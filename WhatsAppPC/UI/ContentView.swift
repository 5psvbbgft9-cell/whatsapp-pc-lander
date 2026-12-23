import SwiftUI
import UIKit

private struct ShareFileItem: Identifiable {
    let id = UUID()
    let url: URL
}

struct ContentView: View {
    @StateObject private var controller = WhatsAppWebController()
    @ObservedObject private var preferences = WhatsAppPreferences.shared

    @State private var showControls: Bool = false
    @State private var showQuickResBar: Bool = false
    @State private var webViewRevision: Int = 0
    @State private var hasMountedHook: Bool = false
    @State private var pillOffset: CGSize = .zero
    @State private var pillDragStart: CGSize = .zero
    @State private var isDraggingPill: Bool = false

    @State private var stealthHookRectBox = StealthRectBox()

    private let bgDark = Color(red: 11/255, green: 20/255, blue: 26/255)
    private let cardBG = Color(red: 17/255, green: 27/255, blue: 33/255)
    private let surfaceBG = Color(red: 32/255, green: 44/255, blue: 51/255)
    private let emerald = Color(red: 0/255, green: 168/255, blue: 132/255)
    private let waGreen = Color(red: 37/255, green: 211/255, blue: 102/255)

    private var isHookOverlayVisible: Bool {
        preferences.hookEnabled && preferences.hookVisible
    }

    private var quickResPresets: [WhatsAppResolutionPreset] {
        [.auto, .hd720, .laptop, .fhd1080, .qhd1440, .uhd4k]
    }

    var body: some View {
        ZStack {
            bgDark.ignoresSafeArea()

            WhatsAppWebView(
                controller: controller,
                resolutionPreset: preferences.resolutionPreset,
                customZoom: preferences.customZoom,
                respectSafeArea: preferences.respectSafeArea,
                hookEnabled: preferences.hookEnabled,
                browserProfile: preferences.browserProfile
            )
            .id("wa-webview-\(webViewRevision)-\(preferences.hookEnabled)-\(preferences.browserProfile.rawValue)")
            .ignoresSafeArea(.container, edges: .all)
            .ignoresSafeArea(.keyboard, edges: .all)

            if controller.isLoading && controller.loadError == nil {
                WhatsAppLaunchSplash()
                    .transition(.opacity)
                    .zIndex(20)
            }

            if let errorMessage = controller.loadError {
                errorOverlay(message: errorMessage)
                    .transition(.opacity)
                    .zIndex(30)
            }

            // Persistent warm Stealth Hook UI — mounted once, stays alive in memory on toggle
            if preferences.hookEnabled && (hasMountedHook || isHookOverlayVisible) {
                SecureStealthOverlay(
                    passThroughTransparent: true,
                    isProtected: preferences.streamProofMode,
                    clipAllHitsToRects: true,
                    externalRectBox: stealthHookRectBox
                ) {
                    StealthHookWebView(
                        controller: controller,
                        rectBox: stealthHookRectBox,
                        hookScale: preferences.hookScale,
                        isVisible: isHookOverlayVisible
                    )
                    .id("wa-stealth-hook-\(webViewRevision)")
                }
                .ignoresSafeArea()
                .opacity(isHookOverlayVisible ? 1 : 0)
                .allowsHitTesting(isHookOverlayVisible)
                .zIndex(5000)
            }

            // Draggable Floating Stealth Control Pill (Hook + Quick Resolutions + Settings)
            if preferences.showFloatingPill {
                SecureStealthOverlay(
                    passThroughTransparent: true,
                    isProtected: preferences.streamProofMode
                ) {
                    floatingPillOverlay
                }
                .ignoresSafeArea()
                .zIndex(6000)
            }
        }
        .statusBarHidden(false)
        .onAppear {
            if isHookOverlayVisible {
                hasMountedHook = true
            }
            WhatsAppVoiceModule.shared.requestMicrophonePermission()
        }
        .onChange(of: preferences.hookVisible) { _, newValue in
            if newValue {
                hasMountedHook = true
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .whatsappViewportDidChange)) { _ in
            controller.applyViewport()
        }
        .onReceive(NotificationCenter.default.publisher(for: .whatsappVoiceX10DidChange)) { _ in
            controller.pushVoiceX10Update()
        }
        .onReceive(NotificationCenter.default.publisher(for: .whatsappAudioRouteDidChange)) { _ in
            WhatsAppVoiceModule.shared.applyUpdatedRoutePreferences()
            controller.pushAudioRouteUpdate()
        }
        .sheet(isPresented: $showControls) {
            ControlCenterSheet(
                preferences: preferences,
                controller: controller,
                onRequireWebViewReload: {
                    hasMountedHook = false
                    webViewRevision += 1
                },
                onClose: {
                    showControls = false
                }
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(
            isPresented: Binding(
                get: { controller.popupWebView != nil },
                set: { if !$0 { controller.dismissPopup() } }
            )
        ) {
            if let popup = controller.popupWebView {
                NavigationView {
                    PopupWebViewSheet(webView: popup)
                        .navigationTitle("WhatsApp PC")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .navigationBarTrailing) {
                                Button("Cerrar") { controller.dismissPopup() }
                                    .foregroundColor(waGreen)
                            }
                        }
                }
                .preferredColorScheme(.dark)
            }
        }
        .sheet(
            item: Binding<ShareFileItem?>(
                get: { controller.shareFileURL.map { ShareFileItem(url: $0) } },
                set: { if $0 == nil { controller.shareFileURL = nil } }
            )
        ) { item in
            ShareFileSheet(url: item.url)
        }
    }

    // MARK: - Floating Control Pill
    private var floatingPillOverlay: some View {
        GeometryReader { geo in
            VStack(alignment: .trailing, spacing: 8) {
                if showQuickResBar {
                    quickResolutionPopover
                        .frame(width: min(312, geo.size.width - 24))
                        .stealthInteractiveHitArea(offset: pillOffset)
                        .transition(.scale(scale: 0.94, anchor: .topTrailing).combined(with: .opacity))
                }

                HStack(spacing: 6) {
                    // Instant Hook toggle
                    Button {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        if !preferences.hookEnabled {
                            preferences.hookEnabled = true
                            webViewRevision += 1
                        }
                        preferences.hookVisible.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: preferences.hookVisible ? "waveform.circle.fill" : "waveform")
                                .font(.system(size: 12, weight: .bold))
                            Text("HOOK")
                                .font(.system(size: 10, weight: .heavy, design: .monospaced))
                        }
                        .foregroundColor(preferences.hookVisible ? .black : waGreen)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(
                            Capsule().fill(preferences.hookVisible ? waGreen : surfaceBG)
                        )
                    }
                    .buttonStyle(.plain)

                    // Quick Resolution popover toggle
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                            showQuickResBar.toggle()
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "display")
                                .font(.system(size: 11, weight: .bold))
                            Text(preferences.resolutionPreset == .custom
                                 ? "\(Int(round(preferences.customZoom * 100)))%"
                                 : preferences.resolutionPreset.title)
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .lineLimit(1)
                        }
                        .foregroundColor(showQuickResBar ? .black : .white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(
                            Capsule().fill(showQuickResBar ? waGreen : surfaceBG)
                        )
                    }
                    .buttonStyle(.plain)

                    // Open full Control Center
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        showQuickResBar = false
                        showControls = true
                    } label: {
                        Image(systemName: "gearshape.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(.white.opacity(0.92))
                            .padding(6)
                            .background(Circle().fill(surfaceBG))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 5)
                .background(
                    Capsule()
                        .fill(cardBG.opacity(0.94))
                        .overlay(
                            Capsule().stroke(emerald.opacity(0.55), lineWidth: 1)
                        )
                )
                .shadow(color: .black.opacity(0.45), radius: 10, x: 0, y: 4)
                .stealthInteractiveHitArea(offset: pillOffset)
                .gesture(
                    DragGesture(minimumDistance: 6)
                        .onChanged { value in
                            if !isDraggingPill {
                                isDraggingPill = true
                                pillDragStart = pillOffset
                            }
                            let maxDx = max(40, geo.size.width - 140)
                            let maxDy = max(80, geo.size.height - 140)
                            let nx = min(max(pillDragStart.width + value.translation.width, -maxDx), 12)
                            let ny = min(max(pillDragStart.height + value.translation.height, 0), maxDy)
                            pillOffset = CGSize(width: nx, height: ny)
                        }
                        .onEnded { _ in
                            isDraggingPill = false
                        }
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .padding(.top, max(geo.safeAreaInsets.top, 44) + 4)
            .padding(.trailing, 10)
            .offset(pillOffset)
        }
    }

    private var quickResolutionPopover: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("RESOLUCIÓN PC")
                    .font(.system(size: 10, weight: .heavy, design: .monospaced))
                    .foregroundColor(waGreen)
                Spacer()
                Text(controller.resolutionSummary)
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundColor(.white.opacity(0.85))
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                ForEach(quickResPresets) { preset in
                    let isSelected = (preferences.resolutionPreset == preset)
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        preferences.resolutionPreset = preset
                        controller.applyViewport()
                    } label: {
                        VStack(spacing: 1) {
                            Text(preset.title)
                                .font(.system(size: 10, weight: .heavy))
                                .lineLimit(1)
                            Text(preset.targetWidth.map { "\(Int($0))px" } ?? "Auto")
                                .font(.system(size: 8, weight: .semibold, design: .monospaced))
                                .opacity(0.8)
                        }
                        .foregroundColor(isSelected ? .black : .white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(isSelected ? waGreen : surfaceBG)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: 8) {
                Text("Zoom")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundColor(.white.opacity(0.8))
                Slider(
                    value: Binding(
                        get: { preferences.customZoom },
                        set: { val in
                            preferences.resolutionPreset = .custom
                            preferences.customZoom = val
                            controller.applyViewport()
                        }
                    ),
                    in: 0.25...1.50,
                    step: 0.01
                )
                .tint(emerald)
                Text("\(Int(round(preferences.customZoom * 100)))%")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundColor(waGreen)
                    .frame(width: 38, alignment: .trailing)
            }

            HStack(spacing: 8) {
                Button {
                    preferences.respectSafeArea.toggle()
                    controller.applyViewport()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: preferences.respectSafeArea ? "checkmark.square.fill" : "square")
                            .font(.system(size: 11))
                        Text("Safe Area")
                            .font(.system(size: 10, weight: .bold))
                    }
                    .foregroundColor(preferences.respectSafeArea ? waGreen : .white.opacity(0.7))
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    controller.reload()
                    showQuickResBar = false
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10, weight: .bold))
                        Text("Recargar")
                            .font(.system(size: 10, weight: .bold))
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(surfaceBG))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(11)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(cardBG.opacity(0.97))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(emerald.opacity(0.55), lineWidth: 1)
                )
        )
        .shadow(color: .black.opacity(0.55), radius: 14, x: 0, y: 6)
    }

    // MARK: - Error Overlay
    private func errorOverlay(message: String) -> some View {
        ZStack {
            bgDark.opacity(0.96).ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: "wifi.exclamationmark")
                    .font(.system(size: 38, weight: .bold))
                    .foregroundColor(waGreen)
                Text("No se pudo cargar WhatsApp Web")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(.white)
                Text(message)
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.75))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
                Button {
                    controller.reload()
                } label: {
                    Text("Reintentar")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.black)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(waGreen))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private struct WhatsAppLaunchSplash: View {
    @State private var pulse: Bool = false

    private let bgDark = Color(red: 11/255, green: 20/255, blue: 26/255)
    private let waGreen = Color(red: 37/255, green: 211/255, blue: 102/255)

    var body: some View {
        ZStack {
            bgDark.ignoresSafeArea()
            VStack(spacing: 18) {
                ZStack {
                    Circle()
                        .fill(waGreen.opacity(0.14))
                        .frame(width: 96, height: 96)
                        .scaleEffect(pulse ? 1.08 : 0.94)
                    Image(systemName: "desktopcomputer")
                        .font(.system(size: 42, weight: .semibold))
                        .foregroundColor(waGreen)
                }

                VStack(spacing: 6) {
                    Text("INICIANDO WHATSAPP PC...")
                        .font(.system(size: 11, weight: .bold))
                        .tracking(1.6)
                        .foregroundColor(Color(red: 134/255, green: 150/255, blue: 160/255))
                    Text("WhatsApp PC by lander · v1.0.3")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundColor(waGreen.opacity(0.75))
                }
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 0.95).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
    }
}
