import Foundation
import Then

// MARK: - Shell helper

enum Shell {
    /// 작은 출력 전용 동기 실행기. stdout 과 종료 코드를 함께 반환한다(stderr 은 버린다).
    /// 절대 @MainActor 에서 osascript 같은 블로킹 명령에 쓰지 말 것 — Task.detached 안에서 호출.
    @discardableResult
    static func run(_ path: String, _ args: [String], timeout: TimeInterval = 8) -> (output: String, status: Int32) {
        let out = Pipe()
        let p = Process().then {
            $0.executableURL = URL(fileURLWithPath: path)
            $0.arguments = args
            $0.standardOutput = out
            $0.standardError = FileHandle.nullDevice
        }
        do { try p.run() } catch { return ("", -1) }
        // 워치독: 응답 없는 lsof/ps(예: 끊긴 NFS/SMB 마운트)가 스캔을 영구히 막지 않도록 강제 종료한다.
        let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        killer.cancel()
        return (String(decoding: data, as: UTF8.self), p.terminationStatus)
    }
}

// MARK: - System process protection

/// dev 서버를 죽이려다 macOS 핵심 프로세스를 실수로 죽이지 않도록 표시할 대상.
enum SystemProtection {
    static let names: Set<String> = [
        "ControlCenter", "ControlCe", "rapportd", "rapport", "sharingd",
        "WindowServer", "loginwindow", "launchd", "identityservicesd",
        "nsurlsessiond", "remoted", "sshd", "cupsd", "mDNSResponder",
        "apsd", "trustd", "AirPlayXPCHelper", "coreaudiod", "bluetoothd",
    ]
    static func isProtected(command: String, fullCommand: String) -> Bool {
        if names.contains(command) { return true }
        if names.contains(where: { command.hasPrefix($0) }) { return true }
        return fullCommand.hasPrefix("/System/Library/")
            || fullCommand.hasPrefix("/usr/libexec/")
            || fullCommand.hasPrefix("/usr/sbin/")
    }
}

// MARK: - Project resolver

/// java/IDE 프로세스의 명령줄에서 "실제 프로젝트 루트"를 최선으로 추정한다.
/// IntelliJ 가 Tomcat/JVM 을 자기 디렉터리에서 실행하면 cwd 로는 프로젝트를 알 수 없으므로,
/// catalina.base 의 배포 설정(docBase)이나 classpath 의 빌드 출력 경로에서 역추적한다.
enum ProjectResolver {
    /// 해석 성공 시 프로젝트 루트 경로, 실패 시 "".
    static func resolve(args: String, cwd: String) -> String {
        if let base = flagValue("-Dcatalina.base=", in: args), let doc = tomcatDocBase(base) {
            return stripBuildDir(doc)
        }
        if let proj = classpathProject(args) { return proj }
        return ""
    }

    /// "-Dcatalina.base=" 같은 접두사 뒤 공백 전까지의 값(해당 경로엔 공백 없음).
    static func flagValue(_ prefix: String, in s: String) -> String? {
        guard let r = s.range(of: prefix) else { return nil }
        let rest = s[r.upperBound...]
        let end = rest.firstIndex(of: " ") ?? rest.endIndex
        let v = String(rest[..<end])
        return v.isEmpty ? nil : v
    }

    /// catalina.base/conf 의 컨텍스트 XML 에서 첫 docBase 값을 읽는다.
    static func tomcatDocBase(_ base: String) -> String? {
        let fm = FileManager.default
        var files: [String] = []
        let ctxDir = base + "/conf/Catalina/localhost"
        if let items = try? fm.contentsOfDirectory(atPath: ctxDir) {
            files = items.filter { $0.hasSuffix(".xml") }.map { ctxDir + "/" + $0 }
        }
        files.append(base + "/conf/server.xml")
        for path in files {
            guard let xml = try? String(contentsOfFile: path, encoding: .utf8),
                  let doc = firstCapture(#"docBase="([^"]+)""#, in: xml) else { continue }
            return doc
        }
        return nil
    }

    /// classpath 등에 등장하는 빌드 출력 경로에서 그 앞 경로(프로젝트 루트)를 떼어낸다.
    static func classpathProject(_ args: String) -> String? {
        let markers = ["/out/production/", "/out/test/", "/build/classes/", "/target/classes", "/build/libs/"]
        for m in markers {
            guard let r = args.range(of: m) else { continue }
            let before = args[..<r.lowerBound]
            let sp = before.lastIndex(of: " ")
            let cp = before.lastIndex(of: ":")
            let bound: String.Index?
            switch (sp, cp) {
            case let (.some(a), .some(b)): bound = max(a, b)
            case let (.some(a), nil):      bound = a
            case let (nil, .some(b)):      bound = b
            default:                       bound = nil
            }
            let start = bound.map { before.index(after: $0) } ?? before.startIndex
            let proj = String(args[start..<r.lowerBound])
            if proj.hasPrefix("/") { return proj }
        }
        return nil
    }

    /// /x/y/target/ROOT.war → /x/y. 빌드 디렉터리가 없으면 .war/.jar 의 상위 폴더.
    static func stripBuildDir(_ path: String) -> String {
        for marker in ["/target/", "/build/", "/out/"] {
            if let r = path.range(of: marker) { return String(path[..<r.lowerBound]) }
        }
        if path.hasSuffix(".war") || path.hasSuffix(".jar") {
            return (path as NSString).deletingLastPathComponent
        }
        return path
    }

    static func firstCapture(_ pattern: String, in text: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let m = re.firstMatch(in: text, range: range), m.numberOfRanges > 1,
              let r = Range(m.range(at: 1), in: text) else { return nil }
        return String(text[r])
    }
}

// MARK: - Scanner

/// pid 단위로 안정적인(수명 동안 변하지 않는) 보강 정보. 캐시 키는 pid.
/// `command` 는 pid 재사용 감지를 위한 신원 식별자(실시간 lsof 값과 다르면 캐시 무효).
struct Enrichment: Sendable {
    var command: String
    var fullCommand: String
    var workingDir: String
    var projectPath: String
}

/// 저수준 lsof/ps 파싱 헬퍼 모음. 스캔 오케스트레이션은 `SystemPortScanner`(Services.swift)가 담당.
enum PortScanner {
    /// lsof 로 LISTEN 소켓 목록만 파싱(보강 전). 동기, 메인 밖에서 호출.
    static func rawListeners() -> [PortProcess] {
        let raw = Shell.run("/usr/sbin/lsof",
                            ["-nP", "-w", "-iTCP", "-sTCP:LISTEN", "-F", "pcLtPn"]).output
        var byKey: [String: PortProcess] = [:]
        var order: [String] = []
        var pid: Int32 = -1
        var cmd = ""
        var user = ""
        var ftype = ""
        var proto = ""

        for sub in raw.split(separator: "\n", omittingEmptySubsequences: true) {
            let line = String(sub)
            guard let tag = line.first else { continue }
            let val = String(line.dropFirst())
            switch tag {
            case "p":
                pid = Int32(val) ?? -1
                cmd = ""; user = ""; ftype = ""; proto = ""
            case "c": cmd = val
            case "L": user = val
            case "f": ftype = ""; proto = ""
            case "t": ftype = val
            case "P": proto = val
            case "n":
                guard pid > 0, let (host, port) = parseHostPort(val) else { continue }
                let key = "\(pid)-\(port)"
                if var ex = byKey[key] {
                    if !host.isEmpty, !ex.addresses.contains(host) { ex.addresses.append(host) }
                    if !ftype.isEmpty, !ex.families.contains(ftype) { ex.families.append(ftype) }
                    byKey[key] = ex
                } else {
                    byKey[key] = PortProcess(
                        pid: pid, port: port, command: cmd, user: user,
                        addresses: host.isEmpty ? [] : [host],
                        families: ftype.isEmpty ? [] : [ftype],
                        proto: proto.isEmpty ? "TCP" : proto,
                        fullCommand: "", workingDir: "", projectPath: "", isProtected: false)
                    order.append(key)
                }
            default: break
            }
        }
        return order.compactMap { byKey[$0] }
    }

    /// "*:3000", "127.0.0.1:8080", "[::1]:5173" → (host, port)
    static func parseHostPort(_ raw: String) -> (String, Int)? {
        var s = raw
        if let arrow = s.range(of: "->") { s = String(s[..<arrow.lowerBound]) }
        guard let colon = s.lastIndex(of: ":") else { return nil }
        let host = String(s[..<colon])
        guard let port = Int(String(s[s.index(after: colon)...])) else { return nil }
        return (host, port)
    }

    /// 여러 PID 의 전체 명령줄을 한 번의 ps 호출로 가져온다.
    static func fullCommands(for pids: Set<Int32>) -> [Int32: String] {
        guard !pids.isEmpty else { return [:] }
        let raw = Shell.run("/bin/ps",
                            ["-ww", "-o", "pid=", "-o", "args=",
                             "-p", pids.map(String.init).joined(separator: ",")]).output
        var map: [Int32: String] = [:]
        for sub in raw.split(separator: "\n") {
            let line = String(sub).trimmingCharacters(in: .whitespaces)
            guard let sp = line.firstIndex(of: " "),
                  let pid = Int32(String(line[..<sp])) else { continue }
            map[pid] = String(line[line.index(after: sp)...]).trimmingCharacters(in: .whitespaces)
        }
        return map
    }

    /// 각 PID 의 작업 디렉터리(cwd)를 한 번의 lsof 호출로 가져온다.
    static func workingDirs(for pids: Set<Int32>) -> [Int32: String] {
        guard !pids.isEmpty else { return [:] }
        let raw = Shell.run("/usr/sbin/lsof",
                            ["-w", "-a", "-d", "cwd", "-Fpn",
                             "-p", pids.map(String.init).joined(separator: ",")]).output
        var map: [Int32: String] = [:]
        var cur: Int32 = -1
        for sub in raw.split(separator: "\n") {
            let line = String(sub)
            guard let tag = line.first else { continue }
            let val = String(line.dropFirst())
            switch tag {
            case "p": cur = Int32(val) ?? -1
            case "n": if cur > 0, map[cur] == nil { map[cur] = val }
            default: break
            }
        }
        return map
    }
}
