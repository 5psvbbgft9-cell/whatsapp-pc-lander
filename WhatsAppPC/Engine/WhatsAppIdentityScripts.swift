import Foundation
import WebKit

enum WhatsAppIdentityScripts {
    /// Clean Windows 11 Desktop Chrome 138 UA so web.whatsapp.com serves the 100% genuine Desktop Web app
    /// (QR link + Link with phone number + 2-column Desktop chats + voice notes/calls).
    static let desktopUserAgent: String =
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/138.0.7204.243 Safari/537.36"

    static let nativeBridgeHandlerName: String = "whatsappNative"
    static let nativeAudioPullHandlerName: String = "landerAudioPull"
    static let opusTxHandlerName: String = "landerOpusTx"

    static func identityBootstrapScript(voiceX10ConfigJSON: String) -> String {
        """
        (function () {
            "use strict";
            if (window.__landerWhatsAppPCBootstrapped) return;
            window.__landerWhatsAppPCBootstrapped = true;
            window.__landerPlatformApp = "whatsapp-pc";

            // 1) Windows 11 Chrome 138 Desktop identity spoofing (prevents mobile download redirect)
            try {
                const defineConst = (obj, prop, val) => {
                    try {
                        Object.defineProperty(obj, prop, {
                            get: () => val,
                            configurable: true
                        });
                    } catch (_) {}
                };
                defineConst(navigator, "platform", "Win32");
                defineConst(navigator, "vendor", "Google Inc.");
                defineConst(navigator, "maxTouchPoints", 0);
                defineConst(navigator, "hardwareConcurrency", Math.max(4, navigator.hardwareConcurrency || 6));
                defineConst(navigator, "deviceMemory", 8);
                if (!navigator.userAgentData) {
                    const brands = [
                        { brand: "Chromium", version: "138" },
                        { brand: "Google Chrome", version: "138" },
                        { brand: "Not)A;Brand", version: "99" }
                    ];
                    const uaData = {
                        brands: brands,
                        mobile: false,
                        platform: "Windows",
                        getHighEntropyValues: function () {
                            return Promise.resolve({
                                architecture: "x86",
                                bitness: "64",
                                brands: brands,
                                fullVersionList: [
                                    { brand: "Chromium", version: "138.0.7204.243" },
                                    { brand: "Google Chrome", version: "138.0.7204.243" },
                                    { brand: "Not)A;Brand", version: "99.0.0.0" }
                                ],
                                mobile: false,
                                model: "",
                                platform: "Windows",
                                platformVersion: "15.0.0",
                                uaFullVersion: "138.0.7204.243"
                            });
                        },
                        toJSON: function () {
                            return { brands: brands, mobile: false, platform: "Windows" };
                        }
                    };
                    defineConst(navigator, "userAgentData", uaData);
                }
                if (!window.chrome) {
                    window.chrome = { runtime: {}, app: { isInstalled: false } };
                }
            } catch (_) {}

            // 2) Voice x10 shared state (synchronized live with Lander Audio Hook)
            let VOICE_X10_CONFIG = \(voiceX10ConfigJSON);
            window.__landerVoiceX10Config = VOICE_X10_CONFIG;
            window.__landerDiscordOutputVol = 1.0;
            window.__landerRemoteVoiceBoostPct = 100.0;

            window.__landerUpdateVoiceX10 = function (nextCfg) {
                if (nextCfg && typeof nextCfg === "object") {
                    VOICE_X10_CONFIG = Object.assign({}, VOICE_X10_CONFIG, nextCfg);
                    window.__landerVoiceX10Config = VOICE_X10_CONFIG;
                    try {
                        if (window.__landerHookBridge && typeof window.__landerHookBridge.syncX10 === "function") {
                            window.__landerHookBridge.syncX10(VOICE_X10_CONFIG);
                        }
                    } catch (_) {}
                }
            };

            // 3) Shakaz ARM64 libopus Float32 (>0 dBFS) verification state
            (function installShakazState() {
                if (window.__landerShakazOpusInjector) return;
                let isActive = false;
                let framesPushed = 0;
                window.__landerSetShakazOpusActive = function (on) { isActive = Boolean(on); };
                window.__landerPushShakazOpusPacket = function (u8) {
                    if (!isActive || !u8 || !u8.byteLength) return;
                    framesPushed++;
                };
                window.__landerGetShakazOpusState = function () {
                    return {
                        supported: true,
                        active: isActive,
                        ports: 0,
                        attachedSenders: 0,
                        framesPushed: framesPushed,
                        packetsReplaced: 0,
                        daveSafePassthrough: true
                    };
                };
                window.__landerShakazOpusInjector = true;
            })();

            // 4) Notify native AVAudioSession whenever WhatsApp requests mic (voice notes / calls)
            try {
                if (navigator.mediaDevices && typeof navigator.mediaDevices.getUserMedia === "function" && !navigator.mediaDevices.__landerWaMicNotified) {
                    navigator.mediaDevices.__landerWaMicNotified = true;
                    const rawGUM = navigator.mediaDevices.getUserMedia.bind(navigator.mediaDevices);
                    navigator.mediaDevices.getUserMedia = function (constraints) {
                        try {
                            if (constraints && constraints.audio && window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.whatsappNative) {
                                window.webkit.messageHandlers.whatsappNative.postMessage({ type: "audioCaptureStart" });
                            }
                        } catch (_) {}
                        return rawGUM(constraints);
                    };
                }
            } catch (_) {}

            // 5) Clean Desktop PC layout polish for WhatsApp Web (zero clipping, crisp PC scrollbars, dark boot)
            function injectWhatsAppDesktopCSS() {
                try {
                    if (document.getElementById("lander-wa-pc-css")) return;
                    const st = document.createElement("style");
                    st.id = "lander-wa-pc-css";
                    st.textContent = [
                        "html, body, #app { width: 100% !important; height: 100% !important; min-width: 0 !important; min-height: 0 !important; margin: 0 !important; padding: 0 !important; overflow: hidden !important; background-color: #0b141a !important; -webkit-text-size-adjust: 100% !important; }",
                        "#app > div, .app-wrapper-web, .two, .three { max-width: none !important; width: 100% !important; height: 100% !important; top: 0 !important; margin: 0 !important; border-radius: 0 !important; box-shadow: none !important; }",
                        "::-webkit-scrollbar { width: 6px !important; height: 6px !important; }",
                        "::-webkit-scrollbar-thumb { background: rgba(134, 150, 160, 0.32) !important; border-radius: 3px !important; }",
                        "::-webkit-scrollbar-track { background: transparent !important; }",
                        "input, textarea, [contenteditable='true'] { font-size: max(14px, 1em) !important; }"
                    ].join("\\n");
                    (document.head || document.documentElement).appendChild(st);
                } catch (_) {}
            }
            injectWhatsAppDesktopCSS();
            if (document.readyState === "loading") {
                document.addEventListener("DOMContentLoaded", injectWhatsAppDesktopCSS, { once: true });
            }
        })();
        """
    }

    @MainActor
    static func hookEngineUserScript() -> WKUserScript? {
        autoreleasepool {
            guard let hookURL = Bundle.main.url(forResource: "lander_hook", withExtension: "js", subdirectory: "Hook"),
                  let rawJS = try? String(contentsOf: hookURL, encoding: .utf8),
                  rawJS.utf8.count > 10_000 else {
                return nil
            }
            let guardedHook = """
            if ((function () {
                var h = (window.location && window.location.hostname || "").toLowerCase();
                var isWA = h === "web.whatsapp.com" || h === "whatsapp.com" || h.endsWith(".whatsapp.com");
                if (!isWA || window.__landerHookBootstrapped) return false;
                window.__landerHookBootstrapped = true;
                window.__landerHookEngineOnly = true;
                window.__landerHookStreamHidden = true;
                window.__landerHookUserVisible = false;
                window.__landerPlatformApp = "whatsapp-pc";
                return true;
            })()) {
                try {
            \(rawJS)
                } catch (err) {
                    console.error("[WhatsAppPC] Audio Hook bootstrap error:", err);
                }
            }
            """
            return WKUserScript(
                source: guardedHook,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true
            )
        }
    }

    @MainActor
    static func stealthHookUIUserScript() -> WKUserScript? {
        autoreleasepool {
            guard let hookURL = Bundle.main.url(forResource: "lander_hook", withExtension: "js", subdirectory: "Hook"),
                  let rawJS = try? String(contentsOf: hookURL, encoding: .utf8),
                  rawJS.utf8.count > 10_000 else {
                return nil
            }
            let guardedStealthUI = """
            if (!window.__landerStealthUIBootstrapped) {
                window.__landerStealthUIBootstrapped = true;
                window.__landerHookUIMode = "stealth-ui";
                window.__landerHookStreamHidden = false;
                window.__landerHookUserVisible = true;
                window.__landerPlatformApp = "whatsapp-pc";
                try {
            \(rawJS)
                } catch (err) {
                    console.error("[WhatsAppPC] Stealth Hook UI bootstrap error:", err);
                }
            }
            """
            return WKUserScript(
                source: guardedStealthUI,
                injectionTime: .atDocumentEnd,
                forMainFrameOnly: true
            )
        }
    }
}
