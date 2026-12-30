import SwiftUI

@main
struct AlexmoneyApp: App {
    @State private var model = AppModel.shared
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(\.locale, Locale(identifier: "pt_BR"))
                .tint(Color.brand)
                .onChange(of: phase) { _, new in
                    if new != .active { model.pause(); return }
                    model.refreshDay()
                    if model.unreadable { model.retry() }
                    model.drainNotices()
                }
                .task(id: phase) {
                    guard phase == .active else { return }
                    model.drainNotices()
                    await model.sync.automatic()
                }
                .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in model.refreshDay() }
        }
    }
}
