import SwiftUI

@main
struct PockCamApp: App {
    @StateObject private var settings = SettingsStore()
    @StateObject private var colorways = ColorwayStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(settings)
                .environmentObject(colorways)
                .preferredColorScheme(.dark)
        }
    }
}
