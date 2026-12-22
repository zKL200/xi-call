import SwiftUI

@main
struct XiCallApp: App {
    @StateObject private var keeper = BackgroundKeeper()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .onAppear { keeper.start() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { keeper.start() }
        }
    }
}
