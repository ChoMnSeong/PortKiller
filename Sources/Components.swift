import SwiftUI

// MARK: - 위치(프로젝트/cwd) 라벨 — 메뉴막대·표 공용

struct LocationLabel: View, Equatable {   // 값이 같으면 재평가 생략 (자동 합성 ==)
    let process: PortProcess
    var compact = false   // 메뉴막대: 폴더 이름만, 표: 전체 경로

    var body: some View {
        if process.locationDisplay.isEmpty {
            Text("—").foregroundStyle(.tertiary)
        } else {
            Label(compact ? process.locationName : process.locationDisplay,
                  systemImage: process.locationIsResolved ? "shippingbox" : "folder")
                .lineLimit(1)
                .truncationMode(compact ? .tail : .head)
                .help(process.locationIsResolved
                      ? "프로젝트: \(process.locationPath)\ncwd: \(process.workingDir)"
                      : process.locationPath)
        }
    }
}

// MARK: - 메뉴막대 한 줄

struct MenuPortRow: View, Equatable {
    let process: PortProcess
    let me: String
    let onKill: (_ force: Bool) -> Void

    // 클로저는 비교에서 제외하고 데이터(process·me)만 비교 → 변하지 않은 행은 재평가 생략.
    static func == (lhs: MenuPortRow, rhs: MenuPortRow) -> Bool {
        lhs.process == rhs.process && lhs.me == rhs.me
    }

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    if process.isProtected {
                        Image(systemName: "lock.shield")
                            .font(.caption2).foregroundStyle(.secondary).help("시스템/중요 프로세스")
                    }
                    Text(":" + String(process.port))
                        .font(.system(.body, design: .monospaced)).bold()
                }
                Text("\(process.command) · PID \(process.pid)\(process.user == me ? "" : " · \(process.user)")")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                if !process.locationName.isEmpty {
                    LocationLabel(process: process, compact: true)
                        .font(.caption2).foregroundStyle(.tertiary)
                }
            }
            Spacer(minLength: 4)
            Button { onKill(false) } label: { Image(systemName: "stop.circle") }
                .buttonStyle(.borderless).help("종료 (SIGTERM)")
            Button { onKill(true) } label: { Image(systemName: "bolt.fill").foregroundStyle(.orange) }
                .buttonStyle(.borderless).help("강제 종료 (SIGKILL)")
        }
        .padding(.vertical, 4).padding(.horizontal, 6)
        .background(RoundedRectangle(cornerRadius: 6)
            .fill(Color.primary.opacity(process.isProtected ? 0.07 : 0.04)))
    }
}

// MARK: - 본체 표

struct ProcessTable: View {
    let rows: [PortProcess]
    @Binding var selection: Set<PortProcess.ID>
    let totalCount: Int
    let onContextKill: (_ ids: Set<PortProcess.ID>, _ force: Bool) -> Void
    let onPrimary: (_ ids: Set<PortProcess.ID>) -> Void

    var body: some View {
        Table(rows, selection: $selection) {
            TableColumn("포트") {
                Text(":" + String($0.port)).font(.system(.body, design: .monospaced)).bold()
            }.width(64)
            TableColumn("프로토콜") { Text($0.proto) }.width(min: 56, ideal: 64)
            TableColumn("프로세스") { p in
                HStack(spacing: 4) {
                    if p.isProtected {
                        Image(systemName: "lock.shield").foregroundStyle(.secondary).help("시스템/중요 프로세스")
                    }
                    Text(p.command)
                }
            }.width(min: 100, ideal: 150)
            TableColumn("PID") { Text(String($0.pid)).font(.system(.body, design: .monospaced)) }.width(64)
            TableColumn("사용자") { Text($0.user) }.width(min: 70, ideal: 90)
            TableColumn("프로젝트 · 실행 위치") { LocationLabel(process: $0) }.width(min: 150, ideal: 240)
            TableColumn("전체 명령어") {
                Text($0.fullCommand).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle).help($0.fullCommand)
            }
        }
        .contextMenu(forSelectionType: PortProcess.ID.self) { ids in
            if !ids.isEmpty {
                Button("종료 (SIGTERM)") { onContextKill(ids, false) }
                Button("강제 종료 (SIGKILL)") { onContextKill(ids, true) }
            }
        } primaryAction: { ids in
            onPrimary(ids)
        }
        .overlay {
            if totalCount == 0 {
                ContentUnavailableView("열려 있는 포트가 없습니다",
                                       systemImage: "bolt.horizontal.circle",
                                       description: Text("새로고침을 누르거나 서버를 실행해 보세요"))
            } else if rows.isEmpty {
                ContentUnavailableView.search
            }
        }
    }
}

// MARK: - 본체 하단 상태바

struct ProcessStatusBar: View, Equatable {   // 입력이 같으면 재평가 생략 (자동 합성 ==)
    let shown: Int
    let total: Int
    let lastScanText: String?
    let isLoading: Bool
    let errorText: String?

    var body: some View {
        HStack(spacing: 12) {
            Text("\(shown)개 표시 · 전체 \(total)개").font(.caption).foregroundStyle(.secondary)
            if let t = lastScanText { Text("갱신 \(t)").font(.caption).foregroundStyle(.tertiary) }
            if isLoading { ProgressView().controlSize(.small) }
            Spacer()
            if let err = errorText { Text(err).font(.caption).foregroundStyle(.red).lineLimit(1) }
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
    }
}
