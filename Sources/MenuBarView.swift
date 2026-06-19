import SwiftUI
import AppKit
import Then

struct MenuBarView: View {
    @Environment(PortMonitor.self) private var monitor
    @Environment(\.openWindow) private var openWindow
    @AppStorage("myProcessesOnly") private var myOnly = true
    @State private var search = ""
    @State private var loginItemOn = LoginItem.isEnabled

    private let me = NSUserName()   // 렌더마다 NSUserName() 호출하지 않도록 1회 캐시
    private var filtered: [PortProcess] {
        monitor.processes.filtered(myOnly: myOnly, me: me, query: search)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header

            TextField("포트 또는 프로세스 검색", text: $search)
                .textFieldStyle(.roundedBorder)

            HStack {
                Toggle("내 프로세스만", isOn: $myOnly)
                    .toggleStyle(.checkbox).controlSize(.small).font(.caption)
                Spacer()
                if let t = monitor.lastScanText {
                    Text("갱신 \(t)").font(.caption2).foregroundStyle(.tertiary)
                }
            }

            content

            if let err = monitor.errorText {
                Text(err).font(.caption).foregroundStyle(.red).lineLimit(2)
            }

            Divider()
            footer
        }
        .padding(12)
        .frame(width: 430)
        .task {
            // 팝오버가 보이는 동안에만 폴링 (닫히면 .task 가 취소됨)
            while !Task.isCancelled {
                monitor.refresh()
                try? await Task.sleep(for: .seconds(4))
            }
        }
    }

    @ViewBuilder private var content: some View {
        if monitor.processes.isEmpty && monitor.isLoading {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("스캔 중…").foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 56)
        } else if filtered.isEmpty {
            Text(monitor.processes.isEmpty ? "열려 있는 포트가 없습니다" : "검색 결과가 없습니다")
                .font(.callout).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 56)
        } else {
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(filtered) { p in
                        MenuPortRow(process: p, me: me) { force in attemptKill(p, force: force) }
                            .equatable()   // process·me 가 같으면 행 body 재평가 생략
                    }
                }
            }
            // 메뉴막대 팝오버는 콘텐츠에 맞춰 자동 크기가 잡혀 ScrollView 가 찌부러지므로
            // 명시적 높이를 준다(행 수에 맞추되 240~460 범위).
            .frame(height: min(max(CGFloat(filtered.count) * 46 + 6, 240), 460))
        }
    }

    private var header: some View {
        HStack {
            Image(systemName: "bolt.horizontal.circle.fill").foregroundStyle(.tint)
            Text("포트킬러").font(.headline)
            Text("\(filtered.count)")
                .font(.caption).foregroundStyle(.secondary)
                .padding(.horizontal, 6).padding(.vertical, 1)
                .background(Capsule().fill(Color.primary.opacity(0.08)))
            Spacer()
            if monitor.isLoading { ProgressView().controlSize(.small) }
            Button { monitor.refresh() } label: { Image(systemName: "arrow.clockwise") }
                .buttonStyle(.borderless).help("새로고침")
        }
    }

    private var footer: some View {
        VStack(spacing: 6) {
            Toggle("로그인 시 자동 실행", isOn: Binding(
                get: { loginItemOn },
                set: { want in
                    _ = LoginItem.set(want)
                    loginItemOn = LoginItem.isEnabled
                    if want && !loginItemOn {
                        monitor.errorText = LoginItem.requiresApproval
                            ? "시스템 설정 → 일반 → 로그인 항목에서 ‘포트킬러’를 켜 주세요"
                            : "로그인 항목 등록 실패 — /Applications 에 설치 후 다시 시도하세요"
                    } else {
                        monitor.errorText = nil
                    }
                }
            ))
            .toggleStyle(.switch).controlSize(.mini).font(.caption)

            HStack {
                Button("전체 목록 열기") {
                    openWindow(id: "main")
                    NSApp.activate()
                }
                Spacer()
                Button("종료") { NSApp.terminate(nil) }
            }
        }
    }

    /// 보호 대상이면 NSAlert 로 확인을 받고, 일반 dev 서버는 곧바로 종료(빠른 경로).
    private func attemptKill(_ p: PortProcess, force: Bool) {
        guard p.isProtected else { monitor.kill(p, force: force); return }
        let alert = NSAlert().then {
            $0.alertStyle = .warning
            $0.messageText = "시스템 프로세스 종료"
            $0.informativeText = "‘\(p.command)’ (PID \(p.pid)) 은(는) 시스템/중요 프로세스로 보입니다.\n정말 \(force ? "강제 " : "")종료할까요?"
            $0.addButton(withTitle: force ? "강제 종료" : "종료")
            $0.addButton(withTitle: "취소")
        }
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn {
            monitor.kill(p, force: force)
        }
    }
}
