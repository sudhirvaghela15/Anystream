import SwiftUI
#if os(iOS)
import UIKit
#endif
#if os(macOS)
import AppKit
#endif

struct PlaybackScreen: View {
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.scenePhase) private var scenePhase

    private let onClose: () -> Void

    @StateObject private var hls = HLSPlayerModel()
    @State private var request: PlaybackRequest
    @State private var embedURL: URL?
    @State private var sourceError: String?
    @State private var hiState: HiAnimeState = .idle
    @State private var proxy: LocalProxy?
    @State private var reloadKey = 0
    @State private var seconds: Double = 0
    @State private var duration: Double = 0
    @State private var lastSaved: Double = 0
    /// iOS overlay top bar: shown on appear/tap, auto-hidden after a delay.
    /// Incrementing the token restarts the `.task(id:)` auto-hide timer.
    @State private var isTopBarVisible = true
    @State private var topBarRefreshToken = 0

    private enum HiAnimeState {
        case idle
        case resolving
        case ready(URL)
        case failed(String)
    }

    init(request: PlaybackRequest, onClose: @escaping () -> Void = {}) {
        _request = State(initialValue: request)
        self.onClose = onClose
    }

    var body: some View {
        playerLayout
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .task(id: request.source) {
                await prepareSource()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background {
                    saveProgress()
                    pausePlayback()
                }
            }
            .onDisappear {
                saveProgress()
                teardown()
                #if os(macOS)
                app.isPlayerActive = false
                #endif
            }
            #if os(macOS)
            .onAppear { app.isPlayerActive = true }
            .navigationTitle(request.detail.displayTitle)
            .toolbar { toolbarContent }
            .onExitCommand(perform: close)
            #else
            .onAppear { showTopBarTemporarily() }
            .onChange(of: isPlayerReady) { _, ready in
                if ready {
                    showTopBarTemporarily()
                } else {
                    keepTopBarVisible()
                }
            }
            .task(id: topBarRefreshToken) {
                await autoHideTopBarAfterDelay()
            }
            #endif
    }

    @ViewBuilder
    private var playerLayout: some View {
        #if os(macOS)
        // No overlay chrome: the video uses the whole content area and the
        // controls live in the window's native toolbar.
        ZStack {
            Color.black.ignoresSafeArea()
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        #else
        // iOS: the top bar overlays the video but sits inside the safe area,
        // below the status bar / Dynamic Island.
        ZStack {
            Color.black.ignoresSafeArea()

            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()

            VStack {
                topBar
                    .opacity(isTopBarVisible ? 1 : 0)
                    .offset(y: isTopBarVisible ? 0 : -8)
                    .allowsHitTesting(isTopBarVisible)
                Spacer(minLength: 0)
            }
            .ignoresSafeArea(edges: .bottom)
        }
        #endif
    }

    // MARK: - Player content

    @ViewBuilder
    private var content: some View {
        if request.source == .hianime {
            switch hiState {
            case .idle, .resolving:
                VStack(spacing: 14) {
                    ProgressView()
                        .controlSize(.large)
                        .tint(.white)
                    Text("Resolving HiAnime stream…")
                        .font(.callout)
                        .foregroundStyle(.white)
                    Text("Search → episode list → decrypt embed config → local proxy")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.55))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            case let .ready(url):
                HLSPlayerView(
                    model: hls,
                    url: url,
                    startTime: request.startTime,
                    onProgress: updateProgress,
                    onTap: { showTopBarTemporarily() }
                )

            case let .failed(message):
                playerError(message)
            }
        } else if let embedURL {
            EmbedWebView(
                url: embedURL,
                cleanUserAgent: request.source.usesCleanUserAgent,
                onProgress: updateProgress,
                onTap: { showTopBarTemporarily() }
            )
            .id(reloadKey)
        } else if let sourceError {
            playerError(sourceError)
        } else {
            ProgressView()
                .tint(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func playerError(_ message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle")
                .font(.largeTitle)
                .foregroundStyle(.orange)

            Text(message)
                .multilineTextAlignment(.center)
                .foregroundStyle(.white)
                .frame(maxWidth: 480)

            HStack(spacing: 12) {
                Button("Try Again") {
                    Task { await prepareSource() }
                }
                .buttonStyle(.borderedProminent)

                if request.source.isEmbed {
                    Button("Reload Page") {
                        reloadKey += 1
                    }
                    .buttonStyle(.bordered)
                }
            }

            Text("If this source stays unavailable, open the source menu above and pick another one.")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.6))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    #if os(macOS)
    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if request.source.isEmbed {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    reloadKey += 1
                } label: {
                    Label("Reload", systemImage: "arrow.clockwise")
                }
                .help("Reload the player page")
            }
        }

        let sources = StreamSources.availableSources(for: request)
        if sources.count > 1 {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    ForEach(sources) { source in
                        Button {
                            switchSource(source)
                        } label: {
                            Text(source == request.source ? "✓ \(source.label)" : source.label)
                        }
                    }
                } label: {
                    Label(request.source.label, systemImage: "rectangle.on.rectangle")
                }
                .help("Choose playback source")
            }
        }

        ToolbarItem(placement: .primaryAction) {
            Button {
                toggleFullScreen()
            } label: {
                Label("Full Screen", systemImage: "arrow.up.left.and.arrow.down.right")
            }
            .help("Toggle Full Screen")
        }
    }
    #endif

    // MARK: - Top bar

    private var topBar: some View {
        HStack(spacing: 12) {
            Button {
                close()
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.bordered)

            VStack(alignment: .leading, spacing: 1) {
                Text(request.detail.displayTitle)
                    .font(.headline)
                    .lineLimit(1)
                Text(secondaryText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            if request.source.isEmbed {
                Button {
                    reloadKey += 1
                    showTopBarTemporarily()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
            }

            let sources = StreamSources.availableSources(for: request)
            if sources.count > 1 {
                Menu {
                    ForEach(sources) { source in
                        Button {
                            switchSource(source)
                        } label: {
                            Text(source == request.source ? "✓ \(source.label)" : source.label)
                        }
                    }
                } label: {
                    Image(systemName: "rectangle.on.rectangle")
                }
                .buttonStyle(.bordered)
            }

            #if os(macOS)
            Button {
                toggleFullScreen()
            } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
            }
            .buttonStyle(.bordered)
            .help("Toggle Full Screen")
            #endif
        }
        .padding(10)
        .background(.ultraThinMaterial)
    }

    private var secondaryText: String {
        var parts: [String] = []
        if request.kind == .movie {
            parts.append("Movie")
        } else {
            parts.append("S\(request.season) · E\(request.episode)")
        }
        if request.source == .hianime {
            parts.append(request.dub ? "Dub" : "Sub")
        }
        parts.append(request.source.label)
        return parts.joined(separator: " · ")
    }

    // MARK: - Auto-hide top bar (iOS overlay only; harmless on macOS)

    /// Only a playing, loaded stream may auto-hide the bar. Resolving,
    /// loading, paused (HiAnime), or error states keep it visible.
    private var isPlayerReady: Bool {
        if request.source == .hianime {
            guard case .ready = hiState else { return false }
            return !hls.loading && hls.errorMessage == nil && hls.isPlaying
        }
        return embedURL != nil && sourceError == nil
    }

    private func showTopBarTemporarily() {
        withAnimation(.easeInOut(duration: 0.25)) { isTopBarVisible = true }
        topBarRefreshToken += 1 // restart the auto-hide timer
    }

    private func keepTopBarVisible() {
        withAnimation(.easeInOut(duration: 0.25)) { isTopBarVisible = true }
        topBarRefreshToken += 1 // cancel any pending hide via task(id:) restart
    }

    private func autoHideTopBarAfterDelay() async {
        guard isPlayerReady else { return }
        #if os(iOS)
        guard !UIAccessibility.isVoiceOverRunning else { return }
        #endif
        try? await Task.sleep(for: .seconds(3))
        guard !Task.isCancelled, isPlayerReady else { return }
        withAnimation(.easeInOut(duration: 0.25)) { isTopBarVisible = false }
    }

    // MARK: - Sources

    private func prepareSource() async {
        // Tear down whatever was playing before switching sources.
        hls.stop()
        NotificationCenter.default.post(name: .anyStreamPauseEmbedMedia, object: nil)

        sourceError = nil
        embedURL = nil
        reloadKey += 1
        seconds = request.startTime
        lastSaved = request.startTime

        if request.source == .hianime {
            hiState = .resolving
            proxy?.stop()
            proxy = nil

            do {
                let stream = try await HiAnimeResolver().resolve(
                    title: StreamSources.hianimeSearchTitle(for: request),
                    episode: StreamSources.hianimeEpisodeNumber(for: request),
                    dub: request.dub
                )
                guard !Task.isCancelled else { return }

                let proxy = LocalProxy(referer: stream.referer)
                try await proxy.start()
                guard !Task.isCancelled else {
                    proxy.stop()
                    return
                }
                guard let url = proxy.playbackURL(for: stream.masterURL) else {
                    proxy.stop()
                    throw LocalProxy.ProxyError.invalidTarget
                }

                self.proxy = proxy
                hiState = .ready(url)
            } catch {
                guard !Task.isCancelled else { return }
                hiState = .failed(error.localizedDescription)
            }
        } else {
            hiState = .idle
            if let url = StreamSources.embedURL(for: request) {
                embedURL = url
            } else {
                sourceError = "\(request.source.label) cannot play this "
                    + (request.kind == .movie ? "movie." : "series.")
            }
        }
    }

    private func switchSource(_ source: PlayerSource) {
        guard source != request.source else { return }
        saveProgress()
        request.startTime = seconds
        request.source = source
        showTopBarTemporarily()
    }

    // MARK: - Teardown

    private func close() {
        saveProgress()
        teardown()
        onClose()
    }

    #if os(macOS)
    private func toggleFullScreen() {
        (NSApp.keyWindow ?? NSApp.mainWindow)?.toggleFullScreen(nil)
    }
    #endif

    /// Stops every kind of playback explicitly. Relying on SwiftUI's
    /// `onDisappear` alone was not enough: a dismissed sheet can keep its
    /// WKWebView alive long enough to continue playing audio.
    private func teardown() {
        hls.stop()
        proxy?.stop()
        proxy = nil
        hiState = .idle
        embedURL = nil
        NotificationCenter.default.post(name: .anyStreamPauseEmbedMedia, object: nil)
    }

    private func pausePlayback() {
        hls.pause()
        NotificationCenter.default.post(name: .anyStreamPauseEmbedMedia, object: nil)
    }

    // MARK: - Progress

    private func updateProgress(_ current: Double, _ total: Double) {
        guard current.isFinite else { return }
        seconds = current
        if total.isFinite, total > 0 {
            duration = total
        }
        if abs(current - lastSaved) > 30 {
            lastSaved = current
            saveProgress()
        }
    }

    private func saveProgress() {
        guard seconds > 1 else { return }
        app.library.record(
            kind: request.kind,
            id: request.detail.id,
            title: request.detail.displayTitle,
            posterPath: request.detail.posterPath,
            season: request.season,
            episode: request.episode,
            seconds: seconds,
            duration: max(duration, seconds)
        )
    }
}
