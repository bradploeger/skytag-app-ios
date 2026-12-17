import Foundation

/// Which aircraft to leave off the display. Pure arithmetic, unit-tested.
enum TrafficFilter {
    /// Choices offered in Setup for HIDE TRAFFIC BELOW, degrees above the horizon (0 = off).
    static let minElevationSteps: [Double] = [0, 1, 2, 3, 5, 8]

    /// You count as flying above this ground speed (about 60 kt), so taxiing and driving don't trigger it.
    static let ownMinSpeedMps = 30.0
    /// An aircraft this close to you, while you're flying, is taken to be the one you're on.
    static let ownMaxDistM = 0.25 * nmToM
    static let ownMaxHeightDiffM = 150.0

    /// True for the aircraft you're riding in: you're moving at flying speed and it's within a quarter of
    /// a mile and 500 ft of you. `enu` is the aircraft relative to you; `userSpeedMps` is the GPS speed.
    static func isOwnAircraft(_ enu: Enu, userSpeedMps: Double?) -> Bool {
        (userSpeedMps ?? 0) >= ownMinSpeedMps && enu.groundDistM <= ownMaxDistM && abs(enu.u) <= ownMaxHeightDiffM
    }

    /// True when the aircraft is lower in the sky than the cutoff (and the cutoff is on).
    static func belowCutoff(_ enu: Enu, minElevationDeg: Double) -> Bool {
        minElevationDeg > 0 && enu.elevationDeg < minElevationDeg
    }
}
