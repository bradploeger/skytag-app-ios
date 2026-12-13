import Foundation

enum Fmt {
    private static let grouped: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "en_US")
        f.maximumFractionDigits = 0
        return f
    }()

    private static func group(_ v: Int) -> String { grouped.string(from: NSNumber(value: v)) ?? "\(v)" }
    private static func r(_ d: Double) -> Int { Int(d.rounded()) }

    static func alt(_ ft: Int?) -> String { ft.map { "\(group($0)) ft" } ?? "—" }
    static func deg(_ d: Double) -> String { "\(r(posMod(d, 360)) % 360)°" }
    static func speed(_ kt: Double?) -> String { kt.map { "\(r($0)) kt" } ?? "—" }

    static func vrate(_ fpm: Int?) -> String {
        guard let fpm else { return "—" }
        if abs(fpm) < 100 { return "level" }
        return fpm > 0 ? "climbing \(group(fpm)) ft/min" : "descending \(group(-fpm)) ft/min"
    }

    /// Tag altitude: flight level at or above 18,000 ft (US transition altitude), feet below it.
    static func altShort(_ ft: Int?) -> String {
        guard let ft else { return "---" }
        let hundreds = Int((Double(ft + 50) / 100).rounded(.down))
        if hundreds >= 180 { return "FL" + String(format: "%03d", hundreds) }
        return group(hundreds * 100)
    }

    static func trendArrow(_ fpm: Int?) -> String {
        guard let fpm else { return "" }
        if fpm >= 500 { return " \u{2191}" }
        if fpm <= -500 { return " \u{2193}" }
        return ""
    }

    static func distShort(_ m: Double) -> String {
        let nm = m / nmToM
        return nm < 10 ? String(format: "%.1fNM", locale: Locale(identifier: "en_US_POSIX"), nm) : "\(r(nm))NM"
    }

    /// Azimuth tape label: compass letters at the cardinal and intercardinal points, else three digits.
    static func azLabel(_ deg: Int) -> String {
        let d = ((deg % 360) + 360) % 360
        switch d {
        case 0: return "N"
        case 45: return "NE"
        case 90: return "E"
        case 135: return "SE"
        case 180: return "S"
        case 225: return "SW"
        case 270: return "W"
        case 315: return "NW"
        default: return String(format: "%03d", d)
        }
    }

    static func elLabel(_ deg: Int) -> String {
        if deg > 0 { return "+\(deg)" }
        if deg < 0 { return "\u{2212}\(-deg)" }
        return "0"
    }

    static func cardinal(_ bearing: Double) -> String {
        let names = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        return names[Int((posMod(bearing, 360) + 22.5) / 45) % 8]
    }

    static func source(_ s: String?) -> String {
        guard let s else { return "—" }
        if s == "forecast" { return "Forecast (ADS-B + radar)" }
        if s == "observed" { return "ADS-B" }
        if s.hasPrefix("adsb") { return "ADS-B" }
        if s.hasPrefix("mlat") { return "MLAT (multilateration)" }
        if s.hasPrefix("tisb") { return "TIS-B" }
        if s.hasPrefix("adsr") { return "ADS-R" }
        if s.hasPrefix("mode_s") { return "Mode S" }
        return s
    }

    static func signed0(_ v: Double) -> String { String(format: "%+.0f", locale: Locale(identifier: "en_US_POSIX"), v) }
    static func fixed2(_ v: Double) -> String { String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), v) }
}
