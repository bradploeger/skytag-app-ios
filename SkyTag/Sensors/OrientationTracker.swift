import CoreMotion
import Foundation

/// Tracks which way the phone is pointing, from Core Motion's fused attitude (accelerometer, gyroscope
/// and magnetometer). Readings live in memory only.
///
/// The reference frame is true north when iOS offers it (it uses the location already granted to
/// apply magnetic declination itself), so the app adds no declination of its own. The app runs in
/// portrait only, so the device axes are the screen axes.
final class OrientationTracker {
    private let mm = CMMotionManager()

    /// True when headings are relative to true north; false on a fallback to magnetic north.
    private(set) var trueNorth = false

    var available: Bool { mm.isDeviceMotionAvailable }

    /// Whether Core Motion's rotation matrix maps reference → device (true, the documented meaning) or
    /// device → reference. Settled from the measured gravity on the first clear reading.
    private var matrixIsReferenceToDevice: Bool?

    private var poorSince: TimeInterval = 0
    private var goodSince: TimeInterval = 0
    private var calibrationFlag = false

    static let flagOnS = 3.0
    static let flagOffS = 1.0

    func start() {
        guard mm.isDeviceMotionAvailable, !mm.isDeviceMotionActive else { return }
        mm.deviceMotionUpdateInterval = 1.0 / 60
        // Lets iOS show its own compass-calibration prompt when it wants one.
        mm.showsDeviceMovementDisplay = true
        let frames = CMMotionManager.availableAttitudeReferenceFrames()
        let frame: CMAttitudeReferenceFrame
        if frames.contains(.xTrueNorthZVertical) {
            frame = .xTrueNorthZVertical; trueNorth = true
        } else if frames.contains(.xMagneticNorthZVertical) {
            frame = .xMagneticNorthZVertical; trueNorth = false
        } else {
            frame = .xArbitraryCorrectedZVertical; trueNorth = false
        }
        mm.startDeviceMotionUpdates(using: frame)
    }

    func stop() {
        mm.stopDeviceMotionUpdates()
    }

    /// Magnetometer calibration as Core Motion reports it, or nil before the first reading.
    var magAccuracy: CMMagneticFieldCalibrationAccuracy? { mm.deviceMotion?.magneticField.accuracy }

    /// True when the compass is reading poorly right now (no time filtering).
    func compassPoor() -> Bool {
        guard let a = magAccuracy else { return false }
        return a == .uncalibrated || a == .low
    }

    /// Whether to show the calibration advisory: on after 3 s of poor readings, off after 1 s of good ones.
    func needsCalibration(now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        if compassPoor() {
            goodSince = 0
            if poorSince == 0 { poorSince = now }
            if now - poorSince >= Self.flagOnS { calibrationFlag = true }
        } else {
            poorSince = 0
            if goodSince == 0 { goodSince = now }
            if now - goodSince >= Self.flagOffS { calibrationFlag = false }
        }
        return calibrationFlag
    }

    static func accuracyLabel(_ a: CMMagneticFieldCalibrationAccuracy?) -> String {
        switch a {
        case .some(.high): return "HIGH"
        case .some(.medium): return "MEDIUM"
        case .some(.low): return "LOW"
        case .some(.uncalibrated): return "UNCALIBRATED"
        default: return "WAITING"
        }
    }

    /// Current screen-to-world rotation (row-major 3×3; world x east, y north, z up), or nil before the
    /// first reading.
    func screenToWorld() -> [Double]? {
        guard let dm = mm.deviceMotion else { return nil }
        let m = dm.attitude.rotationMatrix
        let mRows: [[Double]] = [[m.m11, m.m12, m.m13], [m.m21, m.m22, m.m23], [m.m31, m.m32, m.m33]]
        let mT: [[Double]] = [[m.m11, m.m21, m.m31], [m.m12, m.m22, m.m32], [m.m13, m.m23, m.m33]]

        if matrixIsReferenceToDevice == nil {
            // Gravity in device axes is reference "down" (0, 0, −1) carried into the device frame.
            // reference → device: g = M·(0,0,−1) = −(third column); device → reference: −(third row).
            let g = dm.gravity
            let gLen = (g.x * g.x + g.y * g.y + g.z * g.z).squareRoot()
            if gLen > 0.5 {
                let gx = g.x / gLen, gy = g.y / gLen, gz = g.z / gLen
                func err(_ v: (Double, Double, Double)) -> Double {
                    let dx = gx + v.0, dy = gy + v.1, dz = gz + v.2
                    return (dx * dx + dy * dy + dz * dz).squareRoot()
                }
                let eCol = err((m.m13, m.m23, m.m33))
                let eRow = err((m.m31, m.m32, m.m33))
                if abs(eCol - eRow) > 0.3 { matrixIsReferenceToDevice = eCol < eRow }
            }
        }
        // A maps device (= screen) axes into the reference frame (x north, y west, z up).
        let a = (matrixIsReferenceToDevice ?? true) ? mT : mRows
        // Reference → app world: east = −west (−y), north = x, up = z.
        return [
            -a[1][0], -a[1][1], -a[1][2],
            a[0][0], a[0][1], a[0][2],
            a[2][0], a[2][1], a[2][2],
        ]
    }
}
