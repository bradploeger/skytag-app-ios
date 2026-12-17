import SwiftUI

// Vector Scope skin: an original retro space-sim cockpit look, drawn in the current colour scheme.

/// One full turn of the scope's sweep line, seconds.
private let sweepPeriodS = 4.0

/// Round proximity scope, seen from above with the view direction at the top. Rings at a third and two
/// thirds of the range, a wedge showing the camera's field of view, a rotating sweep line, and a blip per
/// aircraft: filled when above the horizon, hollow when below, brightening as the sweep passes.
struct RadarScope: View {
    let store: FrameStore
    let selectedHex: String?
    let rangeNm: Double
    let c: PfdColors

    var body: some View {
        TimelineView(.animation) { tl in
            Canvas { ctx, size in draw(ctx, size, store.last, tl.date) }
        }
    }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize, _ f: SkyFrame, _ date: Date) {
        let ink = Ink(ctx: ctx)
        let W = Double(size.width), H = Double(size.height)
        let cx = W / 2, cy = H / 2
        let r = min(cx, cy) - 2
        let line = c.target
        let faint = line.opacity(0.35)
        func circle(_ rad: Double) -> Path { Path(ellipseIn: CGRect(x: cx - rad, y: cy - rad, width: 2 * rad, height: 2 * rad)) }
        func pt(_ d: Double, _ a: Double) -> CGPoint { CGPoint(x: cx + d * sin(a), y: cy - d * cos(a)) }

        ctx.fill(circle(r), with: .color(Color.black.opacity(0.6)))
        ctx.stroke(circle(r), with: .color(line), lineWidth: 1.5)
        for k in [1.0 / 3, 2.0 / 3] { ctx.stroke(circle(r * k), with: .color(faint), lineWidth: 1) }
        var cross = Path()
        cross.move(to: CGPoint(x: cx - r, y: cy)); cross.addLine(to: CGPoint(x: cx + r, y: cy))
        cross.move(to: CGPoint(x: cx, y: cy - r)); cross.addLine(to: CGPoint(x: cx, y: cy + r))
        ctx.stroke(cross, with: .color(faint), lineWidth: 1)
        // tick marks every 30 degrees around the rim
        var rim = Path()
        for k in 0..<12 {
            let a = radians(Double(k) * 30)
            rim.move(to: pt(r - 6, a)); rim.addLine(to: pt(r, a))
        }
        ctx.stroke(rim, with: .color(line), lineWidth: 1.5)

        guard let aim = f.aimAz, f.pxPerDeg > 0 else {
            let t = ink.resolve("NO ATT", monoFont(11), c.advisory)
            let ts = ink.size(t)
            ink.draw(t, topLeft: CGPoint(x: cx - ts.w / 2, y: cy - ts.h / 2))
            return
        }
        // field-of-view wedge
        let halfFov = min(max(Double(f.size.width) / f.pxPerDeg / 2, 5), 80)
        var wedge = Path()
        for sgn in [-1.0, 1.0] {
            wedge.move(to: CGPoint(x: cx, y: cy)); wedge.addLine(to: pt(r, radians(sgn * halfFov)))
        }
        ctx.stroke(wedge, with: .color(line.opacity(0.6)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

        // Rotating sweep with a fading trail. Blips light up as the sweep passes and dim until the next
        // pass, like phosphor on an old radar screen (positions themselves stay live).
        let sweepDeg = posMod(date.timeIntervalSinceReferenceDate, sweepPeriodS) / sweepPeriodS * 360
        let trailSteps = 30
        for k in 0..<trailSteps {
            let a0 = radians(sweepDeg - Double(k + 1) * 3), a1 = radians(sweepDeg - Double(k) * 3)
            var wedgePath = Path()
            wedgePath.move(to: CGPoint(x: cx, y: cy))
            wedgePath.addLine(to: pt(r - 1, a0))
            wedgePath.addLine(to: pt(r - 1, a1))
            wedgePath.closeSubpath()
            ctx.fill(wedgePath, with: .color(line.opacity(0.35 * (1 - Double(k) / Double(trailSteps)))))
        }
        var sweep = Path()
        sweep.move(to: CGPoint(x: cx, y: cy)); sweep.addLine(to: pt(r, radians(sweepDeg)))
        ctx.stroke(sweep, with: .color(line), lineWidth: 2)

        let rangeM = rangeNm * nmToM
        for p in f.items {
            let relDeg = wrap180(p.enu.bearingDeg - aim)
            let since = posMod(sweepDeg - relDeg, 360)   // degrees since the sweep last passed it
            let glow = 1 - since / 360 * 0.7
            let d = min(p.enu.groundDistM / rangeM, 1) * (r - 4)
            let pos = pt(d, radians(relDeg))
            let sel = p.ac.hex == selectedHex
            let col = sel ? trafficColor(p.ac, selected: true, c) : trafficColor(p.ac, selected: false, c).opacity(glow)
            let s = sel ? 4.0 : 3.0
            let blip = Path(CGRect(x: Double(pos.x) - s, y: Double(pos.y) - s, width: 2 * s, height: 2 * s))
            if p.enu.elevationDeg >= 0 { ctx.fill(blip, with: .color(col)) } else { ctx.stroke(blip, with: .color(col), lineWidth: 1.5) }
            if sel {
                let rr = s + 5
                ctx.stroke(Path(ellipseIn: CGRect(x: Double(pos.x) - rr, y: Double(pos.y) - rr, width: 2 * rr, height: 2 * rr)),
                           with: .color(col), lineWidth: 1.5)
            }
        }
        // Sun and moon on the rim at their compass direction (they're too far away for any range ring).
        let rimR = r - 9
        func rimPos(_ az: Double) -> (x: Double, y: Double) {
            let a = radians(wrap180(az - aim))
            return (cx + rimR * sin(a), cy - rimR * cos(a))
        }
        let sunAt = f.bodies.first { $0.body == .sun }.map { rimPos($0.azimuthDeg) }
        for b in f.bodies {
            let at = rimPos(b.azimuthDeg)
            let br = 4.0
            ctx.fill(Path(ellipseIn: CGRect(x: at.x - br - 2, y: at.y - br - 2, width: 2 * br + 4, height: 2 * br + 4)),
                     with: .color(Color.black.opacity(0.6)))
            if b.body == .sun {
                ctx.fill(Path(ellipseIn: CGRect(x: at.x - br, y: at.y - br, width: 2 * br, height: 2 * br)), with: .color(c.advisory))
            } else {
                // Lit side toward the sun's mark on the rim when it's up; otherwise the usual waxing/waning side.
                let limb = sunAt.map { atan2($0.y - at.y, $0.x - at.x) } ?? (b.waxing ? 0 : .pi)
                drawPhase(ctx, x: at.x, y: at.y, r: br, illuminated: b.illuminated, limbAngle: limb, lit: c.text)
            }
        }
        ctx.fill(circle(2.5), with: .color(c.boresight))   // you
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
