import SwiftUI
import ServiceManagement

@main
struct PortKillerApp: App {
    @State private var monitor = PortMonitor()

    var body: some Scene {
        // 본체 윈도우 — 필터링/테이블/다중선택 종료
        Window("포트킬러", id: "main") {
            MainWindowView()
                .environment(monitor)
        }
        .defaultSize(width: 780, height: 480)
        .commands { CommandGroup(replacing: .newItem) {} }

        // 메뉴막대(제어센터 옆) — 빠른 조회/종료
        MenuBarExtra {
            MenuBarView()
                .environment(monitor)
        } label: {
            Image(systemName: "bolt.horizontal.circle")
        }
        .menuBarExtraStyle(.window)
    }
}

/// 로그인 시 자동 실행 (SMAppService). /Applications 에 설치된 서명 앱에서 가장 안정적.
enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }
    static var requiresApproval: Bool { SMAppService.mainApp.status == .requiresApproval }

    @discardableResult
    static func set(_ on: Bool) -> Bool {
        do {
            if on {
                try SMAppService.mainApp.register()
            } else if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            }
            return true
        } catch {
            NSLog("PortKiller 로그인 항목 오류: \(error.localizedDescription)")
            return false
        }
    }
}
