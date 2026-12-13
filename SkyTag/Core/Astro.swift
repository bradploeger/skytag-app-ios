import Foundation

/// Sun and Moon positions, computed on the phone from the time and the user's position, for compass
/// calibration. Nothing is fetched.
///
/// Sun: Meeus, Astronomical Algorithms, ch. 25 (about 0.01°). Moon: Meeus ch. 47 with the largest
/// periodic terms (a few hundredths of a degree), then corrected for parallax, which moves the Moon
/// by up to 1° depending on where you stand. Elevations include standard atmospheric refraction.
enum Astro {
    enum Body { case sun, moon }

    /// A body as seen by the observer. `dir` is a unit vector in the true-north East-North-Up frame.
    struct Sighting {
        let body: Body
        let dir: Enu
        /// Apparent diameter, degrees.
        let diameterDeg: Double
        /// Illuminated fraction of the Moon's disc, 0...1 (1 for the Sun).
        let illuminated: Double
        /// True while the Moon's lit fraction is growing.
        let waxing: Bool

        var azimuthDeg: Double { dir.bearingDeg }
        var elevationDeg: Double { dir.elevationDeg }
    }

    /// Geocentric equatorial position of date.
    struct Equatorial {
        let raDeg: Double
        let decDeg: Double
        let distKm: Double
    }

    static let auKm = 149_597_870.7
    /// TT − UT, close enough for a decade either side of 2026.
    static let deltaTS = 69.0

    static func julianDay(_ date: Date) -> Double { date.timeIntervalSince1970 / 86_400 + 2_440_587.5 }

    private static func norm360(_ d: Double) -> Double { posMod(d, 360) }
    private static func centuries(_ jdTT: Double) -> Double { (jdTT - 2_451_545.0) / 36_525.0 }

    private static func obliquityDeg(_ t: Double) -> Double {
        let omega = 125.04 - 1934.136 * t
        let e0 = 23.0 + 26.0 / 60 + (21.448 - 46.8150 * t - 0.00059 * t * t + 0.001813 * t * t * t) / 3600
        return e0 + 0.00256 * cos(radians(omega))
    }

    /// Apparent ecliptic longitude (degrees) and distance (km) of the Sun.
    static func sunEcliptic(_ jdTT: Double) -> (lon: Double, distKm: Double) {
        let t = centuries(jdTT)
        let l0 = 280.46646 + 36000.76983 * t + 0.0003032 * t * t
        let m = 357.52911 + 35999.05029 * t - 0.0001537 * t * t
        let e = 0.016708634 - 0.000042037 * t - 0.0000001267 * t * t
        let mr = radians(m)
        let c = (1.914602 - 0.004817 * t - 0.000014 * t * t) * sin(mr)
            + (0.019993 - 0.000101 * t) * sin(2 * mr) + 0.000289 * sin(3 * mr)
        let trueLon = l0 + c
        let v = radians(m + c)
        let r = 1.000001018 * (1 - e * e) / (1 + e * cos(v))
        let omega = 125.04 - 1934.136 * t
        return (norm360(trueLon - 0.00569 - 0.00478 * sin(radians(omega))), r * auKm)
    }

    static func sunEquatorial(_ jdTT: Double) -> Equatorial {
        let (lon, dist) = sunEcliptic(jdTT)
        let eps = radians(obliquityDeg(centuries(jdTT)))
        let l = radians(lon)
        return Equatorial(
            raDeg: norm360(degrees(atan2(cos(eps) * sin(l), cos(l)))),
            decDeg: degrees(asin(sin(eps) * sin(l))),
            distKm: dist
        )
    }

    // Meeus table 47.A: multiples of D, M, M', F; longitude (1e-6 deg); distance (1e-3 km).
    private static let lr: [[Double]] = [
        [0, 0, 1, 0, 6288774, -20905355],
        [2, 0, -1, 0, 1274027, -3699111],
        [2, 0, 0, 0, 658314, -2955968],
        [0, 0, 2, 0, 213618, -569925],
        [0, 1, 0, 0, -185116, 48888],
        [0, 0, 0, 2, -114332, -3149],
        [2, 0, -2, 0, 58793, 246158],
        [2, -1, -1, 0, 57066, -152138],
        [2, 0, 1, 0, 53322, -170733],
        [2, -1, 0, 0, 45758, -204586],
        [0, 1, -1, 0, -40923, -129620],
        [1, 0, 0, 0, -34720, 108743],
        [0, 1, 1, 0, -30383, 104755],
        [2, 0, 0, -2, 15327, 10321],
        [0, 0, 1, 2, -12528, 0],
        [0, 0, 1, -2, 10980, 79661],
        [4, 0, -1, 0, 10675, -34782],
        [0, 0, 3, 0, 10034, -23210],
        [4, 0, -2, 0, 8548, -21636],
        [2, 1, -1, 0, -7888, 24208],
        [2, 1, 0, 0, -6766, 30824],
        [1, 0, -1, 0, -5163, -8379],
        [1, 1, 0, 0, 4987, -16675],
        [2, -1, 1, 0, 4036, -12831],
        [2, 0, 2, 0, 3994, -10445],
        [4, 0, 0, 0, 3861, -11650],
        [2, 0, -3, 0, 3665, 14403],
        [0, 1, -2, 0, -2689, -7003],
        [2, 0, -1, 2, -2602, 0],
        [2, -1, -2, 0, 2390, 10056],
        [1, 0, 1, 0, -2348, 6322],
        [2, -2, 0, 0, 2236, -9884],
    ]

    // Meeus table 47.B: multiples of D, M, M', F; latitude (1e-6 deg).
    private static let lb: [[Double]] = [
        [0, 0, 0, 1, 5128122],
        [0, 0, 1, 1, 280602],
        [0, 0, 1, -1, 277693],
        [2, 0, 0, -1, 173237],
        [2, 0, -1, 1, 55413],
        [2, 0, -1, -1, 46271],
        [2, 0, 0, 1, 32573],
        [0, 0, 2, 1, 17198],
        [2, 0, 1, -1, 9266],
        [0, 0, 2, -1, 8822],
        [2, -1, 0, -1, 8216],
        [2, 0, -2, -1, 4324],
        [2, 0, 1, 1, 4200],
        [2, 1, 0, -1, -3359],
        [2, -1, -1, 1, 2463],
        [2, -1, 0, 1, 2211],
        [2, -1, -1, -1, 2065],
        [0, 1, -1, -1, -1870],
        [4, 0, -1, -1, 1828],
        [0, 1, 0, 1, -1794],
    ]

    /// Geocentric ecliptic longitude and latitude (degrees, mean equinox of date, no nutation) and distance (km).
    static func moonEcliptic(_ jdTT: Double) -> (lon: Double, lat: Double, distKm: Double) {
        let t = centuries(jdTT)
        let t2 = t * t, t3 = t2 * t, t4 = t3 * t
        let lp = 218.3164477 + 481267.88123421 * t - 0.0015786 * t2 + t3 / 538841 - t4 / 65194000
        let d = 297.8501921 + 445267.1114034 * t - 0.0018819 * t2 + t3 / 545868 - t4 / 113065000
        let m = 357.5291092 + 35999.0502909 * t - 0.0001536 * t2 + t3 / 24490000
        let mp = 134.9633964 + 477198.8675055 * t + 0.0087414 * t2 + t3 / 69699 - t4 / 14712000
        let f = 93.2720950 + 483202.0175233 * t - 0.0036539 * t2 - t3 / 3526000 + t4 / 863310000
        let a1 = 119.75 + 131.849 * t
        let a2 = 53.09 + 479264.290 * t
        let a3 = 313.45 + 481266.484 * t
        let e = 1 - 0.002516 * t - 0.0000074 * t2
        func eFactor(_ mMul: Double) -> Double {
            switch abs(mMul) {
            case 1: return e
            case 2: return e * e
            default: return 1
            }
        }

        var sl = 0.0, sr = 0.0, sb = 0.0
        for row in lr {
            let arg = radians(row[0] * d + row[1] * m + row[2] * mp + row[3] * f)
            let k = eFactor(row[1])
            sl += row[4] * k * sin(arg)
            sr += row[5] * k * cos(arg)
        }
        for row in lb {
            let arg = radians(row[0] * d + row[1] * m + row[2] * mp + row[3] * f)
            sb += row[4] * eFactor(row[1]) * sin(arg)
        }
        sl += 3958 * sin(radians(a1)) + 1962 * sin(radians(lp - f)) + 318 * sin(radians(a2))
        sb += -2235 * sin(radians(lp)) + 382 * sin(radians(a3)) + 175 * sin(radians(a1 - f))
            + 175 * sin(radians(a1 + f)) + 127 * sin(radians(lp - mp)) - 115 * sin(radians(lp + mp))
        return (norm360(lp + sl / 1e6), sb / 1e6, 385000.56 + sr / 1000)
    }

    static func moonEquatorial(_ jdTT: Double) -> Equatorial {
        let (lon0, lat, dist) = moonEcliptic(jdTT)
        let t = centuries(jdTT)
        let lon = lon0 - 0.00478 * sin(radians(125.04 - 1934.136 * t))   // nutation in longitude (main term)
        let eps = radians(obliquityDeg(t))
        let l = radians(lon), b = radians(lat)
        let ra = atan2(sin(l) * cos(eps) - tan(b) * sin(eps), cos(l))
        let dec = asin(sin(b) * cos(eps) + cos(b) * sin(eps) * sin(l))
        return Equatorial(raDeg: norm360(degrees(ra)), decDeg: degrees(dec), distKm: dist)
    }

    /// Greenwich mean sidereal time, degrees.
    static func gmstDeg(_ jdUT: Double) -> Double {
        let t = (jdUT - 2_451_545.0) / 36_525.0
        return norm360(280.46061837 + 360.98564736629 * (jdUT - 2_451_545.0) + 0.000387933 * t * t - t * t * t / 38_710_000)
    }

    /// Topocentric direction of a body, in the true-north ENU frame at the observer. Works in
    /// Earth-fixed coordinates so the Moon's parallax comes out exactly.
    static func topocentric(_ eq: Equatorial, jdUT: Double, lat: Double, lon: Double, heightM: Double) -> Enu {
        let ha = radians(eq.raDeg - gmstDeg(jdUT))   // right ascension measured from Greenwich
        let dec = radians(eq.decDeg)
        let r = eq.distKm * 1000
        let bx = r * cos(dec) * cos(ha), by = r * cos(dec) * sin(ha), bz = r * sin(dec)
        let o = EnuFrame.ecef(lat, lon, heightM)
        let dx = bx - o.0, dy = by - o.1, dz = bz - o.2
        let sLat = sin(radians(lat)), cLat = cos(radians(lat))
        let sLon = sin(radians(lon)), cLon = cos(radians(lon))
        let e = -sLon * dx + cLon * dy
        let n = -sLat * cLon * dx - sLat * sLon * dy + cLat * dz
        let u = cLat * cLon * dx + cLat * sLon * dy + sLat * dz
        let len = (e * e + n * n + u * u).squareRoot()
        return Enu(e: e / len, n: n / len, u: u / len)
    }

    /// Lifts a direction by standard atmospheric refraction (Bennett), leaving its azimuth alone.
    static func refracted(_ dir: Enu) -> Enu {
        let h = dir.elevationDeg
        if h < -1 { return dir }
        let r = 1 / tan(radians(h + 7.31 / (h + 4.4))) / 60
        let ha = radians(h + r)
        let g = hypot(dir.e, dir.n)
        if g < 1e-9 { return dir }
        return Enu(e: dir.e / g * cos(ha), n: dir.n / g * cos(ha), u: sin(ha))
    }

    static func sight(_ body: Body, at date: Date, lat: Double, lon: Double, heightM: Double) -> Sighting {
        let jdUT = julianDay(date)
        let jdTT = jdUT + deltaTS / 86_400
        let sun = sunEquatorial(jdTT)
        switch body {
        case .sun:
            return Sighting(
                body: .sun, dir: refracted(topocentric(sun, jdUT: jdUT, lat: lat, lon: lon, heightM: heightM)),
                diameterDeg: 2 * 959.63 / 3600 * auKm / sun.distKm, illuminated: 1, waxing: true
            )
        case .moon:
            let moon = moonEquatorial(jdTT)
            let phase = moonPhase(sun: sun, moon: moon)
            return Sighting(
                body: .moon, dir: refracted(topocentric(moon, jdUT: jdUT, lat: lat, lon: lon, heightM: heightM)),
                diameterDeg: 2 * degrees(asin(1737.4 / moon.distKm)), illuminated: phase.k, waxing: phase.waxing
            )
        }
    }

    /// Illuminated fraction of the Moon and whether it is waxing (Meeus ch. 48).
    static func moonPhase(sun: Equatorial, moon: Equatorial) -> (k: Double, waxing: Bool) {
        let ds = radians(sun.decDeg), dm = radians(moon.decDeg), da = radians(sun.raDeg - moon.raDeg)
        let cosPsi = min(1, max(-1, sin(ds) * sin(dm) + cos(ds) * cos(dm) * cos(da)))
        let psi = acos(cosPsi)
        let i = atan2(sun.distKm * sin(psi), moon.distKm - sun.distKm * cos(psi))
        // Waxing while the Moon is east of the Sun (its RA ahead of the Sun's by less than 180°).
        let waxing = norm360(moon.raDeg - sun.raDeg) < 180
        return ((1 + cos(i)) / 2, waxing)
    }
}
