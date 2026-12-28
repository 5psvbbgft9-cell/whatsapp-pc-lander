import SwiftUI
import UIKit
import WebKit
import Combine

struct WhatsAppGroupJIDItem: Identifiable, Hashable, Codable, Sendable {
    let jid: String
    let name: String
    let participants: Int
    let isActive: Bool
    let pinned: Bool
    let lastTs: Double
    let source: String

    var id: String { jid }
}

struct WhatsAppGroupJIDResult: Sendable {
    let active: WhatsAppGroupJIDItem?
    let groups: [WhatsAppGroupJIDItem]
    let layers: [String]
    let error: String?
}

private struct WhatsAppGroupJIDPayload: Decodable {
    let ok: Bool?
    let phase: String?
    let active: WhatsAppGroupJIDItem?
    let groups: [WhatsAppGroupJIDItem]?
    let layers: [String]?
    let error: String?
}

@MainActor
final class WhatsAppWebController: ObservableObject {
    @Published var isLoading: Bool = true
    @Published var loadError: String? = nil
    @Published var currentZoom: Double = 0.72
    @Published var effectiveWidth: Int = 1100
    @Published var effectiveHeight: Int = 720
    @Published var popupWebView: WKWebView? = nil
    @Published var shareFileURL: URL? = nil
    @Published var diagLogs: [String] = []
    @Published var activeGroupJID: WhatsAppGroupJIDItem? = nil
    @Published var groupJIDList: [WhatsAppGroupJIDItem] = []
    @Published var isLoadingGroupJIDs: Bool = false
    @Published var groupJIDError: String? = nil

    var onGroupJIDAutoCopied: ((WhatsAppGroupJIDItem) -> Void)? = nil
    private var currentGroupJIDReqId: String = ""
    private var pendingAutoCopyForReqId: Bool = false
    private var hasAutoCopiedCurrentReq: Bool = false
    private var groupJIDTimeoutTask: Task<Void, Never>? = nil

    weak var containerView: WhatsAppContainerView?
    private var hasInjectedDeferredHook: Bool = false
    private var deferredHookTask: Task<Void, Never>? = nil

    static let whatsappWebURL = URL(string: "https://web.whatsapp.com/")!

    var resolutionSummary: String {
        let pct = Int(round(currentZoom * 100))
        return "\(effectiveWidth)×\(effectiveHeight) · \(pct)%"
    }

    func applyViewport() {
        let prefs = WhatsAppPreferences.shared
        containerView?.syncViewport(
            preset: prefs.resolutionPreset,
            customZoom: prefs.customZoom,
            respectSafeArea: prefs.respectSafeArea
        )
    }

    func resetDeferredHookState() {
        deferredHookTask?.cancel()
        deferredHookTask = nil
        hasInjectedDeferredHook = false
    }

    func reload() {
        guard let webView = containerView?.webView else { return }
        resetDeferredHookState()
        loadError = nil
        isLoading = true
        var req = URLRequest(url: Self.whatsappWebURL)
        req.cachePolicy = .useProtocolCachePolicy
        webView.load(req)
    }

    func clearCacheKeepingSession() {
        let types: Set<String> = [
            WKWebsiteDataTypeDiskCache,
            WKWebsiteDataTypeMemoryCache,
            WKWebsiteDataTypeOfflineWebApplicationCache
        ]
        WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: .distantPast) { [weak self] in
            Task { @MainActor in
                URLCache.shared.removeAllCachedResponses()
                self?.reload()
            }
        }
    }

    func resetSessionAndReload() {
        let allTypes = WKWebsiteDataStore.allWebsiteDataTypes()
        WKWebsiteDataStore.default().removeData(ofTypes: allTypes, modifiedSince: .distantPast) { [weak self] in
            Task { @MainActor in
                URLCache.shared.removeAllCachedResponses()
                self?.reload()
            }
        }
    }

    func pushVoiceX10Update() {
        guard let webView = containerView?.webView else { return }
        let json = WhatsAppPreferences.shared.voiceX10ConfigJSON
        webView.evaluateJavaScript(
            "if(typeof window.__landerUpdateVoiceX10==='function'){window.__landerUpdateVoiceX10(\(json));}",
            completionHandler: nil
        )
    }

    func pushAudioRouteUpdate() {
        guard let webView = containerView?.webView else { return }
        let btConnected = WhatsAppVoiceModule.shared.isBluetoothConnected
        let json = WhatsAppPreferences.shared.audioRouteConfigJSON(bluetoothConnected: btConnected)
        webView.evaluateJavaScript(
            "if(typeof window.__landerUpdateAudioRoute==='function'){window.__landerUpdateAudioRoute(\(json));}",
            completionHandler: nil
        )
    }

    func evaluateHookJS(_ script: String, completion: (@MainActor (Any?) -> Void)? = nil) {
        guard let webView = containerView?.webView else {
            completion?(nil)
            return
        }
        webView.evaluateJavaScript(script) { value, _ in
            guard let completion else { return }
            Task { @MainActor in
                completion(value)
            }
        }
    }

    func forwardStealthHookMessage(_ jsonPayload: String, completion: (@MainActor () -> Void)? = nil) {
        guard let webView = containerView?.webView else {
            completion?()
            return
        }
        webView.callAsyncJavaScript(
            "if(window.__landerHookBridge && typeof window.__landerHookBridge.applyFromStealthUI==='function'){window.__landerHookBridge.applyFromStealthUI(rawJson);}",
            arguments: ["rawJson": jsonPayload],
            in: nil,
            in: .page
        ) { _ in
            guard let completion else { return }
            Task { @MainActor in
                completion()
            }
        }
    }

    func pushNativeAudioPCM(slot: Int, base64: String, sampleRate: Int, channels: Int) {
        guard let webView = containerView?.webView else { return }
        webView.callAsyncJavaScript(
            "if(typeof window.__landerPushNativeAudioPCM==='function'){window.__landerPushNativeAudioPCM(slot,b64,sr,ch);}",
            arguments: ["slot": slot, "b64": base64, "sr": sampleRate, "ch": channels],
            in: nil,
            in: .page,
            completionHandler: nil
        )
    }

    func ensureDeferredHookInjected(immediate: Bool = false) {
        guard WhatsAppPreferences.shared.hookEnabled else { return }
        guard !hasInjectedDeferredHook else { return }
        guard containerView?.webView != nil else { return }

        deferredHookTask?.cancel()
        deferredHookTask = Task { @MainActor [weak self] in
            if !immediate {
                try? await Task.sleep(nanoseconds: 350_000_000)
            }
            guard !Task.isCancelled, let self, !self.hasInjectedDeferredHook else { return }
            guard let webView = self.containerView?.webView else { return }

            let hookJS: String? = await Task.detached(priority: .userInitiated) {
                WhatsAppIdentityScripts.deferredHookBootstrapJS()
            }.value

            guard !Task.isCancelled, let script = hookJS, !self.hasInjectedDeferredHook else { return }
            self.hasInjectedDeferredHook = true
            webView.evaluateJavaScript(script, completionHandler: nil)
        }
    }

    func extractGroupJIDs(autoCopyActive: Bool) {
        guard let webView = containerView?.webView else {
            groupJIDError = "WhatsApp Web aún no está listo."
            isLoadingGroupJIDs = false
            return
        }

        let reqId = UUID().uuidString
        currentGroupJIDReqId = reqId
        pendingAutoCopyForReqId = autoCopyActive
        hasAutoCopiedCurrentReq = false
        isLoadingGroupJIDs = true
        groupJIDError = nil

        groupJIDTimeoutTask?.cancel()
        groupJIDTimeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            guard !Task.isCancelled, let self, self.currentGroupJIDReqId == reqId else { return }
            self.isLoadingGroupJIDs = false
        }

        let script = WhatsAppIdentityScripts.groupJIDExtractorJS(reqId: reqId)
        webView.evaluateJavaScript(script) { [weak self] value, error in
            Task { @MainActor [weak self] in
                guard let self, self.currentGroupJIDReqId == reqId else { return }
                if let jsonStr = value as? String {
                    self.decodeAndApplyGroupJIDJSON(jsonStr, reqId: reqId, isFinal: false)
                } else if let error {
                    self.groupJIDError = "Error JS: \(error.localizedDescription)"
                    self.isLoadingGroupJIDs = false
                } else {
                    self.groupJIDError = "Sin respuesta del extractor (tipo: \(String(describing: value)))."
                    self.isLoadingGroupJIDs = false
                }
            }
        }
    }

    func handleAsyncGroupJIDResult(reqId: String, json: String) {
        guard reqId == currentGroupJIDReqId else { return }
        decodeAndApplyGroupJIDJSON(json, reqId: reqId, isFinal: true)
    }

    private func decodeAndApplyGroupJIDJSON(_ jsonStr: String, reqId: String, isFinal: Bool) {
        guard reqId == currentGroupJIDReqId else { return }
        guard let data = jsonStr.data(using: .utf8) else {
            if isFinal || groupJIDList.isEmpty {
                groupJIDError = "Respuesta inválida del extractor."
            }
            if isFinal { isLoadingGroupJIDs = false }
            return
        }
        do {
            let payload = try JSONDecoder().decode(WhatsAppGroupJIDPayload.self, from: data)
            if let active = payload.active {
                activeGroupJID = active
            } else if isFinal && activeGroupJID == nil {
                activeGroupJID = nil
            }
            let incomingGroups = payload.groups ?? []
            if !incomingGroups.isEmpty || isFinal {
                groupJIDList = incomingGroups
            }
            if let jsErr = payload.error, !jsErr.isEmpty, groupJIDList.isEmpty {
                groupJIDError = jsErr
            } else {
                groupJIDError = nil
            }
            if pendingAutoCopyForReqId && !hasAutoCopiedCurrentReq, let active = activeGroupJID {
                hasAutoCopiedCurrentReq = true
                onGroupJIDAutoCopied?(active)
            }
            if isFinal {
                groupJIDTimeoutTask?.cancel()
                isLoadingGroupJIDs = false
            }
        } catch {
            if isFinal || groupJIDList.isEmpty {
                groupJIDError = "Error decodificando JIDs: \(error.localizedDescription)"
            }
            if isFinal { isLoadingGroupJIDs = false }
        }
    }

    func dismissPopup() {
        popupWebView?.stopLoading()
        popupWebView = nil
    }
}

/// Exact sub-pixel constant physical surface container:
/// Scales WhatsApp Web cleanly to any desktop resolution (Auto PC, 720p, Laptop, 900p, 1080p, 1440p, 4K, or Custom Zoom)
/// with ZERO top-bar clipping and ZERO bottom cut-off in both Portrait & Landscape.
final class WhatsAppContainerView: UIView, UIScrollViewDelegate {
    let webView: WKWebView
    weak var controller: WhatsAppWebController?

    private var preset: WhatsAppResolutionPreset = .auto
    private var customZoom: Double = 0.72
    private var respectSafeArea: Bool = true
    private var lastLayoutKey: String = ""
    private var isResettingScroll: Bool = false

    init(webView: WKWebView) {
        self.webView = webView
        super.init(frame: .zero)
        backgroundColor = UIColor(red: 11/255, green: 20/255, blue: 26/255, alpha: 1)
        clipsToBounds = true
        webView.translatesAutoresizingMaskIntoConstraints = true
        webView.autoresizingMask = []

        let sv = webView.scrollView
        sv.delegate = self
        sv.bounces = false
        sv.bouncesZoom = false
        sv.isScrollEnabled = false
        sv.minimumZoomScale = 1.0
        sv.maximumZoomScale = 1.0
        sv.zoomScale = 1.0
        sv.pinchGestureRecognizer?.isEnabled = false
        sv.contentInsetAdjustmentBehavior = .never
        sv.automaticallyAdjustsScrollIndicatorInsets = false
        sv.contentInset = .zero
        sv.scrollIndicatorInsets = .zero
        sv.contentOffset = .zero

        addSubview(webView)
        installKeyboardLocks()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func removeKeyboardLocks() {
        NotificationCenter.default.removeObserver(self)
    }

    private func installKeyboardLocks() {
        let names: [Notification.Name] = [
            UIResponder.keyboardWillShowNotification,
            UIResponder.keyboardDidShowNotification,
            UIResponder.keyboardWillChangeFrameNotification,
            UIResponder.keyboardWillHideNotification,
            UIResponder.keyboardDidHideNotification
        ]
        for name in names {
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(handleKeyboardNotification),
                name: name,
                object: nil
            )
        }
    }

    @objc private func handleKeyboardNotification() {
        lockScrollForKeyboard()
    }

    @MainActor
    private func lockScrollForKeyboard() {
        resetScrollStateNow()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self] in
            self?.resetScrollStateNow()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.resetScrollStateNow()
        }
    }

    private func resetScrollStateNow() {
        guard !isResettingScroll else { return }
        isResettingScroll = true
        let sv = webView.scrollView
        sv.minimumZoomScale = 1.0
        sv.maximumZoomScale = 1.0
        sv.pinchGestureRecognizer?.isEnabled = false
        if abs(sv.zoomScale - 1.0) > 0.0005 {
            sv.setZoomScale(1.0, animated: false)
        }
        if sv.contentInset != .zero {
            sv.contentInset = .zero
        }
        if sv.scrollIndicatorInsets != .zero {
            sv.scrollIndicatorInsets = .zero
        }
        if sv.contentOffset != .zero {
            sv.setContentOffset(.zero, animated: false)
        }
        isResettingScroll = false
    }

    // MARK: UIScrollViewDelegate (Rock-solid Discord-PC anti-zoom & anti-drift lock)

    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        nil
    }

    func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) {
        scrollView.pinchGestureRecognizer?.isEnabled = false
        resetScrollStateNow()
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        resetScrollStateNow()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        if scrollView.contentOffset != .zero || scrollView.contentInset != .zero {
            resetScrollStateNow()
        }
    }

    func syncViewport(preset: WhatsAppResolutionPreset, customZoom: Double, respectSafeArea: Bool) {
        self.preset = preset
        self.customZoom = min(max(customZoom, 0.25), 1.50)
        self.respectSafeArea = respectSafeArea
        applyDesktopSurfaceLayout(force: true)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        applyDesktopSurfaceLayout(force: false)
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        applyDesktopSurfaceLayout(force: true)
    }

    private func applyDesktopSurfaceLayout(force: Bool) {
        guard bounds.width > 40, bounds.height > 40 else { return }

        let insets = respectSafeArea ? safeAreaInsets : .zero
        let isLandscape = bounds.width > bounds.height
        let leftInset = isLandscape ? insets.left : 0
        let rightInset = isLandscape ? insets.right : 0
        let topInset = insets.top
        let bottomInset = isLandscape ? 0 : min(insets.bottom, 12)

        let physW = max(120, bounds.width - leftInset - rightInset)
        let physH = max(120, bounds.height - topInset - bottomInset)

        let scale: CGFloat
        if let targetW = preset.targetWidth {
            scale = max(0.10, min(1.50, physW / targetW))
        } else if preset == .custom {
            scale = CGFloat(min(max(customZoom, 0.25), 1.50))
        } else {
            // Auto PC: smart 2-column WhatsApp Desktop width (1080 portrait, 1280 landscape)
            let autoW: CGFloat = isLandscape ? 1280 : 1080
            scale = max(0.32, min(1.0, physW / autoW))
        }

        // Exact sub-pixel logical dimensions so scaled surface fills physW × physH with zero gap/clipping
        let logicalW = physW / scale
        let logicalH = physH / scale
        let key = "\(Int(round(physW)))x\(Int(round(physH)))_\(String(format: "%.4f", scale))_\(Int(topInset))_\(Int(leftInset))"
        guard force || key != lastLayoutKey else { return }
        lastLayoutKey = key

        let centerPt = CGPoint(x: leftInset + physW * 0.5, y: topInset + physH * 0.5)
        UIView.performWithoutAnimation {
            webView.transform = .identity
            webView.bounds = CGRect(x: 0, y: 0, width: logicalW, height: logicalH)
            webView.center = centerPt
            webView.transform = CGAffineTransform(scaleX: scale, y: scale)
            resetScrollStateNow()
        }

        let effW = Int(round(logicalW))
        let effH = Int(round(logicalH))
        let z = Double(scale)
        Task { @MainActor [weak self] in
            guard let ctrl = self?.controller else { return }
            if abs(ctrl.currentZoom - z) > 0.002 { ctrl.currentZoom = z }
            if ctrl.effectiveWidth != effW { ctrl.effectiveWidth = effW }
            if ctrl.effectiveHeight != effH { ctrl.effectiveHeight = effH }
        }
    }
}

struct WhatsAppWebView: UIViewRepresentable {
    @ObservedObject var controller: WhatsAppWebController
    let resolutionPreset: WhatsAppResolutionPreset
    let customZoom: Double
    let respectSafeArea: Bool
    let hookEnabled: Bool
    let browserProfile: WhatsAppBrowserProfile

    private static let mainProcessPool = WKProcessPool()

    func makeCoordinator() -> Coordinator {
        Coordinator(controller: controller)
    }

    func makeUIView(context: Context) -> WhatsAppContainerView {
        let config = WKWebViewConfiguration()
        config.processPool = Self.mainProcessPool
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.suppressesIncrementalRendering = false
        config.defaultWebpagePreferences.preferredContentMode = .desktop
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        config.preferences.isFraudulentWebsiteWarningEnabled = false

        let ucc = WKUserContentController()
        let msgProxy = WeakScriptProxy(delegate: context.coordinator)
        let replyProxy = WeakReplyScriptProxy(delegate: context.coordinator)
        ucc.add(msgProxy, name: WhatsAppIdentityScripts.nativeBridgeHandlerName)
        ucc.addScriptMessageHandler(replyProxy, contentWorld: .page, name: WhatsAppIdentityScripts.nativeAudioPullHandlerName)
        ucc.addScriptMessageHandler(replyProxy, contentWorld: .page, name: WhatsAppIdentityScripts.opusTxHandlerName)

        let idScript = WKUserScript(
            source: WhatsAppIdentityScripts.identityBootstrapScript(
                browserProfile: browserProfile,
                voiceX10ConfigJSON: WhatsAppPreferences.shared.voiceX10ConfigJSON,
                audioRouteConfigJSON: WhatsAppPreferences.shared.audioRouteConfigJSON(
                    bluetoothConnected: WhatsAppVoiceModule.shared.isBluetoothConnected
                )
            ),
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        )
        ucc.addUserScript(idScript)

        // Audio Hook (708 KB) is deferred until post-paint (didFinish) or instant HOOK tap so cold boot stays instant.
        config.userContentController = ucc

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.customUserAgent = WhatsAppIdentityScripts.userAgent(for: browserProfile)
        webView.isOpaque = true
        webView.backgroundColor = UIColor(red: 11/255, green: 20/255, blue: 26/255, alpha: 1)
        webView.scrollView.backgroundColor = UIColor(red: 11/255, green: 20/255, blue: 26/255, alpha: 1)
        webView.scrollView.bounces = false
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.allowsBackForwardNavigationGestures = false
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator

        let container = WhatsAppContainerView(webView: webView)
        container.controller = controller
        controller.containerView = container
        context.coordinator.mainWebView = webView
        context.coordinator.installLifecycleObservers()
        context.coordinator.bindNativeMicCallbacks()

        container.syncViewport(
            preset: resolutionPreset,
            customZoom: customZoom,
            respectSafeArea: respectSafeArea
        )

        var req = URLRequest(url: WhatsAppWebController.whatsappWebURL)
        req.cachePolicy = .useProtocolCachePolicy
        webView.load(req)

        return container
    }

    func updateUIView(_ uiView: WhatsAppContainerView, context: Context) {
        uiView.controller = controller
        uiView.syncViewport(
            preset: resolutionPreset,
            customZoom: customZoom,
            respectSafeArea: respectSafeArea
        )
    }

    static func dismantleUIView(_ uiView: WhatsAppContainerView, coordinator: Coordinator) {
        coordinator.teardown()
        coordinator.resetNativeMicIPC()
        WhatsAppVoiceModule.shared.onNativeMicPCMChunk = nil
        WhatsAppVoiceModule.shared.onNativeMicFailed = nil
        WhatsAppVoiceModule.shared.onBluetoothStateChanged = nil
        WhatsAppVoiceModule.shared.stopNativeMicCapture(keepDesired: false)
        DiscordNativeAudioStreamer.shared.stopAll()
        let ucc = uiView.webView.configuration.userContentController
        ucc.removeScriptMessageHandler(forName: WhatsAppIdentityScripts.nativeBridgeHandlerName)
        ucc.removeScriptMessageHandler(forName: WhatsAppIdentityScripts.nativeAudioPullHandlerName, contentWorld: .page)
        ucc.removeScriptMessageHandler(forName: WhatsAppIdentityScripts.opusTxHandlerName, contentWorld: .page)
        ucc.removeAllUserScripts()
        uiView.removeKeyboardLocks()
        uiView.webView.scrollView.delegate = nil
        uiView.webView.navigationDelegate = nil
        uiView.webView.uiDelegate = nil
        uiView.webView.stopLoading()
    }

    private final class WeakScriptProxy: NSObject, WKScriptMessageHandler {
        weak var delegate: WKScriptMessageHandler?
        init(delegate: WKScriptMessageHandler) { self.delegate = delegate }
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            delegate?.userContentController(userContentController, didReceive: message)
        }
    }

    private final class WeakReplyScriptProxy: NSObject, WKScriptMessageHandlerWithReply {
        weak var delegate: WKScriptMessageHandlerWithReply?
        init(delegate: WKScriptMessageHandlerWithReply) { self.delegate = delegate }
        func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage,
            replyHandler: @escaping (Any?, String?) -> Void
        ) {
            if let delegate {
                delegate.userContentController(userContentController, didReceive: message, replyHandler: replyHandler)
            } else {
                replyHandler(["ok": false], nil)
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, WKScriptMessageHandlerWithReply, WKDownloadDelegate {
        let controller: WhatsAppWebController
        weak var mainWebView: WKWebView?
        private var memoryObserver: NSObjectProtocol?
        private var foregroundObserver: NSObjectProtocol?
        private var crashRecoveryTask: Task<Void, Never>?
        private var pendingForegroundReload: Bool = false
        private var activeDownloads: [ObjectIdentifier: (WKDownload, URL)] = [:]
        private var nativeMicIPCInFlight: Bool = false
        private var pendingNativeMicChunk: (b64: String, sr: Double)? = nil

        func resetNativeMicIPC() {
            nativeMicIPCInFlight = false
            pendingNativeMicChunk = nil
        }

        func bindNativeMicCallbacks() {
            WhatsAppVoiceModule.shared.onNativeMicPCMChunk = { [weak self] base64, sampleRate in
                Task { @MainActor [weak self] in
                    self?.enqueueNativeMicPCM(base64: base64, sampleRate: sampleRate)
                }
            }
            WhatsAppVoiceModule.shared.onNativeMicFailed = { [weak self] in
                guard let self, let wv = self.mainWebView else { return }
                wv.evaluateJavaScript(
                    "if(typeof window.__landerOnNativeMicFailed==='function'){window.__landerOnNativeMicFailed();}",
                    completionHandler: nil
                )
            }
            WhatsAppVoiceModule.shared.onBluetoothStateChanged = { [weak self] _ in
                self?.controller.pushAudioRouteUpdate()
            }
        }

        func enqueueNativeMicPCM(base64: String, sampleRate: Double) {
            guard mainWebView != nil, !base64.isEmpty else { return }
            if nativeMicIPCInFlight {
                pendingNativeMicChunk = (base64, sampleRate)
                return
            }
            dispatchNativeMicPCM(base64: base64, sampleRate: sampleRate)
        }

        private func dispatchNativeMicPCM(base64: String, sampleRate: Double) {
            guard let wv = mainWebView else {
                nativeMicIPCInFlight = false
                pendingNativeMicChunk = nil
                return
            }
            nativeMicIPCInFlight = true
            let srInt = max(8000, Int(round(sampleRate)))
            wv.callAsyncJavaScript(
                "if(window.__landerPushNativeMicPCM)window.__landerPushNativeMicPCM(b64,sr);",
                arguments: ["b64": base64, "sr": srInt],
                in: nil,
                in: .page
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if let next = self.pendingNativeMicChunk {
                        self.pendingNativeMicChunk = nil
                        self.dispatchNativeMicPCM(base64: next.b64, sampleRate: next.sr)
                    } else {
                        self.nativeMicIPCInFlight = false
                    }
                }
            }
        }

        init(controller: WhatsAppWebController) {
            self.controller = controller
            super.init()
        }

        func installLifecycleObservers() {
            memoryObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.didReceiveMemoryWarningNotification,
                object: nil,
                queue: .main
            ) { _ in
                URLCache.shared.removeAllCachedResponses()
            }
            foregroundObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.willEnterForegroundNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.pendingForegroundReload, let wv = self.mainWebView else { return }
                    self.pendingForegroundReload = false
                    var req = URLRequest(url: WhatsAppWebController.whatsappWebURL)
                    req.cachePolicy = .useProtocolCachePolicy
                    wv.load(req)
                }
            }
        }

        func teardown() {
            crashRecoveryTask?.cancel()
            crashRecoveryTask = nil
            if let obs = memoryObserver {
                NotificationCenter.default.removeObserver(obs)
                memoryObserver = nil
            }
            if let obs = foregroundObserver {
                NotificationCenter.default.removeObserver(obs)
                foregroundObserver = nil
            }
        }

        // MARK: WKNavigationDelegate

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            preferences: WKWebpagePreferences,
            decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void
        ) {
            preferences.preferredContentMode = .desktop
            guard let url = navigationAction.request.url else {
                decisionHandler(.allow, preferences)
                return
            }
            let host = (url.host ?? "").lowercased()
            let abs = url.absoluteString.lowercased()

            // Prevent WhatsApp from redirecting web.whatsapp.com to the mobile landing page
            if webView === mainWebView && (host == "www.whatsapp.com" || host == "whatsapp.com") && navigationAction.targetFrame?.isMainFrame == true {
                decisionHandler(.cancel, preferences)
                var req = URLRequest(url: WhatsAppWebController.whatsappWebURL)
                req.cachePolicy = .useProtocolCachePolicy
                webView.load(req)
                return
            }

            if navigationAction.shouldPerformDownload || abs.hasPrefix("blob:") && navigationAction.navigationType == .linkActivated {
                decisionHandler(.download, preferences)
                return
            }

            decisionHandler(.allow, preferences)
        }

        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
            guard webView === mainWebView else { return }
            controller.resetDeferredHookState()
            controller.loadError = nil
            controller.isLoading = false
            controller.applyViewport()
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard webView === mainWebView else { return }
            controller.loadError = nil
            controller.isLoading = false
            controller.applyViewport()
            controller.pushVoiceX10Update()
            controller.pushAudioRouteUpdate()
            if WhatsAppPreferences.shared.hookEnabled {
                controller.ensureDeferredHookInjected(immediate: false)
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            handleLoadError(webView: webView, error: error)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            handleLoadError(webView: webView, error: error)
        }

        private func handleLoadError(webView: WKWebView, error: Error) {
            guard webView === mainWebView else { return }
            let nsErr = error as NSError
            if nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled {
                return
            }
            controller.isLoading = false
            controller.loadError = error.localizedDescription
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            guard webView === mainWebView else {
                if webView === controller.popupWebView {
                    controller.dismissPopup()
                }
                return
            }
            controller.resetDeferredHookState()
            resetNativeMicIPC()
            WhatsAppVoiceModule.shared.stopNativeMicCapture(keepDesired: false)
            DiscordNativeAudioStreamer.shared.stopAll()
            URLCache.shared.removeAllCachedResponses()

            if UIApplication.shared.applicationState != .active {
                pendingForegroundReload = true
                return
            }
            controller.isLoading = true
            crashRecoveryTask?.cancel()
            crashRecoveryTask = Task { @MainActor [weak self, weak webView] in
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard !Task.isCancelled, let self, let wv = webView, wv === self.mainWebView else { return }
                var req = URLRequest(url: WhatsAppWebController.whatsappWebURL)
                req.cachePolicy = .useProtocolCachePolicy
                wv.load(req)
            }
        }

        func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
            download.delegate = self
        }

        func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
            download.delegate = self
        }

        // MARK: WKDownloadDelegate

        func download(
            _ download: WKDownload,
            decideDestinationUsing response: URLResponse,
            suggestedFilename: String,
            completionHandler: @escaping (URL?) -> Void
        ) {
            let safeName = suggestedFilename.isEmpty ? "whatsapp_media" : suggestedFilename
            let dest = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString)_\(safeName)")
            activeDownloads[ObjectIdentifier(download)] = (download, dest)
            completionHandler(dest)
        }

        func downloadDidFinish(_ download: WKDownload) {
            let key = ObjectIdentifier(download)
            if let (_, url) = activeDownloads.removeValue(forKey: key) {
                controller.shareFileURL = url
            }
        }

        func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
            activeDownloads.removeValue(forKey: ObjectIdentifier(download))
        }

        // MARK: WKUIDelegate

        func webView(
            _ webView: WKWebView,
            requestMediaCapturePermissionFor origin: WKSecurityOrigin,
            initiatedByFrame frame: WKFrameInfo,
            type: WKMediaCaptureType,
            decisionHandler: @escaping (WKPermissionDecision) -> Void
        ) {
            let host = origin.host.lowercased()
            if host == "web.whatsapp.com" || host == "whatsapp.com" || host.hasSuffix(".whatsapp.com") {
                WhatsAppVoiceModule.shared.configureSession(route: WhatsAppPreferences.shared.audioRoute)
                decisionHandler(.grant)
            } else {
                decisionHandler(.prompt)
            }
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if navigationAction.targetFrame == nil {
                let popup = WKWebView(frame: .zero, configuration: configuration)
                popup.customUserAgent = WhatsAppIdentityScripts.userAgent(for: WhatsAppPreferences.shared.browserProfile)
                popup.navigationDelegate = self
                popup.uiDelegate = self
                if let url = navigationAction.request.url {
                    popup.load(URLRequest(url: url))
                }
                controller.popupWebView = popup
                return popup
            }
            return nil
        }

        func webViewDidClose(_ webView: WKWebView) {
            if webView === controller.popupWebView {
                controller.dismissPopup()
            }
        }

        // MARK: WKScriptMessageHandler

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == WhatsAppIdentityScripts.nativeBridgeHandlerName,
                  let body = message.body as? [String: Any],
                  let type = body["type"] as? String else { return }

            switch type {
            case "audioCaptureStart":
                WhatsAppVoiceModule.shared.configureSession(route: WhatsAppPreferences.shared.audioRoute)
            case "armKeepAlive":
                WhatsAppVoiceModule.shared.armBackgroundKeepAlive()
            case "diagLog":
                if let msg = body["msg"] as? String, !msg.isEmpty {
                    if controller.diagLogs.count >= 12 {
                        controller.diagLogs.removeFirst()
                    }
                    controller.diagLogs.append(msg)
                }
            case "startNativeMic":
                WhatsAppVoiceModule.shared.startNativeMicCapture()
            case "stopNativeMic":
                resetNativeMicIPC()
                WhatsAppVoiceModule.shared.stopNativeMicCapture(keepDesired: false)
            case "nativeAudioStop":
                let slot = (body["slot"] as? NSNumber)?.intValue ?? 1
                DiscordNativeAudioStreamer.shared.stopStreaming(slot: slot)
            case "groupJIDResult":
                if let reqId = body["reqId"] as? String,
                   let json = body["json"] as? String {
                    controller.handleAsyncGroupJIDResult(reqId: reqId, json: json)
                }
            default:
                break
            }
        }

        // MARK: WKScriptMessageHandlerWithReply

        func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage,
            replyHandler: @escaping (Any?, String?) -> Void
        ) {
            guard let body = message.body as? [String: Any] else {
                replyHandler(["ok": false], nil)
                return
            }

            if message.name == WhatsAppIdentityScripts.nativeAudioPullHandlerName {
                let op = (body["op"] as? String) ?? "pull"
                let slot = (body["slot"] as? NSNumber)?.intValue ?? 1
                switch op {
                case "reset":
                    DiscordNativeAudioStreamer.shared.resetSession(slot: slot)
                    replyHandler(["ok": true, "slot": slot], nil)
                case "stop":
                    if body["slot"] != nil {
                        DiscordNativeAudioStreamer.shared.stopStreaming(slot: slot)
                    } else {
                        DiscordNativeAudioStreamer.shared.stopAll()
                    }
                    replyHandler(["ok": true, "slot": slot], nil)
                case "rawFile":
                    DiscordNativeAudioStreamer.shared.readRawFileForWebFallback(slot: slot) { payload in
                        DispatchQueue.main.async {
                            replyHandler(payload, nil)
                        }
                    }
                default:
                    let loop = (body["loop"] as? NSNumber)?.boolValue ?? true
                    DiscordNativeAudioStreamer.shared.pullNextPCMChunk(slot: slot, loop: loop) { payload in
                        DispatchQueue.main.async {
                            replyHandler(payload, nil)
                        }
                    }
                }
                return
            }

            if message.name == WhatsAppIdentityScripts.opusTxHandlerName {
                let op = (body["op"] as? String) ?? "encode"
                let br = Int32((body["bitrate"] as? NSNumber)?.intValue ?? 510_000)
                switch op {
                case "init":
                    let ok = WhatsAppRustBridge.shared.initShakazOpus(bitrateBps: br)
                    replyHandler(["ok": ok, "bitrate": Int(br)], nil)
                case "stats":
                    let js = WhatsAppRustBridge.shared.shakazOpusStatsJSON()
                    replyHandler(["ok": true, "stats": js], nil)
                default:
                    guard let pcmB64 = body["pcm"] as? String, !pcmB64.isEmpty else {
                        replyHandler(["ok": false], nil)
                        return
                    }
                    let gain = (body["gain"] as? NSNumber)?.floatValue ?? 1.0
                    let wantLoopback = (body["loopback"] as? NSNumber)?.boolValue ?? false
                    WhatsAppRustBridge.shared.encodeShakazOpusFrameAsync(
                        pcmBase64: pcmB64,
                        txGain: gain,
                        bitrateBps: br,
                        wantLoopbackPCM: wantLoopback
                    ) { payload in
                        DispatchQueue.main.async {
                            replyHandler(payload, nil)
                        }
                    }
                }
                return
            }

            replyHandler(["ok": false], nil)
        }
    }
}

struct PopupWebViewSheet: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

struct ShareFileSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
