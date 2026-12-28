import Foundation
import SwiftUI

@main
struct WhatsAppPCApp: App {
    init() {
        // Generous persistent HTTP cache so WhatsApp Web static chunks & avatars load straight from disk
        URLCache.shared = URLCache(
            memoryCapacity: 48 * 1024 * 1024,
            diskCapacity: 256 * 1024 * 1024,
            diskPath: "whatsapp_pc_http_cache"
        )
        // Read 708 KB lander_hook.js off the main thread immediately so cold boot never stalls
        WhatsAppIdentityScripts.preloadHookSourceInBackground()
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
