import Foundation

/// The only form in which the user's location ever leaves the phone.
///
/// The precise fix from the GPS stays in memory on the device and is used only to aim labels on screen.
/// Anything sent over the network goes through `CoarseLocation.of`, which snaps it to the centre of a
/// 0.1-degree grid cell (about 11 km north-south) and formats it with exactly one decimal place, so a
/// value more precise than 0.1 degree cannot be produced from this type.
struct CoarseCell: Equatable {
    let lat: Double
    let lon: Double

    fileprivate init(lat: Double, lon: Double) {
        self.lat = lat
        self.lon = lon
    }

    /// Latitude as sent on the wire, e.g. "40.6". Always exactly one decimal place.
    var latText: String { CoarseCell.fmt(lat) }
    /// Longitude as sent on the wire, e.g. "-73.8". Always exactly one decimal place.
    var lonText: String { CoarseCell.fmt(lon) }

    static func == (a: CoarseCell, b: CoarseCell) -> Bool { a.latText == b.latText && a.lonText == b.lonText }

    private static func fmt(_ v: Double) -> String { String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), v) }
}

enum CoarseLocation {
    static let stepDeg = 0.1

    /// Farthest the user can be from the centre of their cell, in nautical miles: half a cell each way
    /// (0.05° of latitude = 3.0 nm, 0.05° of longitude ≤ 3.0 nm), so at most √2 × 3.0 = 4.25 nm.
    /// Requests add this to the radius so the area the user can see is always fully covered.
    static let maxOffsetNm = 4.3

    /// Nil only for a non-finite coordinate.
    static func of(lat: Double, lon: Double) -> CoarseCell? {
        guard lat.isFinite, lon.isFinite else { return nil }
        let la = min(90, max(-90, (lat / stepDeg).rounded() * stepDeg))
        var lo = (lon / stepDeg).rounded() * stepDeg
        while lo > 180 { lo -= 360 }
        while lo < -180 { lo += 360 }
        // Re-round after the arithmetic above so binary floating-point noise can't add digits.
        return CoarseCell(lat: clean(la), lon: clean(lo))
    }

    private static func clean(_ v: Double) -> Double {
        let r = (v * 10).rounded() / 10
        return r == 0 ? 0 : r   // turns -0.0 into 0.0
    }
}
