import SwiftUI
import UIKit
import WebKit

/// Persistent warm transparent WKWebView hosting ONLY the Lander Audio Hook UI
/// inside `SecureStealthOverlay` (invisible to screenshots / recordings when Stealth is ON).
/// Stays warm in memory once opened so toggling the Hook panel never restarts or loses state,
/// with automatic `webViewWebContentProcessDidTerminate` recovery and zero Metal blur overhead.
struct StealthHookWebView: UIViewRepresentable {
    @ObservedObject var controller: WhatsAppWebController
    let rectBox: StealthRectBox
    let hookScale: Double
    let isVisible: Bool

    private static let sharedProcessPool = WKProcessPool()

    private static func makeBlankHTML() -> String {
        """
        <!DOCTYPE html>
        <html lang="es">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no,viewport-fit=cover">
        <style>
        html, body {
            margin: 0 !important;
            padding: 0 !important;
            width: 100% !important;
            height: 100% !important;
            background: transparent !important;
            overflow: hidden !important;
            -webkit-user-select: none !important;
            user-select: none !important;
            touch-action: none !important;
        }
        </style>
        </head>
        <body></body>
        </html>
        """
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(controller: controller, rectBox: rectBox)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.processPool = Self.sharedProcessPool
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []

        let userContent = WKUserContentController()
        let proxy = WeakStealthScriptProxy(delegate: context.coordinator)
        userContent.add(proxy, name: Coordinator.bridgeHandlerName)
        userContent.add(proxy, name: Coordinator.rectsHandlerName)

        if let stealthUIScript = WhatsAppIdentityScripts.stealthHookUIUserScript() {
            userContent.addUserScript(stealthUIScript)
        }
        config.userContentController = userContent

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.bounces = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.allowsLinkPreview = false
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.isHidden = !isVisible

        context.coordinator.hookWebView = webView
        context.coordinator.isVisibleState = isVisible
        context.coordinator.installMemoryObserver()

        // Use web.whatsapp.com baseURL so localStorage shares yex_params_v1 & saved presets directly
        webView.loadHTMLString(Self.makeBlankHTML(), baseURL: URL(string: "https://web.whatsapp.com/"))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        context.coordinator.hookWebView = uiView
        context.coordinator.setVisible(isVisible, in: uiView)
        if abs(context.coordinator.lastAppliedHookScale - hookScale) > 0.001 {
            context.coordinator.lastAppliedHookScale = hookScale
            let js = String(
                format: "if(typeof window.__landerSetHookScale==='function')window.__landerSetHookScale(%.3f);",
                hookScale
            )
            uiView.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        coordinator.teardown()
        coordinator.rectBox.globalRects = []
        DiscordNativeAudioStreamer.shared.onTrackPicked = nil
        DiscordNativeAudioStreamer.shared.onPickerStatus = nil
        let ucc = uiView.configuration.userContentController
        ucc.removeScriptMessageHandler(forName: Coordinator.bridgeHandlerName)
        ucc.removeScriptMessageHandler(forName: Coordinator.rectsHandlerName)
        ucc.removeAllUserScripts()
        uiView.navigationDelegate = nil
        uiView.uiDelegate = nil
        uiView.stopLoading()
        uiView.loadHTMLString("", baseURL: nil)
        URLCache.shared.removeAllCachedResponses()
    }

    private final class WeakStealthScriptProxy: NSObject, WKScriptMessageHandler {
        weak var delegate: WKScriptMessageHandler?
        init(delegate: WKScriptMessageHandler) {
            self.delegate = delegate
        }
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            delegate?.userContentController(userContentController, didReceive: message)
        }
    }

    @MainActor
    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
        static let bridgeHandlerName = "stealthHookBridge"
        static let rectsHandlerName = "stealthHookRects"

        let controller: WhatsAppWebController
        let rectBox: StealthRectBox
        weak var hookWebView: WKWebView?

        private var meterTask: Task<Void, Never>?
        private var crashRecoveryTask: Task<Void, Never>?
        private var memoryWarningObserver: NSObjectProtocol?
        private var didCommitInitialLoad: Bool = false
        private var isMeterInFlight: Bool = false
        private var memoryWarningPauseUntil: CFAbsoluteTime = 0
        private var consecutiveCrashCount: Int = 0
        private var lastCrashAt: CFAbsoluteTime = 0

        var isVisibleState: Bool = false
        var lastAppliedHookScale: Double = -1.0

        init(controller: WhatsAppWebController, rectBox: StealthRectBox) {
            self.controller = controller
            self.rectBox = rectBox
            super.init()
        }

        func installMemoryObserver() {
            guard memoryWarningObserver == nil else { return }
            memoryWarningObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.didReceiveMemoryWarningNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.memoryWarningPauseUntil = CFAbsoluteTimeGetCurrent() + 3.0
                    URLCache.shared.removeAllCachedResponses()
                }
            }
        }

        func teardown() {
            stopMeterSync()
            crashRecoveryTask?.cancel()
            crashRecoveryTask = nil
            if let obs = memoryWarningObserver {
                NotificationCenter.default.removeObserver(obs)
                memoryWarningObserver = nil
            }
        }

        func setVisible(_ visible: Bool, in webView: WKWebView) {
            let changed = (isVisibleState != visible)
            isVisibleState = visible
            if webView.isHidden == visible {
                webView.isHidden = !visible
            }
            guard changed else { return }
            if !visible {
                rectBox.globalRects = []
                stopMeterSync()
                webView.evaluateJavaScript("window.__landerStealthVisible=false;", completionHandler: nil)
                return
            }

            let currentHookScale = WhatsAppPreferences.shared.hookScale
            lastAppliedHookScale = currentHookScale
            let revealJS = String(format: """
            (() => {
                try {
                    window.__landerStealthVisible = true;
                    if (document.documentElement) {
                        document.documentElement.classList.remove('lander-hook-hidden', 'lander-hook-stealth');
                    }
                    const root = document.getElementById('yex-root');
                    if (root) {
                        root.classList.remove('ym-min');
                        root.style.display = 'flex';
                        root.style.visibility = 'visible';
                        root.style.opacity = '1';
                    }
                    if (typeof window.__landerSetHookScale === 'function') {
                        window.__landerSetHookScale(%.3f);
                    }
                    if (typeof window.__landerReportStealthRects === 'function') {
                        window.__landerReportStealthRects();
                        setTimeout(window.__landerReportStealthRects, 80);
                    }
                } catch (_) {}
            })();
            """, currentHookScale)
            webView.evaluateJavaScript(revealJS, completionHandler: nil)
            syncEngineParamsIntoStealth()
            startMeterSync()
        }

        private func syncEngineParamsIntoStealth() {
            controller.evaluateHookJS("window.__landerHookBridge && window.__landerHookBridge.exportParams ? window.__landerHookBridge.exportParams() : null") { [weak self] raw in
                guard let self, let jsonStr = raw as? String, !jsonStr.isEmpty else { return }
                self.hookWebView?.callAsyncJavaScript(
                    "if(window.__landerImportEngineParams)window.__landerImportEngineParams(rawJson);",
                    arguments: ["rawJson": jsonStr],
                    in: nil,
                    in: .page,
                    completionHandler: nil
                )
            }
        }

        private func topViewControllerForAlert() -> UIViewController? {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            let keyWin = scenes.flatMap { $0.windows }.first(where: { $0.isKeyWindow }) ?? scenes.first?.windows.first
            var top = keyWin?.rootViewController
            while let presented = top?.presentedViewController {
                top = presented
            }
            return top
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptAlertPanelWithMessage message: String,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping () -> Void
        ) {
            guard let top = topViewControllerForAlert() else {
                completionHandler()
                return
            }
            let ac = UIAlertController(title: "Audio Hook · WhatsApp PC", message: message, preferredStyle: .alert)
            ac.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
            top.present(ac, animated: true)
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptConfirmPanelWithMessage message: String,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping (Bool) -> Void
        ) {
            guard let top = topViewControllerForAlert() else {
                completionHandler(true)
                return
            }
            let ac = UIAlertController(title: "Audio Hook · WhatsApp PC", message: message, preferredStyle: .alert)
            ac.addAction(UIAlertAction(title: "Cancelar", style: .cancel) { _ in completionHandler(false) })
            ac.addAction(UIAlertAction(title: "Confirmar", style: .destructive) { _ in completionHandler(true) })
            top.present(ac, animated: true)
        }

        func webView(
            _ webView: WKWebView,
            requestMediaCapturePermissionFor origin: WKSecurityOrigin,
            initiatedByFrame frame: WKFrameInfo,
            type: WKMediaCaptureType,
            decisionHandler: @escaping (WKPermissionDecision) -> Void
        ) {
            // UI-only WebView must never steal iOS mic/camera from WhatsApp Web
            decisionHandler(.deny)
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.cancel)
                return
            }
            let lower = url.absoluteString.lowercased()
            if lower == "about:blank" || lower.hasPrefix("about:srcdoc") || lower.hasPrefix("blob:") || lower.hasPrefix("data:") {
                decisionHandler(.allow)
                return
            }
            if !didCommitInitialLoad && (lower == "https://web.whatsapp.com/" || lower == "https://web.whatsapp.com") {
                decisionHandler(.allow)
                return
            }
            decisionHandler(.cancel)
        }

        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
            didCommitInitialLoad = true
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            didCommitInitialLoad = true
            isMeterInFlight = false
            let currentHookScale = WhatsAppPreferences.shared.hookScale
            lastAppliedHookScale = currentHookScale
            let visFlag = isVisibleState ? "true" : "false"
            let ensureVisibleJS = String(format: """
            (() => {
                try {
                    window.__landerStealthVisible = %@;
                    try { localStorage.setItem('yex_min_col', '0'); } catch (_) {}
                    if (document.documentElement) {
                        document.documentElement.classList.remove('lander-hook-hidden', 'lander-hook-stealth');
                    }
                    const root = document.getElementById('yex-root');
                    if (root) {
                        root.classList.remove('ym-min');
                        root.style.display = 'flex';
                        root.style.visibility = 'visible';
                        root.style.opacity = '1';
                    }
                    if (typeof window.__landerSetHookScale === 'function') {
                        window.__landerSetHookScale(%.3f);
                        setTimeout(() => window.__landerSetHookScale(%.3f), 140);
                    }
                    if (window.__landerStealthVisible && typeof window.__landerReportStealthRects === 'function') {
                        window.__landerReportStealthRects();
                        setTimeout(window.__landerReportStealthRects, 140);
                        setTimeout(window.__landerReportStealthRects, 420);
                    }
                } catch (_) {}
            })();
            """, visFlag, currentHookScale, currentHookScale)
            webView.evaluateJavaScript(ensureVisibleJS, completionHandler: nil)
            syncEngineParamsIntoStealth()

            for slot in [1, 2] {
                if let info = DiscordNativeAudioStreamer.shared.trackInfo(slot: slot) {
                    notifyStealthTrackPicked(info)
                }
            }
            bindNativeAudioPickerCallbacks()
            if isVisibleState {
                startMeterSync()
            } else {
                rectBox.globalRects = []
                stopMeterSync()
            }
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            stopMeterSync()
            isMeterInFlight = false
            didCommitInitialLoad = false
            rectBox.globalRects = []
            URLCache.shared.removeAllCachedResponses()

            let now = CFAbsoluteTimeGetCurrent()
            if now - lastCrashAt < 12.0 {
                consecutiveCrashCount = min(6, consecutiveCrashCount + 1)
            } else {
                consecutiveCrashCount = 1
            }
            lastCrashAt = now
            let delayNs = UInt64(min(3.0, 0.45 * Double(consecutiveCrashCount)) * 1_000_000_000)

            crashRecoveryTask?.cancel()
            crashRecoveryTask = Task { @MainActor [weak self, weak webView] in
                try? await Task.sleep(nanoseconds: delayNs)
                guard !Task.isCancelled, let self, let wv = webView, wv === self.hookWebView else { return }
                self.didCommitInitialLoad = false
                wv.loadHTMLString(StealthHookWebView.makeBlankHTML(), baseURL: URL(string: "https://web.whatsapp.com/"))
            }
        }

        private func bindNativeAudioPickerCallbacks() {
            DiscordNativeAudioStreamer.shared.onTrackPicked = { [weak self] info in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.notifyStealthTrackPicked(info)
                    let payload: [String: Any] = [
                        "action": "nativeAudioReady",
                        "slot": info.slot,
                        "name": info.fileName,
                        "sizeBytes": info.fileSizeBytes,
                        "duration": info.durationSeconds,
                        "mode": info.isWebFallback ? "webFallback" : "pcm"
                    ]
                    if let data = try? JSONSerialization.data(withJSONObject: payload),
                       let jsonStr = String(data: data, encoding: .utf8) {
                        self.controller.forwardStealthHookMessage(jsonStr)
                    }
                }
            }
            DiscordNativeAudioStreamer.shared.onPickerStatus = { [weak self] slot, msg in
                Task { @MainActor [weak self] in
                    guard let self, msg != "cancel", let hookWV = self.hookWebView else { return }
                    hookWV.callAsyncJavaScript(
                        "if(window.__landerOnNativeAudioStatus)window.__landerOnNativeAudioStatus(slot,msg);",
                        arguments: ["slot": slot, "msg": msg],
                        in: nil,
                        in: .page,
                        completionHandler: nil
                    )
                }
            }
        }

        private func notifyStealthTrackPicked(_ info: DiscordNativeAudioStreamer.PickedTrackInfo) {
            guard let hookWV = hookWebView else { return }
            let sizeMB = Double(info.fileSizeBytes) / (1024.0 * 1024.0)
            hookWV.callAsyncJavaScript(
                "if(window.__landerOnNativeAudioPicked)window.__landerOnNativeAudioPicked(slot,name,sizeMB,dur);",
                arguments: [
                    "slot": info.slot,
                    "name": info.fileName,
                    "sizeMB": sizeMB,
                    "dur": info.durationSeconds
                ],
                in: nil,
                in: .page,
                completionHandler: nil
            )
        }

        func startMeterSync() {
            stopMeterSync()
            guard isVisibleState else { return }
            meterTask = Task { @MainActor [weak self] in
                var lastPayload = ""
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 220_000_000)
                    guard !Task.isCancelled, let self, let hookWV = self.hookWebView else { break }
                    if !self.isVisibleState
                        || hookWV.isHidden
                        || !WhatsAppPreferences.shared.hookVisible
                        || UIApplication.shared.applicationState != .active
                        || CFAbsoluteTimeGetCurrent() < self.memoryWarningPauseUntil
                        || self.isMeterInFlight {
                        continue
                    }
                    self.isMeterInFlight = true
                    self.controller.evaluateHookJS("window.__landerHookBridge && window.__landerHookBridge.getMeter ? window.__landerHookBridge.getMeter() : null") { [weak self] raw in
                        guard let self else { return }
                        self.isMeterInFlight = false
                        guard self.isVisibleState,
                              let currentHookWV = self.hookWebView,
                              !currentHookWV.isHidden,
                              let jsonStr = raw as? String,
                              !jsonStr.isEmpty,
                              jsonStr != lastPayload else { return }
                        lastPayload = jsonStr
                        currentHookWV.callAsyncJavaScript(
                            "if(window.__landerUpdateStealthMeter)window.__landerUpdateStealthMeter(rawJson);",
                            arguments: ["rawJson": jsonStr],
                            in: nil,
                            in: .page,
                            completionHandler: nil
                        )
                    }
                }
            }
        }

        func stopMeterSync() {
            meterTask?.cancel()
            meterTask = nil
            isMeterInFlight = false
        }

        func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            switch message.name {
            case Self.rectsHandlerName:
                guard isVisibleState,
                      let rawRects = message.body as? [[String: Any]],
                      let webView = hookWebView,
                      !webView.isHidden else {
                    if !isVisibleState { rectBox.globalRects = [] }
                    return
                }
                let originInWindow = webView.window.map { webView.convert(CGPoint.zero, to: $0) }
                    ?? webView.convert(CGPoint.zero, to: nil)
                var mapped: [CGRect] = []
                mapped.reserveCapacity(rawRects.count)
                for item in rawRects {
                    let x = (item["x"] as? NSNumber)?.doubleValue ?? 0
                    let y = (item["y"] as? NSNumber)?.doubleValue ?? 0
                    let w = (item["w"] as? NSNumber)?.doubleValue ?? 0
                    let h = (item["h"] as? NSNumber)?.doubleValue ?? 0
                    guard w > 4, h > 4 else { continue }
                    mapped.append(CGRect(
                        x: originInWindow.x + CGFloat(x),
                        y: originInWindow.y + CGFloat(y),
                        width: CGFloat(w),
                        height: CGFloat(h)
                    ))
                }
                rectBox.globalRects = mapped

            case Self.bridgeHandlerName:
                guard let payload = message.body as? [String: Any] else { return }
                let action = payload["action"] as? String
                if action == "closeStealthUI" {
                    WhatsAppPreferences.shared.hookVisible = false
                    return
                }
                if action == "pickNativeAudio" {
                    let slot = (payload["slot"] as? NSNumber)?.intValue ?? 1
                    bindNativeAudioPickerCallbacks()
                    DiscordNativeAudioStreamer.shared.presentPicker(slot: slot)
                    return
                }
                if action == "stopMp3" {
                    DiscordNativeAudioStreamer.shared.stopStreaming(slot: 1)
                } else if action == "stopMp32" {
                    DiscordNativeAudioStreamer.shared.stopStreaming(slot: 2)
                }

                let ackKey = (action == "mp3Chunk") ? (payload["ackKey"] as? String) : nil
                let jsonStr: String? = autoreleasepool {
                    guard let data = try? JSONSerialization.data(withJSONObject: payload) else {
                        return nil
                    }
                    return String(data: data, encoding: .utf8)
                }
                guard let jsonStr else {
                    if let ackKey, let hookWV = hookWebView {
                        hookWV.callAsyncJavaScript(
                            "if(window.__landerOnMp3ChunkAck)window.__landerOnMp3ChunkAck(k);",
                            arguments: ["k": ackKey],
                            in: nil,
                            in: .page,
                            completionHandler: nil
                        )
                    }
                    return
                }
                if let ackKey {
                    controller.forwardStealthHookMessage(jsonStr) { [weak self] in
                        guard let hookWV = self?.hookWebView else { return }
                        hookWV.callAsyncJavaScript(
                            "if(window.__landerOnMp3ChunkAck)window.__landerOnMp3ChunkAck(k);",
                            arguments: ["k": ackKey],
                            in: nil,
                            in: .page,
                            completionHandler: nil
                        )
                    }
                } else {
                    controller.forwardStealthHookMessage(jsonStr)
                }

            default:
                break
            }
        }
    }
}
