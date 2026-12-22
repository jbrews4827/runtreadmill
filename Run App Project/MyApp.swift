import SwiftUI

@main struct MyApp: App {
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .onAppear {
                    ScreenWakeLock.setEnabled(true)
                }
        }
        .onChange(of: scenePhase) { _, phase in
            ScreenWakeLock.setEnabled(phase == .active)
        }
    }
}
