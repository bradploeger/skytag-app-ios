import SwiftUI

extension Color {
    /// 0xAARRGGBB, as in the Android palettes.
    init(argb: UInt32) {
        self.init(
            .sRGB,
            red: Double((argb >> 16) & 0xFF) / 255,
            green: Double((argb >> 8) & 0xFF) / 255,
            blue: Double(argb & 0xFF) / 255,
            opacity: Double((argb >> 24) & 0xFF) / 255
        )
    }
}

/// A display colour scheme, modelled on glass-cockpit conventions: one colour for traffic, a distinct
/// "bug" colour for the selected target (magenta on the G1000), readout values, yellow advisories, red
/// warnings, and translucent black panels with grey borders.
struct PfdColors: Equatable {
    let id: String
    let name: String
    /// Traffic brackets, tape tick marks for traffic.
    let target: Color
    /// Selected target and its bugs on the tapes.
    let selected: Color
    /// Labels and tape scale text.
    let text: Color
    /// Readout values (data fields, tape readout boxes).
    let value: Color
    let advisory: Color
    let warning: Color
    /// Military traffic.
    let special: Color
    /// Centre boresight symbol.
    let boresight: Color
    let horizon: Color
    let panel: Color
    let tape: Color
    let border: Color
}

enum PfdPalettes {
    static let g1000 = PfdColors(
        id: "g1000", name: "G1000",
        target: Color(argb: 0xFF00E5FF), selected: Color(argb: 0xFFFF3CFF), text: .white, value: Color(argb: 0xFF3DFF6E),
        advisory: Color(argb: 0xFFFFE81A), warning: Color(argb: 0xFFFF3B30), special: Color(argb: 0xFFFFB300),
        boresight: Color(argb: 0xFFFFE81A), horizon: Color.white.opacity(0.55),
        panel: Color(argb: 0xD9000000), tape: Color(argb: 0x8C303030), border: Color(argb: 0xFF9A9A9A)
    )
    static let night = PfdColors(
        id: "night", name: "Night (red)",
        target: Color(argb: 0xFFFF4A2E), selected: Color(argb: 0xFFFFB4A3), text: Color(argb: 0xFFFF8F7A), value: Color(argb: 0xFFFF6A50),
        advisory: Color(argb: 0xFFFFC2B3), warning: Color(argb: 0xFFFF1A1A), special: Color(argb: 0xFFFF7A1A),
        boresight: Color(argb: 0xFFFF8F7A), horizon: Color(argb: 0x99FF4A2E),
        panel: Color(argb: 0xE0000000), tape: Color(argb: 0x8C200805), border: Color(argb: 0xFF7A2A20)
    )
    static let phosphor = PfdColors(
        id: "phosphor", name: "Green phosphor",
        target: Color(argb: 0xFF39FF14), selected: .white, text: Color(argb: 0xFFB9FFB0), value: Color(argb: 0xFF39FF14),
        advisory: Color(argb: 0xFFE6FF00), warning: Color(argb: 0xFFFF3B30), special: Color(argb: 0xFFE6FF00),
        boresight: Color(argb: 0xFFB9FFB0), horizon: Color(argb: 0x9939FF14),
        panel: Color(argb: 0xD9000A00), tape: Color(argb: 0x8C0A200A), border: Color(argb: 0xFF2E7D32)
    )
    static let amber = PfdColors(
        id: "amber", name: "Amber",
        target: Color(argb: 0xFFFFB000), selected: .white, text: Color(argb: 0xFFFFE0A0), value: Color(argb: 0xFFFFB000),
        advisory: Color(argb: 0xFFFFFF66), warning: Color(argb: 0xFFFF3B30), special: Color(argb: 0xFFFF7043),
        boresight: Color(argb: 0xFFFFE0A0), horizon: Color(argb: 0x99FFB000),
        panel: Color(argb: 0xD9000000), tape: Color(argb: 0x8C2A1C00), border: Color(argb: 0xFF8D6E00)
    )
    static let highContrast = PfdColors(
        id: "contrast", name: "High contrast",
        target: .white, selected: Color(argb: 0xFFFFFF00), text: .white, value: Color(argb: 0xFFFFFF00),
        advisory: Color(argb: 0xFFFFFF00), warning: Color(argb: 0xFFFF3B30), special: Color(argb: 0xFFFF9100),
        boresight: Color(argb: 0xFFFFFF00), horizon: Color.white.opacity(0.8),
        panel: Color(argb: 0xF0000000), tape: Color(argb: 0xCC000000), border: .white
    )

    static let all = [g1000, night, phosphor, amber, highContrast]
    static func byId(_ id: String) -> PfdColors { all.first { $0.id == id } ?? g1000 }
}

/// Display layouts. The colour scheme applies to all of them.
enum Skin: String, CaseIterable, Identifiable {
    case pfd, scope, minimal

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pfd: return "G1000 PFD"
        case .scope: return "Vector Scope"
        case .minimal: return "Minimal"
        }
    }

    var blurb: String {
        switch self {
        case .pfd: return "Azimuth and elevation tapes, corner brackets, softkeys"
        case .scope: return "Retro space-sim cockpit: radar scope at the bottom, lock markers, terminal text"
        case .minimal: return "Brackets and labels only, no tapes"
        }
    }

    static func byId(_ id: String) -> Skin { Skin(rawValue: id) ?? .pfd }
}

private struct PfdKey: EnvironmentKey {
    static let defaultValue = PfdPalettes.g1000
}

extension EnvironmentValues {
    var pfd: PfdColors {
        get { self[PfdKey.self] }
        set { self[PfdKey.self] = newValue }
    }
}

/// Avionics-style lettering.
func pfdFont(_ size: CGFloat, bold: Bool = true) -> Font { .system(size: size, weight: bold ? .bold : .medium) }
/// Fixed-width lettering for the Vector Scope skin.
func monoFont(_ size: CGFloat, bold: Bool = true) -> Font { .system(size: size, weight: bold ? .bold : .regular, design: .monospaced) }

extension View {
    /// A black data window with a thin grey border, like a G1000 inset window.
    func pfdPanel(_ c: PfdColors, highlight: Color? = nil) -> some View {
        background(c.panel).overlay(Rectangle().stroke(highlight ?? c.border, lineWidth: 1))
    }
}

/// A softkey: black key, grey frame, white caps label; inverted when `active`.
struct Softkey: View {
    @Environment(\.pfd) private var c
    let label: String
    var active = false
    var enabled = true
    let action: () -> Void

    init(_ label: String, active: Bool = false, enabled: Bool = true, action: @escaping () -> Void) {
        self.label = label
        self.active = active
        self.enabled = enabled
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(label.uppercased())
                .font(pfdFont(13))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundColor(!enabled ? c.text.opacity(0.35) : (active ? .black : c.text))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(active ? c.target : c.panel)
                .overlay(Rectangle().stroke(c.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

/// Section heading in the sheets.
struct SectionTitle: View {
    @Environment(\.pfd) private var c
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View {
        Text(title)
            .font(pfdFont(13))
            .foregroundColor(c.target)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(c.border.opacity(0.25))
            .padding(.top, 10)
    }
}

/// Sheet background used by every panel (near-black, square corners).
struct SheetBackground: View {
    var body: some View { Color(argb: 0xF2050505).ignoresSafeArea() }
}
