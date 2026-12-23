import SwiftUI

@main
struct WhatsAppPCApp: App {
    init() {
        _ = WhatsAppRustBridge.shared.initShakazOpus(bitrateBps: 510_000)
        WhatsAppVoiceModule.shared.configureSession(route: WhatsAppPreferences.shared.audioRoute)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.dark)
        }
    }
}
