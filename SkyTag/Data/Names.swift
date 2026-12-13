import Foundation

/// Plain-English names for aircraft types and airlines, read from tables built into the app
/// (Resources/types.tsv and airlines.tsv), so looking one up never uses the network.
enum Names {
    private static let types: [String: String] = {
        var m: [String: String] = [:]
        for r in table("types") where r.count >= 2 { m[r[0]] = r[1] }
        return m
    }()

    /// Airline code → (name, true for airlines with public flight numbers / false for private-jet operators).
    private static let airlines: [String: (name: String, scheduled: Bool)] = {
        var m: [String: (name: String, scheduled: Bool)] = [:]
        for r in table("airlines") where r.count >= 3 { m[r[0]] = (r[1], r[2] == "1") }
        return m
    }()

    /// Emitter categories, for aircraft whose exact type isn't known.
    private static let categories: [String: String] = [
        "A1": "Light Aircraft", "A2": "Small Aircraft", "A3": "Large Aircraft", "A4": "Large Aircraft",
        "A5": "Heavy Aircraft", "A6": "High-Performance Aircraft", "A7": "Helicopter",
        "B1": "Glider", "B2": "Balloon or Airship", "B4": "Ultralight", "B6": "Drone",
    ]

    /// Reads both tables ahead of time, so the first tap on an aircraft doesn't wait for them.
    static func preload() {
        _ = types.count
        _ = airlines.count
    }

    /// "B738" → "Boeing 737-800 Narrow Body Jet". Falls back to the feed's description, then the size category.
    static func type(_ ac: Aircraft) -> String {
        if let t = ac.typeCode, let n = types[t.uppercased()] { return n }
        return ac.typeDescription ?? ac.category.flatMap { categories[$0] } ?? ac.typeCode ?? "Type not reported"
    }

    /// "DAL123" → "Delta Air Lines Flight 123", or nil when the callsign isn't a known operator's.
    /// Callsigns with letters in the number (BAW15K) and private-jet callsigns aren't public flight
    /// numbers, so those leave out "Flight".
    static func flight(_ callsign: String?) -> String? {
        guard let cs = callsign?.trimmingCharacters(in: .whitespaces).uppercased(), cs.count >= 4 else { return nil }
        let chars = Array(cs)
        let code = String(chars[0..<3])
        guard code.allSatisfy({ $0 >= "A" && $0 <= "Z" }) else { return nil }
        // Number part, as the regex 0*([0-9][0-9A-Z]*): skip leading zeros, but give back a zero if
        // what follows doesn't start with a digit ("UAL0" → "0").
        let tail = Array(chars[3...])
        guard tail.allSatisfy({ $0.isASCII && ($0.isNumber || ($0 >= "A" && $0 <= "Z")) }) else { return nil }
        let zeros = tail.prefix(while: { $0 == "0" }).count
        var number: String?
        for start in stride(from: zeros, through: 0, by: -1) where start < tail.count && tail[start].isNumber {
            number = String(tail[start...])
            break
        }
        guard let number else { return nil }
        guard let airline = airlines[code] else { return nil }
        return airline.scheduled && number.allSatisfy({ $0.isNumber }) ? "\(airline.name) Flight \(number)" : "\(airline.name) \(number)"
    }

    private static func table(_ name: String) -> [[String]] {
        guard let url = Bundle.main.url(forResource: name, withExtension: "tsv"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(whereSeparator: \.isNewline)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .map { $0.split(separator: "\t", omittingEmptySubsequences: false).map(String.init) }
    }
}
