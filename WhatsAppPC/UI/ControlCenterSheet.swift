import SwiftUI
import UIKit

struct ControlCenterSheet: View {
    @ObservedObject var preferences: WhatsAppPreferences
    @ObservedObject var controller: WhatsAppWebController
    @ObservedObject var voiceModule = WhatsAppVoiceModule.shared
    let onRequireWebViewReload: () -> Void
    let onOpenGroupJID: () -> Void
    let onClose: () -> Void

    @State private var confirmResetSession: Bool = false

    private let bgDark = Color(red: 11/255, green: 20/255, blue: 26/255)
    private let cardBG = Color(red: 17/255, green: 27/255, blue: 33/255)
    private let surfaceBG = Color(red: 32/255, green: 44/255, blue: 51/255)
    private let emerald = Color(red: 0/255, green: 168/255, blue: 132/255)
    private let waGreen = Color(red: 37/255, green: 211/255, blue: 102/255)
    private let textMuted = Color(red: 134/255, green: 150/255, blue: 160/255)

    private let quickZooms: [Int] = [40, 55, 70, 85, 100, 120]

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 14) {
                    groupJIDSection
                    hookSection
                    resolutionSection
                    audioSection
                    systemSection
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(bgDark.ignoresSafeArea())
            .navigationTitle("WhatsApp PC · Control")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Listo") {
                        onClose()
                    }
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(waGreen)
                }
            }
        }
        .preferredColorScheme(.dark)
        .alert("¿Cerrar sesión de WhatsApp Web?", isPresented: $confirmResetSession) {
            Button("Cancelar", role: .cancel) {}
            Button("Cerrar sesión", role: .destructive) {
                controller.resetSessionAndReload()
                onClose()
            }
        } message: {
            Text("Se borrarán las cookies de WhatsApp Web y volverá a mostrar el código QR para vincular tu dispositivo.")
        }
    }

    // MARK: - Group JID Extractor Section
    private var groupJIDSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader(title: "Extractor de JID de Grupos", badge: "3 CAPAS · @g.us")

            Button {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                onClose()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    onOpenGroupJID()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "number.circle.fill")
                        .font(.system(size: 16, weight: .bold))
                    Text("Sacar JID del Grupo / Ver Todos")
                        .font(.system(size: 14, weight: .bold))
                }
                .foregroundColor(.black)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(waGreen)
                )
            }
            .buttonStyle(.plain)

            Text("Copia al instante el JID (@g.us) del grupo abierto y lista todos tus grupos desde DOM, Store e IndexedDB.")
                .font(.system(size: 11))
                .foregroundColor(textMuted)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(cardBG))
    }

    // MARK: - Hook Section
    private var hookSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title: "Lander Audio Hook", badge: "v10.37 · 1:1")

            HStack(spacing: 10) {
                Button {
                    if !preferences.hookEnabled {
                        preferences.hookEnabled = true
                        onRequireWebViewReload()
                    }
                    preferences.hookVisible.toggle()
                    if preferences.hookVisible {
                        onClose()
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: preferences.hookVisible ? "waveform.circle.fill" : "slider.horizontal.3")
                            .font(.system(size: 16, weight: .bold))
                        Text(preferences.hookVisible ? "Ocultar Panel Hook" : "Abrir Panel Audio Hook")
                            .font(.system(size: 14, weight: .bold))
                    }
                    .foregroundColor(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(waGreen)
                    )
                }
                .buttonStyle(.plain)
            }

            Toggle(isOn: Binding(
                get: { preferences.hookEnabled },
                set: { newVal in
                    preferences.hookEnabled = newVal
                    if !newVal { preferences.hookVisible = false }
                    onRequireWebViewReload()
                }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Motor Audio Hook activo")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                    Text("Notas de voz, llamadas, 9 VSTs, 18 Paneos, MP3 A/B y Auto-escucha 1:1")
                        .font(.system(size: 11))
                        .foregroundColor(textMuted)
                }
            }
            .tint(emerald)

            Toggle(isOn: $preferences.streamProofMode) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Modo Stealth (anti-captura)")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                    Text("Oculta el Hook y la píldora en capturas y grabaciones de pantalla")
                        .font(.system(size: 11))
                        .foregroundColor(textMuted)
                }
            }
            .tint(emerald)

            Toggle(isOn: $preferences.showFloatingPill) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Botón flotante rápido (WA PC)")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                    Text("Acceso instantáneo al Hook, resoluciones y ajustes")
                        .font(.system(size: 11))
                        .foregroundColor(textMuted)
                }
            }
            .tint(emerald)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Escala visual del panel Hook")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.white.opacity(0.9))
                    Spacer()
                    Text("\(Int(round(preferences.hookScale * 100)))%")
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundColor(waGreen)
                }
                Slider(value: $preferences.hookScale, in: 0.50...1.10, step: 0.02)
                    .tint(emerald)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(cardBG))
    }

    // MARK: - Resolution Section
    private var resolutionSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title: "Resoluciones Desktop PC", badge: controller.resolutionSummary)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(WhatsAppResolutionPreset.allCases) { preset in
                    let isSelected = (preferences.resolutionPreset == preset)
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        preferences.resolutionPreset = preset
                        controller.applyViewport()
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(preset.title)
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(isSelected ? .black : .white)
                                Spacer()
                                if isSelected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 13))
                                        .foregroundColor(.black)
                                }
                            }
                            Text(preset.subtitle)
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .foregroundColor(isSelected ? .black.opacity(0.75) : textMuted)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(isSelected ? waGreen : surfaceBG)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Zoom Manual")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.white.opacity(0.9))
                    Spacer()
                    Text("\(Int(round(preferences.customZoom * 100)))%")
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundColor(waGreen)
                }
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

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(quickZooms, id: \.self) { pct in
                            let selected = (preferences.resolutionPreset == .custom && Int(round(preferences.customZoom * 100)) == pct)
                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                preferences.resolutionPreset = .custom
                                preferences.customZoom = Double(pct) / 100.0
                                controller.applyViewport()
                            } label: {
                                Text("\(pct)%")
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                    .foregroundColor(selected ? .black : .white.opacity(0.85))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(
                                        Capsule().fill(selected ? waGreen : surfaceBG)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            Toggle(isOn: Binding(
                get: { preferences.respectSafeArea },
                set: { val in
                    preferences.respectSafeArea = val
                    controller.applyViewport()
                }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Respetar Safe Area (Notch)")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                    Text("Evita recortes en la barra superior de chats y el notch")
                        .font(.system(size: 11))
                        .foregroundColor(textMuted)
                }
            }
            .tint(emerald)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(cardBG))
    }

    // MARK: - Audio Section
    private var audioSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title: "Audio & Micrófono Pro", badge: voiceModule.activeRouteName)

            Toggle(isOn: $preferences.voiceX10Enabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Voice x10 Boost (sin limitador)")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                    Text("Amplifica micrófono en notas de voz y llamadas hasta 10x")
                        .font(.system(size: 11))
                        .foregroundColor(textMuted)
                }
            }
            .tint(emerald)

            if preferences.voiceX10Enabled {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Ganancia Voice x10")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.white.opacity(0.9))
                        Spacer()
                        Text(String(format: "%.1fx", preferences.voiceX10Gain))
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundColor(waGreen)
                    }
                    Slider(value: $preferences.voiceX10Gain, in: 1.0...10.0, step: 0.2)
                        .tint(emerald)
                }

                Toggle(isOn: $preferences.voiceX10Overdrive) {
                    Text("Overdrive directo (>0 dBFS)")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.white)
                }
                .tint(emerald)
            }

            VStack(alignment: .leading, spacing: 8) {
                if voiceModule.isBluetoothConnected {
                    HStack(spacing: 6) {
                        Image(systemName: voiceModule.isA2DPSplitActive ? "airpodspro" : "wave.3.right")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(voiceModule.isA2DPSplitActive ? waGreen : .orange)
                        Text(voiceModule.isA2DPSplitActive
                             ? "A2DP Split Activo: BT Estéreo + Mic iPhone"
                             : "Bluetooth detectado · Entrada: \(voiceModule.activeInputRouteName)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(voiceModule.isA2DPSplitActive ? waGreen : .white.opacity(0.9))
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(surfaceBG))
                }

                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("Micrófono (Entrada)")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(textMuted)
                        Spacer()
                        Text(voiceModule.activeInputRouteName)
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundColor(waGreen)
                    }
                    Picker("Micrófono", selection: $preferences.audioInputRoute) {
                        ForEach(WhatsAppAudioInputRoute.allCases) { input in
                            Text(input.title).tag(input)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text("Salida de Audio")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(textMuted)
                    Picker("Salida", selection: $preferences.audioRoute) {
                        ForEach(WhatsAppAudioRoute.allCases) { route in
                            Text(route.title).tag(route)
                        }
                    }
                    .pickerStyle(.segmented)
                }
            }

            if !voiceModule.micGranted {
                Button {
                    voiceModule.requestMicrophonePermission()
                } label: {
                    HStack {
                        Image(systemName: "mic.fill")
                        Text("Activar permiso de Micrófono iOS")
                            .font(.system(size: 13, weight: .bold))
                    }
                    .foregroundColor(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 10).fill(waGreen))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(cardBG))
    }

    // MARK: - System Section
    private var systemSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title: "Optimización & Sesión", badge: WhatsAppRustBridge.shared.version())

            Toggle(isOn: $preferences.keepScreenAwake) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Mantener pantalla encendida")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                    Text("Evita suspensiones de WebKit durante llamadas o audios largos")
                        .font(.system(size: 11))
                        .foregroundColor(textMuted)
                }
            }
            .tint(emerald)

            Toggle(isOn: $preferences.backgroundKeepAlive) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Mantener vivo al vincular (2do plano)")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                    Text("Evita que iOS congele WhatsApp Web al cambiar a WA Business para poner el código de 8 dígitos")
                        .font(.system(size: 11))
                        .foregroundColor(textMuted)
                }
            }
            .tint(emerald)

            VStack(alignment: .leading, spacing: 5) {
                Text("Perfil de Navegador PC (Safari macOS recomendado en iPhone)")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(textMuted)
                Picker("Perfil", selection: Binding(
                    get: { preferences.browserProfile },
                    set: { val in
                        preferences.browserProfile = val
                        onRequireWebViewReload()
                    }
                )) {
                    ForEach(WhatsAppBrowserProfile.allCases) { p in
                        Text(p.title).tag(p)
                    }
                }
                .pickerStyle(.segmented)
            }

            if !controller.diagLogs.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Diagnóstico Web (últimos eventos)")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.orange)
                    ForEach(controller.diagLogs.suffix(5), id: \.self) { line in
                        Text(line)
                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                            .foregroundColor(.white.opacity(0.8))
                            .lineLimit(2)
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(surfaceBG))
            }

            VStack(spacing: 8) {
                actionButton(title: "Recargar WhatsApp Web", icon: "arrow.clockwise", color: surfaceBG, textColor: .white) {
                    controller.reload()
                    onClose()
                }
                actionButton(title: "Limpiar Caché (mantiene sesión)", icon: "sparkles", color: surfaceBG, textColor: .white) {
                    controller.clearCacheKeepingSession()
                    onClose()
                }
                actionButton(title: "Cerrar Sesión y Reiniciar QR", icon: "rectangle.portrait.and.arrow.right", color: Color.red.opacity(0.22), textColor: Color.red) {
                    confirmResetSession = true
                }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(cardBG))
    }

    private func sectionHeader(title: String, badge: String) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 14, weight: .heavy))
                .foregroundColor(.white)
            Spacer()
            Text(badge)
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundColor(waGreen)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(surfaceBG))
        }
    }

    private func actionButton(title: String, icon: String, color: Color, textColor: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .bold))
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
            }
            .foregroundColor(textColor)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(color))
        }
        .buttonStyle(.plain)
    }
}
