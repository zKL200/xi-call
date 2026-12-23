import SwiftUI

@main
struct XiCallApp: App {
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .onAppear { BackgroundKeeper.shared.start() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { BackgroundKeeper.shared.start() }
        }
    }
}
