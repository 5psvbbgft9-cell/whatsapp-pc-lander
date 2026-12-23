import Foundation
import Combine
import UIKit

extension Notification.Name {
    static let whatsappViewportDidChange = Notification.Name("WhatsAppPC.viewportDidChange")
    static let whatsappHookVisibilityDidChange = Notification.Name("WhatsAppPC.hookVisibilityDidChange")
    static let whatsappVoiceX10DidChange = Notification.Name("WhatsAppPC.voiceX10DidChange")
    static let whatsappAudioRouteDidChange = Notification.Name("WhatsAppPC.audioRouteDidChange")
}

enum WhatsAppResolutionPreset: String, CaseIterable, Identifiable {
    case auto = "auto"
    case hd720 = "720p"
    case laptop = "laptop"
    case wide900 = "900p"
    case fhd1080 = "1080p"
    case qhd1440 = "1440p"
    case uhd4k = "4k"
    case custom = "custom"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "Auto PC"
        case .hd720: return "720p HD"
        case .laptop: return "Laptop"
        case .wide900: return "900p Wide"
        case .fhd1080: return "1080p FHD"
        case .qhd1440: return "1440p 2K"
        case .uhd4k: return "4K UHD"
        case .custom: return "Zoom Manual"
        }
    }

    var subtitle: String {
        switch self {
        case .auto: return "Adaptativo 2 columnas"
        case .hd720: return "1280 × 720"
        case .laptop: return "1366 × 768"
        case .wide900: return "1600 × 900"
        case .fhd1080: return "1920 × 1080"
        case .qhd1440: return "2560 × 1440"
        case .uhd4k: return "3840 × 2160"
        case .custom: return "Escala libre"
        }
    }

    var targetWidth: CGFloat? {
        switch self {
        case .auto, .custom: return nil
        case .hd720: return 1280
        case .laptop: return 1366
        case .wide900: return 1600
        case .fhd1080: return 1920
        case .qhd1440: return 2560
        case .uhd4k: return 3840
        }
    }
}

enum WhatsAppBrowserProfile: String, CaseIterable, Identifiable {
    case safariMac = "safariMac"
    case chromeWin = "chromeWin"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .safariMac: return "Safari macOS"
        case .chromeWin: return "Chrome Win"
        }
    }
}

enum WhatsAppAudioInputRoute: String, CaseIterable, Identifiable {
    case builtInMic = "builtInMic"
    case bluetoothHFP = "bluetoothHFP"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .builtInMic: return "Mic iPhone"
        case .bluetoothHFP: return "Mic Bluetooth"
        }
    }
}

enum WhatsAppAudioRoute: String, CaseIterable, Identifiable {
    case auto = "auto"
    case bluetoothA2DP = "bluetoothA2DP"
    case speaker = "speaker"
    case receiver = "receiver"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "Auto"
        case .bluetoothA2DP: return "BT Estéreo"
        case .speaker: return "Altavoz"
        case .receiver: return "Auricular"
        }
    }
}

@MainActor
final class WhatsAppPreferences: ObservableObject {
    static let shared = WhatsAppPreferences()

    private let defaults = UserDefaults.standard

    private enum Keys {
        static let resolutionPreset = "wapc.resolutionPreset"
        static let customZoom = "wapc.customZoom"
        static let respectSafeArea = "wapc.respectSafeArea"
        static let hookEnabled = "wapc.hookEnabled"
        static let hookVisible = "wapc.hookVisible"
        static let hookScale = "wapc.hookScale"
        static let streamProofMode = "wapc.streamProofMode"
        static let showFloatingPill = "wapc.showFloatingPill"
        static let voiceX10Enabled = "wapc.voiceX10Enabled"
        static let voiceX10Gain = "wapc.voiceX10Gain"
        static let voiceX10Overdrive = "wapc.voiceX10Overdrive"
        static let audioRoute = "wapc.audioRoute"
        static let audioInputRoute = "wapc.audioInputRoute"
        static let keepScreenAwake = "wapc.keepScreenAwake"
        static let backgroundKeepAlive = "wapc.backgroundKeepAlive"
        static let browserProfile = "wapc.browserProfile"
    }

    @Published var resolutionPreset: WhatsAppResolutionPreset {
        didSet {
            defaults.set(resolutionPreset.rawValue, forKey: Keys.resolutionPreset)
            NotificationCenter.default.post(name: .whatsappViewportDidChange, object: nil)
        }
    }

    @Published var customZoom: Double {
        didSet {
            let clamped = min(max(customZoom, 0.25), 1.50)
            if abs(clamped - customZoom) > 0.0001 {
                customZoom = clamped
                return
            }
            defaults.set(clamped, forKey: Keys.customZoom)
            NotificationCenter.default.post(name: .whatsappViewportDidChange, object: nil)
        }
    }

    @Published var respectSafeArea: Bool {
        didSet {
            defaults.set(respectSafeArea, forKey: Keys.respectSafeArea)
            NotificationCenter.default.post(name: .whatsappViewportDidChange, object: nil)
        }
    }

    @Published var hookEnabled: Bool {
        didSet {
            defaults.set(hookEnabled, forKey: Keys.hookEnabled)
        }
    }

    @Published var hookVisible: Bool {
        didSet {
            defaults.set(hookVisible, forKey: Keys.hookVisible)
            NotificationCenter.default.post(name: .whatsappHookVisibilityDidChange, object: nil)
        }
    }

    @Published var hookScale: Double {
        didSet {
            let clamped = min(max(hookScale, 0.50), 1.10)
            if abs(clamped - hookScale) > 0.0001 {
                hookScale = clamped
                return
            }
            defaults.set(clamped, forKey: Keys.hookScale)
        }
    }

    @Published var streamProofMode: Bool {
        didSet {
            defaults.set(streamProofMode, forKey: Keys.streamProofMode)
        }
    }

    @Published var showFloatingPill: Bool {
        didSet {
            defaults.set(showFloatingPill, forKey: Keys.showFloatingPill)
        }
    }

    @Published var voiceX10Enabled: Bool {
        didSet {
            defaults.set(voiceX10Enabled, forKey: Keys.voiceX10Enabled)
            NotificationCenter.default.post(name: .whatsappVoiceX10DidChange, object: nil)
        }
    }

    @Published var voiceX10Gain: Double {
        didSet {
            let clamped = min(max(voiceX10Gain, 1.0), 10.0)
            if abs(clamped - voiceX10Gain) > 0.0001 {
                voiceX10Gain = clamped
                return
            }
            defaults.set(clamped, forKey: Keys.voiceX10Gain)
            NotificationCenter.default.post(name: .whatsappVoiceX10DidChange, object: nil)
        }
    }

    @Published var voiceX10Overdrive: Bool {
        didSet {
            defaults.set(voiceX10Overdrive, forKey: Keys.voiceX10Overdrive)
            NotificationCenter.default.post(name: .whatsappVoiceX10DidChange, object: nil)
        }
    }

    @Published var audioRoute: WhatsAppAudioRoute {
        didSet {
            defaults.set(audioRoute.rawValue, forKey: Keys.audioRoute)
            NotificationCenter.default.post(name: .whatsappAudioRouteDidChange, object: nil)
        }
    }

    @Published var audioInputRoute: WhatsAppAudioInputRoute {
        didSet {
            defaults.set(audioInputRoute.rawValue, forKey: Keys.audioInputRoute)
            NotificationCenter.default.post(name: .whatsappAudioRouteDidChange, object: nil)
        }
    }

    @Published var keepScreenAwake: Bool {
        didSet {
            defaults.set(keepScreenAwake, forKey: Keys.keepScreenAwake)
            UIApplication.shared.isIdleTimerDisabled = keepScreenAwake
        }
    }

    @Published var backgroundKeepAlive: Bool {
        didSet {
            defaults.set(backgroundKeepAlive, forKey: Keys.backgroundKeepAlive)
        }
    }

    @Published var browserProfile: WhatsAppBrowserProfile {
        didSet {
            defaults.set(browserProfile.rawValue, forKey: Keys.browserProfile)
        }
    }

    var voiceX10ConfigJSON: String {
        let obj: [String: Any] = [
            "enabled": voiceX10Enabled,
            "gain": voiceX10Gain,
            "overdrive": voiceX10Overdrive,
            "bypassProcessing": true
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: obj),
              let str = String(data: data, encoding: .utf8) else {
            return "{\"enabled\":false,\"gain\":1.0,\"overdrive\":false,\"bypassProcessing\":true}"
        }
        return str
    }

    func audioRouteConfigJSON(bluetoothConnected: Bool) -> String {
        let obj: [String: Any] = [
            "inputRoute": audioInputRoute.rawValue,
            "outputRoute": audioRoute.rawValue,
            "bluetoothConnected": bluetoothConnected
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: obj),
              let str = String(data: data, encoding: .utf8) else {
            return "{\"inputRoute\":\"builtInMic\",\"outputRoute\":\"auto\",\"bluetoothConnected\":false}"
        }
        return str
    }

    private init() {
        let presetRaw = defaults.string(forKey: Keys.resolutionPreset) ?? WhatsAppResolutionPreset.auto.rawValue
        self.resolutionPreset = WhatsAppResolutionPreset(rawValue: presetRaw) ?? .auto

        let savedZoom = defaults.object(forKey: Keys.customZoom) as? Double ?? 0.72
        self.customZoom = min(max(savedZoom, 0.25), 1.50)

        self.respectSafeArea = defaults.object(forKey: Keys.respectSafeArea) as? Bool ?? true
        self.hookEnabled = defaults.object(forKey: Keys.hookEnabled) as? Bool ?? true
        self.hookVisible = defaults.object(forKey: Keys.hookVisible) as? Bool ?? false

        let savedScale = defaults.object(forKey: Keys.hookScale) as? Double ?? 0.92
        self.hookScale = min(max(savedScale, 0.50), 1.10)

        self.streamProofMode = defaults.object(forKey: Keys.streamProofMode) as? Bool ?? true
        self.showFloatingPill = defaults.object(forKey: Keys.showFloatingPill) as? Bool ?? true
        self.voiceX10Enabled = defaults.object(forKey: Keys.voiceX10Enabled) as? Bool ?? false

        let savedGain = defaults.object(forKey: Keys.voiceX10Gain) as? Double ?? 1.0
        self.voiceX10Gain = min(max(savedGain, 1.0), 10.0)
        self.voiceX10Overdrive = defaults.object(forKey: Keys.voiceX10Overdrive) as? Bool ?? false

        let routeRaw = defaults.string(forKey: Keys.audioRoute) ?? WhatsAppAudioRoute.auto.rawValue
        self.audioRoute = WhatsAppAudioRoute(rawValue: routeRaw) ?? .auto

        let inputRaw = defaults.string(forKey: Keys.audioInputRoute) ?? WhatsAppAudioInputRoute.builtInMic.rawValue
        self.audioInputRoute = WhatsAppAudioInputRoute(rawValue: inputRaw) ?? .builtInMic

        let awake = defaults.object(forKey: Keys.keepScreenAwake) as? Bool ?? true
        self.keepScreenAwake = awake
        UIApplication.shared.isIdleTimerDisabled = awake
        self.backgroundKeepAlive = defaults.object(forKey: Keys.backgroundKeepAlive) as? Bool ?? true
        let profRaw = defaults.string(forKey: Keys.browserProfile) ?? WhatsAppBrowserProfile.safariMac.rawValue
        self.browserProfile = WhatsAppBrowserProfile(rawValue: profRaw) ?? .safariMac
    }
}
