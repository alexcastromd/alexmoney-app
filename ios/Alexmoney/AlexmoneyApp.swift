import SwiftUI

@main
struct AlexmoneyApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(\.locale, Locale(identifier: "pt_BR"))
                .tint(Color.brand)
                .onChange(of: phase) { _, new in if new == .active { model.refreshDay() } else { model.pause() } }
                .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in model.refreshDay() }
        }
    }
}
