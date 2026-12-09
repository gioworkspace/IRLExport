import SwiftUI

// IRL Export hardware design system.
// Built from the IRL Export Design Kit: IRLHardware.xcassets supplies the molded surfaces,
// LEDs, PCB, shell, vent, screws and wordmark; everything interactive is native SwiftUI.
// These views are presentation only. No scanning or reconstruction logic belongs here.

enum IRLTheme {
    /// Chassis navy #0D1C2B
    static let navy = Color(red: 0.051, green: 0.110, blue: 0.169)
    /// PCB teal #214D53
    static let pcb = Color(red: 0.129, green: 0.302, blue: 0.325)
    /// Lavender #AEBCE6
    static let lavender = Color(red: 0.682, green: 0.737, blue: 0.902)
    /// Translucent violet casing tint used over the PCB (approved reconstruction mockup).
    static let casing = Color(red: 0.600, green: 0.545, blue: 0.890)
    /// Ice cyan #A6E0F0
    static let cyan = Color(red: 0.651, green: 0.878, blue: 0.941)
    /// LCD pale moss #A6BF8F
    static let lcd = Color(red: 0.651, green: 0.749, blue: 0.561)
    /// LCD ink #1A302B
    static let ink = Color(red: 0.102, green: 0.188, blue: 0.169)
    /// Ready LED green #BFEA78
    static let ledGreen = Color(red: 0.749, green: 0.918, blue: 0.471)
    static let amber = Color(red: 0.580, green: 0.380, blue: 0.040)
    static let red = Color(red: 0.640, green: 0.130, blue: 0.120)
    /// Pale label text on plastic
    static let pale = Color(red: 0.92, green: 0.95, blue: 1.0)

    static func mono(_ style: Font.TextStyle = .body, weight: Font.Weight = .regular) -> Font {
        .system(style, design: .monospaced).weight(weight)
    }
}

// MARK: - Surfaces

/// A resizable molded surface from the asset catalog (cap insets keep the corners intact).
struct IRLSurface: View {
    let name: String
    var inset: CGFloat = 18

    var body: some View {
        Image(name)
            .resizable(capInsets: EdgeInsets(top: inset, leading: inset, bottom: inset, trailing: inset), resizingMode: .stretch)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}

/// Full-screen faceplate: PCB, translucent violet plastic and the shell overlay.
/// Purely decorative, behind all content, never hit-testable.
struct IRLChassis<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        ZStack {
            GeometryReader { proxy in
                ZStack {
                    IRLTheme.navy
                    Image("IRL_PCB")
                        .resizable()
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                    LinearGradient(
                        colors: [IRLTheme.casing.opacity(0.62), IRLTheme.casing.opacity(0.40), IRLTheme.casing.opacity(0.52)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    Image("IRL_Shell")
                        .resizable()
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                }
            }
            .ignoresSafeArea()
            .accessibilityHidden(true)
            .allowsHitTesting(false)

            content
                .padding(.horizontal, 14)
        }
        .background(IRLTheme.navy)
    }
}

/// Clear molded plastic plate (translucent, slightly violet, with a highlight edge).
struct IRLPlate<Content: View>: View {
    var padding: CGFloat = 12
    private let content: Content

    init(padding: CGFloat = 12, @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.content = content()
    }

    var body: some View {
        content
            .padding(padding)
            .background {
                ZStack {
                    IRLSurface(name: "IRL_PanelClear")
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(IRLTheme.casing.opacity(0.30))
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(IRLTheme.pale.opacity(0.35), lineWidth: 1)
                }
                .allowsHitTesting(false)
            }
    }
}

/// Green LCD panel. Text inside uses LCD ink and the system monospaced font.
struct IRLLCD<Content: View>: View {
    var padding: CGFloat = 16
    private let content: Content

    init(padding: CGFloat = 16, @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.content = content()
    }

    var body: some View {
        content
            .font(IRLTheme.mono(.callout))
            .foregroundStyle(IRLTheme.ink)
            .tint(IRLTheme.ink)
            // Native controls on the pale LCD use their light appearance so they stay readable.
            .environment(\.colorScheme, .light)
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { IRLSurface(name: "IRL_LCD", inset: 17) }
    }
}

/// Dark glass viewport frame for the live camera and the full-colour model.
struct IRLViewport<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(6)
            .background { IRLSurface(name: "IRL_Viewport", inset: 17) }
    }
}

// MARK: - Buttons

/// Molded hardware key. Selected keys use the lit (green) surface.
struct IRLHardwareButtonStyle: ButtonStyle {
    var selected = false
    var compact = false
    @Environment(\.isEnabled) private var isEnabled

    init(selected: Bool = false, compact: Bool = false) {
        self.selected = selected
        self.compact = compact
    }

    func makeBody(configuration: Configuration) -> some View {
        let asset = !isEnabled ? "IRL_ButtonDisabled"
            : configuration.isPressed ? "IRL_ButtonPressed"
            : selected ? "IRL_ButtonActive" : "IRL_Button"
        configuration.label
            .font(IRLTheme.mono(compact ? .caption : .subheadline, weight: .semibold))
            .textCase(.uppercase)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(IRLTheme.ink)
            .padding(.horizontal, compact ? 12 : 18)
            .padding(.vertical, compact ? 8 : 14)
            .frame(maxWidth: .infinity, minHeight: compact ? 44 : 54)
            .background { IRLSurface(name: asset, inset: compact ? 14 : 18) }
            .contentShape(Rectangle())
            .opacity(isEnabled ? 1 : 0.7)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

/// Round molded key (stop / shutter / shortcut buttons).
struct IRLRoundButtonStyle: ButtonStyle {
    var diameter: CGFloat = 60
    var selected = false
    @Environment(\.isEnabled) private var isEnabled

    init(diameter: CGFloat = 60, selected: Bool = false) {
        self.diameter = diameter
        self.selected = selected
    }

    func makeBody(configuration: Configuration) -> some View {
        let asset = !isEnabled ? "IRL_ButtonDisabled"
            : configuration.isPressed ? "IRL_ButtonPressed"
            : selected ? "IRL_ButtonActive" : "IRL_Button"
        configuration.label
            .font(.system(size: diameter * 0.32, weight: .semibold))
            .foregroundStyle(IRLTheme.ink)
            .frame(width: diameter, height: diameter)
            .background {
                IRLSurface(name: asset, inset: min(18, diameter / 4))
                    .clipShape(Circle())
                    .overlay(Circle().strokeBorder(IRLTheme.pale.opacity(0.5), lineWidth: 1))
            }
            .contentShape(Circle())
            .opacity(isEnabled ? 1 : 0.7)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
    }
}

// MARK: - Indicators

enum IRLIndicatorState {
    case off, ready, warning, error
}

/// Status LED, always paired with a text state.
struct IRLIndicator: View {
    let state: IRLIndicatorState
    let label: String
    var labelColor: Color = IRLTheme.pale

    private var asset: String {
        switch state {
        case .off: return "IRL_LEDOff"
        case .ready: return "IRL_LEDGreen"
        case .warning: return "IRL_LEDAmber"
        case .error: return "IRL_LEDRed"
        }
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(asset)
                .resizable()
                .frame(width: 20, height: 20)
                .accessibilityHidden(true)
            Text(label)
                .font(IRLTheme.mono(.caption, weight: .semibold))
                .foregroundStyle(labelColor)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(stateDescription)
    }

    private var stateDescription: String {
        switch state {
        case .off: return "off"
        case .ready: return "on"
        case .warning: return "warning"
        case .error: return "error"
        }
    }
}

/// Segmented LCD progress. Only pass measured progress in 0...1; nil means indeterminate.
struct IRLSegmentProgress: View {
    let progress: Double?
    var segments = 20

    var body: some View {
        if let progress, progress.isFinite {
            let value = min(1, max(0, progress))
            HStack(spacing: 10) {
                HStack(spacing: 3) {
                    ForEach(0..<segments, id: \.self) { index in
                        RoundedRectangle(cornerRadius: 1)
                            .fill(Double(index + 1) / Double(segments) <= value + 0.0001 ? IRLTheme.ink : IRLTheme.ink.opacity(0.14))
                            .frame(height: 16)
                    }
                }
                .padding(3)
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(IRLTheme.ink, lineWidth: 1.5))
                .accessibilityHidden(true)
                Text(value, format: .percent.precision(.fractionLength(0)))
                    .font(IRLTheme.mono(.callout, weight: .semibold))
                    .monospacedDigit()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Progress")
            .accessibilityValue(Text(value, format: .percent.precision(.fractionLength(0))))
        } else {
            HStack(spacing: 10) {
                ProgressView().tint(IRLTheme.ink)
                Text("Waiting for progress…")
                    .font(IRLTheme.mono(.caption))
            }
        }
    }
}

// MARK: - Decorations

struct IRLScrew: View {
    var body: some View {
        Image("IRL_Screw")
            .resizable()
            .frame(width: 16, height: 16)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}

struct IRLVent: View {
    var body: some View {
        Image("IRL_Vent")
            .resizable()
            .scaledToFit()
            .frame(width: 64, height: 34)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}

/// LCD corner brackets (viewfinder frame).
struct IRLCornerBrackets: View {
    var color: Color = IRLTheme.ink
    var length: CGFloat = 18

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            Path { path in
                path.move(to: CGPoint(x: 0, y: length)); path.addLine(to: .zero); path.addLine(to: CGPoint(x: length, y: 0))
                path.move(to: CGPoint(x: w - length, y: 0)); path.addLine(to: CGPoint(x: w, y: 0)); path.addLine(to: CGPoint(x: w, y: length))
                path.move(to: CGPoint(x: w, y: h - length)); path.addLine(to: CGPoint(x: w, y: h)); path.addLine(to: CGPoint(x: w - length, y: h))
                path.move(to: CGPoint(x: length, y: h)); path.addLine(to: CGPoint(x: 0, y: h)); path.addLine(to: CGPoint(x: 0, y: h - length))
            }
            .stroke(color, lineWidth: 2)
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

/// Neutral LCD illustration: a wireframe cube over a perspective grid. It is a placeholder
/// graphic and is never presented as the model being reconstructed.
struct IRLWireCubeIllustration: View {
    var color: Color = IRLTheme.ink

    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            // Floor grid
            var grid = Path()
            let horizon = h * 0.62
            for i in 0...8 {
                let x = w * CGFloat(i) / 8
                grid.move(to: CGPoint(x: w / 2 + (x - w / 2) * 0.35, y: horizon))
                grid.addLine(to: CGPoint(x: x, y: h))
            }
            for i in 0...4 {
                let t = CGFloat(i) / 4
                let y = horizon + (h - horizon) * t * t
                let spread = 0.35 + 0.65 * t * t
                grid.move(to: CGPoint(x: w / 2 - w / 2 * spread, y: y))
                grid.addLine(to: CGPoint(x: w / 2 + w / 2 * spread, y: y))
            }
            context.stroke(grid, with: .color(color.opacity(0.35)), lineWidth: 1)

            // Isometric cube
            let s = min(w, h) * 0.26
            let cx = w / 2, cy = h * 0.46
            let dx = s * 0.866, dy = s * 0.5
            let top = CGPoint(x: cx, y: cy - s)
            let left = CGPoint(x: cx - dx, y: cy - s + dy)
            let right = CGPoint(x: cx + dx, y: cy - s + dy)
            let front = CGPoint(x: cx, y: cy - s + 2 * dy)
            func down(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x, y: p.y + s) }
            var cube = Path()
            cube.move(to: top); cube.addLine(to: left); cube.addLine(to: front); cube.addLine(to: right); cube.closeSubpath()
            cube.move(to: left); cube.addLine(to: down(left)); cube.addLine(to: down(front)); cube.addLine(to: down(right)); cube.addLine(to: right)
            cube.move(to: front); cube.addLine(to: down(front))
            context.stroke(cube, with: .color(color), lineWidth: 2)
            var hidden = Path()
            hidden.move(to: top); hidden.addLine(to: down(top))
            hidden.move(to: down(left)); hidden.addLine(to: down(top)); hidden.addLine(to: down(right))
            context.stroke(hidden, with: .color(color.opacity(0.3)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

// MARK: - Formatting

enum Format {
    static func bytes(_ value: Int64?) -> String {
        guard let value else { return "Unavailable" }
        return ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
    }

    static func count(_ value: Int?) -> String {
        guard let value else { return "Unavailable" }
        return value.formatted(.number.grouping(.automatic))
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 { return String(format: "%d:%02d:%02d", hours, minutes, secs) }
        return String(format: "%02d:%02d", minutes, secs)
    }

    static func meters(_ value: Double) -> String {
        if value < 1 { return String(format: "%.1f cm", value * 100) }
        return String(format: "%.2f m", value)
    }

    static func dimensions(_ dimensions: ModelDimensions?) -> String {
        guard let d = dimensions else { return "Unavailable" }
        return String(format: "%.2f × %.2f × %.2f m", d.width, d.height, d.depth)
    }

    static func date(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .shortened)
    }
}
