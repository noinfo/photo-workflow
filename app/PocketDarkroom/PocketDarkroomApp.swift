import SwiftUI

@main
struct PocketDarkroomApp: App {
    @Environment(\.scenePhase) private var phase
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            ProjectsView()
                .environment(model)
                .tint(Color(red: 0.85, green: 0.60, blue: 0.29))
                .task { await model.start() }
                .onChange(of: phase) { model.isOnScreen(phase != .background) }
        }
    }
}
