import CoreMotion
import SwiftUI

/// Brad's manifesto in full. The app links to it rather than bundling a copy that can fall behind.
let manifestoURL = "https://bradploeger.com/manifesto/"

/// Inset window for the selected target, styled like a G1000 traffic/info window. Not modal, so the view stays live.
struct DetailsWindow: View {
    @Environment(\.pfd) private var c
    @Environment(\.openURL) private var openURL
    let ac: Aircraft
    let enu: Enu?
    let now: Date
    /// Tallest the window may grow, points.
    let maxHeight: CGFloat
    let onClose: () -> Void

    var body: some View {
        let flight = Names.flight(ac.callsign)
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("TARGET").font(pfdFont(11, bold: false)).foregroundColor(c.text)
                Text(flight ?? ac.label).font(pfdFont(17)).foregroundColor(trafficColor(ac, selected: true, c))
                    .lineLimit(1).minimumScaleFactor(0.6)
                Spacer(minLength: 0)
                Softkey("CLR", action: onClose).frame(width: 64)
            }
            .padding(.leading, 10)
            .background(c.border.opacity(0.35))
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Names.type(ac)).font(pfdFont(15)).foregroundColor(c.text)
                    if flight == nil, let op = ac.operatorName {
                        Text(op.uppercased()).font(pfdFont(12, bold: false)).foregroundColor(c.text)
                    }
                    if let em = emergencyText {
                        Text(em).font(pfdFont(13)).foregroundColor(.black)
                            .padding(.horizontal, 6).padding(.vertical, 2).background(c.warning).padding(.top, 4)
                    }
                    if let enu {
                        HStack {
                            BigField(label: "DIST", value: Fmt.distShort(enu.groundDistM), c: c)
                            Spacer()
                            BigField(label: "AZ", value: azText(enu.bearingDeg), c: c)
                            Spacer()
                            BigField(label: "EL", value: Fmt.elLabel(Int(enu.elevationDeg.rounded())) + "°", c: c)
                        }
                        .padding(.vertical, 6)
                    }
                    DataRow(label: "ALT", value: ac.onGround ? "GROUND" : Fmt.alt(ac.altBaroFt ?? ac.altGeomFt), c: c)
                    if let g = ac.altGeomFt, ac.altBaroFt != nil, !ac.onGround { DataRow(label: "GPS ALT", value: Fmt.alt(g), c: c) }
                    DataRow(label: "VS", value: Fmt.vrate(ac.verticalRateFpm).uppercased(), c: c)
                    DataRow(label: "GS", value: Fmt.speed(ac.groundSpeedKt).uppercased(), c: c)
                    DataRow(label: "TRK", value: ac.trackDeg.map { "\(Fmt.deg($0)) \(Fmt.cardinal($0))" } ?? "---", c: c)
                    if flight != nil { DataRow(label: "CALL", value: ac.label, c: c) }
                    DataRow(label: "REG", value: ac.registration ?? "---", c: c)
                    DataRow(label: "TYPE", value: ac.typeCode ?? "---", c: c)
                    if let y = ac.year { DataRow(label: "BUILT", value: y, c: c) }
                    DataRow(label: "SQK", value: ac.squawk ?? "---", c: c)
                    DataRow(label: "ICAO", value: ac.hex.uppercased(), c: c)
                    DataRow(label: "SRC", value: Fmt.source(ac.source).uppercased(), c: c)
                    DataRow(label: "AGE", value: "\(max(0, Int(now.timeIntervalSince(ac.reportTime).rounded())))S", c: c)
                    if ac.military { DataRow(label: "FLAG", value: "MILITARY", c: c) }
                    // Opens the public tracker for this aircraft only. The link carries the aircraft's
                    // ICAO address, never the user's location.
                    Softkey("TRACK ON GLOBE.ADSB.LOL") {
                        if let url = URL(string: "https://globe.adsb.lol/?icao=\(ac.hex)") { openURL(url) }
                    }
                    .padding(.top, 6)
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
            }
        }
        .frame(maxHeight: maxHeight)
        .pfdPanel(c, highlight: c.selected)
    }

    private var emergencyText: String? {
        if ac.squawk == "7700" || ac.emergency == "general" { return "EMERGENCY 7700" }
        if ac.squawk == "7600" || ac.emergency == "nordo" { return "RADIO FAILURE 7600" }
        if ac.squawk == "7500" || ac.emergency == "unlawful" { return "UNLAWFUL INTERFERENCE 7500" }
        if let e = ac.emergency { return "EMERGENCY \(e.uppercased())" }
        return nil
    }

    private func azText(_ bearing: Double) -> String {
        let l = Fmt.azLabel(Int(bearing.rounded()))
        return (l.first?.isNumber ?? false) ? "\(l)°" : "\(l) \(Fmt.deg(bearing))"
    }
}

private struct BigField: View {
    let label: String
    let value: String
    let c: PfdColors
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).font(pfdFont(10, bold: false)).foregroundColor(c.text)
            Text(value).font(pfdFont(18)).foregroundColor(c.value)
        }
    }
}

private struct DataRow: View {
    let label: String
    let value: String
    let c: PfdColors
    var body: some View {
        HStack(spacing: 0) {
            Text(label).font(pfdFont(12, bold: false)).foregroundColor(c.text).frame(width: 72, alignment: .leading)
            Text(value).font(pfdFont(14)).foregroundColor(c.value)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 1)
    }
}

/// Nearest-traffic list, laid out like a G1000 NRST page.
struct NearbySheet: View {
    @Environment(\.pfd) private var c
    let items: [Projected]
    let selectedHex: String?
    let onPick: (String) -> Void

    private let cols: [(String, CGFloat)] = [("IDENT", 1.3), ("TYPE", 1), ("ALT", 1), ("DIST", 0.9), ("AZ / EL", 1.1)]

    var body: some View {
        let sorted = items.sorted { $0.enu.groundDistM < $1.enu.groundDistM }
        VStack(alignment: .leading, spacing: 0) {
            Text("NEAREST TRAFFIC").font(pfdFont(16)).foregroundColor(c.target)
            Text("SELECT A TARGET AND THE DISPLAY WILL POINT YOU TO IT").font(pfdFont(11, bold: false)).foregroundColor(c.text)
                .padding(.bottom, 8)
            GeometryReader { geo in
                let total: CGFloat = cols.reduce(0) { $0 + $1.1 }
                let unit = (geo.size.width - 12) / total
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        ForEach(cols.indices, id: \.self) { i in
                            Text(cols[i].0).font(pfdFont(11, bold: false)).foregroundColor(c.text)
                                .frame(width: unit * cols[i].1, alignment: .leading)
                        }
                    }
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(c.border.opacity(0.3))
                    if sorted.isEmpty {
                        Text("NO TRAFFIC IN RANGE").font(pfdFont(13)).foregroundColor(c.advisory).padding(16)
                    }
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(sorted) { p in row(p, unit: unit) }
                        }
                    }
                }
            }
        }
        .padding(12)
        .background(SheetBackground())
    }

    private func row(_ p: Projected, unit: CGFloat) -> some View {
        let ac = p.ac
        let sel = ac.hex == selectedHex
        return Button { onPick(ac.hex) } label: {
            HStack(spacing: 0) {
                cell(ac.label, 14, trafficColor(ac, selected: sel, c), unit * cols[0].1)
                cell(ac.typeCode ?? "---", 13, c.text, unit * cols[1].1)
                cell(ac.onGround ? "GND" : Fmt.altShort(ac.displayAltFt), 13, c.value, unit * cols[2].1)
                cell(Fmt.distShort(p.enu.groundDistM), 13, c.value, unit * cols[3].1)
                cell("\(Fmt.deg(p.enu.bearingDeg)) \(Fmt.elLabel(Int(p.enu.elevationDeg.rounded())))°", 13, c.value, unit * cols[4].1)
            }
            .padding(.horizontal, 6).padding(.vertical, 9)
            .overlay(Rectangle().stroke(sel ? c.selected : Color.clear, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func cell(_ s: String, _ size: CGFloat, _ color: Color, _ width: CGFloat) -> some View {
        Text(s).font(pfdFont(size)).foregroundColor(color).lineLimit(1).minimumScaleFactor(0.7)
            .frame(width: width, alignment: .leading)
    }
}

/// Range choices in Setup, in nautical miles.
private let rangePresets: [Double] = [5, 10, 15, 20, 30, 40, 55]

@MainActor
struct SettingsSheet: View {
    @Environment(\.pfd) private var c
    @ObservedObject var model: AppModel
    let onCompassHelp: () -> Void
    let onSight: () -> Void
    let onManifesto: () -> Void

    private var s: Settings { model.settings }

    private func update(_ change: (inout Settings) -> Void) {
        var v = model.settings
        change(&v)
        model.settings = v
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Text("SETUP").font(pfdFont(18)).foregroundColor(c.target)
                Text("SETTINGS ARE SAVED ON THIS PHONE ONLY AND NEVER SENT ANYWHERE.")
                    .font(pfdFont(11, bold: false)).foregroundColor(c.text.opacity(0.7))

                SectionTitle("STATUS")
                HStack {
                    Text("GPS ACCURACY").font(pfdFont(13)).foregroundColor(c.text)
                    Spacer()
                    let acc = model.user?.accuracyM
                    Text(acc.map { "±\(Int($0.rounded())) M" } ?? "NO FIX").font(pfdFont(13))
                        .foregroundColor(acc == nil || (acc ?? 0) > 200 ? c.advisory : c.value)
                }

                SectionTitle("TRAFFIC")
                Text("RANGE  \(Int(s.rangeNm.rounded()))NM").font(pfdFont(13)).foregroundColor(c.value)
                HStack(spacing: 4) {
                    ForEach(rangePresets, id: \.self) { r in
                        Softkey("\(Int(r))", active: Int(s.rangeNm.rounded()) == Int(r)) { update { $0.rangeNm = r } }
                    }
                }
                Text("HIDE TRAFFIC BELOW  " + (s.minElevationDeg <= 0 ? "OFF" : "\(Int(s.minElevationDeg.rounded()))°"))
                    .font(pfdFont(13)).foregroundColor(c.value)
                HStack(spacing: 4) {
                    ForEach(TrafficFilter.minElevationSteps, id: \.self) { e in
                        Softkey(e <= 0 ? "OFF" : "\(Int(e))°", active: s.minElevationDeg == e) { update { $0.minElevationDeg = e } }
                    }
                }
                Text("Leaves off aircraft lower in the sky than this, such as traffic near the horizon hidden behind buildings or trees. A selected aircraft still shows, and the NRST list shows everything.")
                    .font(pfdFont(11, bold: false)).foregroundColor(c.text.opacity(0.7)).fixedSize(horizontal: false, vertical: true)
                toggleRow("SHOW TRAFFIC ON THE GROUND", nil, isOn: s.showGround) { v in update { $0.showGround = v } }

                SectionTitle("DISPLAY SKIN")
                ForEach(Skin.allCases) { sk in
                    choiceRow(selected: sk.rawValue == s.skinId, action: { update { $0.skinId = sk.rawValue } }) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(sk.title.uppercased()).font(sk == .scope ? monoFont(14) : pfdFont(14)).foregroundColor(c.target)
                            Text(sk.blurb).font(pfdFont(11, bold: false)).foregroundColor(c.text.opacity(0.7))
                        }
                    }
                }

                SectionTitle("DISPLAY COLORS")
                ForEach(PfdPalettes.all, id: \.id) { p in
                    choiceRow(selected: p.id == s.paletteId, action: { update { $0.paletteId = p.id } }) {
                        HStack(spacing: 4) {
                            ForEach(Array([p.target, p.selected, p.value, p.advisory].enumerated()), id: \.offset) { item in
                                Rectangle().fill(item.element).frame(width: 14, height: 14)
                            }
                            Text(p.name.uppercased()).font(pfdFont(14)).foregroundColor(p.target).padding(.leading, 6)
                        }
                    }
                }

                SectionTitle("CALIBRATION")
                para("The most accurate way: sight the sun or moon. The app works out exactly where it is from your position and the time, and you line its marker up with the real one. This sets the compass and the scale.")
                Softkey("SIGHT THE SUN OR MOON", action: onSight)
                toggleRow("SHOW SUN AND MOON",
                          "Marks them in the main view. If a marker isn't on the real sun or moon, aircraft labels are off by the same amount: time to sight again.",
                          isOn: s.showSunMoon) { v in update { $0.showSunMoon = v } }
                toggleRow("ASK TO SIGHT WHEN THE APP OPENS", nil, isOn: s.askSightOnLaunch) { v in update { $0.askSightOnLaunch = v } }
                para("Or adjust by hand: point at an aircraft you can see. If its marker sits to one side, adjust the compass. If markers are right in the middle but drift apart toward the edges, adjust the scale.")
                Text("COMPASS  \(Fmt.signed0(s.headingOffsetDeg))°").font(pfdFont(13)).foregroundColor(c.value)
                Slider(value: Binding(get: { s.headingOffsetDeg }, set: { v in update { $0.headingOffsetDeg = v.rounded() } }), in: -30...30)
                    .tint(c.target)
                Text("SCALE  \(Fmt.fixed2(s.scale))×").font(pfdFont(13)).foregroundColor(c.value)
                Slider(value: Binding(get: { s.scale }, set: { v in update { $0.scale = (v * 100).rounded() / 100 } }), in: 0.75...1.35)
                    .tint(c.target)
                Softkey("HOW TO CALIBRATE THE COMPASS", action: onCompassHelp)
                Softkey("RESET CALIBRATION") { update { $0.headingOffsetDeg = 0; $0.scale = 1 } }

                SectionTitle("PRIVACY")
                para("Your exact location stays on this phone. To fetch traffic, the app sends only your area, rounded to 0.1° (about 11 km), to the Arkturis aircraft position forecaster. The forecaster gathers aircraft positions and flight plans from several public sources, including adsb.lol, and answers from its own data, so your request isn't passed on to them.")
                para("Each request also carries a code that proves it comes from SkyTag. It's a time-based code (TOTP) that changes every 30 seconds and is the same for every copy of the app at that moment, so it can't identify you or your phone. It only lets the forecaster spend its limited data budget on areas SkyTag users are looking at.")
                para("The app has no accounts, analytics, ads or crash reporting, and records nothing from the camera. The only thing it saves is these settings and your compass calibration, on this phone; they aren't sent anywhere or included in backups, and deleting the app deletes them.")
                Text("Positions come from volunteer ADS-B receivers and other public data and can be missing, delayed or wrong. Forecast paths are shown only for aircraft with flight-plan data; other aircraft are shown where they were last reported. Not for navigation.")
                    .font(pfdFont(12, bold: false)).foregroundColor(c.advisory).fixedSize(horizontal: false, vertical: true)
                SectionTitle("ABOUT")
                para("I built SkyTag on one belief: your personal data is not a product. My manifesto explains why, in full. —Brad Ploeger")
                Softkey("READ MY MANIFESTO  ›", action: onManifesto)
                Softkey("RESET ALL SETTINGS") { model.resetSettings() }.padding(.top, 10)
            }
            .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 32)
        }
        .background(SheetBackground())
    }

    private func para(_ t: String) -> some View {
        Text(t).font(pfdFont(12, bold: false)).foregroundColor(c.text).fixedSize(horizontal: false, vertical: true)
    }

    private func toggleRow(_ title: String, _ detail: String?, isOn: Bool, set: @escaping (Bool) -> Void) -> some View {
        Toggle(isOn: Binding(get: { isOn }, set: set)) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(pfdFont(13)).foregroundColor(c.text)
                if let detail {
                    Text(detail).font(pfdFont(11, bold: false)).foregroundColor(c.text.opacity(0.7)).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .tint(c.target)
    }

    private func choiceRow<Label: View>(selected: Bool, action: @escaping () -> Void, @ViewBuilder label: () -> Label) -> some View {
        Button(action: action) {
            HStack {
                label()
                Spacer()
                Text(selected ? "ACTIVE" : "").font(pfdFont(11)).foregroundColor(c.selected)
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(Color.black)
            .overlay(Rectangle().stroke(selected ? c.selected : c.border.opacity(0.5), lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// How to calibrate the compass, with the phone's own compass status shown live so you can see when it
/// has worked.
struct CompassHelpSheet: View {
    @Environment(\.pfd) private var c
    let orientation: OrientationTracker
    let onSight: () -> Void
    let onClose: () -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let acc = orientation.magAccuracy
            let poor = orientation.compassPoor()
            let statusColor: Color = (acc == .high && !poor) ? c.value : (poor ? c.warning : c.advisory)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text("CALIBRATING THE COMPASS").font(pfdFont(18)).foregroundColor(c.target)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("LIVE STATUS").font(pfdFont(10, bold: false)).foregroundColor(c.text)
                        Text("COMPASS  \(OrientationTracker.accuracyLabel(acc))").font(pfdFont(16)).foregroundColor(statusColor)
                        Text(poor ? "Still reading poorly. Keep going, or move somewhere else." : "Good. The advisory clears by itself.")
                            .font(pfdFont(12, bold: false)).foregroundColor(c.text)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .pfdPanel(c, highlight: statusColor)
                    step("1  GET AWAY FROM MAGNETS AND METAL",
                         "Take the phone out of any magnetic case, wallet or MagSafe mount, and keep it away from car dashboards, laptops, speakers, steel tables and railings. Indoors, steel framing and wiring throw compasses off, so go outside if you can.")
                    step("2  TRACE A FIGURE 8",
                         "Hold the phone and slowly draw a large figure 8 in the air, three or four times, rolling your wrist so the phone turns face-up, sideways and on end along the way. Take 10 to 15 seconds. Watch the live status above: you want MEDIUM or HIGH.")
                    step("3  IF IT WON'T CLEAR",
                         "Repeat the figure 8 somewhere else outside; a nearby car or buried pipe can be enough to spoil it. Also check Settings → Privacy & Security → Location Services → System Services → Compass Calibration is on.")
                    step("4  SIGHT THE SUN OR MOON",
                         "Once the compass reads well, sight the sun or moon to correct what's left. SkyTag works out exactly where it is, draws a marker there, and you drag the marker onto the real one. A second sighting near the edge of the screen sets the scale. Both are saved on this phone.")
                    Softkey("SIGHT THE SUN OR MOON", action: onSight)
                    Text("The advisory comes from the phone's own report of how well its compass is calibrated. It appears after 3 seconds of poor readings and clears after 1 second of good ones.")
                        .font(pfdFont(11, bold: false)).foregroundColor(c.text.opacity(0.7)).fixedSize(horizontal: false, vertical: true)
                    Softkey("CLOSE", action: onClose)
                }
                .padding(16)
            }
        }
        .background(SheetBackground())
    }

    private func step(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(pfdFont(13)).foregroundColor(c.value)
            Text(body).font(pfdFont(12, bold: false)).foregroundColor(c.text).fixedSize(horizontal: false, vertical: true)
        }
    }
}
