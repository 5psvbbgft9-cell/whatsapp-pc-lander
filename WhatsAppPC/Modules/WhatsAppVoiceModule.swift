import AVFoundation
import Combine
import Foundation
import UIKit

@MainActor
final class WhatsAppVoiceModule: ObservableObject {
    static let shared = WhatsAppVoiceModule()

    @Published private(set) var activeRouteName: String = "Altavoz"
    @Published private(set) var activeInputRouteName: String = "Micrófono iPhone"
    @Published private(set) var isBluetoothConnected: Bool = false
    @Published private(set) var isA2DPSplitActive: Bool = false
    @Published private(set) var micGranted: Bool = false
    @Published private(set) var nativeMicActive: Bool = false
    @Published private(set) var nativeMicPacketsSent: Int = 0
    @Published private(set) var nativeMicInputLevelDB: Float = -80.0
    @Published private(set) var backgroundKeepAliveActive: Bool = false

    var onNativeMicPCMChunk: (@Sendable (String, Double) -> Void)?
    var onNativeMicFailed: (@MainActor () -> Void)?
    var onBluetoothStateChanged: (@MainActor (Bool) -> Void)?

    private var interruptionObserver: NSObjectProtocol?
    private var routeObserver: NSObjectProtocol?
    private var willResignObserver: NSObjectProtocol?
    private var didEnterBgObserver: NSObjectProtocol?
    private var didBecomeActiveObserver: NSObjectProtocol?
    private var silentKeepAlivePlayer: AVAudioPlayer?
    private var bgTaskId: UIBackgroundTaskIdentifier = .invalid
    private var nativeMicEngine: AVAudioEngine?
    private var nativeMicConfigObserver: NSObjectProtocol?
    private var nativeMicHealthTask: Task<Void, Never>?
    private var nativeMicRestartTask: Task<Void, Never>?
    private var isApplyingSession: Bool = false
    private var isCaptureDesired: Bool = false
    private var resumeAfterInterruption: Bool = false
    private var nativeMicRetryCount: Int = 0

    private init() {
        refreshPermission()
        refreshRouteState(notifyIfChanged: false)
        installObservers()
    }

    func preparePlaybackIdleSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true, options: [])
        refreshRouteState(notifyIfChanged: false)
    }

    func refreshPermission() {
        micGranted = (AVAudioSession.sharedInstance().recordPermission == .granted)
    }

    func requestMicrophonePermission() {
        let session = AVAudioSession.sharedInstance()
        switch session.recordPermission {
        case .granted:
            micGranted = true
            configureSession(route: WhatsAppPreferences.shared.audioRoute)
        case .undetermined:
            session.requestRecordPermission { [weak self] granted in
                Task { @MainActor [weak self] in
                    self?.micGranted = granted
                    if granted {
                        self?.configureSession(route: WhatsAppPreferences.shared.audioRoute)
                    }
                }
            }
        case .denied:
            micGranted = false
        @unknown default:
            break
        }
    }

    // MARK: - Bluetooth / Route Detection

    private func hasBluetoothAvailable(session: AVAudioSession) -> Bool {
        let btPorts: Set<AVAudioSession.Port> = [.bluetoothA2DP, .bluetoothHFP, .bluetoothLE]
        if session.currentRoute.outputs.contains(where: { btPorts.contains($0.portType) }) {
            return true
        }
        if session.currentRoute.inputs.contains(where: { btPorts.contains($0.portType) }) {
            return true
        }
        if let inputs = session.availableInputs, inputs.contains(where: { btPorts.contains($0.portType) }) {
            return true
        }
        return false
    }

    private func hasExternalAudioRoute(session: AVAudioSession) -> Bool {
        let extPorts: Set<AVAudioSession.Port> = [
            .headphones, .bluetoothA2DP, .bluetoothHFP, .bluetoothLE, .usbAudio, .carAudio, .airPlay
        ]
        return session.currentRoute.outputs.contains(where: { extPorts.contains($0.portType) })
    }

    private func isStuckOnHFP(session: AVAudioSession) -> Bool {
        session.currentRoute.outputs.contains(where: { $0.portType == .bluetoothHFP })
            || session.currentRoute.inputs.contains(where: { $0.portType == .bluetoothHFP })
    }

    private func selectPreferredBuiltInMic(on session: AVAudioSession) {
        guard let builtInMic = session.availableInputs?.first(where: { $0.portType == .builtInMic }) else {
            return
        }
        if let dataSources = builtInMic.dataSources, !dataSources.isEmpty {
            let preferredSource = dataSources.first(where: { $0.orientation == .front })
                ?? dataSources.first(where: { $0.orientation == .bottom })
                ?? dataSources.first
            if let preferredSource {
                try? builtInMic.setPreferredDataSource(preferredSource)
            }
        }
        try? session.setPreferredInput(builtInMic)
    }

    /// Configures AVAudioSession identically to Discord PC A2DP Split:
    /// - When Bluetooth headphones are connected AND input is `.builtInMic` (default) AND output isn't speaker/receiver:
    ///   uses `.playAndRecord`, mode `.default`, options `[.allowBluetoothA2DP, .mixWithOthers]` (NO `.allowBluetooth` HFP!)
    ///   and pins `preferredInput` to iPhone's `builtInMic` so audio stays 48 kHz Stereo A2DP while speaking on iPhone mic!
    func configureSession(route: WhatsAppAudioRoute, allowForceCycle: Bool = false) {
        let prefs = WhatsAppPreferences.shared
        let session = AVAudioSession.sharedInstance()
        let btAvailable = hasBluetoothAvailable(session: session)
        let wantsA2DPSplit = (btAvailable || route == .bluetoothA2DP)
            && prefs.audioInputRoute == .builtInMic
            && route != .speaker
            && route != .receiver

        let sessionMode: AVAudioSession.Mode
        var options: AVAudioSession.CategoryOptions = []

        if route == .speaker {
            sessionMode = .default
            options.insert(.defaultToSpeaker)
        } else if route == .receiver {
            sessionMode = .voiceChat
        } else if prefs.audioInputRoute == .bluetoothHFP {
            sessionMode = .voiceChat
            options.insert(.allowBluetooth)
            options.insert(.allowBluetoothA2DP)
        } else if wantsA2DPSplit {
            // Exact Discord PC v10.9 A2DP Split: Host AVAudioEngine captures iPhone builtInMic while
            // WebKit GPUProcess plays WhatsApp audio to Bluetooth 48 kHz Stereo A2DP (`audioSession.type="playback"`).
            // `.mixWithOthers` prevents CoreAudio interruption between Host & GPUProcess; omitting `.allowBluetooth` prevents HFP SCO!
            sessionMode = .default
            options = [.allowBluetoothA2DP, .mixWithOthers]
        } else {
            sessionMode = .default
            options.insert(.allowBluetoothA2DP)
            if !btAvailable && !hasExternalAudioRoute(session: session) {
                options.insert(.defaultToSpeaker)
            }
        }

        isApplyingSession = true
        defer { isApplyingSession = false }

        let applyInputsAndOutputs = {
            if prefs.audioInputRoute == .bluetoothHFP {
                if let hfpMic = session.availableInputs?.first(where: { $0.portType == .bluetoothHFP }) {
                    try? session.setPreferredInput(hfpMic)
                }
            } else if btAvailable || wantsA2DPSplit {
                self.selectPreferredBuiltInMic(on: session)
            }

            if route == .speaker {
                try? session.overrideOutputAudioPort(.speaker)
            } else if route == .receiver {
                try? session.overrideOutputAudioPort(.none)
            } else if wantsA2DPSplit || self.hasExternalAudioRoute(session: session) || btAvailable {
                try? session.overrideOutputAudioPort(.none)
            } else {
                try? session.overrideOutputAudioPort(.speaker)
            }
        }

        do {
            try session.setCategory(.playAndRecord, mode: sessionMode, options: options)
            try? session.setPreferredSampleRate(48_000.0)
            try? session.setPreferredIOBufferDuration(wantsA2DPSplit ? 0.020 : 0.010)
            applyInputsAndOutputs()
            try session.setActive(true, options: [])
            applyInputsAndOutputs()

            if allowForceCycle && !nativeMicActive && wantsA2DPSplit && isStuckOnHFP(session: session) {
                try? session.setActive(false, options: [])
                try session.setCategory(.playAndRecord, mode: .default, options: [.allowBluetoothA2DP, .mixWithOthers])
                try? session.setPreferredSampleRate(48_000.0)
                try? session.setPreferredIOBufferDuration(0.020)
                applyInputsAndOutputs()
                try session.setActive(true, options: [])
                applyInputsAndOutputs()
            }
        } catch {
            try? session.setCategory(.playAndRecord, mode: .default, options: [.allowBluetoothA2DP, .mixWithOthers])
            try? session.setActive(true, options: [])
        }

        refreshRouteState(notifyIfChanged: true)
    }

    func applyUpdatedRoutePreferences() {
        let prefs = WhatsAppPreferences.shared
        let btNow = hasBluetoothAvailable(session: AVAudioSession.sharedInstance())
        let wantsSplit = btNow
            && prefs.audioInputRoute == .builtInMic
            && prefs.audioRoute != .speaker
            && prefs.audioRoute != .receiver

        if nativeMicActive && !wantsSplit {
            stopNativeMicCapture(keepDesired: false)
        }
        configureSession(route: prefs.audioRoute, allowForceCycle: wantsSplit)
        if wantsSplit && isCaptureDesired && !nativeMicActive {
            startNativeMicCapture()
        }
        onBluetoothStateChanged?(isBluetoothConnected)
    }

    func refreshRouteState(notifyIfChanged: Bool = true) {
        let session = AVAudioSession.sharedInstance()
        let outputs = session.currentRoute.outputs
        let inputs = session.currentRoute.inputs
        let prevBT = isBluetoothConnected
        let btNow = hasBluetoothAvailable(session: session)
        isBluetoothConnected = btNow

        if let out = outputs.first {
            activeRouteName = out.portName
        } else {
            activeRouteName = "Altavoz iPhone"
        }

        if let inp = inputs.first {
            activeInputRouteName = inp.portName
        } else {
            activeInputRouteName = WhatsAppPreferences.shared.audioInputRoute.title
        }

        let outIsA2DP = outputs.contains(where: { $0.portType == .bluetoothA2DP || $0.portType == .bluetoothLE })
        let inpIsBuiltIn = inputs.first?.portType == .builtInMic || WhatsAppPreferences.shared.audioInputRoute == .builtInMic
        isA2DPSplitActive = (outIsA2DP && inpIsBuiltIn) || (btNow && nativeMicActive)

        if notifyIfChanged && prevBT != btNow {
            onBluetoothStateChanged?(btNow)
        }
    }

    // MARK: - Native AVAudioEngine Built-in Mic Capture (Bluetooth A2DP Split)

    func startNativeMicCapture() {
        isCaptureDesired = true
        resumeAfterInterruption = false
        let session = AVAudioSession.sharedInstance()
        switch session.recordPermission {
        case .granted:
            micGranted = true
            beginNativeMicEngine()
        case .undetermined:
            session.requestRecordPermission { [weak self] granted in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.micGranted = granted
                    if granted {
                        self.beginNativeMicEngine()
                    } else {
                        self.onNativeMicFailed?()
                    }
                }
            }
        case .denied:
            micGranted = false
            onNativeMicFailed?()
        @unknown default:
            beginNativeMicEngine()
        }
    }

    private func beginNativeMicEngine() {
        let prefs = WhatsAppPreferences.shared
        let session = AVAudioSession.sharedInstance()
        stopNativeMicCapture(keepDesired: true)

        // Configure & force-cycle AVAudioSession STRICTLY BEFORE creating AVAudioEngine!
        let btNow = hasBluetoothAvailable(session: session)
        configureSession(route: prefs.audioRoute, allowForceCycle: btNow)

        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        let hwFormat = inputNode.outputFormat(forBus: 0)
        guard hwFormat.channelCount > 0, hwFormat.sampleRate > 0 else {
            if nativeMicRetryCount < 3 && isCaptureDesired {
                nativeMicRetryCount += 1
                scheduleNativeMicRestart(delayNs: 180_000_000)
                return
            }
            nativeMicActive = false
            nativeMicRetryCount = 0
            prepareWebKitFallbackAudioSession()
            onNativeMicFailed?()
            return
        }

        let bufferFrames: AVAudioFrameCount = 2048
        let chunkCallback = onNativeMicPCMChunk
        let counter = WaMicChunkCounter()
        let telemetryThrottle = WaMicTapThrottle(minInterval: 0.30)
        let processor = WaNativeMicTapProcessor(targetChunkSamples: 2048)

        Self.installNativeMicTap(
            on: inputNode,
            bufferFrames: bufferFrames,
            processor: processor,
            counter: counter,
            telemetryThrottle: telemetryThrottle,
            chunkCallback: chunkCallback
        ) { [weak self] pktCount, peakDB in
            Task { @MainActor [weak self] in
                guard let self, self.nativeMicActive else { return }
                self.nativeMicPacketsSent = pktCount
                self.nativeMicInputLevelDB = peakDB
            }
        }

        nativeMicConfigObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.nativeMicActive, self.isCaptureDesired else { return }
                let stopped = !(self.nativeMicEngine?.isRunning ?? false)
                let activeSession = AVAudioSession.sharedInstance()
                if stopped || self.isStuckOnHFP(session: activeSession) {
                    self.scheduleNativeMicRestart(delayNs: 220_000_000)
                }
            }
        }

        engine.prepare()
        do {
            try engine.start()
            nativeMicEngine = engine
            nativeMicActive = true
            nativeMicPacketsSent = 0
            nativeMicInputLevelDB = -80.0
            refreshRouteState(notifyIfChanged: true)

            nativeMicHealthTask?.cancel()
            nativeMicHealthTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 1_800_000_000)
                guard !Task.isCancelled, let self, self.nativeMicActive, self.isCaptureDesired else { return }
                let running = self.nativeMicEngine?.isRunning ?? false
                if running && counter.value() > 0 {
                    self.nativeMicRetryCount = 0
                } else if self.nativeMicRetryCount < 2 {
                    self.nativeMicRetryCount += 1
                    self.scheduleNativeMicRestart(delayNs: 180_000_000)
                } else {
                    self.stopNativeMicCapture(keepDesired: false)
                    self.nativeMicRetryCount = 0
                    self.prepareWebKitFallbackAudioSession()
                    self.onNativeMicFailed?()
                }
            }
        } catch {
            inputNode.removeTap(onBus: 0)
            if let obs = nativeMicConfigObserver {
                NotificationCenter.default.removeObserver(obs)
                nativeMicConfigObserver = nil
            }
            nativeMicEngine = nil
            nativeMicActive = false
            nativeMicPacketsSent = 0
            nativeMicInputLevelDB = -80.0
            if nativeMicRetryCount < 2 && isCaptureDesired {
                nativeMicRetryCount += 1
                scheduleNativeMicRestart(delayNs: 220_000_000)
            } else {
                nativeMicRetryCount = 0
                prepareWebKitFallbackAudioSession()
                onNativeMicFailed?()
            }
        }
    }

    private func prepareWebKitFallbackAudioSession() {
        let session = AVAudioSession.sharedInstance()
        isApplyingSession = true
        defer { isApplyingSession = false }
        do {
            try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.allowBluetooth, .allowBluetoothA2DP])
            try? session.setPreferredInput(nil)
            try? session.overrideOutputAudioPort(.none)
            try session.setActive(true, options: [])
        } catch {}
        refreshRouteState(notifyIfChanged: true)
    }

    private nonisolated static func installNativeMicTap(
        on inputNode: AVAudioInputNode,
        bufferFrames: AVAudioFrameCount,
        processor: WaNativeMicTapProcessor,
        counter: WaMicChunkCounter,
        telemetryThrottle: WaMicTapThrottle,
        chunkCallback: (@Sendable (String, Double) -> Void)?,
        onTelemetry: @escaping @Sendable (Int, Float) -> Void
    ) {
        inputNode.installTap(onBus: 0, bufferSize: bufferFrames, format: nil) { buffer, _ in
            guard let cb = chunkCallback else { return }
            let chunks = processor.processAndAccumulate(buffer: buffer)
            for item in chunks {
                let count = counter.incrementAndGet()
                cb(item.base64, item.sampleRate)
                if telemetryThrottle.shouldEmit() {
                    onTelemetry(count, item.peakDB)
                }
            }
        }
    }

    private func scheduleNativeMicRestart(delayNs: UInt64) {
        nativeMicRestartTask?.cancel()
        nativeMicRestartTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: delayNs)
            guard !Task.isCancelled, let self, self.isCaptureDesired else { return }
            self.beginNativeMicEngine()
        }
    }

    func stopNativeMicCapture(keepDesired: Bool = false) {
        resumeAfterInterruption = false
        if !keepDesired {
            isCaptureDesired = false
            nativeMicRetryCount = 0
        }
        nativeMicHealthTask?.cancel()
        nativeMicHealthTask = nil
        nativeMicRestartTask?.cancel()
        nativeMicRestartTask = nil
        if let obs = nativeMicConfigObserver {
            NotificationCenter.default.removeObserver(obs)
            nativeMicConfigObserver = nil
        }
        if let engine = nativeMicEngine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            nativeMicEngine = nil
        }
        nativeMicActive = false
        nativeMicPacketsSent = 0
        nativeMicInputLevelDB = -80.0
        if !keepDesired {
            refreshRouteState(notifyIfChanged: true)
        }
    }

    // MARK: - Background Keep-Alive (Same-iPhone WA Business / WhatsApp Pairing)

    /// Generates an in-memory 1-second 8 kHz mono 16-bit WAV with an inaudible -90 dBFS LSB pulse
    /// so iOS CoreAudio RunningBoard never optimizes away the background audio assertion while
    /// the user switches to WA Business / WhatsApp on the same iPhone to type the 8-digit pairing code.
    private static func makeSilentKeepAliveWavData() -> Data {
        let sampleRate: UInt32 = 8000
        let numSamples: Int = 8000
        let dataSize: UInt32 = UInt32(numSamples * 2)
        let chunkSize: UInt32 = 36 + dataSize
        var d = Data(capacity: Int(44 + dataSize))
        func appendLE32(_ v: UInt32) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { d.append(contentsOf: $0) }
        }
        func appendLE16(_ v: UInt16) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { d.append(contentsOf: $0) }
        }
        d.append(contentsOf: [0x52, 0x49, 0x46, 0x46]) // "RIFF"
        appendLE32(chunkSize)
        d.append(contentsOf: [0x57, 0x41, 0x56, 0x45]) // "WAVE"
        d.append(contentsOf: [0x66, 0x6D, 0x74, 0x20]) // "fmt "
        appendLE32(16) // PCM subchunk size
        appendLE16(1)  // PCM format
        appendLE16(1)  // mono
        appendLE32(sampleRate)
        appendLE32(sampleRate * 2) // byteRate
        appendLE16(2)  // blockAlign
        appendLE16(16) // bitsPerSample
        d.append(contentsOf: [0x64, 0x61, 0x74, 0x61]) // "data"
        appendLE32(dataSize)
        // Fill with ultra-quiet -66 dBFS 20 Hz sub-audible sine (amp = 16/32768) so CoreAudio / RunningBoard
        // NEVER drops the audio session as digital silence while remaining completely inaudible to humans.
        var samples = [UInt8](repeating: 0, count: Int(dataSize))
        for i in 0..<numSamples {
            let s = Int16(round(16.0 * sin(2.0 * Double.pi * 20.0 * Double(i) / Double(sampleRate))))
            let u = UInt16(bitPattern: s)
            samples[i * 2] = UInt8(truncatingIfNeeded: u & 0x00FF)
            samples[i * 2 + 1] = UInt8(truncatingIfNeeded: u &>> 8)
        }
        d.append(contentsOf: samples)
        return d
    }

    func armBackgroundKeepAlive() {
        guard WhatsAppPreferences.shared.backgroundKeepAlive else { return }
        if silentKeepAlivePlayer == nil {
            let wav = Self.makeSilentKeepAliveWavData()
            if let player = try? AVAudioPlayer(data: wav) {
                player.numberOfLoops = -1
                player.volume = 0.01
                player.prepareToPlay()
                silentKeepAlivePlayer = player
            }
        }
        // Use true .playback + .mixWithOthers when mic isn't actively recording so iOS RunningBoard
        // honors UIBackgroundModes:audio reliably without suspending WKWebView during WA Business pairing!
        if !nativeMicActive {
            let session = AVAudioSession.sharedInstance()
            try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try? session.setActive(true, options: [])
        }
        if let player = silentKeepAlivePlayer, !player.isPlaying {
            player.play()
        }
        backgroundKeepAliveActive = true
    }

    func enterBackgroundKeepAlive() {
        guard WhatsAppPreferences.shared.backgroundKeepAlive else { return }
        if bgTaskId == .invalid {
            bgTaskId = UIApplication.shared.beginBackgroundTask(withName: "WhatsAppPC.PairingKeepAlive") { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if self.bgTaskId != .invalid {
                        UIApplication.shared.endBackgroundTask(self.bgTaskId)
                        self.bgTaskId = .invalid
                    }
                }
            }
        }
        armBackgroundKeepAlive()
    }

    func leaveBackgroundKeepAlive() {
        if bgTaskId != .invalid {
            UIApplication.shared.endBackgroundTask(bgTaskId)
            bgTaskId = .invalid
        }
        if let player = silentKeepAlivePlayer, player.isPlaying {
            player.pause()
        }
        backgroundKeepAliveActive = false
    }

    // MARK: - Observers

    private func installObservers() {
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let info = note.userInfo,
                  let rawType = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: rawType) else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                if type == .began {
                    if self.nativeMicActive {
                        self.resumeAfterInterruption = true
                        self.stopNativeMicCapture(keepDesired: true)
                    }
                } else if type == .ended {
                    self.configureSession(route: WhatsAppPreferences.shared.audioRoute)
                    if self.resumeAfterInterruption || self.isCaptureDesired {
                        self.resumeAfterInterruption = false
                        self.scheduleNativeMicRestart(delayNs: 260_000_000)
                    }
                }
            }
        }

        willResignObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.enterBackgroundKeepAlive()
            }
        }

        didEnterBgObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.enterBackgroundKeepAlive()
            }
        }

        didBecomeActiveObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.leaveBackgroundKeepAlive()
            }
        }

        routeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, !self.isApplyingSession else { return }
                let prevBT = self.isBluetoothConnected
                self.refreshRouteState(notifyIfChanged: true)
                let prefs = WhatsAppPreferences.shared
                let session = AVAudioSession.sharedInstance()
                let wantsSplit = self.isBluetoothConnected
                    && prefs.audioInputRoute == .builtInMic
                    && prefs.audioRoute != .speaker
                    && prefs.audioRoute != .receiver

                if wantsSplit && self.isStuckOnHFP(session: session) {
                    if self.nativeMicActive {
                        self.scheduleNativeMicRestart(delayNs: 220_000_000)
                    } else {
                        self.configureSession(route: prefs.audioRoute, allowForceCycle: true)
                    }
                } else if prevBT && !self.isBluetoothConnected && self.nativeMicActive {
                    self.stopNativeMicCapture(keepDesired: false)
                    self.configureSession(route: prefs.audioRoute)
                }
            }
        }
    }
}

// MARK: - Lock-Free CoreAudio Render Thread Helpers

private final class WaMicChunkCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count: Int = 0
    func incrementAndGet() -> Int {
        lock.lock()
        count += 1
        let v = count
        lock.unlock()
        return v
    }
    func value() -> Int {
        lock.lock()
        let v = count
        lock.unlock()
        return v
    }
}

private final class WaMicTapThrottle: @unchecked Sendable {
    private let minInterval: CFAbsoluteTime
    private let lock = NSLock()
    private var lastEmit: CFAbsoluteTime = 0
    init(minInterval: CFAbsoluteTime) {
        self.minInterval = minInterval
    }
    func shouldEmit() -> Bool {
        let now = CFAbsoluteTimeGetCurrent()
        lock.lock()
        defer { lock.unlock() }
        if now - lastEmit >= minInterval {
            lastEmit = now
            return true
        }
        return false
    }
}

private final class WaNativeMicTapProcessor: @unchecked Sendable {
    struct EncodedChunk {
        let base64: String
        let sampleRate: Double
        let peakDB: Float
    }

    private var dcPrevX: Float = 0.0
    private var dcPrevY: Float = 0.0
    private var hpPrevX: Float = 0.0
    private var hpPrevY: Float = 0.0
    private var presenceLP: Float = 0.0
    private var decimatePending: Bool = false
    private var decimateCarry: Float = 0.0
    private var cachedSampleRate: Double = 0.0
    private var hpAlpha: Float = 0.989636
    private var lpAlpha: Float = 0.210

    private let targetChunkSamples: Int
    private var pcmBytes: [UInt8]
    private var accumulatedSamples: Int = 0
    private var accumulatedPeak: Float = 0.0

    init(targetChunkSamples: Int = 2048) {
        let cap = max(512, targetChunkSamples)
        self.targetChunkSamples = cap
        self.pcmBytes = [UInt8](repeating: 0, count: cap * 2)
    }

    func processAndAccumulate(buffer: AVAudioPCMBuffer) -> [EncodedChunk] {
        guard let floatData = buffer.floatChannelData else { return [] }
        let frameCount = Int(buffer.frameLength)
        guard frameCount > 0 else { return [] }

        let hwSr = buffer.format.sampleRate > 8_000.0 ? buffer.format.sampleRate : 48_000.0
        let shouldDecimate2x = hwSr >= 40_000.0
        let outSr = shouldDecimate2x ? (hwSr * 0.5) : hwSr

        if abs(hwSr - cachedSampleRate) > 1.0 {
            cachedSampleRate = hwSr
            let srFloat = Float(hwSr)
            hpAlpha = 1.0 / (1.0 + (2.0 * Float.pi * 80.0) / srFloat)
            lpAlpha = 1.0 - expf((-2.0 * Float.pi * 1_800.0) / srFloat)
            decimatePending = false
            decimateCarry = 0.0
            accumulatedSamples = 0
            accumulatedPeak = 0.0
        }

        let chCount = max(1, Int(buffer.format.channelCount))
        let ch0 = floatData[0]
        let ch1 = chCount > 1 ? floatData[1] : ch0

        var dcX = dcPrevX
        var dcY = dcPrevY
        var hpX = hpPrevX
        var hpY = hpPrevY
        var lp = presenceLP
        let hpA = hpAlpha
        let lpA = lpAlpha

        let baseGain: Float = 2.05
        let presenceBoost: Float = 0.26
        let limiterKnee: Float = 0.72
        let limiterHeadroom: Float = 0.275

        var emitted: [EncodedChunk] = []
        let target = targetChunkSamples

        for i in 0..<frameCount {
            let rawIn: Float = chCount == 1 ? ch0[i] : (ch0[i] + ch1[i]) * 0.5
            let x: Float = rawIn.isFinite ? rawIn : 0.0

            let dcOut = x - dcX + 0.995 * dcY
            dcX = x
            dcY = dcOut

            let hpOut = hpA * (hpY + dcOut - hpX)
            hpX = dcOut
            hpY = hpOut

            lp += lpA * (hpOut - lp)
            let present = hpOut + presenceBoost * (hpOut - lp)

            let boosted = present * baseGain
            let absVal = abs(boosted)
            let limited: Float
            if absVal <= limiterKnee {
                limited = boosted
            } else {
                let shaped = limiterKnee + limiterHeadroom * tanhf((absVal - limiterKnee) / limiterHeadroom)
                limited = boosted >= 0.0 ? shaped : -shaped
            }

            let outSample: Float
            if shouldDecimate2x {
                if !decimatePending {
                    decimateCarry = limited
                    decimatePending = true
                    continue
                } else {
                    outSample = (decimateCarry + limited) * 0.5
                    decimatePending = false
                }
            } else {
                outSample = limited
            }

            let clamped = max(-1.0 as Float, min(1.0 as Float, outSample))
            let mag = abs(clamped)
            if mag > accumulatedPeak { accumulatedPeak = mag }

            let intSample = Int16(clamped * 32767.0)
            let u16 = UInt16(bitPattern: intSample)
            let offset = accumulatedSamples &<< 1
            pcmBytes[offset] = UInt8(truncatingIfNeeded: u16 & 0x00FF)
            pcmBytes[offset &+ 1] = UInt8(truncatingIfNeeded: u16 &>> 8)
            accumulatedSamples += 1

            if accumulatedSamples >= target {
                let byteCount = target * 2
                let b64 = pcmBytes.withUnsafeMutableBytes { rawBuf -> String in
                    guard let base = rawBuf.baseAddress else { return "" }
                    let view = Data(bytesNoCopy: base, count: byteCount, deallocator: .none)
                    return view.base64EncodedString()
                }
                let db: Float = accumulatedPeak > 0.0001
                    ? max(-80.0, 20.0 * log10f(accumulatedPeak))
                    : -80.0
                emitted.append(EncodedChunk(base64: b64, sampleRate: outSr, peakDB: db))
                accumulatedSamples = 0
                accumulatedPeak = 0.0
            }
        }

        dcPrevX = dcX
        dcPrevY = dcY
        hpPrevX = hpX
        hpPrevY = hpY
        presenceLP = lp
        return emitted
    }
}
