import SwiftUI

@main
@MainActor
struct AnyStreamApp: App {
    @StateObject private var app = AppState()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(app)
                .environmentObject(app.settings)
                .environmentObject(app.library)
                .task { await app.bootstrap() }
        }
        #if os(macOS)
        .defaultSize(width: 1240, height: 840)
        #endif
    }
}
