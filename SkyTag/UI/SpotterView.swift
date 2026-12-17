import AVFoundation
import SwiftUI
import UIKit

private let compassMsg = "COMPASS CAL – TAP FOR HELP"

@MainActor
struct SpotterView: View {
    @Environment(\.pfd) private var c
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @ObservedObject var model: AppModel
    @ObservedObject var location: LocationTracker
    @Binding var cameraGranted: Bool

    @StateObject private var camera = CameraController()
    @State private var orientation = OrientationTracker()
    @State private var store = FrameStore()
    @State private var showList = false
    @State private var showSettings = false
    @State private var showManifesto = false
    @State private var showCompassHelp = false
    @State private var sighting: SightingSession?
    @State private var launchPrompt: Astro.Body?
    @State private var running = false

    private var skin: Skin { Skin.byId(model.settings.skinId) }

    var body: some View {
        ZStack {
            if cameraGranted {
                CameraPreview(session: camera.session).ignoresSafeArea()
            } else {
                Color(argb: 0xFF040A12).ignoresSafeArea()
            }
            overlay
            GeometryReader { geo in hud(height: geo.size.height) }
        }
        .background(Color.black)
        .onAppear {
            location.onUpdate = { p in Task { @MainActor in model.onLocation(p) } }
            UIApplication.shared.isIdleTimerDisabled = true
            startAll()
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            stopAll()
        }
        .onChange(of: scenePhase) {
            switch scenePhase {
            case .active: startAll()
            case .inactive: stopAll()
            case .background:
                stopAll()
                // Once the app is in the background, drop the position from memory too.
                model.forgetLocation()
            @unknown default: break
            }
        }
        .onChange(of: cameraGranted) { if cameraGranted { camera.start() } }
        .onChange(of: sighting == nil) { camera.setLowExposure(sighting != nil) }
        .onChange(of: model.user != nil) { maybeOfferSighting() }
        .sheet(isPresented: $showList) {
            NearbySheet(items: store.last.listed, selectedHex: model.selectedHex) { hex in
                model.selectedHex = hex
                showList = false
            }
            .environment(\.pfd, c)
            .presentationDetents([.medium, .large])
            .presentationBackground(.clear)
        }
        .sheet(isPresented: $showSettings) {
            SettingsSheet(
                model: model,
                onCompassHelp: { showSettings = false; showCompassHelp = true },
                onSight: { showSettings = false; startSighting() },
                onManifesto: { showSettings = false; showManifesto = true }
            )
            .environment(\.pfd, c)
            .presentationBackground(.clear)
        }
        .sheet(isPresented: $showManifesto) {
            ManifestoView(onClose: { showManifesto = false })
                .environment(\.pfd, c)
                .presentationBackground(.clear)
        }
        .sheet(isPresented: $showCompassHelp) {
            CompassHelpSheet(
                orientation: orientation,
                onSight: { showCompassHelp = false; startSighting() },
                onClose: { showCompassHelp = false }
            )
            .environment(\.pfd, c)
            .presentationBackground(.clear)
        }
        .sheet(item: Binding(get: { launchPrompt.map(PromptItem.init) }, set: { if $0 == nil { launchPrompt = nil } })) { item in
            LaunchSightSheet(
                body0: item.body,
                onSight: { again in
                    if !again { update { $0.askSightOnLaunch = false } }
                    launchPrompt = nil
                    sighting = SightingSession(body: item.body, before: model.settings)
                },
                onSkip: { again in
                    if !again { update { $0.askSightOnLaunch = false } }
                    launchPrompt = nil
                }
            )
            .environment(\.pfd, c)
            .presentationDetents([.medium])
            .presentationBackground(.clear)
        }
    }

    // MARK: - Overlay

    private var overlay: some View {
        GeometryReader { geo in
            TimelineView(.animation) { tl in
                let f = SkyEngine.frame(
                    date: tl.date, size: geo.size, model: model, orientation: orientation,
                    lens: camera.lens, cameraOn: cameraGranted && camera.lens != nil, sighting: sighting
                )
                let _ = (store.last = f)
                Canvas { ctx, _ in
                    drawOverlay(ctx, f, model: model, skin: skin, c: c, sighting: sighting)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(coordinateSpace: .local) { loc in
                guard sighting == nil else { return }
                tap(at: loc)
            }
            .gesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { g in
                        guard let s = sighting else { return }
                        s.drag = CGSize(width: s.dragBase.width + g.translation.width, height: s.dragBase.height + g.translation.height)
                    }
                    .onEnded { _ in
                        guard let s = sighting else { return }
                        s.dragBase = s.drag
                    },
                including: sighting == nil ? .none : .all
            )
        }
        .ignoresSafeArea()
    }

    private func tap(at loc: CGPoint) {
        let hit = store.last.items
            .filter { $0.sp.onScreen }
            .map { ($0, hypot($0.sp.x - Double(loc.x), $0.sp.y - Double(loc.y))) }
            .filter { $0.1 <= 44 }
            .min { $0.1 < $1.1 }
        if let hit { model.selectedHex = hit.0.ac.hex }
    }

    // MARK: - Heads-up controls

    @ViewBuilder
    private func hud(height: CGFloat) -> some View {
        // Room kept clear on the right for the elevation tape (PFD skin only).
        let rightGutter: CGFloat = skin == .pfd ? 70 : 6
        ZStack(alignment: .trailing) {
            VStack(spacing: 4) {
                if skin != .scope {
                    TimelineView(.periodic(from: .now, by: 1)) { tl in dataBar(now: tl.date) }
                }
                if skin == .pfd {
                    AzimuthTape(store: store, selectedHex: model.selectedHex, c: c)
                        .frame(height: 54)
                        .padding(.horizontal, 6)
                }
                TimelineView(.periodic(from: .now, by: 1)) { _ in advisories(endPad: rightGutter) }
                Spacer(minLength: 0)
                bottom(rightGutter: rightGutter, maxDetails: height * 0.42)
            }
            if skin == .pfd {
                ElevationTape(store: store, selectedHex: model.selectedHex, c: c)
                    .frame(width: 62, height: min(max(height * 0.46, 180), 420))
                    .padding(.trailing, 6)
                    .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder
    private func bottom(rightGutter: CGFloat, maxDetails: CGFloat) -> some View {
        if let session = sighting {
            // Re-read each second so the sun/moon azimuth and elevation stay current.
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                SightingPanel(
                    session: session, current: store.last.sight?.sight, settings: model.settings,
                    onSet: { if let s = applySighting(session, store.last.sight, model.settings) { model.settings = s } },
                    onSkip: { session.step = .done; session.message = nil },
                    onCancel: {
                        update { $0.headingOffsetDeg = session.before.headingOffsetDeg; $0.scale = session.before.scale }
                        sighting = nil
                    },
                    onDone: { sighting = nil }
                )
            }
        } else {
            TimelineView(.periodic(from: .now, by: 1)) { tl in
                VStack(spacing: 4) {
                    if let hex = model.selectedHex, let ac = model.traffic.first(where: { $0.hex == hex }) {
                        DetailsWindow(
                            ac: ac, enu: store.last.items.first(where: { $0.ac.hex == hex })?.enu, now: tl.date,
                            maxHeight: maxDetails, onClose: { model.selectedHex = nil }
                        )
                        .frame(maxWidth: 460)
                        .padding(.horizontal, 6)
                        .padding(.trailing, rightGutter)
                    }
                    if skin == .scope { scopeBottom(now: tl.date) }
                }
            }
            softkeys
        }
    }

    private var softkeys: some View {
        HStack(spacing: 4) {
            Softkey("NRST") { showList = true }
            if !cameraGranted { Softkey("CAM") { requestCamera() } }
            Softkey("SETUP") { showSettings = true }
        }
        .padding(6)
    }

    private func dataBar(now: Date) -> some View {
        let state = feedState(now: now)
        return HStack {
            field("TRFC", "\(store.last.items.count)")
            Spacer(minLength: 4)
            field("RNG", "\(Int(model.settings.rangeNm))NM")
            Spacer(minLength: 4)
            field("GPS", model.user?.accuracyM.map { "±\(Int($0))M" } ?? "---")
            Spacer(minLength: 4)
            Text(state.0.hasPrefix("PAUSED") ? "FEED \(state.0)" : state.0).font(pfdFont(13)).foregroundColor(state.1)
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .pfdPanel(c)
        .padding(.horizontal, 6)
    }

    private func field(_ label: String, _ value: String) -> some View {
        HStack(spacing: 4) {
            Text(label).font(pfdFont(11, bold: false)).foregroundColor(c.text)
            Text(value).font(pfdFont(14)).foregroundColor(c.value)
        }
    }

    /// Feed status text and colour, shared by the data bar and the scope panels.
    private func feedState(now: Date) -> (String, Color) {
        switch model.status {
        case .waitingForLocation: return ("GPS WAIT", c.advisory)
        case .loading: return ("LOADING", c.advisory)
        case .live: return ("LIVE \(max(0, Int(now.timeIntervalSince(model.lastUpdate))))s", c.value)
        case .error: return ("NO DATA", c.warning)
        case .paused: return ("PAUSED \(max(0, Int(model.pausedUntil.timeIntervalSince(now))))s", c.advisory)
        }
    }

    /// Advisory messages: yellow caps text in black boxes, like the G1000 alerts window.
    private func advisories(endPad: CGFloat) -> some View {
        var msgs: [(String, Color)] = []
        if !orientation.available { msgs.append(("NO ORIENTATION SENSOR – LABELS CAN'T BE AIMED", c.warning)) }
        if orientation.needsCalibration() { msgs.append((compassMsg, c.advisory)) }
        if !location.precise {
            msgs.append(("APPROX LOCATION – LABELS MAY BE OFF", c.advisory))
        } else if let acc = model.user?.accuracyM, acc > 200 {
            msgs.append(("GPS ACCURACY LOW", c.advisory))
        }
        if let u = model.user, !u.hasAltitude { msgs.append(("NO GPS ALTITUDE YET", c.advisory)) }
        if !cameraGranted { msgs.append(("CAMERA OFF – PRESS CAM TO ENABLE", c.text)) }
        return VStack(alignment: .leading, spacing: 3) {
            ForEach(msgs.indices, id: \.self) { i in
                let text = msgs[i].0
                let color = msgs[i].1
                Text(text).font(pfdFont(12)).foregroundColor(color)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .pfdPanel(c)
                    .onTapGesture { if text == compassMsg { showCompassHelp = true } }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 6)
        .padding(.trailing, endPad)
    }

    /// Vector Scope bottom row, kept sparse: feed age and traffic count on the left, the scope in the
    /// centre, and the locked aircraft on the right only while there is a lock.
    private func scopeBottom(now: Date) -> some View {
        let state = feedState(now: now)
        let sel = store.last.items.first { $0.ac.hex == model.selectedHex }
        return HStack(alignment: .bottom, spacing: 6) {
            ScopeSidePanel(c: c, alignEnd: false) {
                ScopeStat(label: "FEED", value: state.0, valueColor: state.1, c: c, alignEnd: false)
                ScopeStat(label: "TRFC", value: "\(store.last.items.count)", valueColor: c.value, c: c, alignEnd: false)
            }
            .frame(maxWidth: .infinity, alignment: .bottomLeading)
            RadarScope(store: store, selectedHex: model.selectedHex, rangeNm: model.settings.rangeNm, c: c)
                .frame(width: 150, height: 150)
            ZStack(alignment: .bottomTrailing) {
                if let sel {
                    ScopeSidePanel(c: c, alignEnd: true) {
                        ScopeStat(label: "LOCK", value: sel.ac.label, valueColor: c.selected, c: c, alignEnd: true)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .bottomTrailing)
        }
        .padding(.horizontal, 6).padding(.top, 4)
    }

    // MARK: - Actions

    private func update(_ change: (inout Settings) -> Void) {
        var v = model.settings
        change(&v)
        model.settings = v
    }

    private func startAll() {
        guard !running else { return }
        running = true
        orientation.start()
        location.start()
        model.start()
        if cameraGranted { camera.start() }
        maybeOfferSighting()
    }

    private func stopAll() {
        guard running else { return }
        running = false
        orientation.stop()
        location.stop()
        model.stop()
        camera.stop()
    }

    private func requestCamera() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .notDetermined:
            CameraController.requestAccess { ok in cameraGranted = ok }
        default:
            // Already refused: iOS only lets the user change it in Settings.
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        }
    }

    /// Starts a sighting on the sun if it's up, otherwise the moon.
    private func startSighting() {
        var body: Astro.Body = .sun
        if let u = model.user, Astro.sight(.sun, at: Date(), lat: u.lat, lon: u.lon, heightM: u.heightM).elevationDeg <= 2 {
            body = .moon
        }
        sighting = SightingSession(body: body, before: model.settings)
    }

    /// Once per launch, after saved settings and a location fix are in: offer a sighting if the sun or moon is up.
    private func maybeOfferSighting() {
        guard !model.launchSightPromptDone, model.settingsLoaded, cameraGranted, let u = model.user else { return }
        model.launchSightPromptDone = true
        if model.settings.askSightOnLaunch && sighting == nil {
            launchPrompt = bodyToSight(date: Date(), user: u)
        }
    }
}

/// Wraps the launch prompt's body for `.sheet(item:)`.
private struct PromptItem: Identifiable {
    let body: Astro.Body
    var id: String { body == .sun ? "sun" : "moon" }
}
