import XCTest
@testable import SkyTag

private let t0 = Date(timeIntervalSince1970: 100)   // "received at" for the parser tests

private func parse(_ json: String, receivedAt: Date = t0) -> [Aircraft] {
    try! AdsbClient.parse(Data(json.utf8), receivedAt: receivedAt)
}

final class ParserTests: XCTestCase {
    private let sample = """
    {"now":1764470000000,"total":4,"ac":[
      {"hex":"a1b2c3","type":"adsb_icao","flight":"DAL123  ","r":"N123DL","t":"A321","desc":"AIRBUS A-321",
       "ownOp":"DELTA AIR LINES INC","year":"2018","alt_baro":35000,"alt_geom":35550,"gs":452.1,"track":271.4,
       "baro_rate":-64,"squawk":"3421","emergency":"none","category":"A3","lat":40.71,"lon":-73.9,"seen_pos":1.5,"seen":0.4},
      {"hex":"~2c0f1e","type":"tisb_trackfile","alt_baro":"ground","gs":12,"lat":40.64,"lon":-73.78,"seen_pos":3,"flight":null},
      {"hex":"ae1234","dbFlags":1,"alt_baro":12000,"lat":40.8,"lon":-74.1,"seen_pos":150},
      {"hex":"nopos","alt_baro":5000}
    ]}
    """

    func testParsesFeed() {
        let list = parse(sample)
        XCTAssertEqual(list.count, 2)   // stale and position-less entries dropped
        let d = list[0]
        XCTAssertEqual(d.callsign, "DAL123")
        XCTAssertEqual(d.registration, "N123DL")
        XCTAssertEqual(d.typeDescription, "AIRBUS A-321")
        XCTAssertEqual(d.altBaroFt, 35000)
        XCTAssertEqual(d.altGeomFt, 35550)
        XCTAssertNil(d.emergency)
        XCTAssertEqual(d.positionTime.timeIntervalSince1970, 98.5, accuracy: 1e-9)
        let g = list[1]
        XCTAssertEqual(g.hex, "2c0f1e")
        XCTAssertTrue(g.onGround)
        XCTAssertNil(g.altBaroFt)
        XCTAssertNil(g.callsign)
        XCTAssertNil(g.displayAltFt)
    }

    func testKeepsFreshestDuplicate() {
        let json = """
        {"ac":[{"hex":"a1","lat":40,"lon":-74,"seen_pos":20,"flight":"OLD"},{"hex":"a1","lat":40.1,"lon":-74,"seen_pos":2,"flight":"NEW"}]}
        """
        let list = parse(json)
        XCTAssertEqual(list.count, 1)
        XCTAssertEqual(list[0].callsign, "NEW")
    }
}

final class ForecastTests: XCTestCase {
    private func one(_ extra: String) -> Aircraft {
        parse("""
        {"ac":[{"hex":"a1b2c3","flight":"DAL123","t":"B738","alt_baro":10000,"gs":360,"track":90,"baro_rate":0,
            "lat":40.0,"lon":-74.0,"seen_pos":25\(extra)}]}
        """)[0]
    }

    private func at(_ s: Double) -> Date { Date(timeIntervalSince1970: s) }

    func testForecastPositionIsCurrent() {
        let a = one(#","type":"forecast","path":[[60,40.1,-74.0,11000,0.5],[400,40.5,-74.0,11000,2.0]]"#)
        XCTAssertEqual(a.positionTime, at(100))   // not moved back by seen_pos
        XCTAssertEqual(a.reportTime, at(75))
        let p = a.position(at: at(130), userHeightM: 0, geoidSepM: 0)   // 30 s later: halfway to the first point
        XCTAssertEqual(p.lat, 40.05, accuracy: 1e-9); XCTAssertEqual(p.lon, -74.0, accuracy: 1e-9)
        XCTAssertEqual(p.hM, 10_500 * 0.3048, accuracy: 1e-6)
    }

    func testFiveMinutesAhead() {
        let a = one(#","type":"forecast","path":[[60,40.1,-74.0,11000,0.5],[400,40.44,-74.0,11000,2.0]]"#)
        let line = a.pathAhead(now: at(100), userHeightM: 0, geoidSepM: 0)
        XCTAssertEqual(line.count, 31)   // now, then every 10 s for 5 minutes
        XCTAssertEqual(line[0].lat, 40.0, accuracy: 1e-9)
        XCTAssertEqual(line[6].lat, 40.1, accuracy: 1e-9)   // the 1-minute mark
        XCTAssertEqual(line[30].lat, 40.34, accuracy: 1e-9)
    }

    func testLineEndsAtLanding() {
        let a = one(#","type":"forecast","forecast":{"arrive_s":90},"path":[[60,40.1,-74.0,5000,1],[120,40.2,-74.0,0,1],[180,40.2,-74.0,0,1]]"#)
        let line = a.pathAhead(now: at(100), userHeightM: 0, geoidSepM: 0)
        XCTAssertEqual(line.last!.lat, 40.15, accuracy: 1e-9)
        XCTAssertEqual(line.count, 10)
        let soon = one(#","type":"forecast","forecast":{"arrive_s":-20},"path":[[4,40.1,-74.0,0,1]]"#)
        XCTAssertTrue(soon.path.isEmpty)
    }

    func testNoStraightLineWithoutForecast() {
        // Without FAA route data there is no forecast: no line ahead, and the aircraft stays where it was seen.
        let a = one(#","type":"observed""#)
        XCTAssertTrue(a.pathAhead(now: at(75), userHeightM: 0, geoidSepM: 0).isEmpty)
        let p = a.position(at: at(160), userHeightM: 0, geoidSepM: 0)   // 85 s after the report, at 360 kt
        XCTAssertEqual(p.lat, 40.0, accuracy: 1e-12); XCTAssertEqual(p.lon, -74.0, accuracy: 1e-12)
        XCTAssertEqual(p.hM, 10_000 * 0.3048, accuracy: 1e-6)
    }

    func testObservedOnlyWhileRecent() {
        let fresh = #"{"hex":"a1","type":"observed","lat":40.0,"lon":-74.0,"seen_pos":110}"#
        let old = #"{"hex":"a2","type":"observed","lat":40.0,"lon":-74.0,"seen_pos":130}"#
        let routed = #"{"hex":"a3","type":"forecast","lat":40.0,"lon":-74.0,"seen_pos":700,"path":[[60,40.1,-74.0,11000]]}"#
        let got = Set(parse("{\"ac\":[\(fresh),\(old),\(routed)]}").map(\.hex))
        XCTAssertEqual(got, ["a1", "a3"])   // a forecast is kept however old its last report
    }

    func testNames() {
        XCTAssertEqual(Names.type(one("")), "Boeing 737-800 Narrow Body Jet")
        XCTAssertEqual(Names.flight("DAL123"), "Delta Air Lines Flight 123")
        XCTAssertEqual(Names.flight("UAL0012"), "United Airlines Flight 12")
        XCTAssertEqual(Names.flight("BAW15K"), "British Airways 15K")
        XCTAssertEqual(Names.flight("EJA857"), "NetJets 857")
        XCTAssertNil(Names.flight("N52CM")); XCTAssertNil(Names.flight("ZZZ9")); XCTAssertNil(Names.flight(nil))
    }
}

final class RequestAuthTests: XCTestCase {
    func testRfc6238Vectors() {
        // RFC 6238 Appendix B, SHA1, secret "12345678901234567890", 8 digits
        let key = Data("12345678901234567890".utf8)
        let cases: [(Int64, String)] = [(59, "94287082"), (1111111109, "07081804"), (1111111111, "14050471"),
                                        (1234567890, "89005924"), (2000000000, "69279037"), (20000000000, "65353130")]
        for (t, code) in cases { XCTAssertEqual(RequestAuth.totp(key: key, step: t / 30), code, "t=\(t)") }
    }

    func testHeaderMatchesServer() {
        // Same value the server's feed_server.totp() gives for this key and time (and the Android app).
        let hex = (0..<32).map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(RequestAuth.headerValue(secretHex: hex, date: Date(timeIntervalSince1970: 1_800_000_015)), "v1.01173504")
        XCTAssertEqual(RequestAuth.headerValue(secretHex: hex, date: Date(timeIntervalSince1970: 1_800_000_000)), "v1.01173504")
    }

    func testNoSecretNoHeader() {
        XCTAssertNil(RequestAuth.headerValue(secretHex: "", date: Date(timeIntervalSince1970: 0)))
        XCTAssertNil(RequestAuth.headerValue(secretHex: "not hex at all, not hex at all!!", date: Date(timeIntervalSince1970: 0)))
    }
}

final class SettingsTests: XCTestCase {
    func testRoundTrip() throws {
        var s = Settings()
        s.rangeNm = 40; s.scale = 1.12; s.headingOffsetDeg = -7; s.showGround = true
        s.paletteId = "night"; s.skinId = "scope"; s.showSunMoon = false; s.askSightOnLaunch = false; s.minElevationDeg = 3
        let back = try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(back, s)
    }

    func testMissingOrWrongTypesFallBack() throws {
        XCTAssertEqual(try JSONDecoder().decode(Settings.self, from: Data("{}".utf8)), Settings())
        let bad = #"{"range_nm":"far","show_ground":"yes","skin":7}"#
        XCTAssertEqual(try JSONDecoder().decode(Settings.self, from: Data(bad.utf8)), Settings())
    }

    func testOutOfRangeIsClamped() throws {
        let s = try JSONDecoder().decode(Settings.self, from: Data(#"{"range_nm":500,"scale":0.1,"heading_offset_deg":-90}"#.utf8))
        XCTAssertEqual(s.rangeNm, 55); XCTAssertEqual(s.scale, 0.75); XCTAssertEqual(s.headingOffsetDeg, -30)
    }

    func testStoreSavesAndClears() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = SettingsStore(directory: dir)
        XCTAssertNil(store.load())
        var s = Settings(); s.rangeNm = 10
        try store.save(s)
        XCTAssertEqual(store.load(), s)
        let excluded = try dir.appendingPathComponent("settings.json").resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup
        XCTAssertEqual(excluded, true)
        store.clear()
        XCTAssertNil(store.load())
    }
}

final class FormatTests: XCTestCase {
    func testAltitudes() {
        XCTAssertEqual(Fmt.altShort(35_000), "FL350")
        XCTAssertEqual(Fmt.altShort(17_980), "FL180")
        XCTAssertEqual(Fmt.altShort(18_960), "FL190")
        XCTAssertEqual(Fmt.altShort(4_470), "4,500")
        XCTAssertEqual(Fmt.altShort(nil), "---")
    }

    func testLabels() {
        XCTAssertEqual(Fmt.azLabel(0), "N"); XCTAssertEqual(Fmt.azLabel(360), "N"); XCTAssertEqual(Fmt.azLabel(-90), "W")
        XCTAssertEqual(Fmt.azLabel(10), "010"); XCTAssertEqual(Fmt.azLabel(-10), "350")
        XCTAssertEqual(Fmt.elLabel(20), "+20"); XCTAssertEqual(Fmt.elLabel(0), "0"); XCTAssertEqual(Fmt.elLabel(-10), "\u{2212}10")
        XCTAssertEqual(Fmt.trendArrow(800), " ↑"); XCTAssertEqual(Fmt.trendArrow(200), ""); XCTAssertEqual(Fmt.trendArrow(-1500), " ↓")
        XCTAssertEqual(Fmt.distShort(4.2 * 1852), "4.2NM"); XCTAssertEqual(Fmt.distShort(23.4 * 1852), "23NM")
    }
}
