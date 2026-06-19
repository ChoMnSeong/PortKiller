import Foundation
import Darwin

// MARK: - Service 추상화 (프로토콜 지향 + 의존성 주입)
//
// ViewModel(PortMonitor)은 아래 추상화에만 의존한다. 운영에선 System*/Signal* 구현체가,
// 테스트에선 목(mock)이 주입되므로 결합도가 낮고 단위 테스트가 가능하다.

/// 포트 스캔 서비스.
protocol PortScanning: Sendable {
    /// LISTEN 중인 TCP 소켓을 수집한다. 비싼 보강(ps/cwd/프로젝트 해석)은 캐시에 없는 새 pid 에만 수행.
    func scan(cache: [Int32: Enrichment]) async -> (list: [PortProcess], cache: [Int32: Enrichment])
}

/// 프로세스 종료 서비스(신호 전송 + 권한 폴백). 부수효과를 한 곳에 격리한다.
protocol ProcessKilling: Sendable {
    /// 신호 전송. 반환 errno(0 = 성공).
    func send(_ signal: Int32, to pid: Int32) -> Int32
    /// 살아있는지(kill(pid,0)). 권한 부족(EPERM)도 "살아있음"으로 본다.
    func isAlive(_ pid: Int32) -> Bool
    /// 관리자 권한으로 SIGKILL. 성공 여부.
    func privilegedKill(_ pid: Int32) async -> Bool
}

// MARK: - 운영 구현체

/// lsof/ps 기반 스캐너. pid 단위 보강 캐시로 정상 새로고침은 lsof 1회만 수행한다.
struct SystemPortScanner: PortScanning {
    func scan(cache: [Int32: Enrichment]) async -> (list: [PortProcess], cache: [Int32: Enrichment]) {
        var base = await Task.detached(priority: .userInitiated) { PortScanner.rawListeners() }.value
        let liveCmd = Dictionary(base.map { ($0.pid, $0.command) }, uniquingKeysWith: { a, _ in a })
        // 캐시 유지: pid 가 살아있고 + 실시간 command 일치(= 같은 프로세스) + cwd 조회 성공했던 것.
        // pid 재사용 시 죽은 프로세스 정보를 재활용하지 않고, 빈 cwd(일시적 실패)는 재조회한다.
        var enrich = cache.filter { pid, e in
            liveCmd[pid] == e.command && !e.workingDir.isEmpty
        }
        let newPids = Set(liveCmd.keys).subtracting(enrich.keys)

        if !newPids.isEmpty {
            // 새 pid 의 전체 명령줄과 cwd 를 병렬 조회(두 detached 작업 동시 시작)
            let argsTask = Task.detached(priority: .userInitiated) { PortScanner.fullCommands(for: newPids) }
            let cwdTask  = Task.detached(priority: .userInitiated) { PortScanner.workingDirs(for: newPids) }
            let args = await argsTask.value
            let cwds = await cwdTask.value
            let resolved = await Task.detached(priority: .userInitiated) { () -> [Int32: Enrichment] in
                var m: [Int32: Enrichment] = [:]
                for pid in newPids {
                    let full = args[pid] ?? ""
                    let cwd = cwds[pid] ?? ""
                    m[pid] = Enrichment(command: liveCmd[pid] ?? "", fullCommand: full, workingDir: cwd,
                                        projectPath: ProjectResolver.resolve(args: full, cwd: cwd))
                }
                return m
            }.value
            enrich.merge(resolved) { _, new in new }
        }

        for i in base.indices {
            let cached = enrich[base[i].pid]
            let cachedFull = cached?.fullCommand ?? ""
            let full = cachedFull.isEmpty ? base[i].command : cachedFull
            base[i].fullCommand = full
            base[i].workingDir = cached?.workingDir ?? ""
            base[i].projectPath = cached?.projectPath ?? ""
            base[i].isProtected = SystemProtection.isProtected(command: base[i].command, fullCommand: full)
        }
        base.sort {
            $0.port != $1.port
                ? $0.port < $1.port
                : $0.command.localizedCaseInsensitiveCompare($1.command) == .orderedAscending
        }
        return (base, enrich)
    }
}

/// POSIX 신호 + osascript 관리자 폴백 기반 킬러.
struct SignalProcessKiller: ProcessKilling {
    func send(_ signal: Int32, to pid: Int32) -> Int32 {
        Darwin.kill(pid, signal) == 0 ? 0 : errno
    }

    func isAlive(_ pid: Int32) -> Bool {
        Darwin.kill(pid, 0) == 0 || errno == EPERM
    }

    func privilegedKill(_ pid: Int32) async -> Bool {
        let result = await Task.detached(priority: .userInitiated) {
            // 관리자 암호 입력 시간을 고려해 워치독 타임아웃을 길게 둔다.
            Shell.run("/usr/bin/osascript",
                      ["-e", "do shell script \"/bin/kill -9 \(pid)\" with administrator privileges"],
                      timeout: 300)
        }.value
        return result.status == 0
    }
}
