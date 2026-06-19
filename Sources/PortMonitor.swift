import Foundation
import Observation
import Darwin
import Then

/// ViewModel — UI 상태를 보유하고, 스캔/종료는 주입된 서비스(`PortScanning`/`ProcessKilling`)에 위임한다.
/// 뷰가 읽지 않는 내부 상태는 `@ObservationIgnored` 로 두어 불필요한 관찰/무효화를 막는다.
@MainActor
@Observable
final class PortMonitor {
    // 뷰가 관찰하는 상태
    var processes: [PortProcess] = []
    var isLoading = false
    var errorText: String?
    private(set) var lastScan: Date?

    // 주입된 의존성 (관찰 대상 아님)
    @ObservationIgnored private let scanner: PortScanning
    @ObservationIgnored private let killer: ProcessKilling

    // 내부 상태 (뷰가 읽지 않음 → 관찰 제외)
    @ObservationIgnored private var enrichCache: [Int32: Enrichment] = [:]
    @ObservationIgnored private var recentlyKilled: [Int32: Date] = [:]
    @ObservationIgnored private var scanTask: Task<Void, Never>?

    init(scanner: PortScanning = SystemPortScanner(),
         killer: ProcessKilling = SignalProcessKiller()) {
        self.scanner = scanner
        self.killer = killer
    }

    private static let timeFormatter = DateFormatter().then { $0.dateFormat = "HH:mm:ss" }
    var lastScanText: String? { lastScan.map { Self.timeFormatter.string(from: $0) } }

    // MARK: Refresh

    /// 비동기 새로고침. 진행 중이면 합쳐서 무시한다.
    func refresh() {
        guard scanTask == nil else { return }
        if processes.isEmpty { isLoading = true }   // 스피너는 첫 로드 때만(매 폴링마다 깜빡이지 않게)
        let cache = enrichCache
        scanTask = Task { [weak self] in
            guard let self else { return }
            let result = await self.scanner.scan(cache: cache)
            if !Task.isCancelled {
                self.enrichCache = result.cache
                self.apply(result.list)
                self.lastScan = Date()
            }
            self.isLoading = false
            self.scanTask = nil
        }
    }

    /// 스캔 결과 반영. 방금 종료한 프로세스가 (a)이미 죽었으면 깜빡임 없이 숨기고,
    /// (b)아직 살아있으면(SIGTERM 무시 등) 다시 보여 준다.
    private func apply(_ scanned: [PortProcess]) {
        let now = Date()
        recentlyKilled = recentlyKilled.filter { now.timeIntervalSince($0.value) < 6 }
        guard !recentlyKilled.isEmpty else { processes = scanned; return }
        processes = scanned.filter { p in
            guard recentlyKilled[p.pid] != nil else { return true }
            if killer.isAlive(p.pid) { recentlyKilled.removeValue(forKey: p.pid); return true } // 살아남음 → 표시
            return false                                                                        // 죽은 잔상 → 숨김
        }
    }

    // MARK: Kill

    /// 단일 프로세스 종료. SIGTERM(기본) 또는 SIGKILL(force). 권한 부족이면 관리자 폴백.
    func kill(_ proc: PortProcess, force: Bool) {
        let err = killer.send(force ? SIGKILL : SIGTERM, to: proc.pid)
        if err == 0 || err == ESRCH { optimisticRemove(proc.pid); return }
        if err == EPERM {
            Task { [weak self] in
                guard let self else { return }
                if await self.killer.privilegedKill(proc.pid) {
                    self.optimisticRemove(proc.pid)
                } else {
                    self.errorText = "관리자 권한 종료 실패 또는 취소됨 · PID \(proc.pid)"
                }
            }
            return
        }
        errorText = "종료 실패 · PID \(proc.pid): \(String(cString: strerror(err)))"
    }

    /// 선택된 여러 행을 종료. 같은 PID 가 여러 포트로 중복돼도 한 번만 죽는다.
    func kill(ids: Set<PortProcess.ID>, force: Bool) {
        var seen = Set<Int32>()
        for p in processes where ids.contains(p.id) {
            if seen.insert(p.pid).inserted { kill(p, force: force) }
        }
    }

    private func optimisticRemove(_ pid: Int32) {
        recentlyKilled[pid] = Date()
        processes.removeAll { $0.pid == pid }
        errorText = nil
    }
}
