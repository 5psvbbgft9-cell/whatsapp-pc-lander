import Foundation
import AVFoundation
import Combine

@MainActor
final class WhatsAppVoiceModule: ObservableObject {
    static let shared = WhatsAppVoiceModule()

    @Published private(set) var activeRouteName: String = "Sistema"
    @Published private(set) var micGranted: Bool = false

    private var interruptionObserver: NSObjectProtocol?
    private var routeObserver: NSObjectProtocol?

    private init() {
        refreshPermission()
        installObservers()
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

    /// Configures AVAudioSession in `.playAndRecord` + `.default` so Bluetooth A2DP stays 48 kHz Stereo
    /// while WhatsApp Web records voice notes, runs calls, or monitors audio through the Lander Hook.
    func configureSession(route: WhatsAppAudioRoute) {
        let session = AVAudioSession.sharedInstance()
        var options: AVAudioSession.CategoryOptions = [.allowBluetoothA2DP, .allowBluetooth]
        if route == .speaker {
            options.insert(.defaultToSpeaker)
        } else if route == .auto {
            // Keep defaultToSpeaker only when no wired/BT output is connected
            let outputs = session.currentRoute.outputs
            let hasExternal = outputs.contains { out in
                out.portType == .headphones || out.portType == .bluetoothA2DP ||
                out.portType == .bluetoothHFP || out.portType == .bluetoothLE ||
                out.portType == .usbAudio
            }
            if !hasExternal {
                options.insert(.defaultToSpeaker)
            }
        }
        do {
            try session.setCategory(.playAndRecord, mode: .default, options: options)
            try? session.setPreferredSampleRate(48_000)
            try? session.setPreferredIOBufferDuration(0.010)
            if route == .speaker {
                try? session.overrideOutputAudioPort(.speaker)
            } else {
                try? session.overrideOutputAudioPort(.none)
            }
            try session.setActive(true, options: [])
        } catch {
            // Fallback best-effort
            try? session.setCategory(.playAndRecord, mode: .default, options: [.allowBluetoothA2DP, .defaultToSpeaker])
            try? session.setActive(true, options: [])
        }
        refreshRouteName()
    }

    func refreshRouteName() {
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        if let first = outputs.first {
            activeRouteName = first.portName
        } else {
            activeRouteName = "Altavoz iPhone"
        }
    }

    private func installObservers() {
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let info = note.userInfo,
                  let rawType = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: rawType) else { return }
            if type == .ended {
                Task { @MainActor [weak self] in
                    self?.configureSession(route: WhatsAppPreferences.shared.audioRoute)
                }
            }
        }

        routeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshRouteName()
            }
        }
    }
}
