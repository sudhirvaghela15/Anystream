import SwiftUI

struct RootView: View {
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var settings: AppSettings

    @State private var showSplash = true

    var body: some View {
        ZStack {
            content
            if showSplash {
                SplashView()
                    .transition(.opacity)
                    .task {
                        try? await Task.sleep(for: .seconds(2.6))
                        withAnimation(.easeOut(duration: 0.55)) { showSplash = false }
                    }
            }
        }
    }

    private var content: some View {
        Group {
            if settings.isConfigured {
                MainTabView()
            } else {
                SetupView()
            }
        }
        .onChange(of: settings.tmdbToken) { _, _ in
            app.configure()
        }
        .alert(
            "Playback",
            isPresented: Binding(
                get: { app.alertMessage != nil },
                set: { if !$0 { app.alertMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(app.alertMessage ?? "")
        }
    }
}

