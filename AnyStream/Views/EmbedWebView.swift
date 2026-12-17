import SwiftUI
import WebKit

extension Notification.Name {
    /// Broadcast when the player screen closes or the app backgrounds, so every
    /// embed web view can pause its media immediately.
    static let anyStreamPauseEmbedMedia = Notification.Name("AnyStreamPauseEmbedMedia")
}

/// Embed-source player: a WKWebView with ad blocking, popup suppression and
/// optional clean user agent (same role as the Electron `<webview>`).
struct EmbedWebView: View {
    let url: URL
    let cleanUserAgent: Bool
    var onProgress: (Double, Double) -> Void = { _, _ in }
    /// Fired on any tap on the web-video area, without consuming the tap
    /// (the site's own player controls still receive it).
    var onTap: () -> Void = {}

    var body: some View {
        WebViewRepresentable(
            url: url,
            cleanUserAgent: cleanUserAgent,
            onProgress: onProgress,
            onTap: onTap
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
    }
}

// MARK: - Platform wrappers

#if os(iOS)
private struct WebViewRepresentable: UIViewRepresentable {
    let url: URL
    let cleanUserAgent: Bool
    let onProgress: (Double, Double) -> Void
    let onTap: () -> Void

    func makeCoordinator() -> EmbedCoordinator { EmbedCoordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let webView = makeEmbedWebView(coordinator: context.coordinator)
        context.coordinator.onTap = onTap
        context.coordinator.attach(webView)
        context.coordinator.load(url, cleanUserAgent: cleanUserAgent, in: webView)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.onProgress = onProgress
        context.coordinator.onTap = onTap
        context.coordinator.load(url, cleanUserAgent: cleanUserAgent, in: webView)
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: EmbedCoordinator) {
        coordinator.teardown()
    }
}
#else
private struct WebViewRepresentable: NSViewRepresentable {
    let url: URL
    let cleanUserAgent: Bool
    let onProgress: (Double, Double) -> Void
    let onTap: () -> Void

    func makeCoordinator() -> EmbedCoordinator { EmbedCoordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let webView = makeEmbedWebView(coordinator: context.coordinator)
        context.coordinator.onTap = onTap
        context.coordinator.attach(webView)
        context.coordinator.load(url, cleanUserAgent: cleanUserAgent, in: webView)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.onProgress = onProgress
        context.coordinator.onTap = onTap
        context.coordinator.load(url, cleanUserAgent: cleanUserAgent, in: webView)
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator: EmbedCoordinator) {
        coordinator.teardown()
    }
}
#endif

// MARK: - Shared configuration

private func makeEmbedWebView(coordinator: EmbedCoordinator) -> WKWebView {
    let configuration = WKWebViewConfiguration()
    configuration.websiteDataStore = .default()
    configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
    configuration.defaultWebpagePreferences.allowsContentJavaScript = true
    configuration.mediaTypesRequiringUserActionForPlayback = []
    // Let the player page's own fullscreen button work (HTML5 element fullscreen).
    configuration.preferences.isElementFullscreenEnabled = true
    #if os(iOS)
    configuration.allowsInlineMediaPlayback = true
    #endif

    let webView = WKWebView(frame: .zero, configuration: configuration)
    webView.navigationDelegate = coordinator
    webView.uiDelegate = coordinator
    webView.allowsBackForwardNavigationGestures = false
    webView.setContentHuggingPriority(.defaultLow, for: .horizontal)
    webView.setContentHuggingPriority(.defaultLow, for: .vertical)

    #if os(iOS)
    webView.scrollView.contentInsetAdjustmentBehavior = .never
    webView.isOpaque = false
    webView.backgroundColor = .black
    webView.scrollView.backgroundColor = .black
    #else
    webView.underPageBackgroundColor = .black
    #endif

    return webView
}

// MARK: - Coordinator

final class EmbedCoordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
    var onProgress: ((Double, Double) -> Void)?
    var onError: ((String?) -> Void)?
    var onTap: (() -> Void)?

    #if os(iOS)
    private var tapRecognizer: UITapGestureRecognizer?
    #endif

    private weak var webView: WKWebView?
    private var loadedURL: URL?
    private var appliedUserAgent: String?
    private var addedRuleList = false
    private var timer: Timer?
    /// Web views created for `window.open()`. Many embed players start their
    /// real video in one of these, so they must be paused on teardown too.
    private var popups: [WKWebView] = []
    private var pauseObserver: NSObjectProtocol?

    func attach(_ webView: WKWebView) {
        self.webView = webView
        startProgressTimer()

        #if os(iOS)
        // Report taps (to show player chrome) without consuming them:
        // cancelsTouchesInView=false + simultaneous recognition lets the
        // site's own play/pause/quality controls receive the same tap.
        let recognizer = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        recognizer.cancelsTouchesInView = false
        recognizer.delegate = self
        webView.addGestureRecognizer(recognizer)
        tapRecognizer = recognizer
        #endif

        pauseObserver = NotificationCenter.default.addObserver(
            forName: .anyStreamPauseEmbedMedia,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.pauseMedia()
        }
    }

    #if os(iOS)
    @objc private func handleTap() {
        onTap?()
    }
    #endif

    /// Pauses playback but keeps the page visible (used when backgrounding).
    func pauseMedia() {
        var views = popups
        if let webView { views.insert(webView, at: 0) }

        let script = """
        document.querySelectorAll('video,audio').forEach(function(el) {
          try { el.pause(); } catch (e) {}
        });
        """
        for view in views {
            view.pauseAllMediaPlayback(completionHandler: nil)
            view.evaluateJavaScript(script, completionHandler: nil)
        }
    }

    /// Removes the page, releases popups and stops all audio. Called from the
    /// representable's `dismantle` hook when the player screen goes away.
    func teardown() {
        timer?.invalidate()
        timer = nil

        if let pauseObserver {
            NotificationCenter.default.removeObserver(pauseObserver)
        }
        pauseObserver = nil

        pauseMedia()

        for popup in popups {
            popup.stopLoading()
            popup.evaluateJavaScript("document.querySelectorAll('video,audio').forEach(function(el){try{el.pause();el.removeAttribute('src');el.load();}catch(e){}});", completionHandler: nil)
            popup.loadHTMLString("<html><body style='background:#000'></body></html>", baseURL: nil)
            popup.removeFromSuperview()
            popup.navigationDelegate = nil
            popup.uiDelegate = nil
        }
        popups.removeAll()

        if let webView {
            #if os(iOS)
            if let tapRecognizer {
                webView.removeGestureRecognizer(tapRecognizer)
            }
            #endif
            webView.stopLoading()
            webView.loadHTMLString("<html><body style='background:#000'></body></html>", baseURL: nil)
            webView.navigationDelegate = nil
            webView.uiDelegate = nil
        }
        #if os(iOS)
        tapRecognizer = nil
        #endif
        webView = nil
        loadedURL = nil
        onProgress = nil
        onError = nil
        onTap = nil
    }

    func load(_ url: URL, cleanUserAgent: Bool, in webView: WKWebView) {
        self.webView = webView
        #if os(iOS)
        let cleanUA = HTTP.mobileUserAgent
        #else
        let cleanUA = HTTP.desktopUserAgent
        #endif
        let userAgent = cleanUserAgent ? cleanUA : nil

        guard loadedURL != url || appliedUserAgent != userAgent else { return }
        loadedURL = url
        appliedUserAgent = userAgent
        onError?(nil)

        Task { @MainActor in
            if !self.addedRuleList,
               let list = await AdBlocker.shared.contentRuleList() {
                webView.configuration.userContentController.add(list)
                self.addedRuleList = true
            }
            if webView.customUserAgent != userAgent {
                webView.customUserAgent = userAgent
            }
            webView.load(URLRequest(url: url))
        }
    }

    // MARK: Progress (best effort: only same-origin top-level video)

    private func startProgressTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in
            self?.pollProgress()
        }
    }

    private func pollProgress() {
        guard let webView else { return }
        let script = """
        (function(){
          var v = document.querySelector('video');
          if (!v) return null;
          return JSON.stringify({ t: v.currentTime || 0, d: v.duration || 0 });
        })()
        """
        webView.evaluateJavaScript(script) { [weak self] result, _ in
            guard let self,
                  let string = result as? String,
                  let data = string.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return
            }
            let seconds = (object["t"] as? NSNumber)?.doubleValue ?? 0
            let duration = (object["d"] as? NSNumber)?.doubleValue ?? 0
            if duration.isFinite, seconds > 0 || duration > 0 {
                self.onProgress?(seconds, duration)
            }
        }
    }

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        onError?(nil)
    }

    func webView(
        _ webView: WKWebView,
        didFail navigation: WKNavigation!,
        withError error: Error
    ) {
        report(error)
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        report(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if let loadedURL {
            webView.load(URLRequest(url: loadedURL))
        }
    }

    private func report(_ error: Error) {
        let nsError = error as NSError
        guard nsError.code != NSURLErrorCancelled else { return }
        onError?(nsError.localizedDescription)
    }

    // MARK: WKUIDelegate

    /// Electron opened a hidden dummy window for players that call
    /// `window.open()`; mirror that instead of letting popups take over.
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        let popup = WKWebView(frame: .zero, configuration: configuration)
        popup.isHidden = true
        popup.navigationDelegate = self
        popup.uiDelegate = self
        popups.append(popup)
        return popup
    }

    // Auto-dismiss JS dialogs. Embed players sometimes call alert()/confirm()
    // for ad or anti-adblock checks; leaving those unanswered freezes the
    // page's scripts and the video never starts.

    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping () -> Void
    ) {
        completionHandler()
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (Bool) -> Void
    ) {
        completionHandler(false)
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptTextInputPanelWithPrompt prompt: String,
        defaultText: String?,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (String?) -> Void
    ) {
        completionHandler(defaultText)
    }
}

#if os(iOS)
extension EmbedCoordinator: UIGestureRecognizerDelegate {
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }
}
#endif
