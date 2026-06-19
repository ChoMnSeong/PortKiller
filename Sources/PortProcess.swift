import Foundation

/// 하나의 (프로세스, 포트) 조합. 같은 프로세스가 여러 포트를 열면 행이 여러 개가 된다.
struct PortProcess: Identifiable, Hashable, Sendable {
    let pid: Int32
    let port: Int
    let command: String       // lsof 가 보고한 짧은 커맨드 이름 (node, java, python3 …)
    let user: String          // 로그인 이름
    var addresses: [String]   // *, 127.0.0.1, [::1] …
    var families: [String]    // IPv4 / IPv6
    var proto: String         // TCP
    var fullCommand: String   // ps 가 보고한 전체 명령줄
    var workingDir: String    // 프로세스의 작업 디렉터리(cwd)
    var projectPath: String   // 명령줄에서 해석한 실제 프로젝트 루트(IDE 실행 등). 없으면 ""
    var isProtected: Bool      // 시스템/중요 프로세스로 추정 → 종료 시 확인 요구

    var id: String { "\(pid)-\(port)" }
    var addressText: String { addresses.isEmpty ? "*" : addresses.joined(separator: ", ") }

    private static let home = NSHomeDirectory()
    private static func abbreviate(_ p: String) -> String {
        if p == home { return "~" }
        if p.hasPrefix(home + "/") { return "~" + p.dropFirst(home.count) }
        return p
    }

    /// 표시용 위치: 프로젝트가 해석되면 그것, 아니면 cwd.
    var locationPath: String { projectPath.isEmpty ? workingDir : projectPath }
    /// 홈을 ~ 로 축약한 위치 경로.
    var locationDisplay: String { locationPath.isEmpty ? "" : Self.abbreviate(locationPath) }
    /// 위치의 마지막 구성요소(프로젝트/폴더 이름). "/" 나 빈 값이면 빈 문자열.
    var locationName: String {
        let p = locationPath
        guard !p.isEmpty, p != "/" else { return "" }
        return (p as NSString).lastPathComponent
    }
    /// 프로젝트를 명령줄에서 해석해 cwd 와 다를 때(= IDE 가 다른 곳에서 실행) true.
    var locationIsResolved: Bool { !projectPath.isEmpty && projectPath != workingDir }

    /// 포트/이름/PID/사용자/경로 어디에든 매칭(빈 질의는 모두 통과).
    func matches(_ q: String) -> Bool {
        q.isEmpty
            || "\(port)".contains(q)
            || command.localizedCaseInsensitiveContains(q)
            || fullCommand.localizedCaseInsensitiveContains(q)
            || workingDir.localizedCaseInsensitiveContains(q)
            || projectPath.localizedCaseInsensitiveContains(q)
            || "\(pid)".contains(q)
            || user.localizedCaseInsensitiveContains(q)
    }
}

extension Array where Element == PortProcess {
    /// "내 프로세스만" + 검색어로 필터링.
    func filtered(myOnly: Bool, me: String, query: String) -> [PortProcess] {
        filter { (!myOnly || $0.user == me) && $0.matches(query) }
    }
}
