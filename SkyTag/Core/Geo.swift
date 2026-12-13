import Foundation

let ftToM = 0.3048
let nmToM = 1852.0
let ktToMps = 1852.0 / 3600.0

@inline(__always) func radians(_ d: Double) -> Double { d * .pi / 180 }
@inline(__always) func degrees(_ r: Double) -> Double { r * 180 / .pi }

/// Floating-point remainder that is always in 0..<m (like Kotlin's `((a % m) + m) % m`).
@inline(__always) func posMod(_ a: Double, _ m: Double) -> Double {
    let r = a.truncatingRemainder(dividingBy: m)
    return r < 0 ? r + m : r
}

/// Signed angle wrapped to −180..<180 degrees.
@inline(__always) func wrap180(_ d: Double) -> Double { posMod(d + 180, 360) - 180 }

/// A position on the WGS84 ellipsoid. `hM` is height above the ellipsoid, in metres.
struct GeoPoint: Equatable {
    var lat: Double
    var lon: Double
    var hM: Double
}

/// A vector in a local East-North-Up frame, in metres.
struct Enu: Equatable {
    var e: Double
    var n: Double
    var u: Double

    var groundDistM: Double { hypot(e, n) }
    var rangeM: Double { (e * e + n * n + u * u).squareRoot() }
    /// True bearing, degrees clockwise from north, 0..<360.
    var bearingDeg: Double { posMod(degrees(atan2(e, n)), 360) }
    /// Angle above the local horizontal plane, degrees.
    var elevationDeg: Double { degrees(atan2(u, groundDistM)) }

    /// Rotates the vector about the vertical axis so that bearings drop by `deg` (true → sensor frame).
    func rotatedBearing(_ deg: Double) -> Enu {
        let r = radians(deg)
        let c = cos(r), s = sin(r)
        return Enu(e: e * c - n * s, n: n * c + e * s, u: u)
    }
}

/// Converts positions into East-North-Up offsets from a fixed observer, through Earth-centred
/// Earth-fixed coordinates. Exact for the ellipsoid; atmospheric refraction is ignored.
struct EnuFrame {
    private let o: (Double, Double, Double)
    private let sLat: Double, cLat: Double, sLon: Double, cLon: Double

    init(origin: GeoPoint) {
        o = EnuFrame.ecef(origin.lat, origin.lon, origin.hM)
        sLat = sin(radians(origin.lat)); cLat = cos(radians(origin.lat))
        sLon = sin(radians(origin.lon)); cLon = cos(radians(origin.lon))
    }

    func toEnu(_ p: GeoPoint) -> Enu {
        let x = EnuFrame.ecef(p.lat, p.lon, p.hM)
        let dx = x.0 - o.0, dy = x.1 - o.1, dz = x.2 - o.2
        let e = -sLon * dx + cLon * dy
        let n = -sLat * cLon * dx - sLat * sLon * dy + cLat * dz
        let u = cLat * cLon * dx + cLat * sLon * dy + sLat * dz
        return Enu(e: e, n: n, u: u)
    }

    private static let a = 6378137.0
    private static let e2 = 6.69437999014e-3

    static func ecef(_ latDeg: Double, _ lonDeg: Double, _ h: Double) -> (Double, Double, Double) {
        let lat = radians(latDeg), lon = radians(lonDeg)
        let sl = sin(lat)
        let n = a / (1 - e2 * sl * sl).squareRoot()
        return ((n + h) * cos(lat) * cos(lon), (n + h) * cos(lat) * sin(lon), (n * (1 - e2) + h) * sl)
    }
}

enum Geo {
    private static let r = 6371008.8

    /// Point reached by travelling `distM` metres from (lat, lon) on true bearing `bearingDeg` (spherical).
    static func destination(lat: Double, lon: Double, bearingDeg: Double, distM: Double) -> (lat: Double, lon: Double) {
        let d = distM / r
        let b = radians(bearingDeg)
        let la1 = radians(lat), lo1 = radians(lon)
        let la2 = asin(sin(la1) * cos(d) + cos(la1) * sin(d) * cos(b))
        let lo2 = lo1 + atan2(sin(b) * sin(d) * cos(la1), cos(d) - sin(la1) * sin(la2))
        return (degrees(la2), posMod(degrees(lo2) + 540, 360) - 180)
    }
}
