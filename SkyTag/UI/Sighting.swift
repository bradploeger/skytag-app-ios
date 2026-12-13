import SwiftUI

/// Compass calibration by sighting the Sun or Moon. The app draws the body where the compass says it
/// should be, at its true size and (for the Moon) phase; you drag that marker onto the real one in the
/// camera view and press SET. A second sighting with the body in a target circle near the top or
/// bottom edge sets the scale.
@MainActor
final class SightingSession: ObservableObject {
    enum Step { case heading, scale, done }

    @Published var body: Astro.Body
    @Published var step: Step = .heading
    /// How far the user has dragged the marker from its predicted spot, in points.
    @Published var drag: CGSize = .zero
    /// Drag offset when the current gesture began.
    var dragBase: CGSize = .zero
    @Published var message: String?
    let before: Settings

    init(body: Astro.Body, before: Settings) {
        self.body = body
        self.before = before
    }

    func resetDrag() {
        drag = .zero
        dragBase = .zero
    }

    var bodyWord: String { body == .sun ? "sun" : "moon" }
    var bodyName: String { body == .sun ? "SUN" : "MOON" }
}

/// What the overlay last drew for a sighting, so a SET press can be turned into corrections.
struct SightFrame {
    let sight: Astro.Sighting
    /// Screen point where the body is drawn before dragging (nil when it's behind the camera).
    let predicted: CGPoint?
    let projector: Projector
    let declinationDeg: Double
    let width: Double
    let height: Double
}

/// Where to put the body for the scale sighting, as a fraction of half the screen height from centre.
let scaleTargetFrac = 0.7

/// Draws the sighting marker: true-size disc with phase, a ring to find it by, and a centre crosshair.
@MainActor
func drawSighting(
    _ ctx: GraphicsContext, _ ink: Ink, _ session: SightingSession, _ sf: SightFrame, sunDir: Enu?,
    toSensor: Double, pxPerDeg: Double, c: PfdColors, size: CGSize
) {
    let W = Double(size.width), H = Double(size.height)
    let cx = W / 2, cy = H / 2
    // Crosshair at the centre while sighting, on every skin.
    var cross = Path()
    for (dx, dy) in [(1.0, 0.0), (-1.0, 0.0), (0.0, 1.0), (0.0, -1.0)] {
        cross.move(to: CGPoint(x: cx + dx * 5, y: cy + dy * 5))
        cross.addLine(to: CGPoint(x: cx + dx * 14, y: cy + dy * 14))
    }
    ctx.stroke(cross, with: .color(c.boresight), lineWidth: 1.5)

    let col = c.selected
    let name = session.bodyName
    guard let p0 = sf.predicted else {
        let t = ink.resolve("\(name) IS BEHIND YOU", monoFont(13), c.advisory)
        let ts = ink.size(t)
        ink.draw(t, topLeft: CGPoint(x: cx - ts.w / 2, y: cy + 30))
        return
    }
    let px = Double(p0.x) + Double(session.drag.width)
    let py = Double(p0.y) + Double(session.drag.height)
    let onScreen = px >= 0 && px <= W && py >= 0 && py <= H
    if !onScreen {
        // Arrow at the edge pointing toward the body.
        let ang = atan2(py - cy, px - cx)
        let ex = cx + cos(ang) * (W / 2 - 40)
        let ey = cy + sin(ang) * (H / 2 - 60)
        let ca = cos(ang), sa = sin(ang)
        func rot(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: ex + x * ca - y * sa, y: ey + x * sa + y * ca) }
        var tri = Path()
        tri.move(to: rot(16, 0)); tri.addLine(to: rot(-8, -11)); tri.addLine(to: rot(-8, 11)); tri.closeSubpath()
        ctx.fill(tri, with: .color(col))
        let t = ink.resolve(name, monoFont(12), col)
        let ts = ink.size(t)
        ink.draw(t, topLeft: CGPoint(x: ex - ts.w / 2, y: ey + 14))
        return
    }
    if session.step == .scale { drawScaleTargets(ctx, ink, markerX: px, markerY: py, name: name, c: c, W: W, H: H) }
    drawBody(ctx, ink, x: px, y: py, p0x: Double(p0.x), p0y: Double(p0.y), sight: sf.sight, sunDir: sunDir,
             toSensor: toSensor, projector: sf.projector, pxPerDeg: pxPerDeg, col: col, ring: 22, label: name, labelSize: 11)
}

/// Two dashed target circles, above and below the centre, for the scale step. The one the marker is in turns green.
private func drawScaleTargets(_ ctx: GraphicsContext, _ ink: Ink, markerX: Double, markerY: Double, name: String,
                              c: PfdColors, W: Double, H: Double) {
    let cx = W / 2, cy = H / 2
    let r = 30.0
    for sgn in [-1.0, 1.0] {
        let tx = cx, ty = cy + sgn * scaleTargetFrac * H / 2
        let on = hypot(markerX - tx, markerY - ty) <= r
        let col = on ? c.value : c.boresight
        let circle = Path(ellipseIn: CGRect(x: tx - r, y: ty - r, width: 2 * r, height: 2 * r))
        ctx.stroke(circle, with: .color(Color.black.opacity(0.45)), lineWidth: 3.5)
        ctx.stroke(circle, with: .color(col), style: StrokeStyle(lineWidth: 2, dash: on ? [] : [7, 5]))
        ctx.fill(Path(ellipseIn: CGRect(x: tx - 2, y: ty - 2, width: 4, height: 4)), with: .color(col))
        let t = ink.resolve(on ? "ON TARGET" : "PUT THE \(name) HERE", monoFont(11), col)
        let ts = ink.size(t)
        let top = sgn < 0 ? ty + r + 4 : ty - r - 4 - ts.h
        ink.draw(t, topLeft: CGPoint(x: tx - ts.w / 2, y: top))
    }
}

/// The body at its true size (and, for the Moon, phase and tilt) at (x, y), with a finder ring and
/// label. (p0x, p0y) is where the body itself projects, used to orient the Moon's lit side.
func drawBody(
    _ ctx: GraphicsContext, _ ink: Ink, x: Double, y: Double, p0x: Double, p0y: Double, sight: Astro.Sighting,
    sunDir: Enu?, toSensor: Double, projector: Projector, pxPerDeg: Double, col: Color, ring: Double,
    label: String, labelSize: CGFloat
) {
    let r = max(sight.diameterDeg / 2 * pxPerDeg, 1.5)
    if sight.body == .moon {
        let limb = brightLimbAngle(sight, projector: projector, sunDir: sunDir, toSensor: toSensor, moonX: p0x, moonY: p0y)
        drawPhase(ctx, x: x, y: y, r: r, illuminated: sight.illuminated, limbAngle: limb, lit: col)
    } else {
        ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)), with: .color(col))
    }
    let ringPath = Path(ellipseIn: CGRect(x: x - ring, y: y - ring, width: 2 * ring, height: 2 * ring))
    ctx.stroke(ringPath, with: .color(Color.black.opacity(0.45)), lineWidth: 3.5)
    ctx.stroke(ringPath, with: .color(col), lineWidth: 1.5)
    var ticks = Path()
    for (dx, dy) in [(1.0, 0.0), (-1.0, 0.0), (0.0, 1.0), (0.0, -1.0)] {
        ticks.move(to: CGPoint(x: x + dx * (ring + 3), y: y + dy * (ring + 3)))
        ticks.addLine(to: CGPoint(x: x + dx * (ring + 10), y: y + dy * (ring + 10)))
    }
    ctx.stroke(ticks, with: .color(col), lineWidth: 1.5)
    let t = ink.resolve(label, monoFont(labelSize), col)
    let ts = ink.size(t)
    ink.draw(t, topLeft: CGPoint(x: x + ring + 6, y: y - ring - ts.h / 2))
}

/// Sun and Moon in the main view (Setup → SHOW SUN AND MOON), drawn where the compass puts them. If the
/// marker isn't on the real disc, the compass needs calibrating, and aircraft labels will be off by the
/// same amount.
func drawSkyBodies(
    _ ctx: GraphicsContext, _ ink: Ink, date: Date, user u: UserPosition, projector: Projector,
    toSensor: Double, pxPerDeg: Double, c: PfdColors
) {
    let sun = Astro.sight(.sun, at: date, lat: u.lat, lon: u.lon, heightM: u.heightM)
    let moon = Astro.sight(.moon, at: date, lat: u.lat, lon: u.lon, heightM: u.heightM)
    for b in [sun, moon] where b.elevationDeg >= -1 {
        let sp = projector.project(b.dir.rotatedBearing(toSensor))
        guard sp.onScreen else { continue }
        let isSun = b.body == .sun
        drawBody(ctx, ink, x: sp.x, y: sp.y, p0x: sp.x, p0y: sp.y, sight: b, sunDir: isSun ? nil : sun.dir,
                 toSensor: toSensor, projector: projector, pxPerDeg: pxPerDeg, col: isSun ? c.advisory : c.text,
                 ring: 14, label: isSun ? "SUN" : "MOON", labelSize: 10)
    }
}

/// Screen angle (radians, from +x toward +y down) from the Moon toward the Sun along the sky.
private func brightLimbAngle(_ sight: Astro.Sighting, projector: Projector, sunDir: Enu?, toSensor: Double,
                             moonX: Double, moonY: Double) -> Double {
    guard let s = sunDir else { return 0 }
    let m = sight.dir
    let dot = m.e * s.e + m.n * s.n + m.u * s.u
    var pe = s.e - dot * m.e, pn = s.n - dot * m.n, pu = s.u - dot * m.u
    let len = (pe * pe + pn * pn + pu * pu).squareRoot()
    if len < 1e-9 { return 0 }
    pe /= len; pn /= len; pu /= len
    let step = 0.01
    let near = Enu(e: m.e + step * pe, n: m.n + step * pn, u: m.u + step * pu).rotatedBearing(toSensor)
    let sp = projector.project(near)
    guard sp.isValid else { return 0 }
    return atan2(sp.y - moonY, sp.x - moonX)
}

/// Moon disc: dim full disc, lit part toward `limbAngle` (screen radians), terminator as a half-ellipse.
func drawPhase(_ ctx: GraphicsContext, x: Double, y: Double, r: Double, illuminated: Double, limbAngle: Double, lit: Color) {
    ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)), with: .color(lit.opacity(0.25)))
    // In local coordinates the bright limb faces +x. Terminator half-width: + for a crescent, − for gibbous.
    let w = r * (1 - 2 * illuminated)
    let n = 24
    var pts: [(Double, Double)] = []
    for i in 0...n {   // bright limb: half circle through +x, top to bottom
        let t = -Double.pi / 2 + Double.pi * Double(i) / Double(n)
        pts.append((r * cos(t), r * sin(t)))
    }
    for i in 0...n {   // terminator, bottom back to top
        let t = Double.pi / 2 - Double.pi * Double(i) / Double(n)
        pts.append((w * cos(t), r * sin(t)))
    }
    let ca = cos(limbAngle), sa = sin(limbAngle)
    var path = Path()
    for (i, q) in pts.enumerated() {
        let pt = CGPoint(x: x + q.0 * ca - q.1 * sa, y: y + q.0 * sa + q.1 * ca)
        if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
    }
    path.closeSubpath()
    ctx.fill(path, with: .color(lit))
}

/// The body worth sighting right now (sun first), or nil when neither is usefully above the horizon.
func bodyToSight(date: Date, user u: UserPosition) -> Astro.Body? {
    let minEl = 2.0
    if Astro.sight(.sun, at: date, lat: u.lat, lon: u.lon, heightM: u.heightM).elevationDeg > minEl { return .sun }
    if Astro.sight(.moon, at: date, lat: u.lat, lon: u.lon, heightM: u.heightM).elevationDeg > minEl { return .moon }
    return nil
}

/// Applies a SET press. Returns the new settings, or nil with `session.message` explaining why nothing changed.
@MainActor
func applySighting(_ session: SightingSession, _ sf: SightFrame?, _ settings: Settings) -> Settings? {
    session.message = nil
    guard let sf, let pred = sf.predicted else {
        session.message = "Point the phone toward the \(session.bodyWord) first."
        return nil
    }
    let placedX = Double(pred.x) + Double(session.drag.width)
    let placedY = Double(pred.y) + Double(session.drag.height)
    switch session.step {
    case .heading:
        let measured = sf.projector.unproject(placedX, placedY).bearingDeg
        let off = Calibration.headingOffset(trueAzDeg: sf.sight.azimuthDeg, sensorBearingDeg: measured,
                                            declinationDeg: sf.declinationDeg)
        if abs(off) > Calibration.maxOffsetDeg {
            session.message = "The compass is more than 30° off. Do the figure 8 (see HELP) and try again."
            return nil
        }
        session.resetDrag()
        session.step = .scale
        var s = settings
        s.headingOffsetDeg = off.rounded()
        return s
    case .scale:
        let cy = sf.height / 2
        let v = Calibration.scale(current: settings.scale, predicted: Double(pred.y) - cy, actual: placedY - cy,
                                  minDistance: 0.3 * sf.height / 2)
        guard let v else {
            session.message = "Move the \(session.bodyWord) into one of the dashed circles."
            return nil
        }
        guard v >= Calibration.minScale && v <= Calibration.maxScale else {
            session.message = "That scale (\(Fmt.fixed2(v))) is out of range. Check the marker is on the \(session.bodyWord)."
            return nil
        }
        session.resetDrag()
        session.step = .done
        var s = settings
        s.scale = (v * 100).rounded() / 100
        return s
    case .done:
        return nil
    }
}

/// Large phase picture for the panel, so you can check you're looking at the right thing.
private struct BodyIcon: View {
    let sight: Astro.Sighting?
    let c: PfdColors

    var body: some View {
        Canvas { ctx, size in
            guard let s = sight else { return }
            let r = Double(min(size.width, size.height)) / 2 - 2
            let x = Double(size.width) / 2, y = Double(size.height) / 2
            if s.body == .sun {
                ctx.fill(Path(ellipseIn: CGRect(x: x - r * 0.6, y: y - r * 0.6, width: r * 1.2, height: r * 1.2)), with: .color(c.selected))
                var rays = Path()
                for k in 0..<8 {
                    let a = Double(k) * .pi / 4
                    rays.move(to: CGPoint(x: x + r * 0.75 * cos(a), y: y + r * 0.75 * sin(a)))
                    rays.addLine(to: CGPoint(x: x + r * cos(a), y: y + r * sin(a)))
                }
                ctx.stroke(rays, with: .color(c.selected), lineWidth: 2)
            } else {
                // Northern-hemisphere view: a waxing Moon is lit on the right. The sky marker shows the true tilt.
                drawPhase(ctx, x: x, y: y, r: r, illuminated: s.illuminated, limbAngle: s.waxing ? 0 : .pi, lit: c.selected)
            }
        }
    }
}

/// Bottom panel shown instead of the softkeys while sighting.
@MainActor
struct SightingPanel: View {
    @Environment(\.pfd) private var c
    @ObservedObject var session: SightingSession
    let current: Astro.Sighting?
    let settings: Settings
    let onSet: () -> Void
    let onSkip: () -> Void
    let onCancel: () -> Void
    let onDone: () -> Void

    var body: some View {
        let below = (current?.elevationDeg ?? 90) < 1
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                BodyIcon(sight: current, c: c).frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("SIGHT THE \(session.bodyName)").font(pfdFont(15)).foregroundColor(c.target)
                    if let s = current {
                        let az = Int(posMod(s.azimuthDeg.rounded(), 360)) % 360
                        let extra = s.body == .moon ? "  \(Int((s.illuminated * 100).rounded()))% \(s.waxing ? "WAXING" : "WANING")" : ""
                        Text("AZ \(az)°  EL \(Fmt.elLabel(Int(s.elevationDeg.rounded())))\(extra)")
                            .font(pfdFont(12)).foregroundColor(c.value)
                    }
                }
                Spacer(minLength: 0)
            }
            Text(instruction(below: below)).font(pfdFont(12, bold: false)).foregroundColor(c.text)
                .fixedSize(horizontal: false, vertical: true)
            if let m = session.message {
                Text(m).font(pfdFont(12)).foregroundColor(c.advisory).fixedSize(horizontal: false, vertical: true)
            }
            if session.body == .sun && session.step != .done {
                Text("Never look at the sun directly. Aim using the screen only.")
                    .font(pfdFont(11, bold: false)).foregroundColor(c.warning)
            }
            HStack(spacing: 4) {
                if session.step != .done {
                    Softkey("SUN", active: session.body == .sun) { session.body = .sun; session.resetDrag(); session.message = nil }
                    Softkey("MOON", active: session.body == .moon) { session.body = .moon; session.resetDrag(); session.message = nil }
                    Softkey("SET", enabled: !below, action: onSet)
                    if session.step == .scale { Softkey("SKIP", action: onSkip) }
                    Softkey("CANCEL", action: onCancel)
                } else {
                    Softkey("DONE", action: onDone)
                }
            }
        }
        .padding(10)
        .pfdPanel(c)
        .padding(6)
    }

    private func instruction(below: Bool) -> String {
        if below { return "The \(session.bodyWord) is below the horizon here. Try the other one." }
        switch session.step {
        case .heading:
            return "Aim so the real \(session.bodyWord) is near the crosshair. Drag the marker onto it, hold the phone still, and press SET."
        case .scale:
            return "Now tilt the phone until the real \(session.bodyWord) sits in one of the dashed circles. Drag the marker onto it again and press SET, or skip."
        case .done:
            return "Done. COMPASS \(Fmt.signed0(settings.headingOffsetDeg))°, SCALE \(Fmt.fixed2(settings.scale))×. Saved on this phone."
        }
    }
}

/// Asked when the app opens with the sun or moon up (Setup → ASK TO SIGHT WHEN THE APP OPENS).
/// Unticking "Ask me each time" turns the prompt off; Setup turns it back on.
struct LaunchSightSheet: View {
    @Environment(\.pfd) private var c
    let body0: Astro.Body
    let onSight: (_ askAgain: Bool) -> Void
    let onSkip: (_ askAgain: Bool) -> Void
    @State private var askAgain = true

    var body: some View {
        let word = body0 == .sun ? "SUN" : "MOON"
        VStack(alignment: .leading, spacing: 10) {
            Text("LINE UP WITH THE \(word)?").font(pfdFont(18)).foregroundColor(c.target)
            Text("The \(word.lowercased()) is up. Phone compasses drift, and a quick sighting (about 20 seconds) makes the aircraft labels line up with the real aircraft.")
                .font(pfdFont(13, bold: false)).foregroundColor(c.text).fixedSize(horizontal: false, vertical: true)
            Button { askAgain.toggle() } label: {
                HStack(spacing: 10) {
                    Image(systemName: askAgain ? "checkmark.square.fill" : "square")
                        .font(.system(size: 22)).foregroundColor(askAgain ? c.target : c.text)
                    Text("ASK ME EACH TIME").font(pfdFont(13)).foregroundColor(c.text)
                }
            }
            .buttonStyle(.plain)
            HStack(spacing: 6) {
                Softkey("SIGHT NOW", active: true) { onSight(askAgain) }
                Softkey("NOT NOW") { onSkip(askAgain) }
            }
            Text("You can change this any time in Setup.").font(pfdFont(11, bold: false)).foregroundColor(c.text.opacity(0.7))
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SheetBackground())
    }
}
