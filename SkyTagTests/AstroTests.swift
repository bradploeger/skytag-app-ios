import XCTest
@testable import SkyTag

/// Checks against the worked examples in Meeus, Astronomical Algorithms (2nd ed.).
final class AstroTests: XCTestCase {
    func testMoonExample47a() {
        let m = Astro.moonEcliptic(2448724.5)
        XCTAssertEqual(m.lon, 133.162655, accuracy: 0.01)
        XCTAssertEqual(m.lat, -3.229126, accuracy: 0.01)
        XCTAssertEqual(m.distKm, 368409.7, accuracy: 50)
    }

    func testSunExample25a() {
        let eq = Astro.sunEquatorial(2448908.5)
        XCTAssertEqual(eq.raDeg, 198.38083, accuracy: 0.01)
        XCTAssertEqual(eq.decDeg, -7.78507, accuracy: 0.01)
        XCTAssertEqual(eq.distKm, 0.99766 * 149_597_870.7, accuracy: 2000)
    }

    func testSiderealTimeExample12a() {
        XCTAssertEqual(Astro.gmstDeg(2446895.5), 197.693195, accuracy: 0.001)
    }

    func testMoonPhaseExample48a() {
        let k = Astro.moonPhase(sun: Astro.sunEquatorial(2448724.5), moon: Astro.moonEquatorial(2448724.5)).k
        XCTAssertEqual(k, 0.6786, accuracy: 0.01)
    }

    func testEquinoxNoonSunOverNewYork() {
        // About local solar noon on the March 2026 equinox: due south, ~49° up at 40.7° N.
        let date = ISO8601DateFormatter().date(from: "2026-03-20T17:04:00Z")!
        let s = Astro.sight(.sun, at: date, lat: 40.7484, lon: -73.9857, heightM: 10)
        XCTAssertEqual(s.azimuthDeg, 180, accuracy: 2)
        XCTAssertEqual(s.elevationDeg, 49.3, accuracy: 1)
        XCTAssertTrue((0.52...0.55).contains(s.diameterDeg))
    }

    func testMoonSizeAndPhaseInRange() {
        let date = ISO8601DateFormatter().date(from: "2026-12-12T00:00:00Z")!
        let s = Astro.sight(.moon, at: date, lat: 40.7484, lon: -73.9857, heightM: 10)
        XCTAssertTrue((0.48...0.57).contains(s.diameterDeg))
        XCTAssertTrue((0.0...1.0).contains(s.illuminated))
    }
}

final class CalibrationTests: XCTestCase {
    func testHeadingOffsetFromSighting() {
        // Sun truly at 200°, frames differ by −13°, the sun's spot reads 210° in the sensor frame: needs +3°.
        XCTAssertEqual(Calibration.headingOffset(trueAzDeg: 200, sensorBearingDeg: 210, declinationDeg: -13), 3, accuracy: 1e-9)
        XCTAssertEqual(Calibration.headingOffset(trueAzDeg: 1, sensorBearingDeg: 3, declinationDeg: 0), -2, accuracy: 1e-9)
        XCTAssertEqual(Calibration.headingOffset(trueAzDeg: 359, sensorBearingDeg: 357, declinationDeg: 0), 2, accuracy: 1e-9)
    }

    func testScaleFromEdgeSighting() {
        XCTAssertEqual(Calibration.scale(current: 1, predicted: 400, actual: 440, minDistance: 100)!, 1.1, accuracy: 1e-9)
        XCTAssertNil(Calibration.scale(current: 1, predicted: 50, actual: 60, minDistance: 100))
        XCTAssertNil(Calibration.scale(current: 1, predicted: 400, actual: -40, minDistance: 100))
    }
}
