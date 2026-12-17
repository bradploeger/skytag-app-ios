import XCTest
@testable import SkyTag

final class CoreTests: XCTestCase {
    func testCoarseCellNeverCarriesMoreThanOneDecimal() {
        var rng = SystemRandomNumberGenerator()
        let oneDecimal = try! NSRegularExpression(pattern: "^-?\\d{1,3}\\.\\d$")
        for _ in 0..<50_000 {
            let lat = Double.random(in: -90...90, using: &rng)
            let lon = Double.random(in: -180...180, using: &rng)
            let c = CoarseLocation.of(lat: lat, lon: lon)!
            for t in [c.latText, c.lonText] {
                XCTAssertEqual(oneDecimal.numberOfMatches(in: t, range: NSRange(t.startIndex..., in: t)), 1, t)
            }
            XCTAssertLessThanOrEqual(abs(c.lat - lat), 0.05 + 1e-9)
        }
    }

    func testCoarseCellEdgeCases() {
        XCTAssertEqual(CoarseLocation.of(lat: 40.6449, lon: -73.7781)!.latText, "40.6")
        XCTAssertEqual(CoarseLocation.of(lat: 40.6449, lon: -73.7781)!.lonText, "-73.8")
        XCTAssertEqual(CoarseLocation.of(lat: -0.04, lon: 0)!.latText, "0.0")   // no "-0.0"
        XCTAssertEqual(CoarseLocation.of(lat: 10, lon: 179.97)!.lonText, "180.0")
        XCTAssertEqual(CoarseLocation.of(lat: 10, lon: -179.97)!.lonText, "-180.0")
        XCTAssertEqual(CoarseLocation.of(lat: 89.99, lon: 0)!.latText, "90.0")
        XCTAssertNil(CoarseLocation.of(lat: .nan, lon: 0))
    }

    func testRequestRadiusCoversRangePlusCellOffset() {
        // Worst case: user in a cell corner looking the far way.
        let worstOffsetNm = hypot(0.05 * 60, 0.05 * 60)
        XCTAssertGreaterThanOrEqual(Double(AdsbClient.requestRadiusNm), Double(AdsbClient.maxRangeNm) + worstOffsetNm)
        XCTAssertGreaterThanOrEqual(CoarseLocation.maxOffsetNm, worstOffsetNm)
    }

    func testEnuOfPointsAroundObserver() {
        let f = EnuFrame(origin: GeoPoint(lat: 40, lon: -74, hM: 10))
        let up = f.toEnu(GeoPoint(lat: 40, lon: -74, hM: 1010))
        XCTAssertEqual(up.e, 0, accuracy: 1e-6); XCTAssertEqual(up.n, 0, accuracy: 1e-6); XCTAssertEqual(up.u, 1000, accuracy: 1e-6)
        let north = f.toEnu(GeoPoint(lat: 40.1, lon: -74, hM: 10))
        XCTAssertEqual(wrap180(north.bearingDeg), 0, accuracy: 0.01)
        XCTAssertEqual(north.groundDistM, 11_100, accuracy: 30)
        XCTAssertLessThan(north.u, 0)   // Earth curves away
        let east = f.toEnu(GeoPoint(lat: 40, lon: -73.9, hM: 10))
        XCTAssertEqual(east.bearingDeg, 90, accuracy: 0.1)
        // A plane 20 nm away at 35,000 ft is about 15 degrees up.
        let d = Geo.destination(lat: 40, lon: -74, bearingDeg: 45, distM: 20 * nmToM)
        let plane = f.toEnu(GeoPoint(lat: d.lat, lon: d.lon, hM: 35_000 * 0.3048))
        XCTAssertEqual(plane.bearingDeg, 45, accuracy: 0.2)
        XCTAssertEqual(plane.elevationDeg, 15, accuracy: 1)
    }

    func testRotationTurnsTrueIntoSensorFrame() {
        // Target due true north; frames differ by 10° → sensor bearing 350.
        XCTAssertEqual(Enu(e: 0, n: 1000, u: 0).rotatedBearing(10).bearingDeg, 350, accuracy: 1e-6)
    }

    // Phone upright in portrait, back camera facing north: screen x → east, y → up, z (toward user) → south.
    private let facingNorthUpright: [Double] = [
        1, 0, 0,
        0, 0, -1,
        0, 1, 0,
    ]

    func testProjectionStraightAheadIsCenter() {
        let p = Projector(rotation: facingNorthUpright, width: 1000, height: 2000, focal: 800)
        let sp = p.project(Enu(e: 0, n: 5000, u: 0))
        XCTAssertTrue(sp.onScreen)
        XCTAssertEqual(sp.x, 500, accuracy: 0.01); XCTAssertEqual(sp.y, 1000, accuracy: 0.01)
        let aim = p.aim()
        XCTAssertEqual(aim.bearing, 0, accuracy: 1e-6); XCTAssertEqual(aim.elevation, 0, accuracy: 1e-6)
    }

    func testProjectionRightAndUp() {
        let p = Projector(rotation: facingNorthUpright, width: 1000, height: 2000, focal: 800)
        let right = p.project(Enu(e: 1000, n: 5000, u: 0))
        XCTAssertEqual(right.x, 500 + 800 * 0.2, accuracy: 0.01); XCTAssertEqual(right.y, 1000, accuracy: 0.01)
        XCTAssertLessThan(p.project(Enu(e: 0, n: 5000, u: 1000)).y, 1000)
    }

    func testUnprojectInvertsProject() {
        let p = Projector(rotation: facingNorthUpright, width: 1000, height: 2000, focal: 800)
        let v = Enu(e: 700, n: 5000, u: 900)
        let sp = p.project(v)
        let back = p.unproject(sp.x, sp.y)
        XCTAssertEqual(back.bearingDeg, v.bearingDeg, accuracy: 1e-6)
        XCTAssertEqual(back.elevationDeg, v.elevationDeg, accuracy: 1e-6)
    }

    func testBehindIsOffScreenWithSensibleArrow() {
        let p = Projector(rotation: facingNorthUpright, width: 1000, height: 2000, focal: 800)
        let behindLeft = p.project(Enu(e: -1000, n: -5000, u: 0))
        XCTAssertFalse(behindLeft.onScreen)
        XCTAssertGreaterThan(abs(behindLeft.edgeAngle), Double.pi / 2)   // points left
    }

    func testPreviewFocal() {
        // 4:3 stream on a 390×844 portrait view: the long side shown is max(844, 390 × 4/3 = 520) = 844 pt.
        let f = Projector.focalForPreview(viewW: 390, viewH: 844, longSideFovDeg: 70, streamAspect: 4.0 / 3.0)
        XCTAssertEqual(f, 422 / tan(radians(35)), accuracy: 1e-9)
    }
}

final class TrafficFilterTests: XCTestCase {
    func testOwnAircraftOnlyWhileFlying() {
        let alongside = Enu(e: 100, n: 50, u: 20)
        XCTAssertTrue(TrafficFilter.isOwnAircraft(alongside, userSpeedMps: 230))     // cruising
        XCTAssertFalse(TrafficFilter.isOwnAircraft(alongside, userSpeedMps: 8))      // taxiing or at the terminal
        XCTAssertFalse(TrafficFilter.isOwnAircraft(alongside, userSpeedMps: nil))    // no GPS speed
        XCTAssertFalse(TrafficFilter.isOwnAircraft(Enu(e: 2000, n: 0, u: 0), userSpeedMps: 230))   // a mile away
        XCTAssertFalse(TrafficFilter.isOwnAircraft(Enu(e: 100, n: 0, u: 600), userSpeedMps: 230))  // 2,000 ft above
    }

    func testElevationCutoff() {
        // Newark approach: 1,500 ft up, 7 nm away ≈ 2.0° above the horizon.
        let approach = Enu(e: 0, n: 7 * 1852, u: 1500 * 0.3048)
        XCTAssertTrue(TrafficFilter.belowCutoff(approach, minElevationDeg: 3))
        XCTAssertFalse(TrafficFilter.belowCutoff(approach, minElevationDeg: 1))
        XCTAssertFalse(TrafficFilter.belowCutoff(approach, minElevationDeg: 0))   // off
        XCTAssertFalse(TrafficFilter.belowCutoff(Enu(e: 0, n: 3 * 1852, u: 3000 * 0.3048), minElevationDeg: 8))
    }
}
