import AVKit
import SwiftUI

/// Native HLS playback through AVPlayer (used by the HiAnime path, where the
/// local proxy serves a rewritten master playlist from 127.0.0.1).
///
/// The player model is owned by `PlaybackScreen` so it can be stopped
/// explicitly when the player is dismissed, instead of relying only on the
/// view's `onDisappear`.
struct HLSPlayerView: View {
    @ObservedObject var model: HLSPlayerModel
    let url: URL
    var startTime: Double = 0
    var onProgress: (Double, Double) -> Void = { _, _ in }
    /// Fired on any tap on the video (alongside the player's own controls,
    /// which still toggle play/pause as usual).
    var onTap: () -> Void = {}

    var body: some View {
        ZStack {
            Color.black
            VideoPlayer(player: model.player)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay {
            if model.loading {
                ProgressView()
                    .controlSize(.large)
                    .tint(.white)
            }
        }
        .overlay {
            if let error = model.errorMessage {
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.largeTitle)
                    Text(error)
                        .multilineTextAlignment(.center)
                        .font(.callout)
                        .frame(maxWidth: 420)
                }
                .foregroundStyle(.white)
                .padding(24)
                .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 14))
            }
        }
        .simultaneousGesture(TapGesture().onEnded { onTap() })
        .onAppear {
            model.onProgress = onProgress
            model.load(url: url, startTime: startTime)
        }
        .onChange(of: url) { _, newValue in
            model.onProgress = onProgress
            model.load(url: newValue, startTime: startTime)
        }
        .onDisappear {
            model.stop()
        }
    }
}

@MainActor
final class HLSPlayerModel: ObservableObject {
    let player = AVPlayer()

    @Published var loading = true
    @Published var errorMessage: String?
    /// True only while actually playing; used to keep chrome visible when paused.
    @Published private(set) var isPlaying = false

    var onProgress: ((Double, Double) -> Void)?

    private var statusObservation: NSKeyValueObservation?
    private var rateObservation: NSKeyValueObservation?
    private var timeObserver: Any?
    private var loadedURL: URL?

    init() {
        player.actionAtItemEnd = .pause
        player.allowsExternalPlayback = true

        rateObservation = player.observe(\.timeControlStatus, options: [.initial, .new]) { [weak self] player, _ in
            Task { @MainActor in
                self?.isPlaying = player.timeControlStatus == .playing
            }
        }

        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 5, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            Task { @MainActor in
                guard let self, let item = self.player.currentItem else { return }
                let duration = item.duration.seconds
                guard duration.isFinite, duration > 0 else { return }
                self.onProgress?(time.seconds, duration)
            }
        }
    }

    deinit {
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
        }
    }

    func load(url: URL, startTime: Double) {
        guard loadedURL != url else { return }
        loadedURL = url
        loading = true
        errorMessage = nil

        player.pause()
        let item = AVPlayerItem(url: url)
        player.replaceCurrentItem(with: item)

        statusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            Task { @MainActor in
                guard let self else { return }
                switch item.status {
                case .readyToPlay:
                    self.loading = false
                    if startTime > 1 {
                        self.player.seek(
                            to: CMTime(seconds: startTime, preferredTimescale: 600),
                            toleranceBefore: .zero,
                            toleranceAfter: .zero
                        ) { _ in
                            Task { @MainActor in self.player.play() }
                        }
                    } else {
                        self.player.play()
                    }
                case .failed:
                    self.loading = false
                    self.errorMessage = item.error?.localizedDescription
                        ?? "The stream could not be played."
                default:
                    break
                }
            }
        }
    }

    /// Pauses without dropping the item, e.g. when the app is backgrounded.
    func pause() {
        player.pause()
    }

    /// Full teardown: pause, drop the item and retire the AVPlayer.
    func stop() {
        player.pause()
        player.rate = 0
        isPlaying = false
        player.replaceCurrentItem(with: nil)
        statusObservation = nil
        loadedURL = nil
        loading = true
        errorMessage = nil

        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(
            false,
            options: .notifyOthersOnDeactivation
        )
        #endif
    }
}
