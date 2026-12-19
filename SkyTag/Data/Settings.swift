import Foundation

/// User settings: display choices and compass calibration. Saved on the phone only (see SettingsStore),
/// never sent anywhere, and excluded from iCloud and device backups.
struct Settings: Equatable, Codable {
    var rangeNm: Double = 30
    /// Multiplies the camera focal length, to fine-tune how far labels sit from the centre.
    var scale: Double = 1
    /// Added to the compass heading, degrees, to correct a compass that reads off.
    var headingOffsetDeg: Double = 0
    var showGround: Bool = false
    /// Display colour scheme id, see PfdPalettes.
    var paletteId: String = "g1000"
    /// Display layout ("skin") id, see Skin.
    var skinId: String = "scope"
    /// Draw the sun and moon in the main view, so a misaligned compass is easy to spot.
    var showSunMoon: Bool = true
    /// When the app opens with the sun or moon up, offer to sight it.
    var askSightOnLaunch: Bool = true
    /// Hide aircraft less than this many degrees above the horizon (0 = show all), for views blocked by buildings or trees.
    var minElevationDeg: Double = 0

    init() {}

    /// The same settings with every value forced into its allowed range (unknown ids are kept; the UI falls back).
    func sanitized() -> Settings {
        var s = self
        s.rangeNm = Self.clamp(rangeNm.isFinite ? rangeNm : 30, 5, 40)
        s.scale = Self.clamp(scale.isFinite ? scale : 1, 0.75, 1.35)
        s.headingOffsetDeg = Self.clamp(headingOffsetDeg.isFinite ? headingOffsetDeg : 0, -30, 30)
        s.minElevationDeg = Self.clamp(minElevationDeg.isFinite ? minElevationDeg : 0, 0, 10)
        s.paletteId = String(paletteId.prefix(32))
        s.skinId = String(skinId.prefix(32))
        return s
    }

    private static func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double { min(hi, max(lo, v)) }

    // Missing or wrong-typed values get their defaults, so older or damaged files still load.
    private enum CodingKeys: String, CodingKey {
        case rangeNm = "range_nm", scale, headingOffsetDeg = "heading_offset_deg", showGround = "show_ground"
        case paletteId = "palette", skinId = "skin", showSunMoon = "show_sun_moon", askSightOnLaunch = "ask_sight_on_launch"
        case minElevationDeg = "min_elevation_deg"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Settings()
        rangeNm = (try? c.decode(Double.self, forKey: .rangeNm)) ?? d.rangeNm
        scale = (try? c.decode(Double.self, forKey: .scale)) ?? d.scale
        headingOffsetDeg = (try? c.decode(Double.self, forKey: .headingOffsetDeg)) ?? d.headingOffsetDeg
        showGround = (try? c.decode(Bool.self, forKey: .showGround)) ?? d.showGround
        paletteId = (try? c.decode(String.self, forKey: .paletteId)) ?? d.paletteId
        skinId = (try? c.decode(String.self, forKey: .skinId)) ?? d.skinId
        showSunMoon = (try? c.decode(Bool.self, forKey: .showSunMoon)) ?? d.showSunMoon
        askSightOnLaunch = (try? c.decode(Bool.self, forKey: .askSightOnLaunch)) ?? d.askSightOnLaunch
        minElevationDeg = (try? c.decode(Double.self, forKey: .minElevationDeg)) ?? d.minElevationDeg
        self = sanitized()
    }
}

/// Keeps Settings in one small JSON file in the app's private Application Support folder, marked to
/// be left out of iCloud and computer backups. Nothing else is ever written to storage.
struct SettingsStore {
    private let url: URL

    init(directory: URL? = nil) {
        let dir = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        url = dir.appendingPathComponent("settings.json")
    }

    func load() -> Settings? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Settings.self, from: data)
    }

    func save(_ s: Settings) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(s).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var u = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try u.setResourceValues(values)
    }

    func clear() {
        try? FileManager.default.removeItem(at: url)
    }
}
