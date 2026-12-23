import SwiftUI

@main
struct WhatsAppPCApp: App {
    init() {
        _ = WhatsAppRustBridge.shared.initShakazOpus(bitrateBps: 510_000)
        WhatsAppVoiceModule.shared.preparePlaybackIdleSession()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.dark)
        }
    }
}
