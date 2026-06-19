import SwiftUI
import AppKit

struct MainWindowView: View {
    @Environment(PortMonitor.self) private var monitor
    @AppStorage("myProcessesOnly") private var myOnly = true
    @AppStorage("autoRefresh") private var autoRefresh = true
    @AppStorage("forceKill") private var forceKill = false
    @State private var search = ""
    @State private var selection = Set<PortProcess.ID>()
    @State private var pending: PendingKill?

    struct PendingKill: Equatable {
        let ids: Set<PortProcess.ID>
        let force: Bool
    }

    private let me = NSUserName()   // 렌더마다 NSUserName() 호출하지 않도록 1회 캐시
    private var rows: [PortProcess] {
        monitor.processes.filtered(myOnly: myOnly, me: me, query: search)
    }

    var body: some View {
        VStack(spacing: 0) {
            ProcessTable(
                rows: rows,
                selection: $selection,
                totalCount: monitor.processes.count,
                onContextKill: { ids, force in requestKill(ids, force: force) },
                onPrimary: { ids in requestKill(ids, force: forceKill) }
            )
            Divider()
            ProcessStatusBar(
                shown: rows.count,
                total: monitor.processes.count,
                lastScanText: monitor.lastScanText,
                isLoading: monitor.isLoading,
                errorText: monitor.errorText
            )
            .equatable()   // 입력이 같으면 상태바 재평가 생략
        }
        .toolbar { toolbarContent }
        .searchable(text: $search, prompt: "포트 · 프로세스 · PID · 사용자")
        .navigationTitle("포트킬러")
        .onChange(of: monitor.processes) { _, new in
            selection.formIntersection(Set(new.map(\.id)))   // 사라진 행의 선택 잔여 제거
        }
        .task(id: autoRefresh) {
            monitor.refresh()
            guard autoRefresh else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                if Task.isCancelled { break }
                monitor.refresh()
            }
        }
        .confirmationDialog(
            confirmTitle,
            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
            titleVisibility: .visible
        ) {
            if let pk = pending {
                Button(pk.force ? "강제 종료" : "종료", role: .destructive) {
                    monitor.kill(ids: pk.ids, force: pk.force)
                    selection.subtract(pk.ids)
                    pending = nil
                }
            }
            Button("취소", role: .cancel) { pending = nil }
        } message: {
            if pendingHasProtected {
                Text("선택 항목에 시스템/중요 프로세스가 포함되어 있습니다. 주의하세요.")
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Toggle(isOn: $myOnly) { Label("내 프로세스만", systemImage: "person.crop.circle") }
                .toggleStyle(.button).help("현재 사용자가 소유한 프로세스만 표시")
            Toggle(isOn: $autoRefresh) { Label("자동", systemImage: "arrow.triangle.2.circlepath") }
                .toggleStyle(.button).help("5초마다 자동 새로고침")
            Toggle(isOn: $forceKill) { Label("강제", systemImage: "bolt.fill") }
                .toggleStyle(.button).help("켜면 SIGKILL 로 즉시 종료")

            Button { monitor.refresh() } label: { Label("새로고침", systemImage: "arrow.clockwise") }

            Button { requestKill(selection, force: forceKill) } label: {
                Label("선택 종료", systemImage: "stop.circle")
            }
            .disabled(selection.isEmpty)
        }
    }

    // MARK: Kill flow

    private func requestKill(_ ids: Set<PortProcess.ID>, force: Bool) {
        guard !ids.isEmpty else { return }
        pending = PendingKill(ids: ids, force: force)
    }

    private var confirmTitle: String {
        guard let pk = pending else { return "" }
        let n = Set(monitor.processes.filter { pk.ids.contains($0.id) }.map(\.pid)).count
        return "선택한 \(n)개 프로세스를 \(pk.force ? "강제 " : "")종료할까요?"
    }

    private var pendingHasProtected: Bool {
        guard let pk = pending else { return false }
        return monitor.processes.contains { pk.ids.contains($0.id) && $0.isProtected }
    }
}
