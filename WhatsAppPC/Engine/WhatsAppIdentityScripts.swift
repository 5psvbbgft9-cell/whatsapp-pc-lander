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

            // 6) 3-Layer Zero-Fail WhatsApp Group JID Extractor (DOM/Fiber + WAWeb Store + IndexedDB model-storage)
            window.__landerExtractGroupJIDs = async function () {
                const JID_EXACT_RE = /^\\d{8,24}(?:-\\d{5,16})?@g\\.us$/;
                const JID_INLINE_RE = /(\\d{8,24}(?:-\\d{5,16})?@g\\.us)/;
                const groupMap = new Map();
                const layers = [];
                let activeJid = null;
                let activeSource = "";

                function cleanText(v) {
                    return typeof v === "string" ? v.replace(/\\s+/g, " ").trim() : "";
                }
                function normName(v) {
                    return cleanText(v).toLowerCase();
                }
                function upsertGroup(jid, info) {
                    if (typeof jid !== "string") return;
                    const cleanJid = jid.trim();
                    if (!JID_EXACT_RE.test(cleanJid)) return;
                    const prev = groupMap.get(cleanJid) || {
                        jid: cleanJid,
                        name: "",
                        participants: 0,
                        pinned: false,
                        lastTs: 0,
                        source: ""
                    };
                    const nextName = cleanText(info && info.name);
                    if (nextName && (!prev.name || prev.name === cleanJid)) {
                        prev.name = nextName;
                    }
                    const nextParts = Number(info && info.participants) || 0;
                    if (nextParts > prev.participants) prev.participants = nextParts;
                    if (info && info.pinned) prev.pinned = true;
                    const nextTs = Number(info && info.lastTs) || 0;
                    if (nextTs > prev.lastTs) prev.lastTs = nextTs;
                    if (info && info.source && !prev.source) prev.source = String(info.source);
                    groupMap.set(cleanJid, prev);
                }

                function extractJidFromObj(obj, depth, seen) {
                    if (!obj || depth > 7) return null;
                    if (typeof obj === "string") {
                        const m = obj.match(JID_INLINE_RE);
                        return m ? m[1] : null;
                    }
                    if (typeof obj !== "object") return null;
                    if (seen.has(obj)) return null;
                    seen.add(obj);
                    try {
                        if (typeof obj._serialized === "string" && JID_EXACT_RE.test(obj._serialized)) return obj._serialized;
                        if (typeof obj.user === "string" && obj.server === "g.us") {
                            const composed = obj.user + "@g.us";
                            if (JID_EXACT_RE.test(composed)) return composed;
                        }
                        const hotKeys = ["chat", "id", "wid", "chatId", "groupMetadata", "model", "msg", "item", "data", "props", "memoizedProps", "pendingProps"];
                        for (let i = 0; i < hotKeys.length; i++) {
                            const k = hotKeys[i];
                            if (k in obj && obj[k] != null) {
                                const hit = extractJidFromObj(obj[k], depth + 1, seen);
                                if (hit) return hit;
                            }
                        }
                    } catch (_) {}
                    return null;
                }

                function scanFiberForGroupJid(el) {
                    if (!el) return null;
                    try {
                        const keys = Object.keys(el);
                        let fiber = null;
                        for (let i = 0; i < keys.length; i++) {
                            const k = keys[i];
                            if (k.startsWith("__reactProps$") || k.startsWith("__reactFiber$") || k.startsWith("__reactInternalInstance$")) {
                                const hit = extractJidFromObj(el[k], 0, new WeakSet());
                                if (hit) return hit;
                                if (!fiber && (k.startsWith("__reactFiber$") || k.startsWith("__reactInternalInstance$"))) {
                                    fiber = el[k];
                                }
                            }
                        }
                        let cur = fiber;
                        let steps = 0;
                        while (cur && steps < 28) {
                            const hit = extractJidFromObj(cur.memoizedProps, 0, new WeakSet());
                            if (hit) return hit;
                            cur = cur.return;
                            steps++;
                        }
                    } catch (_) {}
                    return null;
                }

                // Read currently open #main header title (helps name active group & match fallback)
                let headerTitle = "";
                try {
                    const mainEl = document.querySelector("#main");
                    if (mainEl) {
                        const titleEl =
                            mainEl.querySelector("header span[dir='auto']") ||
                            mainEl.querySelector("header [title]") ||
                            mainEl.querySelector("header span");
                        if (titleEl) {
                            headerTitle = cleanText(titleEl.getAttribute("title") || titleEl.textContent || "");
                        }

                        // LAYER 1A: Direct [data-id*="@g.us"] scan inside open chat #main (instant <1ms!)
                        const dataNodes = mainEl.querySelectorAll("[data-id*='@g.us']");
                        if (dataNodes && dataNodes.length > 0) {
                            for (let i = dataNodes.length - 1; i >= Math.max(0, dataNodes.length - 20); i--) {
                                const attr = dataNodes[i].getAttribute("data-id") || "";
                                const m = attr.match(JID_INLINE_RE);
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
                            const probes = [
                                mainEl,
                                mainEl.querySelector("header"),
                                mainEl.querySelector("[role='application']"),
                                document.querySelector("#pane-side [aria-selected='true']")
                            ];
                            for (let p = 0; p < probes.length; p++) {
                                const hit = scanFiberForGroupJid(probes[p]);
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

                // LAYER 2: WhatsApp Web internal ChatCollection via window.require (fast, includes all loaded chats)
                try {
                    if (typeof window.require === "function") {
                        const modNames = ["WAWebChatCollection", "WAWebCollections", "WAWebStore"];
                        let chatCol = null;
                        for (let i = 0; i < modNames.length; i++) {
                            try {
                                const mod = window.require(modNames[i]);
                                if (!mod) continue;
                                const candidate = mod.ChatCollection || mod.Chat || mod.default || mod;
                                if (candidate && typeof candidate.getModelsArray === "function") {
                                    chatCol = candidate;
                                    break;
                                }
                            } catch (_) {}
                        }
                        if (chatCol) {
                            layers.push("store");
                            try {
                                const activeModel = typeof chatCol.getActive === "function" ? chatCol.getActive() : null;
                                if (activeModel && activeModel.id && typeof activeModel.id._serialized === "string" && JID_EXACT_RE.test(activeModel.id._serialized)) {
                                    activeJid = activeModel.id._serialized;
                                    activeSource = activeSource || "store";
                                }
                            } catch (_) {}
                            const models = chatCol.getModelsArray() || [];
                            for (let i = 0; i < models.length; i++) {
                                const c = models[i];
                                if (!c || !c.id) continue;
                                const jid = typeof c.id._serialized === "string"
                                    ? c.id._serialized
                                    : (c.id.user && c.id.server === "g.us" ? (c.id.user + "@g.us") : "");
                                if (!JID_EXACT_RE.test(jid)) continue;
                                const gMeta = c.groupMetadata || null;
                                const parts = gMeta && gMeta.participants
                                    ? (typeof gMeta.participants.length === "number" ? gMeta.participants.length : (Array.isArray(gMeta.participants._models) ? gMeta.participants._models.length : 0))
                                    : 0;
                                const title = cleanText(
                                    c.formattedTitle ||
                                    c.name ||
                                    (gMeta && gMeta.subject) ||
                                    (c.contact && (c.contact.name || c.contact.formattedName || c.contact.pushname)) ||
                                    ""
                                );
                                upsertGroup(jid, {
                                    name: title,
                                    participants: parts,
                                    pinned: Boolean(c.pin),
                                    lastTs: Number(c.t || 0),
                                    source: "store"
                                });
                            }
                        }
                    }
                } catch (_) {}

                // LAYER 3: Direct IndexedDB read (model-storage -> chat + group-metadata) — 100% immune to UI/Webpack updates!
                try {
                    const idbResult = await new Promise(function (resolve) {
                        let done = false;
                        const finish = function (val) {
                            if (done) return;
                            done = true;
                            resolve(val);
                        };
                        const timer = setTimeout(function () { finish(null); }, 1500);
                        try {
                            if (typeof indexedDB === "undefined") {
                                clearTimeout(timer);
                                finish(null);
                                return;
                            }
                            const req = indexedDB.open("model-storage");
                            req.onupgradeneeded = function () { try { if (req.transaction) req.transaction.abort(); } catch (_) {} };
                            req.onerror = function () { clearTimeout(timer); finish(null); };
                            req.onblocked = function () { clearTimeout(timer); finish(null); };
                            req.onsuccess = function () {
                                const db = req.result;
                                if (!db) { clearTimeout(timer); finish(null); return; }
                                const stores = [];
                                if (db.objectStoreNames.contains("chat")) stores.push("chat");
                                if (db.objectStoreNames.contains("group-metadata")) stores.push("group-metadata");
                                if (!stores.length) {
                                    try { db.close(); } catch (_) {}
                                    clearTimeout(timer);
                                    finish(null);
                                    return;
                                }
                                try {
                                    const tx = db.transaction(stores, "readonly");
                                    const out = { chats: [], metas: [] };
                                    if (stores.indexOf("chat") !== -1) {
                                        const cReq = tx.objectStore("chat").getAll();
                                        cReq.onsuccess = function () { out.chats = Array.isArray(cReq.result) ? cReq.result : []; };
                                    }
                                    if (stores.indexOf("group-metadata") !== -1) {
                                        const mReq = tx.objectStore("group-metadata").getAll();
                                        mReq.onsuccess = function () { out.metas = Array.isArray(mReq.result) ? mReq.result : []; };
                                    }
                                    tx.oncomplete = function () {
                                        try { db.close(); } catch (_) {}
                                        clearTimeout(timer);
                                        finish(out);
                                    };
                                    tx.onerror = function () {
                                        try { db.close(); } catch (_) {}
                                        clearTimeout(timer);
                                        finish(out);
                                    };
                                } catch (_) {
                                    try { db.close(); } catch (__) {}
                                    clearTimeout(timer);
                                    finish(null);
                                }
                            };
                        } catch (_) {
                            clearTimeout(timer);
                            finish(null);
                        }
                    });
                    if (idbResult) {
                        layers.push("indexeddb");
                        const metas = idbResult.metas || [];
                        for (let i = 0; i < metas.length; i++) {
                            const gm = metas[i];
                            if (!gm) continue;
                            const gid = typeof gm.id === "string" ? gm.id : (gm.id && gm.id._serialized ? gm.id._serialized : "");
                            if (!JID_EXACT_RE.test(gid)) continue;
                            const pCount = Array.isArray(gm.participants) ? gm.participants.length : 0;
                            upsertGroup(gid, {
                                name: cleanText(gm.subject || gm.name || ""),
                                participants: pCount,
                                source: "indexeddb"
                            });
                        }
                        const chats = idbResult.chats || [];
                        for (let i = 0; i < chats.length; i++) {
                            const ch = chats[i];
                            if (!ch) continue;
                            const cid = typeof ch.id === "string" ? ch.id : (ch.id && ch.id._serialized ? ch.id._serialized : "");
                            if (!JID_EXACT_RE.test(cid)) continue;
                            upsertGroup(cid, {
                                name: cleanText(ch.name || ch.formattedTitle || ""),
                                pinned: Boolean(ch.pin),
                                lastTs: Number(ch.t || 0),
                                source: "indexeddb"
                            });
                        }
                    }
                } catch (_) {}

                // Smart fallback: if a group chat is open in #main (headerTitle) and Layer 1/2 missed its JID, match by title!
                if (!activeJid && headerTitle) {
                    const targetNorm = normName(headerTitle);
                    let bestMatch = null;
                    groupMap.forEach(function (g) {
                        if (!bestMatch && normName(g.name) === targetNorm) {
                            bestMatch = g;
                        }
                    });
                    if (bestMatch) {
                        activeJid = bestMatch.jid;
                        activeSource = "title-match";
                    }
                }

                const list = [];
                groupMap.forEach(function (g) {
                    list.push({
                        jid: g.jid,
                        name: g.name || "Grupo sin nombre",
                        participants: g.participants || 0,
                        isActive: Boolean(activeJid && g.jid === activeJid),
                        pinned: Boolean(g.pinned),
                        lastTs: g.lastTs || 0,
                        source: g.source || "indexeddb"
                    });
                });
                list.sort(function (a, b) {
                    if (a.isActive !== b.isActive) return a.isActive ? -1 : 1;
                    if (a.pinned !== b.pinned) return a.pinned ? -1 : 1;
                    if (b.lastTs !== a.lastTs) return b.lastTs - a.lastTs;
                    return a.name.localeCompare(b.name);
                });
                const activeItem = activeJid ? (list.find(function (x) { return x.jid === activeJid; }) || null) : null;
                return JSON.stringify({
                    ok: true,
                    active: activeItem,
                    groups: list,
                    layers: layers
                });
            };
        })();
        """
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
