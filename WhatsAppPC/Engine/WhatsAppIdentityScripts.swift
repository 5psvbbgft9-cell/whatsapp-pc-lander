import Foundation
import WebKit

enum WhatsAppIdentityScripts {
    /// Clean Windows 11 Desktop Chrome 138 UA so web.whatsapp.com serves the 100% genuine Desktop Web app
    /// (QR link + Link with phone number + 2-column Desktop chats + voice notes/calls).
    static let safariMacUserAgent: String =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Safari/605.1.15"

    static let chromeWinUserAgent: String =
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/138.0.7204.243 Safari/537.36"

    static func userAgent(for profile: WhatsAppBrowserProfile) -> String {
        switch profile {
        case .safariMac: return safariMacUserAgent
        case .chromeWin: return chromeWinUserAgent
        }
    }

    static let nativeBridgeHandlerName: String = "whatsappNative"
    static let nativeAudioPullHandlerName: String = "landerAudioPull"
    static let opusTxHandlerName: String = "landerOpusTx"

    static func identityBootstrapScript(
        browserProfile: WhatsAppBrowserProfile,
        voiceX10ConfigJSON: String,
        audioRouteConfigJSON: String
    ) -> String {
        let isSafariMac = (browserProfile == .safariMac)
        return
        """
        (function () {
            "use strict";
            if (window.__landerWhatsAppPCBootstrapped) return;
            window.__landerWhatsAppPCBootstrapped = true;
            window.__landerPlatformApp = "whatsapp-pc";

            function postNative(payload) {
                try {
                    if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.whatsappNative) {
                        window.webkit.messageHandlers.whatsappNative.postMessage(payload);
                    }
                } catch (_) {}
            }

            // 1) Authentic Desktop Identity (macOS Safari 18.3 WebKit by default — zero Chrome-API mismatch!)
            const IS_SAFARI_MAC = \(isSafariMac ? "true" : "false");
            try {
                const defineConst = (obj, prop, val) => {
                    try {
                        Object.defineProperty(obj, prop, {
                            get: () => val,
                            configurable: true
                        });
                    } catch (_) {}
                };
                if (IS_SAFARI_MAC) {
                    defineConst(navigator, "platform", "MacIntel");
                    defineConst(navigator, "vendor", "Apple Computer, Inc.");
                    defineConst(navigator, "maxTouchPoints", 0);
                } else {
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
                }
            } catch (_) {}

            // 1.5) Lightweight JS error diagnostic reporter (max 12 events -> Control Center)
            try {
                let diagSent = 0;
                const reportDiag = function (tag, msg) {
                    if (diagSent >= 12) return;
                    diagSent++;
                    postNative({ type: "diagLog", msg: "[" + tag + "] " + String(msg || "").slice(0, 180) });
                };
                window.addEventListener("error", function (ev) {
                    reportDiag("ERR", (ev && ev.message) || "script error");
                });
                window.addEventListener("unhandledrejection", function (ev) {
                    const r = ev && ev.reason;
                    reportDiag("REJ", (r && (r.message || String(r))) || "promise rejected");
                });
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

            // 4) Discord-grade Bluetooth A2DP Split + Native iPhone Built-In Mic Bridge
            // Keeps Bluetooth headphones in 48 kHz Stereo A2DP (`audioSession.type="playback"`)
            // while Swift AVAudioEngine captures iPhone's builtInMic and feeds Lander Hook / WhatsApp Web!
            window.__landerAudioRouteConfig = \(audioRouteConfigJSON);

            const AudioCtxCtor = window.AudioContext || window.webkitAudioContext;
            let nativeMicCtx = null;
            let nativeMicDest = null;
            let nativeMicVolGain = null;
            let nativeMicDirectTap = null;
            let nativeMicBusHolder = null;
            let nativeMicRunning = false;
            let nativeMicPacketCount = 0;
            let nativeMicScheduledCount = 0;
            let nativeMicNextPlayTime = 0;
            let nativeMicFallbackUntil = 0;
            let nativeMicPool = [];

            function enforceA2DPPlaybackSession(enable) {
                try {
                    if (navigator.audioSession && typeof navigator.audioSession.type === "string") {
                        const target = enable ? "playback" : "play-and-record";
                        if (navigator.audioSession.type !== target) {
                            navigator.audioSession.type = target;
                        }
                    }
                } catch (_) {}
            }

            function resetNativeMicRingState() {
                nativeMicNextPlayTime = 0;
                nativeMicPool = [];
            }

            function getOrCreateSharedAudioContext() {
                if (!AudioCtxCtor) return null;
                if (window.__landerSharedAudioCtx && window.__landerSharedAudioCtx.state !== "closed") {
                    nativeMicCtx = window.__landerSharedAudioCtx;
                    return nativeMicCtx;
                }
                if (nativeMicCtx && nativeMicCtx.state !== "closed") {
                    window.__landerSharedAudioCtx = nativeMicCtx;
                    window.__landerPreUnlockedCtx = nativeMicCtx;
                    return nativeMicCtx;
                }
                try {
                    nativeMicCtx = new AudioCtxCtor({ latencyHint: "interactive", sampleRate: 48000 });
                } catch (_) {
                    try { nativeMicCtx = new AudioCtxCtor(); } catch (__) { return null; }
                }
                nativeMicCtx.__landerNativeMicCtx = true;
                window.__landerSharedAudioCtx = nativeMicCtx;
                window.__landerPreUnlockedCtx = nativeMicCtx;
                return nativeMicCtx;
            }

            function preUnlockAudioContextOnGesture() {
                try {
                    const ctx = getOrCreateSharedAudioContext();
                    if (ctx && ctx.state !== "running" && ctx.state !== "closed") {
                        ctx.resume().catch(function () {});
                    }
                } catch (_) {}
            }
            window.addEventListener("pointerdown", preUnlockAudioContextOnGesture, { passive: true, capture: true });
            window.addEventListener("touchstart", preUnlockAudioContextOnGesture, { passive: true, capture: true });
            window.addEventListener("click", preUnlockAudioContextOnGesture, { passive: true, capture: true });

            function acquireNativeMicBuffer(ctx, count, inSr, now) {
                for (let i = 0; i < nativeMicPool.length; i++) {
                    const slot = nativeMicPool[i];
                    if (slot.ctx === ctx && slot.count === count && slot.sr === inSr && slot.busyUntil <= now) {
                        return slot;
                    }
                }
                if (nativeMicPool.length > 24) {
                    nativeMicPool.shift();
                }
                const buf = ctx.createBuffer(1, count, inSr);
                const slot = { ctx: ctx, count: count, sr: inSr, buf: buf, busyUntil: 0 };
                nativeMicPool.push(slot);
                return slot;
            }

            window.__landerCreateNativeMicNode = function (ctx) {
                if (!ctx || ctx.state === "closed") return null;
                if (nativeMicBusHolder && nativeMicBusHolder.ctx === ctx && nativeMicBusHolder.bus) {
                    return nativeMicBusHolder.bus;
                }
                try {
                    const bus = ctx.createGain();
                    bus.channelCount = 2;
                    bus.channelCountMode = "explicit";
                    bus.channelInterpretation = "speakers";
                    bus.gain.value = 1.0;
                    nativeMicBusHolder = { ctx: ctx, bus: bus };
                    nativeMicNextPlayTime = 0;
                    return bus;
                } catch (_) {
                    return null;
                }
            };

            window.__landerPushNativeMicPCM = function (b64, srcSampleRate) {
                if (!nativeMicRunning || !b64) return;
                nativeMicPacketCount++;
                const activeCtx = (nativeMicBusHolder && nativeMicBusHolder.ctx && nativeMicBusHolder.ctx.state !== "closed")
                    ? nativeMicBusHolder.ctx
                    : nativeMicCtx;
                if (!activeCtx || activeCtx.state === "closed") return;
                if (activeCtx.state !== "running") {
                    try { activeCtx.resume().catch(function () {}); } catch (_) {}
                }
                if (!nativeMicBusHolder || nativeMicBusHolder.ctx !== activeCtx) {
                    window.__landerCreateNativeMicNode(activeCtx);
                }
                if (!nativeMicBusHolder || !nativeMicBusHolder.bus) return;
                try {
                    const bin = atob(b64);
                    const len = bin.length;
                    const count = len >> 1;
                    if (count <= 0) return;
                    const inSr = (typeof srcSampleRate === "number" && srcSampleRate >= 8000 && srcSampleRate <= 96000)
                        ? srcSampleRate
                        : (activeCtx.sampleRate || 48000);
                    const now = activeCtx.currentTime || 0;
                    const poolSlot = acquireNativeMicBuffer(activeCtx, count, inSr, now);
                    const buf = poolSlot.buf;
                    const ch0 = buf.getChannelData(0);
                    for (let i = 0; i < count; i++) {
                        const lo = bin.charCodeAt(i * 2);
                        const hi = bin.charCodeAt(i * 2 + 1);
                        let s = (hi << 8) | lo;
                        if (s >= 32768) s -= 65536;
                        ch0[i] = s / 32768.0;
                    }
                    const src = activeCtx.createBufferSource();
                    src.buffer = buf;
                    src.connect(nativeMicBusHolder.bus);
                    if (!Number.isFinite(nativeMicNextPlayTime) || nativeMicNextPlayTime < now + 0.010) {
                        nativeMicNextPlayTime = now + 0.032;
                    } else if (nativeMicNextPlayTime > now + 0.260) {
                        nativeMicNextPlayTime = now + 0.055;
                    }
                    const startAt = nativeMicNextPlayTime;
                    nativeMicNextPlayTime = startAt + buf.duration;
                    poolSlot.busyUntil = startAt + buf.duration + 0.04;
                    src.onended = function () {
                        src.onended = null;
                        try {
                            src.disconnect();
                            src.buffer = null;
                        } catch (_) {}
                    };
                    src.start(startAt);
                    nativeMicScheduledCount++;
                } catch (_) {}
            };

            function stopNativeMicBridge() {
                nativeMicRunning = false;
                resetNativeMicRingState();
                enforceA2DPPlaybackSession(false);
                postNative({ type: "stopNativeMic" });
            }

            window.__landerOnNativeMicFailed = function () {
                nativeMicFallbackUntil = Date.now() + 6000;
                stopNativeMicBridge();
            };

            window.__landerUpdateAudioRoute = function (nextCfg) {
                if (!nextCfg || typeof nextCfg !== "object") return;
                const prev = window.__landerAudioRouteConfig || {};
                const merged = Object.assign({}, prev, nextCfg);
                window.__landerAudioRouteConfig = merged;
                const wantsSplit = merged.bluetoothConnected === true
                    && merged.inputRoute !== "bluetoothHFP"
                    && merged.outputRoute !== "speaker"
                    && merged.outputRoute !== "receiver";
                if (!wantsSplit && nativeMicRunning) {
                    stopNativeMicBridge();
                } else if (wantsSplit) {
                    enforceA2DPPlaybackSession(true);
                }
            };

            function acquireNativeBuiltInMicStream() {
                const ctx = getOrCreateSharedAudioContext();
                if (!ctx) return null;
                try {
                    enforceA2DPPlaybackSession(true);
                    const existingTrack = nativeMicDest && nativeMicDest.stream && nativeMicDest.stream.getAudioTracks
                        ? nativeMicDest.stream.getAudioTracks()[0]
                        : null;
                    const needRebuild = !nativeMicCtx || nativeMicCtx.state === "closed"
                        || !nativeMicDest || !nativeMicVolGain
                        || !existingTrack || existingTrack.readyState === "ended";
                    if (needRebuild) {
                        nativeMicCtx = ctx;
                        if (nativeMicDirectTap) {
                            try { nativeMicDirectTap.disconnect(); } catch (_) {}
                            nativeMicDirectTap = null;
                        }
                        if (nativeMicVolGain) {
                            try { nativeMicVolGain.disconnect(); } catch (_) {}
                            nativeMicVolGain = null;
                        }
                        nativeMicDest = nativeMicCtx.createMediaStreamDestination();
                        nativeMicDest.channelCount = 2;
                        nativeMicDest.channelCountMode = "explicit";
                        nativeMicDest.channelInterpretation = "speakers";
                        nativeMicVolGain = nativeMicCtx.createGain();
                        nativeMicVolGain.channelCount = 2;
                        nativeMicVolGain.channelCountMode = "explicit";
                        nativeMicVolGain.channelInterpretation = "speakers";
                        nativeMicVolGain.gain.value = 1.0;
                        nativeMicDirectTap = window.__landerCreateNativeMicNode(nativeMicCtx);
                        if (nativeMicDirectTap) {
                            nativeMicDirectTap.connect(nativeMicVolGain);
                        }
                        nativeMicVolGain.connect(nativeMicDest);
                    }
                    if (nativeMicCtx.state !== "running") {
                        nativeMicCtx.resume().catch(function () {});
                        setTimeout(function () {
                            try {
                                if (nativeMicCtx && nativeMicCtx.state !== "running" && nativeMicCtx.state !== "closed") {
                                    nativeMicCtx.resume().catch(function () {});
                                }
                            } catch (_) {}
                        }, 180);
                    }
                    nativeMicRunning = true;
                    nativeMicPacketCount = 0;
                    resetNativeMicRingState();
                    postNative({ type: "startNativeMic" });
                    const outStream = nativeMicDest.stream;
                    const track = outStream && outStream.getAudioTracks && outStream.getAudioTracks()[0];
                    if (!track) return null;
                    outStream.__landerIsNativeMicStream = true;
                    return outStream;
                } catch (_) {
                    return null;
                }
            }

            try {
                if (navigator.mediaDevices && typeof navigator.mediaDevices.getUserMedia === "function" && !navigator.mediaDevices.__landerWaMicBridged) {
                    navigator.mediaDevices.__landerWaMicBridged = true;
                    const origGUM = navigator.mediaDevices.getUserMedia.bind(navigator.mediaDevices);

                    async function acquireRawUncappedMedia(constraints) {
                        const wantsAudio = Boolean(constraints && constraints.audio);
                        const wantsVideo = Boolean(constraints && constraints.video);
                        const routeCfg = window.__landerAudioRouteConfig || {
                            inputRoute: "builtInMic",
                            outputRoute: "auto",
                            bluetoothConnected: false
                        };
                        const shouldUseNativeBTSplit = wantsAudio
                            && routeCfg.bluetoothConnected === true
                            && routeCfg.inputRoute !== "bluetoothHFP"
                            && routeCfg.outputRoute !== "speaker"
                            && routeCfg.outputRoute !== "receiver"
                            && Date.now() >= nativeMicFallbackUntil;

                        if (shouldUseNativeBTSplit) {
                            const nativeStream = acquireNativeBuiltInMicStream();
                            if (nativeStream) {
                                if (wantsVideo) {
                                    try {
                                        const vidOnly = await origGUM({ video: constraints.video, audio: false });
                                        const tracks = nativeStream.getAudioTracks().concat(vidOnly.getVideoTracks());
                                        const merged = new MediaStream(tracks);
                                        merged.__landerIsNativeMicStream = true;
                                        return merged;
                                    } catch (_) {
                                        return nativeStream;
                                    }
                                }
                                return nativeStream;
                            }
                        }

                        if (wantsAudio) {
                            const wasPlaybackLocked = Boolean(navigator.audioSession && navigator.audioSession.type === "playback");
                            if (nativeMicRunning) {
                                stopNativeMicBridge();
                            } else {
                                enforceA2DPPlaybackSession(false);
                            }
                            if (wasPlaybackLocked) {
                                await new Promise(function (r) { setTimeout(r, 80); });
                            }
                            postNative({ type: "audioCaptureStart" });
                        }
                        return origGUM(constraints);
                    }

                    window.__landerRawGetUserMedia = acquireRawUncappedMedia;
                    navigator.mediaDevices.getUserMedia = acquireRawUncappedMedia;
                    try {
                        if (typeof MediaDevices !== "undefined" && MediaDevices.prototype) {
                            MediaDevices.prototype.getUserMedia = acquireRawUncappedMedia;
                        }
                    } catch (_) {}

                    // 4.2) Web Calling capability shims (enumerateDevices audiooutput + permissions.query)
                    // Safari/WebKit omits audiooutput devices and sometimes returns 'prompt' for mic/cam,
                    // which can cause WhatsApp Web to hide or disable Web Calling buttons.
                    try {
                        if (typeof navigator.mediaDevices.enumerateDevices === "function" && !navigator.mediaDevices.__landerEnumWrapped) {
                            navigator.mediaDevices.__landerEnumWrapped = true;
                            const origEnum = navigator.mediaDevices.enumerateDevices.bind(navigator.mediaDevices);
                            navigator.mediaDevices.enumerateDevices = function () {
                                return origEnum().then(function (list) {
                                    const out = Array.isArray(list) ? list.slice() : [];
                                    const hasIn = out.some(function (d) { return d && d.kind === "audioinput"; });
                                    const hasOut = out.some(function (d) { return d && d.kind === "audiooutput"; });
                                    if (!hasIn) {
                                        out.push({ deviceId: "default", groupId: "lander-default", kind: "audioinput", label: "Lander Microphone (iPhone)", toJSON: function () { return this; } });
                                    }
                                    if (!hasOut) {
                                        out.push({ deviceId: "default", groupId: "lander-default", kind: "audiooutput", label: "Default Audio Output", toJSON: function () { return this; } });
                                    }
                                    return out;
                                }).catch(function () {
                                    return [
                                        { deviceId: "default", groupId: "lander-default", kind: "audioinput", label: "Lander Microphone (iPhone)", toJSON: function () { return this; } },
                                        { deviceId: "default", groupId: "lander-default", kind: "audiooutput", label: "Default Audio Output", toJSON: function () { return this; } }
                                    ];
                                });
                            };
                        }
                    } catch (_) {}
                    try {
                        if (navigator.permissions && typeof navigator.permissions.query === "function" && !navigator.permissions.__landerPermWrapped) {
                            navigator.permissions.__landerPermWrapped = true;
                            const origPermQuery = navigator.permissions.query.bind(navigator.permissions);
                            navigator.permissions.query = function (desc) {
                                const name = desc && desc.name ? String(desc.name).toLowerCase() : "";
                                if (name === "microphone" || name === "camera") {
                                    return Promise.resolve({
                                        name: name,
                                        state: "granted",
                                        onchange: null,
                                        addEventListener: function () {},
                                        removeEventListener: function () {},
                                        dispatchEvent: function () { return true; }
                                    });
                                }
                                return origPermQuery(desc);
                            };
                        }
                    } catch (_) {}
                }
            } catch (_) {}

            // 4.5) Same-iPhone Pairing Background Keep-Alive + Visibility Spoof
            // Prevents iOS from freezing web.whatsapp.com's WebSocket when switching to WA Business / WhatsApp
            // to enter the 8-digit pairing code ("Iniciando sesión..." infinite spinner fix!)
            try {
                Object.defineProperty(document, "hidden", { get: function () { return false; }, configurable: true });
                Object.defineProperty(document, "visibilityState", { get: function () { return "visible"; }, configurable: true });
                Object.defineProperty(document, "webkitHidden", { get: function () { return false; }, configurable: true });
                Object.defineProperty(document, "webkitVisibilityState", { get: function () { return "visible"; }, configurable: true });
                const blockBgEvent = function (ev) {
                    try { ev.stopImmediatePropagation(); } catch (_) {}
                };
                document.addEventListener("visibilitychange", blockBgEvent, true);
                document.addEventListener("webkitvisibilitychange", blockBgEvent, true);
                window.addEventListener("pagehide", blockBgEvent, true);
                window.addEventListener("freeze", blockBgEvent, true);

                let kaAudio = null;
                let kaArmed = false;
                function buildSilentWavBlobUrl() {
                    const sr = 8000, n = 8000, dataSz = n * 2;
                    const buf = new ArrayBuffer(44 + dataSz);
                    const dv = new DataView(buf);
                    const ws = function (o, s) { for (let i = 0; i < s.length; i++) dv.setUint8(o + i, s.charCodeAt(i)); };
                    ws(0, "RIFF"); dv.setUint32(4, 36 + dataSz, true); ws(8, "WAVE");
                    ws(12, "fmt "); dv.setUint32(16, 16, true); dv.setUint16(20, 1, true);
                    dv.setUint16(22, 1, true); dv.setUint32(24, sr, true); dv.setUint32(28, sr * 2, true);
                    dv.setUint16(32, 2, true); dv.setUint16(34, 16, true);
                    ws(36, "data"); dv.setUint32(40, dataSz, true);
                    for (let i = 0; i < n; i++) dv.setInt16(44 + i * 2, Math.round(16 * Math.sin(2 * Math.PI * 20 * i / sr)), true);
                    return URL.createObjectURL(new Blob([buf], { type: "audio/wav" }));
                }
                function armWebKitKeepAlive() {
                    if (kaArmed) {
                        if (kaAudio && kaAudio.paused) kaAudio.play().catch(function () {});
                        return;
                    }
                    kaArmed = true;
                    postNative({ type: "armKeepAlive" });
                    try {
                        kaAudio = document.createElement("audio");
                        kaAudio.loop = true;
                        kaAudio.playsInline = true;
                        kaAudio.setAttribute("playsinline", "");
                        kaAudio.setAttribute("webkit-playsinline", "");
                        kaAudio.volume = 0.005;
                        kaAudio.src = buildSilentWavBlobUrl();
                        kaAudio.style.display = "none";
                        (document.body || document.documentElement).appendChild(kaAudio);
                        kaAudio.play().catch(function () { kaArmed = false; });
                    } catch (_) {}
                }
                window.__landerArmKeepAlive = armWebKitKeepAlive;
                window.addEventListener("pointerdown", armWebKitKeepAlive, { passive: true, capture: true });
                window.addEventListener("touchstart", armWebKitKeepAlive, { passive: true, capture: true });
                window.addEventListener("click", armWebKitKeepAlive, { passive: true, capture: true });
            } catch (_) {}

            // 5) Discord-PC-grade Anti-Zoom Viewport Lock + Clean Desktop PC Layout Polish
            const LOCKED_VIEWPORT = "width=device-width, initial-scale=1.0, maximum-scale=1.0, minimum-scale=1.0, user-scalable=no, viewport-fit=cover";
            function enforceViewportLock() {
                try {
                    const head = document.head || document.documentElement;
                    if (!head) return;
                    let meta = document.querySelector('meta[name="viewport"]');
                    if (!meta) {
                        meta = document.createElement("meta");
                        meta.name = "viewport";
                        head.appendChild(meta);
                    }
                    if (meta.getAttribute("content") !== LOCKED_VIEWPORT) {
                        meta.setAttribute("content", LOCKED_VIEWPORT);
                    }
                } catch (_) {}
            }
            function resetPageDrift() {
                try {
                    if (window.scrollX !== 0 || window.scrollY !== 0) window.scrollTo(0, 0);
                    if (document.documentElement) {
                        document.documentElement.scrollTop = 0;
                        document.documentElement.scrollLeft = 0;
                    }
                    if (document.body) {
                        document.body.scrollTop = 0;
                        document.body.scrollLeft = 0;
                    }
                } catch (_) {}
            }
            try {
                const blockGesture = function (e) { try { e.preventDefault(); } catch (_) {} };
                document.addEventListener("gesturestart", blockGesture, { passive: false });
                document.addEventListener("gesturechange", blockGesture, { passive: false });
                document.addEventListener("gestureend", blockGesture, { passive: false });
                window.addEventListener("focusin", function () {
                    resetPageDrift();
                    setTimeout(resetPageDrift, 50);
                    setTimeout(resetPageDrift, 220);
                }, true);
                window.addEventListener("focusout", function () {
                    resetPageDrift();
                    setTimeout(resetPageDrift, 80);
                }, true);
                if (window.visualViewport) {
                    window.visualViewport.addEventListener("resize", resetPageDrift, { passive: true });
                    window.visualViewport.addEventListener("scroll", resetPageDrift, { passive: true });
                }
            } catch (_) {}

            // 5.5) Instant DNS/TLS Preconnect for WhatsApp CDN & media hosts
            function injectFastPreconnect() {
                try {
                    const head = document.head || document.documentElement;
                    if (!head || document.getElementById("lander-wa-pc-preconnect")) return;
                    const origins = [
                        "https://web.whatsapp.com",
                        "https://static.whatsapp.net",
                        "https://mmg.whatsapp.net",
                        "https://media.whatsapp.net"
                    ];
                    for (let i = 0; i < origins.length; i++) {
                        const l = document.createElement("link");
                        if (i === 0) l.id = "lander-wa-pc-preconnect";
                        l.rel = "preconnect";
                        l.href = origins[i];
                        l.crossOrigin = "anonymous";
                        head.appendChild(l);
                    }
                } catch (_) {}
            }
            injectFastPreconnect();

            function injectWhatsAppDesktopCSS() {
                enforceViewportLock();
                try {
                    if (document.getElementById("lander-wa-pc-css")) return;
                    const st = document.createElement("style");
                    st.id = "lander-wa-pc-css";
                    st.textContent = [
                        "html, body { position: fixed !important; inset: 0 !important; width: 100% !important; height: 100% !important; min-width: 0 !important; min-height: 0 !important; margin: 0 !important; padding: 0 !important; overflow: hidden !important; overscroll-behavior: none !important; touch-action: manipulation !important; background-color: #0b141a !important; -webkit-text-size-adjust: 100% !important; }",
                        "#app { width: 100% !important; height: 100% !important; min-width: 0 !important; min-height: 0 !important; margin: 0 !important; padding: 0 !important; overflow: hidden !important; background-color: #0b141a !important; }",
                        "#app > div, .app-wrapper-web, .two, .three { max-width: none !important; width: 100% !important; height: 100% !important; top: 0 !important; margin: 0 !important; border-radius: 0 !important; box-shadow: none !important; }",
                        "#pane-side, #main [role='application'] { -webkit-overflow-scrolling: touch !important; }",
                        "#pane-side [role='listitem'], #main [role='row'] { contain: layout style !important; }",
                        "::-webkit-scrollbar { width: 6px !important; height: 6px !important; }",
                        "::-webkit-scrollbar-thumb { background: rgba(134, 150, 160, 0.32) !important; border-radius: 3px !important; }",
                        "::-webkit-scrollbar-track { background: transparent !important; }",
                        "input, textarea, select, [contenteditable='true'] { font-size: max(16px, 1em) !important; }"
                    ].join("\\n");
                    (document.head || document.documentElement).appendChild(st);
                } catch (_) {}
            }
            injectWhatsAppDesktopCSS();
            let vpQueued = false;
            function scheduleViewportLock() {
                if (vpQueued) return;
                vpQueued = true;
                setTimeout(function () {
                    vpQueued = false;
                    enforceViewportLock();
                }, 120);
            }
            if (document.readyState === "loading") {
                document.addEventListener("DOMContentLoaded", function () {
                    injectFastPreconnect();
                    injectWhatsAppDesktopCSS();
                    try {
                        if (document.head && typeof MutationObserver !== "undefined") {
                            // Only watch direct childList mutations on <head> (never subtree+attributes!) to avoid scroll lag
                            new MutationObserver(scheduleViewportLock).observe(document.head, { childList: true });
                        }
                    } catch (_) {}
                }, { once: true });
            }

        })();
        """
    }

    /// Self-contained 3-Layer WhatsApp Group JID Extractor (v1.1.1).
    /// Runs synchronously via evaluateJavaScript (Layers 1A DOM + 1B React Fiber + 2 WAWeb Store) for <2ms instant return,
    /// and pushes Layer 3 (IndexedDB model-storage -> chat + group-metadata) via window.webkit.messageHandlers.(nativeBridgeHandlerName).
    static func groupJIDExtractorJS(reqId: String) -> String {
        let safeReqId = reqId.replacingOccurrences(of: "\\", with: "").replacingOccurrences(of: "\"", with: "")
        return #"""
        (function () {
            try {
                var REQ_ID = "\#(safeReqId)";
                var BRIDGE_NAME = "\#(nativeBridgeHandlerName)";
                var JID_EXACT_RE = /^\d{8,24}(?:-\d{5,16})?@g\.us$/;
                var JID_INLINE_RE = /(\d{8,24}(?:-\d{5,16})?@g\.us)/;
                var groupMap = new Map();
                var layers = [];
                var activeJid = null;
                var activeSource = "";

                function cleanText(v) {
                    return typeof v === "string" ? v.replace(/\s+/g, " ").trim() : "";
                }
                function normName(v) {
                    return cleanText(v).toLowerCase();
                }
                function upsertGroup(jid, info) {
                    if (typeof jid !== "string") return;
                    var cleanJid = jid.trim();
                    if (!JID_EXACT_RE.test(cleanJid)) return;
                    var prev = groupMap.get(cleanJid) || {
                        jid: cleanJid,
                        name: "",
                        participants: 0,
                        pinned: false,
                        lastTs: 0,
                        source: ""
                    };
                    var nextName = cleanText(info && info.name);
                    if (nextName && (!prev.name || prev.name === cleanJid)) {
                        prev.name = nextName;
                    }
                    var nextParts = Number(info && info.participants) || 0;
                    if (nextParts > prev.participants) prev.participants = nextParts;
                    if (info && info.pinned) prev.pinned = true;
                    var nextTs = Number(info && info.lastTs) || 0;
                    if (nextTs > prev.lastTs) prev.lastTs = nextTs;
                    if (info && info.source && !prev.source) prev.source = String(info.source);
                    groupMap.set(cleanJid, prev);
                }

                function extractJidFromObj(obj, depth, seen) {
                    if (!obj || depth > 7) return null;
                    if (typeof obj === "string") {
                        var m = obj.match(JID_INLINE_RE);
                        return m ? m[1] : null;
                    }
                    if (typeof obj !== "object") return null;
                    if (seen.has(obj)) return null;
                    seen.add(obj);
                    try {
                        if (typeof obj._serialized === "string" && JID_EXACT_RE.test(obj._serialized)) return obj._serialized;
                        if (typeof obj.user === "string" && obj.server === "g.us") {
                            var composed = obj.user + "@g.us";
                            if (JID_EXACT_RE.test(composed)) return composed;
                        }
                        var hotKeys = ["chat", "id", "wid", "chatId", "groupMetadata", "model", "msg", "item", "data", "props", "memoizedProps", "pendingProps", "contact"];
                        for (var i = 0; i < hotKeys.length; i++) {
                            var k = hotKeys[i];
                            if (k in obj && obj[k] != null) {
                                var hit = extractJidFromObj(obj[k], depth + 1, seen);
                                if (hit) return hit;
                            }
                        }
                    } catch (_) {}
                    return null;
                }

                function scanFiberForGroupJid(el, maxSteps) {
                    if (!el) return null;
                    var limit = maxSteps || 28;
                    try {
                        var keys = Object.keys(el);
                        var fiber = null;
                        for (var i = 0; i < keys.length; i++) {
                            var k = keys[i];
                            if (k.indexOf("__reactProps$") === 0 || k.indexOf("__reactFiber$") === 0 || k.indexOf("__reactInternalInstance$") === 0) {
                                var hit = extractJidFromObj(el[k], 0, new WeakSet());
                                if (hit) return hit;
                                if (!fiber && (k.indexOf("__reactFiber$") === 0 || k.indexOf("__reactInternalInstance$") === 0)) {
                                    fiber = el[k];
                                }
                            }
                        }
                        var cur = fiber;
                        var steps = 0;
                        while (cur && steps < limit) {
                            var hit2 = extractJidFromObj(cur.memoizedProps, 0, new WeakSet());
                            if (hit2) return hit2;
                            cur = cur.return;
                            steps++;
                        }
                    } catch (_) {}
                    return null;
                }

                // Read currently open #main header title
                var headerTitle = "";
                try {
                    var mainEl = document.querySelector("#main");
                    if (mainEl) {
                        var titleEl =
                            mainEl.querySelector("header span[dir='auto']") ||
                            mainEl.querySelector("header [title]") ||
                            mainEl.querySelector("header span");
                        if (titleEl) {
                            headerTitle = cleanText(titleEl.getAttribute("title") || titleEl.textContent || "");
                        }

                        // LAYER 1A: Direct [data-id*="@g.us"] scan inside open chat #main
                        var dataNodes = mainEl.querySelectorAll("[data-id*='@g.us']");
                        if (dataNodes && dataNodes.length > 0) {
                            for (var i = dataNodes.length - 1; i >= Math.max(0, dataNodes.length - 25); i--) {
                                var attr = dataNodes[i].getAttribute("data-id") || "";
                                var m = attr.match(JID_INLINE_RE);
                                if (m) {
                                    activeJid = m[1];
                                    activeSource = "dom";
                                    upsertGroup(activeJid, { name: headerTitle, source: "dom" });
                                    break;
                                }
                            }
                        }

                        // LAYER 1B: React Fiber inspection on #main & header (works even in empty groups!)
                        if (!activeJid) {
                            var probes = [
                                mainEl,
                                mainEl.querySelector("header"),
                                mainEl.querySelector("[role='application']"),
                                document.querySelector("#pane-side [aria-selected='true']")
                            ];
                            for (var p = 0; p < probes.length; p++) {
                                var hit = scanFiberForGroupJid(probes[p], 30);
                                if (hit) {
                                    activeJid = hit;
                                    activeSource = "fiber";
                                    upsertGroup(activeJid, { name: headerTitle, source: "fiber" });
                                    break;
                                }
                            }
                        }
                        if (activeJid) layers.push("active-" + activeSource);
                    }
                } catch (_) {}

                // LAYER 1C: Scan visible sidebar chat rows (#pane-side) for group JIDs via DOM & React Fiber
                try {
                    var pane = document.querySelector("#pane-side");
                    if (pane) {
                        var paneDataNodes = pane.querySelectorAll("[data-id*='@g.us']");
                        for (var d = 0; d < Math.min(paneDataNodes.length, 100); d++) {
                            var da = paneDataNodes[d].getAttribute("data-id") || "";
                            var dm = da.match(JID_INLINE_RE);
                            if (dm) upsertGroup(dm[1], { source: "pane-dom" });
                        }
                        var rows = pane.querySelectorAll("[role='listitem'], [role='row']");
                        var paneHits = 0;
                        for (var r = 0; r < Math.min(rows.length, 80); r++) {
                            var rowEl = rows[r];
                            var rJid = scanFiberForGroupJid(rowEl, 10);
                            if (rJid) {
                                var rTitleEl = rowEl.querySelector("span[title], [dir='auto']");
                                var rName = rTitleEl ? cleanText(rTitleEl.getAttribute("title") || rTitleEl.textContent || "") : "";
                                upsertGroup(rJid, { name: rName, source: "pane-fiber" });
                                paneHits++;
                            }
                        }
                        if (paneHits > 0) layers.push("pane-fiber");
                    }
                } catch (_) {}

                // LAYER 2: WhatsApp Web internal ChatCollection via window.require / window.Store
                try {
                    var chatCol = null;
                    if (typeof window.require === "function") {
                        var modNames = ["WAWebChatCollection", "WAWebCollections", "WAWebStore"];
                        for (var mi = 0; mi < modNames.length; mi++) {
                            try {
                                var mod = window.require(modNames[mi]);
                                if (!mod) continue;
                                var candidate = mod.ChatCollection || mod.Chat || mod.default || mod;
                                if (candidate && typeof candidate.getModelsArray === "function") {
                                    chatCol = candidate;
                                    break;
                                }
                            } catch (_) {}
                        }
                    }
                    if (!chatCol && window.Store && window.Store.Chat && typeof window.Store.Chat.getModelsArray === "function") {
                        chatCol = window.Store.Chat;
                    }
                    if (chatCol) {
                        var models = chatCol.getModelsArray() || [];
                        var storeHits = 0;
                        for (var ci = 0; ci < models.length; ci++) {
                            var ch = models[ci];
                            if (!ch) continue;
                            var idObj = ch.id || ch.__x_id;
                            var jid = typeof idObj === "string"
                                ? idObj
                                : (idObj && typeof idObj._serialized === "string"
                                    ? idObj._serialized
                                    : (idObj && idObj.user && idObj.server === "g.us" ? (idObj.user + "@g.us") : ""));
                            if (!JID_EXACT_RE.test(jid)) continue;
                            var gm = ch.groupMetadata || ch.__x_groupMetadata || null;
                            var partCount = 0;
                            if (gm && gm.participants) {
                                if (typeof gm.participants.length === "number") partCount = gm.participants.length;
                                else if (typeof gm.participants.getModelsArray === "function") partCount = gm.participants.getModelsArray().length;
                            }
                            var name = cleanText(ch.formattedTitle || ch.name || (gm && gm.subject) || (ch.contact && (ch.contact.name || ch.contact.pushname)) || "");
                            upsertGroup(jid, {
                                name: name,
                                participants: partCount,
                                pinned: Boolean(ch.pin || ch.__x_pin),
                                lastTs: Number(ch.t || ch.__x_t || 0),
                                source: "store"
                            });
                            storeHits++;
                            if (!activeJid && (ch.active || ch.__x_active)) {
                                activeJid = jid;
                                activeSource = "store";
                            }
                        }
                        if (storeHits > 0) layers.push("store");
                    }
                } catch (_) {}

                function matchActiveByHeaderTitle() {
                    if (!activeJid && headerTitle) {
                        var targetNorm = normName(headerTitle);
                        var best = null;
                        groupMap.forEach(function (g) {
                            if (!best && normName(g.name) === targetNorm) best = g;
                        });
                        if (best) {
                            activeJid = best.jid;
                            activeSource = "title-match";
                        }
                    }
                }

                function buildPayload(phase) {
                    matchActiveByHeaderTitle();
                    var list = [];
                    groupMap.forEach(function (g) {
                        list.push({
                            jid: g.jid,
                            name: g.name || "Grupo sin nombre",
                            participants: g.participants || 0,
                            isActive: Boolean(activeJid && g.jid === activeJid),
                            pinned: Boolean(g.pinned),
                            lastTs: g.lastTs || 0,
                            source: g.source || "dom"
                        });
                    });
                    list.sort(function (a, b) {
                        if (a.isActive !== b.isActive) return a.isActive ? -1 : 1;
                        if (a.pinned !== b.pinned) return a.pinned ? -1 : 1;
                        if (b.lastTs !== a.lastTs) return b.lastTs - a.lastTs;
                        return a.name.localeCompare(b.name);
                    });
                    var activeItem = activeJid ? (list.find(function (x) { return x.jid === activeJid; }) || null) : null;
                    return {
                        ok: true,
                        phase: phase,
                        active: activeItem,
                        groups: list,
                        layers: layers.slice()
                    };
                }

                function postFullResult() {
                    try {
                        var handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers[BRIDGE_NAME];
                        if (handler && typeof handler.postMessage === "function") {
                            handler.postMessage({
                                type: "groupJIDResult",
                                reqId: REQ_ID,
                                json: JSON.stringify(buildPayload("full"))
                            });
                        }
                    } catch (_) {}
                }

                // LAYER 3 (Async): Direct IndexedDB read (model-storage -> chat + group-metadata), pushed via native bridge!
                setTimeout(function () {
                    var finished = false;
                    function doneIDB() {
                        if (finished) return;
                        finished = true;
                        postFullResult();
                    }
                    var guardTimer = setTimeout(doneIDB, 2000);
                    try {
                        if (typeof indexedDB === "undefined") {
                            clearTimeout(guardTimer);
                            doneIDB();
                            return;
                        }
                        var req = indexedDB.open("model-storage");
                        req.onupgradeneeded = function () {
                            try { if (req.transaction) req.transaction.abort(); } catch (_) {}
                        };
                        req.onerror = function () { clearTimeout(guardTimer); doneIDB(); };
                        req.onblocked = function () { clearTimeout(guardTimer); doneIDB(); };
                        req.onsuccess = function () {
                            var db = req.result;
                            if (!db) { clearTimeout(guardTimer); doneIDB(); return; }
                            var stores = [];
                            if (db.objectStoreNames.contains("chat")) stores.push("chat");
                            if (db.objectStoreNames.contains("group-metadata")) stores.push("group-metadata");
                            if (!stores.length) {
                                try { db.close(); } catch (_) {}
                                clearTimeout(guardTimer);
                                doneIDB();
                                return;
                            }
                            try {
                                var tx = db.transaction(stores, "readonly");
                                var idbChats = [];
                                var idbMetas = [];
                                if (stores.indexOf("chat") !== -1) {
                                    var cReq = tx.objectStore("chat").getAll();
                                    cReq.onsuccess = function () { idbChats = Array.isArray(cReq.result) ? cReq.result : []; };
                                }
                                if (stores.indexOf("group-metadata") !== -1) {
                                    var mReq = tx.objectStore("group-metadata").getAll();
                                    mReq.onsuccess = function () { idbMetas = Array.isArray(mReq.result) ? mReq.result : []; };
                                }
                                tx.oncomplete = function () {
                                    try { db.close(); } catch (_) {}
                                    layers.push("indexeddb");
                                    for (var i = 0; i < idbMetas.length; i++) {
                                        var gm = idbMetas[i];
                                        if (!gm) continue;
                                        var gid = typeof gm.id === "string" ? gm.id : (gm.id && gm.id._serialized ? gm.id._serialized : "");
                                        if (!JID_EXACT_RE.test(gid)) continue;
                                        var pCount = Array.isArray(gm.participants) ? gm.participants.length : 0;
                                        upsertGroup(gid, {
                                            name: cleanText(gm.subject || gm.name || ""),
                                            participants: pCount,
                                            source: "indexeddb"
                                        });
                                    }
                                    for (var j = 0; j < idbChats.length; j++) {
                                        var ch = idbChats[j];
                                        if (!ch) continue;
                                        var cid = typeof ch.id === "string" ? ch.id : (ch.id && ch.id._serialized ? ch.id._serialized : "");
                                        if (!JID_EXACT_RE.test(cid)) continue;
                                        upsertGroup(cid, {
                                            name: cleanText(ch.name || ch.formattedTitle || ""),
                                            pinned: Boolean(ch.pin),
                                            lastTs: Number(ch.t || 0),
                                            source: "indexeddb"
                                        });
                                    }
                                    clearTimeout(guardTimer);
                                    doneIDB();
                                };
                                tx.onerror = function () {
                                    try { db.close(); } catch (_) {}
                                    clearTimeout(guardTimer);
                                    doneIDB();
                                };
                            } catch (_) {
                                try { db.close(); } catch (__) {}
                                clearTimeout(guardTimer);
                                doneIDB();
                            }
                        };
                    } catch (_) {
                        clearTimeout(guardTimer);
                        doneIDB();
                    }
                }, 0);

                // Return instant sync Phase 1 JSON immediately to Swift evaluateJavaScript!
                return JSON.stringify(buildPayload("fast"));
            } catch (err) {
                return JSON.stringify({
                    ok: false,
                    phase: "error",
                    active: null,
                    groups: [],
                    layers: [],
                    error: String((err && err.message) || err)
                });
            }
        })();
        """#
    }

    private static let hookCacheLock = NSLock()
    private static var cachedRawHookJS: String? = nil

    /// Reads 708 KB lander_hook.js on a utility background queue during app startup so cold boot never blocks the main thread.
    static func preloadHookSourceInBackground() {
        hookCacheLock.lock()
        let alreadyLoaded = (cachedRawHookJS != nil)
        hookCacheLock.unlock()
        guard !alreadyLoaded else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            guard let hookURL = Bundle.main.url(forResource: "lander_hook", withExtension: "js", subdirectory: "Hook"),
                  let rawJS = try? String(contentsOf: hookURL, encoding: .utf8),
                  rawJS.utf8.count > 10_000 else {
                return
            }
            hookCacheLock.lock()
            if cachedRawHookJS == nil {
                cachedRawHookJS = rawJS
            }
            hookCacheLock.unlock()
        }
    }

    static func cachedHookJavaScript() -> String? {
        hookCacheLock.lock()
        if let cached = cachedRawHookJS {
            hookCacheLock.unlock()
            return cached
        }
        hookCacheLock.unlock()
        guard let hookURL = Bundle.main.url(forResource: "lander_hook", withExtension: "js", subdirectory: "Hook"),
              let rawJS = try? String(contentsOf: hookURL, encoding: .utf8),
              rawJS.utf8.count > 10_000 else {
            return nil
        }
        hookCacheLock.lock()
        cachedRawHookJS = rawJS
        hookCacheLock.unlock()
        return rawJS
    }

    /// Deferred Audio Hook bootstrap JS injected AFTER WhatsApp Web paints so launch & chat opening stay blazing fast.
    static func deferredHookBootstrapJS() -> String? {
        autoreleasepool {
            guard let rawJS = cachedHookJavaScript() else { return nil }
            return """
            (function () {
                var h = (window.location && window.location.hostname || "").toLowerCase();
                var isWA = h === "web.whatsapp.com" || h === "whatsapp.com" || h.endsWith(".whatsapp.com");
                if (!isWA || window.__landerHookBootstrapped) return false;
                window.__landerHookBootstrapped = true;
                window.__landerHookEngineOnly = true;
                window.__landerHookStreamHidden = true;
                window.__landerHookUserVisible = false;
                window.__landerPlatformApp = "whatsapp-pc";
                try {
            \(rawJS)
                } catch (err) {
                    console.error("[WhatsAppPC] Audio Hook bootstrap error:", err);
                }
                return true;
            })();
            """
        }
    }

    @MainActor
    static func hookEngineUserScript() -> WKUserScript? {
        guard let js = deferredHookBootstrapJS() else { return nil }
        return WKUserScript(
            source: js,
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: true
        )
    }

    @MainActor
    static func stealthHookUIUserScript() -> WKUserScript? {
        autoreleasepool {
            guard let rawJS = cachedHookJavaScript() else { return nil }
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
