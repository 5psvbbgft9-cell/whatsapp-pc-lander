# WhatsApp PC by lander (iOS IPA)

Cliente de **WhatsApp Web Desktop PC** optimizado para iPhone (iOS 17+), con **Resoluciones PC**, **Lander Audio Hook (v10.37)** adaptado para notas de voz y llamadas, y motor nativo **Rust + libopus 1.5.2 Float32**. Se instala lado a lado junto a Discord PC (`com.lander.whatsapppc`).

## Descarga directa del IPA
- **[WhatsAppPC-Lander.ipa (Última versión)](https://github.com/5psvbbgft9-cell/whatsapp-pc-lander/releases/download/latest/WhatsAppPC-Lander.ipa)**

## Qué incluye
- **WhatsApp Web Desktop real**: User-Agent Chrome 138 Windows 11, modo escritorio nativo, vinculación por QR, descarga/compartir de archivos y popups integrados.
- **Resoluciones Desktop PC + Zoom Manual**: Auto PC, 720p HD, Laptop 1366×768, 900p Wide, 1080p FHD, 1440p 2K, 4K UHD y Zoom Manual `25%–150%` con escalado sub-pixel exacto y control de Safe Area.
- **Lander Audio Hook adaptado para WhatsApp**:
  - 9 VSTs, 18 Paneos, EQ Studio Pro, FastReverb, LoudMax, OverMode, Krystal, Voice x10 y medidor `>0 dBFS`.
  - **Auto-escucha 1:1 Real sin pitido** (sin compresor/tanh artificial, sin bloqueo de op:4/op:5 de Discord).
  - **Protección de clonado de track en notas de voz**: al terminar una nota de voz, tu motor DSP, Auto-escucha y MP3 A/B siguen vivos sin cortes ni reinicios.
  - **MP3 Player A/B** con streaming nativo en disco (`AVAssetReader`) para archivos de 100MB+ sin llenar RAM.
- **Optimizado para iPhone 11 (4 GB RAM)**: Stealth Hook persistente (no se reinicia ni se destruye al abrir/cerrar), recuperación automática de WebKit, cero blur Metal pesado y botón flotante Stealth (`HOOK · Resolución · Ajustes`).
