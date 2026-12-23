import Foundation

final class WhatsAppRustBridge: @unchecked Sendable {
    static let shared = WhatsAppRustBridge()
    private let opusQueue = DispatchQueue(label: "com.lander.whatsapp.shakaz.opus.tx", qos: .userInteractive)

    private init() {}

    private func takeRustString(_ ptr: UnsafeMutablePointer<CChar>?) -> String? {
        guard let ptr else { return nil }
        defer { discord_rs_free_string(ptr) }
        return String(cString: ptr)
    }

    func version() -> String {
        takeRustString(discord_rs_version()) ?? "whatsapp-core-rs 1.0.0"
    }

    @discardableResult
    func initShakazOpus(bitrateBps: Int32 = 510_000) -> Bool {
        discord_rs_opus_init(bitrateBps) == 1
    }

    func encodeShakazOpusFrameAsync(
        pcmBase64: String,
        txGain: Float,
        bitrateBps: Int32 = 510_000,
        wantLoopbackPCM: Bool = false,
        completion: @escaping ([String: Any]) -> Void
    ) {
        opusQueue.async {
            let jsonStr: String? = pcmBase64.withCString { cStr in
                self.takeRustString(
                    discord_rs_opus_encode_verify_json(cStr, txGain, bitrateBps, wantLoopbackPCM)
                )
            }
            if let jsonStr,
               let data = jsonStr.data(using: .utf8),
               let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
               (obj["ok"] as? Bool) == true {
                completion(obj)
            } else {
                completion(["ok": false])
            }
        }
    }

    func shakazOpusStatsJSON() -> String {
        takeRustString(discord_rs_opus_stats_json()) ?? "{}"
    }
}
