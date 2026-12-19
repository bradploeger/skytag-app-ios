import SwiftUI

// Vector Scope skin: an original retro space-sim cockpit look, drawn in the current colour scheme.

/// One full turn of the scope's sweep line, seconds.
private let sweepPeriodS = 4.0

/// Stalk height for an elevation angle, as a fraction of the tallest stalk: square-root scaled so the
/// low angles where most traffic sits (2°–15°) stay easy to tell apart. Negative below the horizon.
func stalkFraction(_ elevationDeg: Double) -> Double {
    let f = min(abs(elevationDeg) / 90, 1).squareRoot()
    return elevationDeg < 0 ? -f : f
}

/// Half-width of the scope's forward fan, degrees either side of the view direction.
private let fanHalfDeg = 60.0
/// How far the ground plane is tilted toward you: vertical squash of the range rings.
private let tilt = 0.62
/// Radius of the rear disc as a fraction of the forward fan's.
private let rearScale = 0.30

/// DRADIS-style 3D scope. The forward 120° (60° either side of where the phone points) is a large fan on
/// a tilted ground plane: an aircraft's spot on the plane gives its azimuth and distance, and a stalk
/// rising from it gives its elevation angle (square-root scaled, with a ladder on the left; dashed and
/// hanging down below the horizon). The other 240° is a small disc behind you with plain dots, since
/// elevation matters little for what's behind you. An arch-shaped sweep rises from you over a bearing to
/// the fan's rim and scans back and forth across the fan; blips brighten as it nears them. The sun and
/// moon stand on the rim, on stalks when they're in the fan.
struct RadarScope: View {
    let store: FrameStore
    let selectedHex: String?
    let rangeNm: Double
    let c: PfdColors

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { tl in
            Canvas { ctx, size in draw(ctx, size, store.last, tl.date) }
        }
    }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize, _ f: SkyFrame, _ date: Date) {
        let ink = Ink(ctx: ctx)
        let W = Double(size.width), H = Double(size.height)
        let line = c.target
        let faint = line.opacity(0.35)
        let ladderW = 22.0
        let cx = ladderW + (W - ladderW) / 2
        let rf = ((W - ladderW) / 2 - 4) / sin(radians(fanHalfDeg))   // fan edges reach the sides
        let rr = rf * rearScale
        let cy = H - rr * tilt - 12          // you
        let stalkMax = cy - rf * tilt - 6    // tallest stalk (90°)
        func inFan(_ rel: Double) -> Bool { abs(rel) <= fanHalfDeg }
        func plane(_ relDeg: Double, _ frac: Double) -> CGPoint {
            let r = inFan(relDeg) ? rf : rr
            let a = radians(relDeg)
            return CGPoint(x: cx + frac * sin(a) * r, y: cy - frac * cos(a) * r * tilt)
        }
        func arc(_ r: Double, _ fromDeg: Double, _ toDeg: Double, close: Bool = false) -> Path {
            var p = Path()
            if close { p.move(to: CGPoint(x: cx, y: cy)) }
            for i in 0...48 {
                let a = radians(fromDeg + (toDeg - fromDeg) * Double(i) / 48)
                let pt = CGPoint(x: cx + sin(a) * r, y: cy - cos(a) * r * tilt)
                if i == 0 && !close { p.move(to: pt) } else { p.addLine(to: pt) }
            }
            if close { p.closeSubpath() }
            return p
        }
        func seg(_ a: CGPoint, _ b: CGPoint) -> Path { var p = Path(); p.move(to: a); p.addLine(to: b); return p }
        func dot(_ p: CGPoint, _ r: Double) -> Path { Path(ellipseIn: CGRect(x: Double(p.x) - r, y: Double(p.y) - r, width: 2 * r, height: 2 * r)) }
        let dash = StrokeStyle(lineWidth: 1, dash: [4, 4])

        // Fan and rear disc
        let fan = arc(rf, -fanHalfDeg, fanHalfDeg, close: true)
        let rear = arc(rr, fanHalfDeg, 360 - fanHalfDeg, close: true)
        ctx.fill(fan, with: .color(Color.black.opacity(0.55)))
        ctx.fill(rear, with: .color(Color.black.opacity(0.55)))
        for k in [1.0 / 3, 2.0 / 3] { ctx.stroke(arc(rf * k, -fanHalfDeg, fanHalfDeg), with: .color(faint), style: dash) }
        ctx.stroke(arc(rr * 0.5, fanHalfDeg, 360 - fanHalfDeg), with: .color(faint), style: dash)
        ctx.stroke(fan, with: .color(line), lineWidth: 1.5)
        ctx.stroke(arc(rr, fanHalfDeg, 360 - fanHalfDeg), with: .color(line), lineWidth: 1.5)

        // Elevation ladder: 10°, 30°, 60° labelled; minor ticks every 5° to 30° and every 10° above.
        let lx = ladderW - 4
        ctx.stroke(seg(CGPoint(x: lx, y: cy), CGPoint(x: lx, y: cy - stalkMax)), with: .color(faint), lineWidth: 1)
        for e in [5.0, 15, 20, 25, 40, 50, 70, 80, 90] {
            let y = cy - stalkFraction(e) * stalkMax
            ctx.stroke(seg(CGPoint(x: lx - 2, y: y), CGPoint(x: lx, y: y)), with: .color(faint), lineWidth: 1)
        }
        for e in [10.0, 30.0, 60.0] {
            let y = cy - stalkFraction(e) * stalkMax
            ctx.stroke(seg(CGPoint(x: lx - 4, y: y), CGPoint(x: lx, y: y)), with: .color(line.opacity(0.6)), lineWidth: 1)
            let t = ink.resolve("\(Int(e))", monoFont(8, bold: false), line.opacity(0.7))
            let ts = ink.size(t)
            ink.draw(t, topLeft: CGPoint(x: lx - 5 - ts.w, y: y - ts.h / 2))
        }

        guard let aim = f.aimAz, f.pxPerDeg > 0 else {
            let t = ink.resolve("NO ATT", monoFont(11), c.advisory)
            let ts = ink.size(t)
            ink.draw(t, topLeft: CGPoint(x: cx - ts.w / 2, y: cy - rf * tilt / 2 - ts.h / 2))
            return
        }
        // Camera field of view inside the fan.
        let halfFov = min(max(Double(f.size.width) / f.pxPerDeg / 2, 5), fanHalfDeg)
        for sgn in [-1.0, 1.0] {
            ctx.stroke(seg(CGPoint(x: cx, y: cy), plane(sgn * halfFov, 1)), with: .color(line.opacity(0.55)), style: dash)
        }

        // Arch sweep: rises from you, over a bearing, down to the fan's rim; scans back and forth across
        // the fan at a steady rate (one pass per period) with a fading trail.
        let phase = posMod(date.timeIntervalSinceReferenceDate, 2 * sweepPeriodS) / (2 * sweepPeriodS)
        let tri = phase < 0.5 ? phase * 2 : 2 - phase * 2
        let sweepAz = -fanHalfDeg + 2 * fanHalfDeg * tri
        let dir = phase < 0.5 ? 1.0 : -1.0
        func arch(_ az: Double) -> Path {
            let a = radians(az)
            var p = Path()
            for i in 0...36 {
                let t = Double.pi * Double(i) / 36
                let fr = (1 - cos(t)) / 2, ht = sin(t)
                let pt = CGPoint(x: cx + fr * sin(a) * rf, y: cy - fr * cos(a) * rf * tilt - ht * stalkMax)
                if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
            }
            return p
        }
        for k in stride(from: 10, through: 1, by: -1) {
            let kd = Double(k)
            let az = min(max(sweepAz - dir * kd * 2.5, -fanHalfDeg), fanHalfDeg)
            ctx.stroke(arch(az), with: .color(line.opacity(0.22 * (1 - kd / 11))), lineWidth: 1 + kd * 0.35)
        }
        ctx.stroke(arch(sweepAz), with: .color(line.opacity(0.25)), lineWidth: 6)
        ctx.stroke(arch(sweepAz), with: .color(line), lineWidth: 1.8)

        let rangeM = rangeNm * nmToM
        // Behind you: plain dots on the small disc.
        for p in f.items {
            let rel = wrap180(p.enu.bearingDeg - aim)
            if inFan(rel) { continue }
            let at = plane(rel, min(p.enu.groundDistM / rangeM, 1))
            let sel = p.ac.hex == selectedHex
            let col = trafficColor(p.ac, selected: sel, c)
            ctx.fill(dot(at, sel ? 3 : 2.5), with: .color(col.opacity(0.85)))
            if sel { ctx.stroke(dot(at, 7), with: .color(col), lineWidth: 1.5) }
        }
        // In the fan: stalks, back to front so nearer ones draw over farther ones.
        let placed = f.items.compactMap { p -> (Projected, Double, CGPoint)? in
            let rel = wrap180(p.enu.bearingDeg - aim)
            guard inFan(rel) else { return nil }
            return (p, rel, plane(rel, min(p.enu.groundDistM / rangeM, 1)))
        }.sorted { $0.2.y < $1.2.y }
        for (p, rel, base) in placed {
            let sel = p.ac.hex == selectedHex
            let glow = 1 - min(abs(rel - sweepAz) / fanHalfDeg, 1) * 0.6
            let col = sel ? trafficColor(p.ac, selected: true, c) : trafficColor(p.ac, selected: false, c).opacity(glow)
            let top = CGPoint(x: base.x, y: Double(base.y) - stalkFraction(p.enu.elevationDeg) * stalkMax)
            let below = p.enu.elevationDeg < 0
            ctx.fill(dot(base, 1.6), with: .color(col.opacity(0.8)))   // footprint on the plane
            ctx.stroke(seg(base, top), with: .color(col.opacity(0.8)),
                       style: StrokeStyle(lineWidth: sel ? 1.6 : 1.1, dash: below ? [4, 4] : []))
            let s = sel ? 4.0 : 3.2
            if below { ctx.stroke(dot(top, s), with: .color(col), lineWidth: 1.5) } else { ctx.fill(dot(top, s), with: .color(col)) }
            if sel { ctx.stroke(dot(top, s + 5), with: .color(col), lineWidth: 1.5) }
        }

        // Sun and moon on the rim: on stalks in the fan, plain marks behind you.
        func bodyTop(_ b: Astro.Sighting) -> CGPoint {
            let rel = wrap180(b.azimuthDeg - aim)
            let base = plane(rel, 1)
            return inFan(rel) ? CGPoint(x: base.x, y: Double(base.y) - stalkFraction(b.elevationDeg) * stalkMax) : base
        }
        let sunAt = f.bodies.first { $0.body == .sun }.map(bodyTop)
        for b in f.bodies {
            let rel = wrap180(b.azimuthDeg - aim)
            let top = bodyTop(b)
            let isSun = b.body == .sun
            if inFan(rel) {
                ctx.stroke(seg(plane(rel, 1), top), with: .color((isSun ? c.advisory : c.text).opacity(0.5)), style: dash)
            }
            let br = inFan(rel) ? 4.0 : 3.0
            ctx.fill(dot(top, br + 2), with: .color(Color.black.opacity(0.6)))
            if isSun {
                ctx.fill(dot(top, br), with: .color(c.advisory))
            } else {
                let tx = Double(top.x), ty = Double(top.y)
                let limb = sunAt.map { atan2(Double($0.y) - ty, Double($0.x) - tx) } ?? (b.waxing ? 0 : .pi)
                drawPhase(ctx, x: tx, y: ty, r: br, illuminated: b.illuminated, limbAngle: limb, lit: c.text)
            }
        }

        ctx.fill(dot(CGPoint(x: cx, y: cy), 2.5), with: .color(c.boresight))   // you
        let t = ink.resolve("\(Int(rangeNm.rounded()))NM", monoFont(10), line)
        let ts = ink.size(t)
        ink.draw(t, topLeft: CGPoint(x: W - ts.w, y: H - ts.h))
        let h = ink.resolve(String(format: "%03d", Int(aim.rounded()) % 360), monoFont(11), c.value)
        let hs = ink.size(h)
        ink.draw(h, topLeft: CGPoint(x: cx - hs.w / 2, y: 0))
    }
}

/// A label over a value, terminal style, for the panels either side of the scope.
struct ScopeStat: View {
    let label: String
    let value: String
    let valueColor: Color
    let c: PfdColors
    let alignEnd: Bool

    var body: some View {
        VStack(alignment: alignEnd ? .trailing : .leading, spacing: 0) {
            Text(label).font(monoFont(10, bold: false)).foregroundColor(c.text.opacity(0.7)).lineLimit(1)
            Text(value).font(monoFont(13)).foregroundColor(valueColor).lineLimit(1).truncationMode(.tail)
        }
    }
}

/// Column of stats beside the scope, on a translucent black panel with a scope-coloured edge.
struct ScopeSidePanel<Content: View>: View {
    let c: PfdColors
    let alignEnd: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: alignEnd ? .trailing : .leading, spacing: 4) { content() }
            .padding(.horizontal, 8).padding(.vertical, 6)
            .background(Color.black.opacity(0.55))
            .overlay(Rectangle().stroke(c.target.opacity(0.6), lineWidth: 1))
    }
}
