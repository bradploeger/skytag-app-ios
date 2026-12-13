import Foundation

/// A point on a forecast path: `tS` seconds after the aircraft's own position time, at `altFt` feet.
struct PathPoint: Equatable {
    var tS: Double
    var lat: Double
    var lon: Double
    var altFt: Double
}

/// One aircraft from the feed (ADSBExchange v2 format, as served by the forecaster).
struct Aircraft: Identifiable, Equatable {
    var hex: String
    var callsign: String?
    var registration: String?
    var typeCode: String?
    var typeDescription: String?
    var operatorName: String?
    var year: String?
    var category: String?
    var lat: Double
    var lon: Double
    /// GNSS altitude, feet above the WGS84 ellipsoid.
    var altGeomFt: Int?
    /// Pressure altitude, feet.
    var altBaroFt: Int?
    var onGround: Bool
    var groundSpeedKt: Double?
    var trackDeg: Double?
    var verticalRateFpm: Int?
    var squawk: String?
    var emergency: String?
    /// How the position was obtained: adsb_icao, mlat, forecast, observed, …
    var source: String?
    var military: Bool
    /// Time when this position was current.
    var positionTime: Date
    /// Time of the last real report. Earlier than `positionTime` when the feed sends forecast positions.
    var reportTime: Date
    /// Where the feed expects the aircraft to go, in time order, not including its position now. May be empty.
    var path: [PathPoint] = []

    var id: String { hex }

    /// Best short name for a label.
    var label: String { callsign ?? registration ?? hex.uppercased() }

    /// Altitude shown to the user, feet: pressure altitude if present (what pilots and ATC use).
    var displayAltFt: Int? { onGround ? nil : (altBaroFt ?? altGeomFt) }

    /// True when the feed gave a forecast from FAA route data.
    var hasForecast: Bool { !onGround && !path.isEmpty }

    /// How far ahead the forecast path runs (s after `positionTime`); 0 without one.
    private var pathEndS: Double { onGround ? 0 : (path.last?.tS ?? 0) }

    /// Position at `now`. Aircraft with a forecast path (the feed only sends one when it has FAA
    /// flight-plan data) move along it, so markers move smoothly between feed updates. Every other
    /// aircraft stays exactly where it was last reported: no straight-line extrapolation.
    ///
    /// `userHeightM` and `geoidSepM` only fill in heights the feed doesn't give: aircraft on the ground
    /// are placed at the user's height, and pressure altitude is treated as height above sea level and
    /// moved onto the ellipsoid with the local geoid separation.
    func position(at now: Date, userHeightM: Double, geoidSepM: Double) -> GeoPoint {
        let dt = min(max(now.timeIntervalSince(positionTime), 0), pathEndS)
        return point(after: dt, userHeightM: userHeightM, geoidSepM: geoidSepM)
    }

    /// Points along the forecast path from the displayed position at `now` to `aheadS` seconds later,
    /// every `stepS` seconds. Ends sooner if the forecast does. Empty without a forecast.
    func pathAhead(now: Date, userHeightM: Double, geoidSepM: Double, aheadS: Double = 300, stepS: Double = 10) -> [GeoPoint] {
        guard hasForecast else { return [] }
        let from = min(max(now.timeIntervalSince(positionTime), 0), pathEndS)
        let until = min(from + aheadS, pathEndS)
        guard until > from else { return [] }
        var out: [GeoPoint] = []
        var i = 0.0
        while from + i * stepS < until - 0.5 {
            out.append(point(after: from + i * stepS, userHeightM: userHeightM, geoidSepM: geoidSepM))
            i += 1
        }
        out.append(point(after: until, userHeightM: userHeightM, geoidSepM: geoidSepM))
        return out
    }

    /// Position `dt` seconds after `positionTime`: along the forecast path, or the reported position.
    private func point(after dt: Double, userHeightM: Double, geoidSepM: Double) -> GeoPoint {
        var climbFt = 0.0
        var la = lat, lo = lon
        if hasForecast, let first = path.first {
            let startFt = (altBaroFt ?? altGeomFt).map { Double($0) } ?? first.altFt
            let k = path.firstIndex { $0.tS >= dt } ?? (path.count - 1)
            let b = path[k]
            let a = k > 0 ? path[k - 1] : PathPoint(tS: 0, lat: lat, lon: lon, altFt: startFt)
            let f = b.tS > a.tS ? min(max((dt - a.tS) / (b.tS - a.tS), 0), 1) : 1
            la = a.lat + (b.lat - a.lat) * f
            lo = a.lon + (b.lon - a.lon) * f
            climbFt = a.altFt + (b.altFt - a.altFt) * f - startFt
        }
        let h: Double
        if onGround {
            h = altGeomFt.map { Double($0) * ftToM } ?? userHeightM
        } else if let g = altGeomFt {
            h = Double(g) * ftToM
        } else if let b = altBaroFt {
            h = Double(b) * ftToM + geoidSepM
        } else {
            h = userHeightM
        }
        return GeoPoint(lat: la, lon: lo, hM: h + climbFt * ftToM)
    }
}
