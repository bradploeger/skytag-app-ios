import CryptoKit
import Foundation

/// Marks traffic requests as coming from SkyTag, so only SkyTag decides where the server spends its
/// limited adsb.lol queries (other callers still get answers; they just don't count).
///
/// The header is "v1." plus an 8-digit TOTP (RFC 6238: HMAC-SHA1, 30 s steps) of a secret every copy
/// of the app shares. At any moment every SkyTag user sends the same code, so it identifies no one.
/// The secret is supplied at build time (Config/Secrets.xcconfig → Info.plist) and is not in the source.
enum RequestAuth {
    static let header = "X-SkyTag-Auth"
    static let version = "v1"
    private static let stepS: Int64 = 30
    private static let defaultDigits = 8

    /// Shared secret (hex) built into this copy of the app; empty in development builds.
    static var builtInSecretHex: String {
        (Bundle.main.object(forInfoDictionaryKey: "SkyTagAuthSecret") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    /// Header value for `date`, or nil when no secret was built in (a development build).
    static func headerValue(secretHex: String, date: Date) -> String? {
        guard let key = hexToBytes(secretHex) else { return nil }
        let seconds = Int64(floor(date.timeIntervalSince1970))
        let step = seconds >= 0 ? seconds / stepS : (seconds - stepS + 1) / stepS
        return "\(version)." + totp(key: key, step: step)
    }

    /// RFC 6238 TOTP for one time step.
    static func totp(key: Data, step: Int64, digits: Int = defaultDigits) -> String {
        var counter = UInt64(bitPattern: step).bigEndian
        let msg = withUnsafeBytes(of: &counter) { Data($0) }
        let mac = HMAC<Insecure.SHA1>.authenticationCode(for: msg, using: SymmetricKey(data: key))
        let h = Array(mac)
        let o = Int(h[h.count - 1] & 0x0F)
        let n = (UInt32(h[o] & 0x7F) << 24) | (UInt32(h[o + 1]) << 16) | (UInt32(h[o + 2]) << 8) | UInt32(h[o + 3])
        var mod: UInt32 = 1
        for _ in 0..<digits { mod *= 10 }
        let s = String(n % mod)
        return String(repeating: "0", count: max(0, digits - s.count)) + s
    }

    private static func hexToBytes(_ hex: String) -> Data? {
        let s = Array(hex.trimmingCharacters(in: .whitespacesAndNewlines))
        guard s.count >= 32, s.count % 2 == 0 else { return nil }
        var out = Data(capacity: s.count / 2)
        var i = 0
        while i < s.count {
            guard let b = UInt8(String(s[i...i + 1]), radix: 16) else { return nil }
            out.append(b)
            i += 2
        }
        return out
    }
}
