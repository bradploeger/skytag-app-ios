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

/// 3D proximity scope, seen from behind and above the user with the view direction straight ahead (top).
/// The range rings lie on a tilted ground plane, so each aircraft's spot on the plane gives its azimuth
/// and distance, and a stalk rising from that spot gives its elevation angle (dashed and hanging down for
/// aircraft below the horizon). A ladder on the left marks the stalk heights for 10°, 30° and 60°. An
/// arc sweep, a vertical loop through the zenith, turns around you; blips brighten as it passes. The sun
/// and moon stand on the rim on stalks of their own.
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
        // Ground plane: an ellipse low in the box, leaving headroom above for stalks.
        let ladderW = 22.0
        let cx = ladderW + (W - ladderW) / 2
        let rx = (W - ladderW) / 2 - 3
        let ry = rx * 0.36
        let cy = H - ry - 14
        let stalkMax = cy - ry - 4
        func plane(_ rel: Double, _ d: Double) -> CGPoint { CGPoint(x: cx + d * sin(rel) * rx, y: cy - d * cos(rel) * ry) }
        func oval(_ k: Double) -> Path { Path(ellipseIn: CGRect(x: cx - rx * k, y: cy - ry * k, width: 2 * rx * k, height: 2 * ry * k)) }
        func seg(_ a: CGPoint, _ b: CGPoint) -> Path { var p = Path(); p.move(to: a); p.addLine(to: b); return p }

        ctx.fill(oval(1), with: .color(Color.black.opacity(0.55)))
        for k in [1.0 / 3, 2.0 / 3] { ctx.stroke(oval(k), with: .color(faint), lineWidth: 1) }
        ctx.stroke(oval(1), with: .color(line), lineWidth: 1.5)
        ctx.stroke(seg(CGPoint(x: cx - rx, y: cy), CGPoint(x: cx + rx, y: cy)), with: .color(faint), lineWidth: 1)
        ctx.stroke(seg(CGPoint(x: cx, y: cy - ry), CGPoint(x: cx, y: cy + ry)), with: .color(faint), lineWidth: 1)

        // Elevation ladder: stalk heights for 10°, 30°, 60°, with minor ticks every 5° to 30° and every 10°
        // above, whose crowding toward the top shows the scale isn't linear.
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
            ink.draw(t, topLeft: CGPoint(x: cx - ts.w / 2, y: cy - ts.h / 2))
            return
        }
        // Field-of-view wedge on the plane.
        let halfFov = min(max(Double(f.size.width) / f.pxPerDeg / 2, 5), 80)
        let dash = StrokeStyle(lineWidth: 1, dash: [4, 4])
        for sgn in [-1.0, 1.0] {
            ctx.stroke(seg(CGPoint(x: cx, y: cy), plane(radians(sgn * halfFov), 1)), with: .color(line.opacity(0.6)), style: dash)
        }

        // Arc sweep: a vertical loop that rises from the rim, passes over the zenith above you and comes
        // down the far side, turning around you. It sweeps every elevation at once, like a beam scanning
        // the sky, and leaves a fading trail. One loop covers two opposite bearings, so a full turn takes
        // twice the period and each direction is still swept once per period.
        let sweepDeg = posMod(date.timeIntervalSinceReferenceDate, 2 * sweepPeriodS) / (2 * sweepPeriodS) * 360
        func loop(_ azDeg: Double) -> Path {
            let a = radians(azDeg)
            let sa = sin(a), ca = cos(a)
            var p = Path()
            for i in 0...36 {
                let t = Double.pi * Double(i) / 36   // 0 = rim ahead of the arc, π/2 = zenith, π = rim behind
                let pt = CGPoint(x: cx + cos(t) * sa * rx, y: cy - cos(t) * ca * ry - sin(t) * stalkMax)
                if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
            }
            return p
        }
        for k in stride(from: 12, through: 1, by: -1) {
            let kd = Double(k)
            ctx.stroke(loop(sweepDeg - kd * 2.5), with: .color(line.opacity(0.22 * (1 - kd / 13))), lineWidth: 1 + kd * 0.35)
        }
        ctx.stroke(loop(sweepDeg), with: .color(line.opacity(0.25)), lineWidth: 6)   // glow
        ctx.stroke(loop(sweepDeg), with: .color(line), lineWidth: 1.8)

        // Aircraft, back to front so nearer stalks draw over farther ones.
        let rangeM = rangeNm * nmToM
        let placed = f.items.map { p -> (Projected, Double, CGPoint) in
            let rel = wrap180(p.enu.bearingDeg - aim)
            return (p, rel, plane(radians(rel), min(p.enu.groundDistM / rangeM, 1)))
        }.sorted { $0.2.y < $1.2.y }
        for (p, relDeg, base) in placed {
            // Degrees since either side of the loop last passed this bearing.
            let since = posMod(sweepDeg - relDeg, 180)
            let glow = 1 - since / 180 * 0.7
            let sel = p.ac.hex == selectedHex
            let col = sel ? trafficColor(p.ac, selected: true, c) : trafficColor(p.ac, selected: false, c).opacity(glow)
            let top = CGPoint(x: base.x, y: Double(base.y) - stalkFraction(p.enu.elevationDeg) * stalkMax)
            let below = p.enu.elevationDeg < 0
            ctx.fill(Path(ellipseIn: CGRect(x: Double(base.x) - 1.6, y: Double(base.y) - 1.6, width: 3.2, height: 3.2)), with: .color(col.opacity(0.8)))
            ctx.stroke(seg(base, top), with: .color(col.opacity(0.8)),
                       style: StrokeStyle(lineWidth: sel ? 1.6 : 1.1, dash: below ? [4, 4] : []))
            let s = sel ? 4.0 : 3.0
            let blip = Path(CGRect(x: Double(top.x) - s, y: Double(top.y) - s, width: 2 * s, height: 2 * s))
            if below { ctx.stroke(blip, with: .color(col), lineWidth: 1.5) } else { ctx.fill(blip, with: .color(col)) }
            if sel {
                let rr = s + 5
                ctx.stroke(Path(ellipseIn: CGRect(x: Double(top.x) - rr, y: Double(top.y) - rr, width: 2 * rr, height: 2 * rr)),
                           with: .color(col), lineWidth: 1.5)
            }
        }

        // Sun and moon on the rim, on stalks at their elevation.
        func bodyTop(_ b: Astro.Sighting) -> CGPoint {
            let base = plane(radians(wrap180(b.azimuthDeg - aim)), 1)
            return CGPoint(x: base.x, y: Double(base.y) - stalkFraction(b.elevationDeg) * stalkMax)
        }
        let sunAt = f.bodies.first { $0.body == .sun }.map(bodyTop)
        for b in f.bodies {
            let base = plane(radians(wrap180(b.azimuthDeg - aim)), 1)
            let top = bodyTop(b)
            let isSun = b.body == .sun
            ctx.stroke(seg(base, top), with: .color((isSun ? c.advisory : c.text).opacity(0.5)), style: dash)
            let br = 4.0
            let tx = Double(top.x), ty = Double(top.y)
            ctx.fill(Path(ellipseIn: CGRect(x: tx - br - 2, y: ty - br - 2, width: 2 * br + 4, height: 2 * br + 4)),
                     with: .color(Color.black.opacity(0.6)))
            if isSun {
                ctx.fill(Path(ellipseIn: CGRect(x: tx - br, y: ty - br, width: 2 * br, height: 2 * br)), with: .color(c.advisory))
            } else {
                let limb = sunAt.map { atan2(Double($0.y) - ty, Double($0.x) - tx) } ?? (b.waxing ? 0 : .pi)
                drawPhase(ctx, x: tx, y: ty, r: br, illuminated: b.illuminated, limbAngle: limb, lit: c.text)
            }
        }

        ctx.fill(Path(ellipseIn: CGRect(x: cx - 2.5, y: cy - 2.5, width: 5, height: 5)), with: .color(c.boresight))   // you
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
