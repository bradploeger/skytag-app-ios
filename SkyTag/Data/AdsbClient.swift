import Foundation

/// The app's only network call: "aircraft within R nm of this grid cell" from the Arkturis aircraft
/// position forecaster.
///
/// What the request carries, and nothing else:
///  - the cell centre, at 0.1-degree precision (it only accepts a `CoarseCell`);
///  - a fixed radius, identical for every user, so nearby users share the server's cache;
///  - a generic User-Agent naming the app, replacing iOS's default (which names the OS and network
///    library versions), and a fixed Accept-Language, replacing the phone's language list;
///  - `path=1`, the same for every user, which asks for forecast paths. Paths come for all aircraft at
///    once, so the service never learns which one the user tapped;
///  - an X-SkyTag-Auth header (`RequestAuth`): a TOTP code that is the same for every copy of the app
///    at any moment, so the server can tell SkyTag from bots without telling users apart;
///  - no cookies, identifiers, API keys or other query parameters.
/// Responses are not cached on the phone.
final class AdsbClient: NSObject, URLSessionTaskDelegate {
    enum FetchError: Error {
        /// The traffic service asked us to wait this many seconds before trying again.
        case retryLater(seconds: Int)
        case http(Int)
        case badResponse
    }

    static let baseURL = "https://ads-b.arkturis.com"
    static let userAgent = "SkyTag/1"
    /// Aircraft without a forecast are shown at their last real position for at most this long, s.
    static let observedMaxS = 120.0
    /// Largest viewing range offered in the app, nm.
    static let maxRangeNm = 55
    /// Fixed request radius: the largest range plus the worst-case distance from the user to the cell centre.
    static let requestRadiusNm = Int((Double(maxRangeNm) + CoarseLocation.maxOffsetNm).rounded(.up))

    private let authSecretHex: String
    private lazy var session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.urlCache = nil
        cfg.httpCookieStorage = nil
        cfg.httpShouldSetCookies = false
        cfg.timeoutIntervalForRequest = 8
        cfg.timeoutIntervalForResource = 12
        return URLSession(configuration: cfg, delegate: self, delegateQueue: nil)
    }()

    init(authSecretHex: String) {
        self.authSecretHex = authSecretHex
    }

    func fetch(_ cell: CoarseCell) async throws -> [Aircraft] {
        guard let url = URL(string: "\(Self.baseURL)/v2/point/\(cell.latText)/\(cell.lonText)/\(Self.requestRadiusNm)?path=1") else {
            throw FetchError.badResponse
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("en", forHTTPHeaderField: "Accept-Language")
        if let auth = RequestAuth.headerValue(secretHex: authSecretHex, date: Date()) {
            req.setValue(auth, forHTTPHeaderField: RequestAuth.header)
        }
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw FetchError.badResponse }
        if http.statusCode == 429 || http.statusCode == 503 {
            // The server (or the feed behind it) is out of quota and says when to come back.
            let wait = (http.value(forHTTPHeaderField: "Retry-After")).flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            throw FetchError.retryLater(seconds: wait ?? 60)
        }
        guard http.statusCode == 200 else { throw FetchError.http(http.statusCode) }
        // When the feeds are down the server may answer with a recent cached copy; its Age header says how old.
        let age = (http.value(forHTTPHeaderField: "Age")).flatMap { Int($0.trimmingCharacters(in: .whitespaces)) } ?? 0
        let received = Date().addingTimeInterval(-Double(min(max(age, 0), 60)))
        return try Self.parse(data, receivedAt: received)
    }

    /// Never follow redirects: the request must only ever go to the forecaster.
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    // MARK: - Parsing

    static func parse(_ data: Data, receivedAt: Date) throws -> [Aircraft] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw FetchError.badResponse }
        guard let arr = root["ac"] as? [Any] else { return [] }
        var out: [Aircraft] = []
        out.reserveCapacity(arr.count)
        for item in arr {
            guard let a = item as? [String: Any],
                  let lat = num(a, "lat"), let lon = num(a, "lon"), let hex = str(a, "hex") else { continue }
            let seenPos = num(a, "seen_pos") ?? num(a, "seen") ?? 0
            // "forecast": a position for right now along FAA route data (its last real report may be
            // older). Anything else is a real report as of seen_pos, shown only while it is recent.
            let forecast = str(a, "type") == "forecast"
            if !forecast && seenPos > observedMaxS { continue }
            let reportTime = receivedAt.addingTimeInterval(-seenPos)
            let baroRaw = a["alt_baro"]
            let onGround = (baroRaw as? String)?.lowercased() == "ground"
            let baroFt: Int? = (baroRaw is String) ? nil : num(a, "alt_baro").map { Int($0) }
            let flags = num(a, "dbFlags").map { Int($0) } ?? 0
            let emergency = str(a, "emergency")
            out.append(Aircraft(
                hex: hex.hasPrefix("~") ? String(hex.dropFirst()) : hex,
                callsign: str(a, "flight"),
                registration: str(a, "r"),
                typeCode: str(a, "t"),
                typeDescription: str(a, "desc"),
                operatorName: str(a, "ownOp"),
                year: str(a, "year"),
                category: str(a, "category"),
                lat: lat,
                lon: lon,
                altGeomFt: num(a, "alt_geom").map { Int($0) },
                altBaroFt: baroFt,
                onGround: onGround,
                groundSpeedKt: num(a, "gs"),
                trackDeg: num(a, "track") ?? num(a, "true_heading"),
                verticalRateFpm: (num(a, "baro_rate") ?? num(a, "geom_rate")).map { Int($0) },
                squawk: str(a, "squawk"),
                emergency: emergency == "none" ? nil : emergency,
                source: str(a, "type"),
                military: (flags & 1) != 0,
                positionTime: forecast ? receivedAt : reportTime,
                reportTime: reportTime,
                path: (forecast && !onGround) ? parsePath(a) : []
            ))
        }
        // The feed occasionally lists an aircraft twice (e.g. ADS-B and MLAT); keep the freshest.
        var byHex: [String: Aircraft] = [:]
        for ac in out {
            if let cur = byHex[ac.hex], cur.reportTime >= ac.reportTime { continue }
            byHex[ac.hex] = ac
        }
        var seen = Set<String>()
        return out.compactMap { ac in seen.insert(ac.hex).inserted ? byHex[ac.hex] : nil }
    }

    /// "path": [[seconds from now, lat, lon, alt ft, ...], ...], cut off at the expected landing time if there is one.
    private static func parsePath(_ a: [String: Any]) -> [PathPoint] {
        guard let arr = a["path"] as? [Any] else { return [] }
        let landsIn = (a["forecast"] as? [String: Any]).flatMap { num($0, "arrive_s") }
        var out: [PathPoint] = []
        for item in arr {
            guard let p = item as? [Any], p.count >= 4 else { continue }
            let v = (0..<4).map { i -> Double in (p[i] as? NSNumber)?.doubleValue ?? .nan }
            let lastT = out.last?.tS ?? 0
            if v.contains(where: { !$0.isFinite }) || v[0] <= lastT { continue }
            let pt = PathPoint(tS: v[0], lat: v[1], lon: v[2], altFt: v[3])
            if let landsIn, pt.tS >= landsIn {
                let from = out.last ?? PathPoint(tS: 0, lat: num(a, "lat") ?? pt.lat, lon: num(a, "lon") ?? pt.lon,
                                                 altFt: num(a, "alt_baro") ?? pt.altFt)
                let f = min(max((landsIn - from.tS) / (pt.tS - from.tS), 0), 1)
                if landsIn > from.tS {
                    out.append(PathPoint(tS: landsIn, lat: from.lat + (pt.lat - from.lat) * f,
                                         lon: from.lon + (pt.lon - from.lon) * f, altFt: from.altFt + (pt.altFt - from.altFt) * f))
                }
                break
            }
            out.append(pt)
        }
        return out
    }

    private static func str(_ a: [String: Any], _ key: String) -> String? {
        let s: String?
        switch a[key] {
        case let v as String: s = v
        case let v as NSNumber where CFGetTypeID(v) != CFBooleanGetTypeID(): s = v.stringValue
        default: s = nil
        }
        guard let t = s?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        return t
    }

    private static func num(_ a: [String: Any], _ key: String) -> Double? {
        guard let v = a[key] as? NSNumber, CFGetTypeID(v) != CFBooleanGetTypeID() else { return nil }
        let d = v.doubleValue
        return d.isFinite ? d : nil
    }
}
