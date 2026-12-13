import Foundation

/// Where a world direction lands on the screen.
struct ScreenPoint {
    var x: Double
    var y: Double
    /// True when the point is in front of the camera and inside the view.
    var onScreen: Bool
    /// Screen-plane angle from the view centre toward the point (radians, 0 = right, +π/2 = up). Used for edge arrows.
    var edgeAngle: Double

    var isValid: Bool { !x.isNaN }
}

/// Pinhole projection of East-North-Up directions onto the screen.
///
/// `rotation` is a row-major 3×3 matrix mapping screen coordinates (x right, y up, z out of the glass
/// toward the user) into the sensor world frame (x east, y north, z up). The back camera looks along
/// screen −z.
struct Projector {
    let rotation: [Double]   // 9 values, row-major
    let width: Double
    let height: Double
    /// Focal length in screen points.
    let focal: Double

    func project(_ v: Enu) -> ScreenPoint {
        let r = rotation
        // screen = Rᵀ · world
        let sx = r[0] * v.e + r[3] * v.n + r[6] * v.u
        let sy = r[1] * v.e + r[4] * v.n + r[7] * v.u
        let sz = r[2] * v.e + r[5] * v.n + r[8] * v.u
        let angle = atan2(sy, sx)
        let depth = -sz
        if depth <= 1e-3 * (abs(sx) + abs(sy) + 1) {
            return ScreenPoint(x: .nan, y: .nan, onScreen: false, edgeAngle: angle)
        }
        let px = width / 2 + focal * sx / depth
        let py = height / 2 - focal * sy / depth
        let inside = px >= 0 && px <= width && py >= 0 && py <= height
        return ScreenPoint(x: px, y: py, onScreen: inside, edgeAngle: angle)
    }

    /// The world direction (sensor frame) seen at screen point (`px`, `py`).
    func unproject(_ px: Double, _ py: Double) -> Enu {
        let r = rotation
        let sx = (px - width / 2) / focal
        let sy = -(py - height / 2) / focal
        let sz = -1.0
        return Enu(
            e: r[0] * sx + r[1] * sy + r[2] * sz,
            n: r[3] * sx + r[4] * sy + r[5] * sz,
            u: r[6] * sx + r[7] * sy + r[8] * sz
        )
    }

    /// Where the screen centre is pointing in the sensor frame: bearing and elevation, degrees.
    func aim() -> (bearing: Double, elevation: Double) {
        let r = rotation
        // world vector of screen −z is minus the third column of R
        let v = Enu(e: -r[2], n: -r[5], u: -r[8])
        return (v.bearingDeg, v.elevationDeg)
    }

    /// Focal length in points for a camera preview that fills the view (aspect fill). The preview has
    /// the sensor's long side along the view's long side and is scaled to cover the view, so the long
    /// side spans max(viewLong, viewShort × streamAspect) points. `longSideFovDeg` is the camera's
    /// field of view across that long side.
    static func focalForPreview(viewW: Double, viewH: Double, longSideFovDeg: Double, streamAspect: Double) -> Double {
        let long = max(viewW, viewH), short = min(viewW, viewH)
        let displayedLong = max(long, short * streamAspect)
        return displayedLong / 2 / tan(radians(longSideFovDeg / 2))
    }

    /// Focal length giving `fovDeg` across the view's short side (used when there's no camera).
    static func focalForFov(viewW: Double, viewH: Double, fovDeg: Double) -> Double {
        min(viewW, viewH) / 2 / tan(radians(fovDeg / 2))
    }
}
