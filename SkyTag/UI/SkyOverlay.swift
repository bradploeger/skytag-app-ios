import SwiftUI

/// One aircraft as placed on screen this frame. `enu` is relative to the user, true-north frame.
struct Projected: Identifiable {
    let ac: Aircraft
    let enu: Enu
    let sp: ScreenPoint
    var id: String { ac.hex }
}

/// Everything one frame of the display needs, computed once and shared by the overlay, the tapes,
/// the scope and the tap handler.
struct SkyFrame {
    var date = Date()
    var size = CGSize.zero
    var projector: Projector?
    /// Rotation from true-north ENU into the sensor frame: declination (none on iOS) plus the user's trim.
    var toSensor = 0.0
    /// True azimuth and elevation of the screen centre, degrees.
    var aimAz: Double?
    var aimEl: Double?
    /// Screen points per degree near the centre, so the tapes line up with the world.
    var pxPerDeg = 0.0
    /// Aircraft shown on screen: in range, not below the elevation cutoff (unless selected), not your own.
    var items: [Projected] = []
    /// Everything in range except your own aircraft, including traffic below the cutoff (for the NRST list).
    var listed: [Projected] = []
    /// Sun and moon above the horizon, for the Vector Scope (Setup → SHOW SUN AND MOON).
    var bodies: [Astro.Sighting] = []
    var user: UserPosition?
    /// The sun or moon sighting as drawn (calibration only).
    var sight: SightFrame?

    var ready: Bool { projector != nil && user != nil }
}

/// Holds the latest frame for views that aren't redrawn with the overlay (tap handling, sheets).
final class FrameStore {
    var last = SkyFrame()
}

private let maxLabels = 25
private let maxEdgeArrows = 5
private let forecastMin = 5
private let forecastStepS = 10.0
private let emergencySquawks: Set<String> = ["7500", "7600", "7700"]

/// 1 for very close traffic, 0 at the edge of the selected range. Log-scaled, so the size changes
/// most where it's easy to see (the first few miles) rather than evenly per mile.
func nearness(_ distM: Double, _ rangeM: Double) -> Double {
    let nm = max(distM / nmToM, 0.5)
    let range = max(rangeM / nmToM, 1)
    return min(1, max(0, 1 - log(nm / 0.5) / log(range / 0.5)))
}

func trafficColor(_ ac: Aircraft, selected: Bool, _ c: PfdColors) -> Color {
    if ac.emergency != nil || ac.squawk.map({ emergencySquawks.contains($0) }) == true { return c.warning }
    if selected { return c.selected }
    if ac.military { return c.special }
    return c.target
}

enum SkyEngine {
    /// Builds this frame from the sensors, the traffic and the settings.
    @MainActor
    static func frame(
        date: Date, size: CGSize, model: AppModel, orientation: OrientationTracker,
        lens: LensInfo?, cameraOn: Bool, sighting: SightingSession?
    ) -> SkyFrame {
        var f = SkyFrame(date: date, size: size)
        guard let u = model.user, let matrix = orientation.screenToWorld(), size.width > 0, size.height > 0 else { return f }
        let s = model.settings
        let w = Double(size.width), h = Double(size.height)
        let baseFocal: Double
        if cameraOn, let lens {
            baseFocal = Projector.focalForPreview(viewW: w, viewH: h, longSideFovDeg: lens.longSideFovDeg, streamAspect: lens.streamAspect)
        } else {
            baseFocal = Projector.focalForFov(viewW: w, viewH: h, fovDeg: 60)
        }
        let focal = baseFocal * s.scale
        let projector = Projector(rotation: matrix, width: w, height: h, focal: focal)
        let toSensor = s.headingOffsetDeg
        let aim = projector.aim()
        f.projector = projector
        f.user = u
        f.toSensor = toSensor
        f.aimAz = posMod(aim.bearing + toSensor, 360)
        f.aimEl = aim.elevation
        f.pxPerDeg = focal * .pi / 180

        let enuFrame = EnuFrame(origin: GeoPoint(lat: u.lat, lon: u.lon, hM: u.heightM))
        let rangeM = s.rangeNm * nmToM
        var listed: [Projected] = []
        for ac in model.traffic where s.showGround || !ac.onGround {
            let enu = enuFrame.toEnu(ac.position(at: date, userHeightM: u.heightM, geoidSepM: u.geoidSepM))
            if enu.groundDistM > rangeM { continue }
            if TrafficFilter.isOwnAircraft(enu, userSpeedMps: u.speedMps) { continue }   // the plane you're on
            listed.append(Projected(ac: ac, enu: enu, sp: projector.project(enu.rotatedBearing(toSensor))))
        }
        listed.sort { $0.enu.rangeM > $1.enu.rangeM }   // far first, so near ones draw on top
        // Traffic low in the sky is usually hidden by buildings and trees: leave it off unless it's selected.
        let selected = model.selectedHex
        f.listed = listed
        f.items = listed.filter { !TrafficFilter.belowCutoff($0.enu, minElevationDeg: s.minElevationDeg) || $0.ac.hex == selected }
        if s.showSunMoon {
            f.bodies = [Astro.Body.sun, .moon]
                .map { Astro.sight($0, at: date, lat: u.lat, lon: u.lon, heightM: u.heightM) }
                .filter { $0.elevationDeg >= -1 }
        }

        if let sighting {
            let body = Astro.sight(sighting.body, at: date, lat: u.lat, lon: u.lon, heightM: u.heightM)
            let sp = projector.project(body.dir.rotatedBearing(toSensor))
            f.sight = SightFrame(
                sight: body, predicted: sp.isValid ? CGPoint(x: sp.x, y: sp.y) : nil, projector: projector,
                declinationDeg: 0, width: w, height: h
            )
        }
        return f
    }
}

// MARK: - Drawing

/// Text drawing in a Canvas.
struct Ink {
    let ctx: GraphicsContext

    func resolve(_ s: String, _ font: Font, _ color: Color) -> GraphicsContext.ResolvedText {
        ctx.resolve(Text(s).font(font).foregroundColor(color))
    }

    /// Width and height of resolved text, in points.
    func size(_ t: GraphicsContext.ResolvedText) -> (w: Double, h: Double) {
        let z = t.measure(in: CGSize(width: 10_000, height: 10_000))
        return (Double(z.width), Double(z.height))
    }

    func draw(_ t: GraphicsContext.ResolvedText, topLeft p: CGPoint) {
        ctx.draw(t, at: p, anchor: .topLeading)
    }
}

/// Draws the full overlay for `f`.
@MainActor
func drawOverlay(
    _ ctx: GraphicsContext, _ f: SkyFrame, model: AppModel, skin: Skin, c: PfdColors, sighting: SightingSession?
) {
    guard let projector = f.projector, let u = f.user else { return }
    let s = model.settings
    let ink = Ink(ctx: ctx)
    let size = f.size

    drawHorizon(ctx, projector, f.toSensor, c, size)
    if sighting == nil && s.showSunMoon {
        drawSkyBodies(ctx, ink, date: f.date, user: u, projector: projector, toSensor: f.toSensor, pxPerDeg: f.pxPerDeg, c: c)
    }
    switch skin {
    case .pfd: drawBoresight(ctx, c, size)
    case .scope: break   // no centre reticle on the scope skin
    case .minimal: drawMinimalCross(ctx, c, size)
    }

    let selected = model.selectedHex
    let rangeM = s.rangeNm * nmToM
    // Where the selected aircraft is expected to fly in the next 5 minutes, under the brackets.
    if let p = f.items.first(where: { $0.ac.hex == selected }) {
        let frame = EnuFrame(origin: GeoPoint(lat: u.lat, lon: u.lon, hM: u.heightM))
        let ahead = p.ac.pathAhead(now: f.date, userHeightM: u.heightM, geoidSepM: u.geoidSepM,
                                   aheadS: Double(forecastMin) * 60, stepS: forecastStepS)
            .map { projector.project(frame.toEnu($0).rotatedBearing(f.toSensor)) }
        drawForecast(ctx, ink, ahead, trafficColor(p.ac, selected: true, c), c, size)
    }
    let onScreen = f.items.filter { $0.sp.onScreen }
    let labelled = Set(onScreen.sorted { $0.enu.rangeM < $1.enu.rangeM }.prefix(maxLabels).map { $0.ac.hex })
    for p in onScreen where p.ac.hex != selected {
        drawSkinTarget(ctx, ink, skin, p, selected: false, withLabel: labelled.contains(p.ac.hex), rangeM: rangeM, c, size)
    }
    // Selected target last, on top of everything.
    if let p = onScreen.first(where: { $0.ac.hex == selected }) {
        drawSkinTarget(ctx, ink, skin, p, selected: true, withLabel: true, rangeM: rangeM, c, size)
    }
    let offScreen = f.items.filter { !$0.sp.onScreen }
    var arrows = Array(offScreen.sorted { $0.enu.rangeM < $1.enu.rangeM }.prefix(maxEdgeArrows))
    if let sel = offScreen.first(where: { $0.ac.hex == selected }), !arrows.contains(where: { $0.ac.hex == selected }) {
        arrows.append(sel)
    }
    for p in arrows { drawEdgeArrow(ctx, ink, p, selected: p.ac.hex == selected, c, size) }

    if let sighting, let sf = f.sight {
        let sunDir = sighting.body == .moon
            ? Astro.sight(.sun, at: f.date, lat: u.lat, lon: u.lon, heightM: u.heightM).dir : nil
        drawSighting(ctx, ink, sighting, sf, sunDir: sunDir, toSensor: f.toSensor, pxPerDeg: f.pxPerDeg, c: c, size: size)
    }
}

private func shadow(_ a: Double = 0.45) -> Color { Color.black.opacity(a) }

/// The true horizon, so the overlay can be seen to line up with the world.
private func drawHorizon(_ ctx: GraphicsContext, _ projector: Projector, _ toSensor: Double, _ c: PfdColors, _ size: CGSize) {
    let W = Double(size.width), H = Double(size.height)
    var path = Path()
    var prev: ScreenPoint?
    for b in stride(from: 0, through: 360, by: 5) {
        let r = radians(Double(b))
        let sp = projector.project(Enu(e: sin(r) * 1e4, n: cos(r) * 1e4, u: 0).rotatedBearing(toSensor))
        if let pv = prev, pv.isValid, sp.isValid,
           abs(pv.x - sp.x) < W * 2, abs(pv.y - sp.y) < H * 2 {
            path.move(to: CGPoint(x: pv.x, y: pv.y))
            path.addLine(to: CGPoint(x: sp.x, y: sp.y))
        }
        prev = sp
    }
    ctx.stroke(path, with: .color(c.horizon), lineWidth: 1.5)
}

/// Fixed centre symbol, like the G1000's aircraft reference: two wings and a dot.
private func drawBoresight(_ ctx: GraphicsContext, _ c: PfdColors, _ size: CGSize) {
    let cx = size.width / 2, cy = size.height / 2
    var p = Path()
    p.move(to: CGPoint(x: cx - 34, y: cy)); p.addLine(to: CGPoint(x: cx - 12, y: cy)); p.addLine(to: CGPoint(x: cx - 12, y: cy + 7))
    p.move(to: CGPoint(x: cx + 34, y: cy)); p.addLine(to: CGPoint(x: cx + 12, y: cy)); p.addLine(to: CGPoint(x: cx + 12, y: cy + 7))
    ctx.stroke(p, with: .color(shadow(0.5)), lineWidth: 5)
    ctx.stroke(p, with: .color(c.boresight), lineWidth: 3)
    ctx.fill(Path(ellipseIn: CGRect(x: cx - 3.5, y: cy - 3.5, width: 7, height: 7)), with: .color(shadow(0.5)))
    ctx.fill(Path(ellipseIn: CGRect(x: cx - 2.5, y: cy - 2.5, width: 5, height: 5)), with: .color(c.boresight))
}

/// Minimal skin's centre mark: a small open cross.
private func drawMinimalCross(_ ctx: GraphicsContext, _ c: PfdColors, _ size: CGSize) {
    let cx = size.width / 2, cy = size.height / 2
    var p = Path()
    p.move(to: CGPoint(x: cx - 14, y: cy)); p.addLine(to: CGPoint(x: cx - 5, y: cy))
    p.move(to: CGPoint(x: cx + 5, y: cy)); p.addLine(to: CGPoint(x: cx + 14, y: cy))
    p.move(to: CGPoint(x: cx, y: cy - 14)); p.addLine(to: CGPoint(x: cx, y: cy - 5))
    p.move(to: CGPoint(x: cx, y: cy + 5)); p.addLine(to: CGPoint(x: cx, y: cy + 14))
    ctx.stroke(p, with: .color(shadow()), lineWidth: 4)
    ctx.stroke(p, with: .color(c.boresight), lineWidth: 2)
}

/// Dashed line through `pts` (one every 10 s, starting at the aircraft), with a dot and label each minute.
private func drawForecast(_ ctx: GraphicsContext, _ ink: Ink, _ pts: [ScreenPoint], _ color: Color, _ c: PfdColors, _ size: CGSize) {
    guard pts.count >= 2 else { return }
    let W = Double(size.width), H = Double(size.height)
    // Points behind the camera have no place on screen, and those far off to the side blow up: leave gaps there.
    func drawable(_ p: ScreenPoint) -> Bool { p.isValid && abs(p.x) < W * 4 && abs(p.y) < H * 4 }
    var line = Path()
    var pen = false
    for p in pts {
        guard drawable(p) else { pen = false; continue }
        if pen { line.addLine(to: CGPoint(x: p.x, y: p.y)) } else { line.move(to: CGPoint(x: p.x, y: p.y)) }
        pen = true
    }
    let dash: [CGFloat] = [10, 7]
    ctx.stroke(line, with: .color(shadow()), style: StrokeStyle(lineWidth: 5, dash: dash))
    ctx.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 2.6, dash: dash))

    let perMinute = Int(60 / forecastStepS)
    var last: (x: Double, y: Double)?
    for m in 1...forecastMin {
        let i = m * perMinute
        guard i < pts.count else { break }
        let p = pts[i]
        guard p.onScreen else { continue }
        let ax = p.x, ay = p.y
        ctx.fill(Path(ellipseIn: CGRect(x: ax - 5, y: ay - 5, width: 10, height: 10)), with: .color(shadow(0.5)))
        ctx.fill(Path(ellipseIn: CGRect(x: ax - 3.5, y: ay - 3.5, width: 7, height: 7)), with: .color(color))
        // Far-off traffic covers little sky in 5 minutes: skip labels that would pile up.
        if let l = last, hypot(ax - l.x, ay - l.y) < 34 { continue }
        let t = ink.resolve("+\(m)M", pfdFont(11), c.text)
        let ts = ink.size(t)
        let left = min(ax + 8, W - ts.w)
        let top = min(max(ay - ts.h - 3, 0), max(H - ts.h, 0))
        ctx.fill(Path(CGRect(x: left - 2, y: top, width: ts.w + 4, height: ts.h)), with: .color(shadow()))
        ink.draw(t, topLeft: CGPoint(x: left, y: top))
        last = (ax, ay)
    }
}

private func drawSkinTarget(
    _ ctx: GraphicsContext, _ ink: Ink, _ skin: Skin, _ p: Projected, selected: Bool, withLabel: Bool,
    rangeM: Double, _ c: PfdColors, _ size: CGSize
) {
    if skin == .scope {
        drawScopeTarget(ctx, ink, p, selected: selected, withLabel: withLabel, near: nearness(p.enu.groundDistM, rangeM), c, size)
    } else {
        drawTarget(ctx, ink, p, selected: selected, withLabel: withLabel, rangeM: rangeM, c, size)
    }
}

/// Corner brackets around the target, sized by distance, with a three-line data tag beside them.
private func drawTarget(
    _ ctx: GraphicsContext, _ ink: Ink, _ p: Projected, selected: Bool, withLabel: Bool, rangeM: Double,
    _ c: PfdColors, _ size: CGSize
) {
    let near = nearness(p.enu.groundDistM, rangeM)
    let W = Double(size.width), H = Double(size.height)
    let cx = p.sp.x, cy = p.sp.y
    let half = 11 + 27 * near   // bracket half-width: 11 pt far → 38 pt close
    let corner = half * 0.45
    let stroke = 1.6 + 1.4 * near + (selected ? 1.0 : 0.0)
    let below = p.enu.elevationDeg < 0
    let color = trafficColor(p.ac, selected: selected, c).opacity(below ? 0.5 : 1)

    // Dark under-stroke so brackets stay visible against bright sky.
    let br = brackets(cx, cy, half, corner)
    ctx.stroke(br, with: .color(shadow()), style: StrokeStyle(lineWidth: CGFloat(stroke + 2), lineCap: .square))
    ctx.stroke(br, with: .color(color), style: StrokeStyle(lineWidth: CGFloat(stroke), lineCap: .square))
    if selected {
        // A small diamond in the middle marks the locked target, like a waypoint bug.
        let d = 3.5
        var dia = Path()
        dia.move(to: CGPoint(x: cx, y: cy - d)); dia.addLine(to: CGPoint(x: cx + d, y: cy))
        dia.addLine(to: CGPoint(x: cx, y: cy + d)); dia.addLine(to: CGPoint(x: cx - d, y: cy))
        dia.closeSubpath()
        ctx.fill(dia, with: .color(color))
    }
    guard withLabel else { return }

    // Tag text: 11 pt far → 16 pt close.
    let big = CGFloat(11 + Int((5 * near).rounded()))
    let small = big - 2
    let alt = p.ac.onGround ? "GND" : Fmt.altShort(p.ac.displayAltFt) + Fmt.trendArrow(p.ac.verticalRateFpm)
    let t1 = ink.resolve(p.ac.label, pfdFont(big), color)
    let t2 = ink.resolve(alt, pfdFont(small), c.text)
    let t3 = ink.resolve(Fmt.distShort(p.enu.groundDistM), pfdFont(small), c.value)
    let s1 = ink.size(t1), s2 = ink.size(t2), s3 = ink.size(t3)
    let w = max(s1.w, s2.w, s3.w)
    let h = s1.h + s2.h + s3.h
    let pad = 3.0, gap = 5.0
    // Keep tags clear of the elevation tape on the right (62 pt wide + margins).
    let rightLimit = W - 76
    let fitsRight = cx + half + gap + w + 2 * pad <= rightLimit
    let rightSide = fitsRight || cx < W / 2
    let left = rightSide ? cx + half + gap + pad : cx - half - gap - pad - w
    let top = min(max(cy - h / 2, pad), H - h - pad)
    let box = CGRect(x: left - pad, y: top - pad, width: w + 2 * pad, height: h + 2 * pad)
    ctx.fill(Path(box), with: .color(Color.black.opacity(selected ? 0.7 : 0.45)))
    if selected { ctx.stroke(Path(box), with: .color(color), lineWidth: 1) }
    ink.draw(t1, topLeft: CGPoint(x: left, y: top))
    ink.draw(t2, topLeft: CGPoint(x: left, y: top + s1.h))
    ink.draw(t3, topLeft: CGPoint(x: left, y: top + s1.h + s2.h))
}

private func brackets(_ cx: Double, _ cy: Double, _ half: Double, _ corner: Double) -> Path {
    let l = cx - half, r = cx + half, t = cy - half, b = cy + half
    var p = Path()
    p.move(to: CGPoint(x: l, y: t + corner)); p.addLine(to: CGPoint(x: l, y: t)); p.addLine(to: CGPoint(x: l + corner, y: t))
    p.move(to: CGPoint(x: r - corner, y: t)); p.addLine(to: CGPoint(x: r, y: t)); p.addLine(to: CGPoint(x: r, y: t + corner))
    p.move(to: CGPoint(x: r, y: b - corner)); p.addLine(to: CGPoint(x: r, y: b)); p.addLine(to: CGPoint(x: r - corner, y: b))
    p.move(to: CGPoint(x: l + corner, y: b)); p.addLine(to: CGPoint(x: l, y: b)); p.addLine(to: CGPoint(x: l, y: b - corner))
    return p
}

/// Lock marker (Vector Scope skin): four small inward-pointing triangles around the target, sized by distance.
private func drawScopeTarget(
    _ ctx: GraphicsContext, _ ink: Ink, _ p: Projected, selected: Bool, withLabel: Bool, near: Double,
    _ c: PfdColors, _ size: CGSize
) {
    let W = Double(size.width)
    let cx = p.sp.x, cy = p.sp.y
    let half = 10 + 22 * near
    let t = 3 + 3 * near + (selected ? 1.5 : 0.0)
    let below = p.enu.elevationDeg < 0
    let col = trafficColor(p.ac, selected: selected, c).opacity(below ? 0.5 : 1)
    for (dx, dy) in [(0.0, -1.0), (1.0, 0.0), (0.0, 1.0), (-1.0, 0.0)] {
        let tipX = cx + dx * half * 0.55, tipY = cy + dy * half * 0.55
        let baseX = cx + dx * half, baseY = cy + dy * half
        let nx = -dy, ny = dx
        var path = Path()
        path.move(to: CGPoint(x: tipX, y: tipY))
        path.addLine(to: CGPoint(x: baseX + nx * t, y: baseY + ny * t))
        path.addLine(to: CGPoint(x: baseX - nx * t, y: baseY - ny * t))
        path.closeSubpath()
        ctx.stroke(path, with: .color(Color.black.opacity(0.4)), lineWidth: 3)
        ctx.fill(path, with: .color(col))
    }
    if selected {
        let r = half + 6
        ctx.stroke(Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: 2 * r, height: 2 * r)),
                   with: .color(col), style: StrokeStyle(lineWidth: 1.2, dash: [6, 5]))
    }
    guard withLabel else { return }
    let s1 = CGFloat(10 + Int((4 * near).rounded()))
    let alt = p.ac.onGround ? "GND" : Fmt.altShort(p.ac.displayAltFt)
    let l1 = ink.resolve(p.ac.label, monoFont(s1), col)
    let l2 = ink.resolve("\(alt) \(Fmt.distShort(p.enu.groundDistM))", monoFont(s1 - 1, bold: false), c.text)
    let z1 = ink.size(l1), z2 = ink.size(l2)
    let w = max(z1.w, z2.w)
    let left = cx + half + 6
    let x = left + w < W - 8 ? left : cx - half - 6 - w
    let y = cy - (z1.h + z2.h) / 2
    ctx.fill(Path(CGRect(x: x - 3, y: y - 2, width: w + 6, height: z1.h + z2.h + 4)),
             with: .color(Color.black.opacity(selected ? 0.6 : 0.35)))
    ink.draw(l1, topLeft: CGPoint(x: x, y: y))
    ink.draw(l2, topLeft: CGPoint(x: x, y: y + z1.h))
}

/// Chevron at the screen edge pointing toward an off-screen aircraft.
private func drawEdgeArrow(_ ctx: GraphicsContext, _ ink: Ink, _ p: Projected, selected: Bool, _ c: PfdColors, _ size: CGSize) {
    let inset = 30.0
    let W = Double(size.width), H = Double(size.height)
    let cx = W / 2, cy = H / 2
    let dx = cos(p.sp.edgeAngle), dy = -sin(p.sp.edgeAngle)
    let tx = abs(dx) < 1e-4 ? Double.greatestFiniteMagnitude : (cx - inset) / abs(dx)
    let ty = abs(dy) < 1e-4 ? Double.greatestFiniteMagnitude : (cy - inset) / abs(dy)
    let t = min(tx, ty)
    let tipX = cx + dx * t, tipY = cy + dy * t
    let nx = -dy, ny = dx
    let len = selected ? 18.0 : 12.0
    let color = trafficColor(p.ac, selected: selected, c).opacity(selected ? 1 : 0.75)
    let backX = tipX - dx * len, backY = tipY - dy * len
    var chevron = Path()
    chevron.move(to: CGPoint(x: backX + nx * len * 0.6, y: backY + ny * len * 0.6))
    chevron.addLine(to: CGPoint(x: tipX, y: tipY))
    chevron.addLine(to: CGPoint(x: backX - nx * len * 0.6, y: backY - ny * len * 0.6))
    ctx.stroke(chevron, with: .color(shadow()), lineWidth: 5)
    ctx.stroke(chevron, with: .color(color), lineWidth: selected ? 3 : 2.2)
    if selected {
        let label = ink.resolve("\(p.ac.label) \(Fmt.distShort(p.enu.groundDistM))", pfdFont(13), c.selected)
        let ls = ink.size(label)
        let posX = tipX - dx * (len + 12), posY = tipY - dy * (len + 12)
        let left = min(max(posX - ls.w / 2, 4), W - ls.w - 4)
        let top = min(max(posY - ls.h / 2, 4), H - ls.h - 4)
        ctx.fill(Path(CGRect(x: left - 3, y: top, width: ls.w + 6, height: ls.h)), with: .color(shadow(0.6)))
        ink.draw(label, topLeft: CGPoint(x: left, y: top))
    }
}
