import Foundation

/// Turns a sun or moon sighting into compass and scale corrections. Pure arithmetic, unit-tested.
enum Calibration {
    /// Largest compass correction the app keeps (matches Settings).
    static let maxOffsetDeg = 30.0
    static let minScale = 0.75
    static let maxScale = 1.35

    /// Compass correction from one sighting: `trueAzDeg` is where the body really is,
    /// `sensorBearingDeg` is the bearing the phone's sensor frame gives for the spot on screen where you
    /// placed it, and `declinationDeg` is the declination already applied between the two frames (0 on
    /// iOS, whose motion frame is referenced to true north).
    static func headingOffset(trueAzDeg: Double, sensorBearingDeg: Double, declinationDeg: Double) -> Double {
        wrap180(trueAzDeg - sensorBearingDeg - declinationDeg)
    }

    /// Scale correction from a sighting away from the centre. `predicted` and `actual` are the body's
    /// distances from the screen centre (along the vertical) as drawn and as placed. Nil when the body is
    /// too near the centre for a useful answer.
    static func scale(current: Double, predicted: Double, actual: Double, minDistance: Double) -> Double? {
        if abs(predicted) < minDistance || predicted * actual <= 0 { return nil }
        return current * actual / predicted
    }
}
