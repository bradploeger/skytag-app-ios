import SwiftUI

private enum PointerSide { case bottom, left }

/// Azimuth tape across the top, like the G1000 heading tape: true azimuth of the view centre in a boxed
/// readout, a scale that moves with the phone at the same degrees-per-point as the view (so marks line
/// up with the world straight ahead), and a tick for each aircraft in range at its azimuth.
struct AzimuthTape: View {
    let store: FrameStore
    let selectedHex: String?
    let c: PfdColors

    var body: some View {
        TimelineView(.animation) { _ in
            Canvas { ctx, size in draw(ctx, size, store.last) }
        }
    }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize, _ f: SkyFrame) {
        let ink = Ink(ctx: ctx)
        let W = Double(size.width), H = Double(size.height)
        let rect = Path(CGRect(origin: .zero, size: size))
        ctx.fill(rect, with: .color(c.tape))
        ctx.stroke(rect, with: .color(c.border), lineWidth: 1)
        let cx = W / 2
        let box = CGRect(x: cx - 32, y: 2, width: 64, height: 24)
        guard let aim = f.aimAz, f.pxPerDeg > 0 else {
            readoutBox(ctx, ink, "---", box, c, .bottom)
            return
        }
        let ppd = f.pxPerDeg
        let halfDeg = cx / ppd
        let labelStep = ppd * 10 >= 40 ? 10 : (ppd * 30 >= 40 ? 30 : 90)
        var clipped = ctx
        clipped.clip(to: rect)
        let cInk = Ink(ctx: clipped)
        var d = Int(((aim - halfDeg) / 5).rounded(.down)) * 5
        let end = Int((aim + halfDeg).rounded(.up))
        var ticks = Path()
        while d <= end {
            let x = cx + (Double(d) - aim) * ppd
            let len = d % 10 == 0 ? 10.0 : 5.0
            ticks.move(to: CGPoint(x: x, y: H))
            ticks.addLine(to: CGPoint(x: x, y: H - len))
            if ((d % labelStep) + labelStep) % labelStep == 0 {
                let label = Fmt.azLabel(d)
                let cardinal = label.count <= 2 && (label.first?.isLetter ?? false)
                let t = cInk.resolve(label, pfdFont(cardinal ? 15 : 13), cardinal ? c.value : c.text)
                let ts = cInk.size(t)
                cInk.draw(t, topLeft: CGPoint(x: x - ts.w / 2, y: H - len - 2 - ts.h))
            }
            d += 5
        }
        clipped.stroke(ticks, with: .color(c.text), lineWidth: 1.5)
        // Traffic ticks along the bottom edge, selected target as a larger bug.
        for p in f.items {
            let delta = wrap180(p.enu.bearingDeg - aim)
            if abs(delta) > halfDeg { continue }
            let x = cx + delta * ppd
            let sel = p.ac.hex == selectedHex
            let s = sel ? 7.0 : 4.0
            var tri = Path()
            tri.move(to: CGPoint(x: x, y: H - 1 - s * 1.4))
            tri.addLine(to: CGPoint(x: x + s, y: H - 1)); tri.addLine(to: CGPoint(x: x - s, y: H - 1)); tri.closeSubpath()
            clipped.fill(tri, with: .color(trafficColor(p.ac, selected: sel, c)))
        }
        // Selected target off the tape: a bug clamped to the nearer end shows which way to turn.
        if let p = f.items.first(where: { $0.ac.hex == selectedHex }) {
            let delta = wrap180(p.enu.bearingDeg - aim)
            if abs(delta) > halfDeg {
                let x = delta > 0 ? W - 8 : 8
                ctx.fill(sideTriangle(x, H / 2, 7, right: delta > 0), with: .color(c.selected))
            }
        }
        let deg = Int(aim.rounded()) % 360
        readoutBox(ctx, ink, String(format: "%03d°", deg), box, c, .bottom)
    }
}

/// Elevation tape down the right side, like the G1000 altitude tape: elevation of the view centre in a
/// boxed readout, a moving scale from −90° to +90°, a heavier mark at the horizon, and a bug for the
/// selected aircraft.
struct ElevationTape: View {
    let store: FrameStore
    let selectedHex: String?
    let c: PfdColors

    var body: some View {
        TimelineView(.animation) { _ in
            Canvas { ctx, size in draw(ctx, size, store.last) }
        }
    }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize, _ f: SkyFrame) {
        let ink = Ink(ctx: ctx)
        let W = Double(size.width), H = Double(size.height)
        let rect = Path(CGRect(origin: .zero, size: size))
        ctx.fill(rect, with: .color(c.tape))
        ctx.stroke(rect, with: .color(c.border), lineWidth: 1)
        let cy = H / 2
        let box = CGRect(x: 8, y: cy - 13, width: W - 9, height: 26)
        guard let aim = f.aimEl, f.pxPerDeg > 0 else {
            readoutBox(ctx, ink, "---", box, c, .left)
            return
        }
        let ppd = f.pxPerDeg
        let halfDeg = cy / ppd
        let labelStep = ppd * 10 >= 26 ? 10 : 30
        var clipped = ctx
        clipped.clip(to: rect)
        let cInk = Ink(ctx: clipped)
        var e = Int(((aim - halfDeg) / 5).rounded(.down)) * 5
        let end = Int((aim + halfDeg).rounded(.up))
        while e <= end {
            if e >= -90 && e <= 90 {
                let y = cy - (Double(e) - aim) * ppd
                let horizon = e == 0
                let len = horizon ? 18.0 : (e % 10 == 0 ? 10.0 : 5.0)
                var tick = Path()
                tick.move(to: CGPoint(x: 0, y: y)); tick.addLine(to: CGPoint(x: len, y: y))
                clipped.stroke(tick, with: .color(horizon ? c.value : c.text), lineWidth: horizon ? 2.5 : 1.5)
                if ((e % labelStep) + labelStep) % labelStep == 0 {
                    let t = cInk.resolve(Fmt.elLabel(e), pfdFont(13), horizon ? c.value : c.text)
                    let ts = cInk.size(t)
                    cInk.draw(t, topLeft: CGPoint(x: len + 4, y: y - ts.h / 2))
                }
            }
            e += 5
        }
        // Selected target's elevation, pinned to the end of the tape when it's off scale.
        if let p = f.items.first(where: { $0.ac.hex == selectedHex }) {
            let y = min(max(cy - (p.enu.elevationDeg - aim) * ppd, 6), H - 6)
            clipped.fill(sideTriangle(7, y, 7, right: false), with: .color(c.selected))
            var line = Path()
            line.move(to: CGPoint(x: 0, y: y)); line.addLine(to: CGPoint(x: W, y: y))
            clipped.stroke(line, with: .color(c.selected), lineWidth: 1.5)
        }
        readoutBox(ctx, ink, Fmt.elLabel(Int(aim.rounded())) + "°", box, c, .left)
    }
}

/// Black readout window with a white frame and a pointer onto the scale, as on the G1000 tapes.
private func readoutBox(_ ctx: GraphicsContext, _ ink: Ink, _ text: String, _ r: CGRect, _ c: PfdColors, _ side: PointerSide) {
    let p: CGFloat = 6
    var path = Path()
    switch side {
    case .bottom:
        path.move(to: CGPoint(x: r.minX, y: r.minY)); path.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        path.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        path.addLine(to: CGPoint(x: r.midX + p, y: r.maxY)); path.addLine(to: CGPoint(x: r.midX, y: r.maxY + p))
        path.addLine(to: CGPoint(x: r.midX - p, y: r.maxY))
        path.addLine(to: CGPoint(x: r.minX, y: r.maxY)); path.closeSubpath()
    case .left:
        path.move(to: CGPoint(x: r.minX, y: r.minY)); path.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        path.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); path.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        path.addLine(to: CGPoint(x: r.minX, y: r.midY + p)); path.addLine(to: CGPoint(x: r.minX - p, y: r.midY))
        path.addLine(to: CGPoint(x: r.minX, y: r.midY - p)); path.closeSubpath()
    }
    ctx.fill(path, with: .color(.black))
    ctx.stroke(path, with: .color(.white), lineWidth: 1.5)
    let t = ink.resolve(text, pfdFont(16), .white)
    let ts = ink.size(t)
    ink.draw(t, topLeft: CGPoint(x: Double(r.midX) - ts.w / 2, y: Double(r.midY) - ts.h / 2))
}

private func sideTriangle(_ x: Double, _ y: Double, _ s: Double, right: Bool) -> Path {
    let dir = right ? 1.0 : -1.0
    var p = Path()
    p.move(to: CGPoint(x: x + dir * s, y: y))
    p.addLine(to: CGPoint(x: x - dir * s, y: y - s)); p.addLine(to: CGPoint(x: x - dir * s, y: y + s)); p.closeSubpath()
    return p
}
