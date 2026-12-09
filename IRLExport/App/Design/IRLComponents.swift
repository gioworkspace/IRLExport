import Observation
import SwiftUI

// Shared IRL Export screen furniture: header, step pills, bottom navigation, D-pad and LCD rows.
// Every control here performs a real action supplied by the screen that uses it.

// MARK: - Navigation

/// Owns the navigation stack so that any screen (including the scan-flow cover) can switch screens.
@MainActor
@Observable
final class Navigator {
    var path: [Route] = []

    /// Pushes a screen on top of the current one.
    func push(_ route: Route) {
        path.append(route)
    }

    /// Switches to a top-level screen, as the bottom navigation keys do.
    func show(_ route: Route) {
        path = [route]
    }

    func remove(_ route: Route) {
        path.removeAll { $0 == route }
    }
}

// MARK: - Header

struct IRLHeaderAction {
    let systemImage: String
    let label: String
    let action: () -> Void
}

/// Wordmark plate with a small engraved tag, an optional labelled status LED and corner keys.
struct IRLHeader: View {
    var tagLines: [String] = ["3D SCAN", "RECONSTRUCT", "EXPORT"]
    var status: IRLStatus?
    var leading: IRLHeaderAction?
    var trailing: IRLHeaderAction?

    var body: some View {
        IRLPlate(padding: 10) {
            HStack(spacing: 10) {
                if let leading { key(leading) }
                Image("IRL_Wordmark")
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 170, maxHeight: 46)
                    .accessibilityLabel("IRL Export")
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 6) {
                    VStack(alignment: .leading, spacing: 1) {
                        ForEach(tagLines, id: \.self) { line in
                            Text(line)
                        }
                    }
                    .font(IRLTheme.mono(.caption2, weight: .semibold))
                    .foregroundStyle(IRLTheme.cyan)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(IRLTheme.navy.opacity(0.55))
                            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(IRLTheme.cyan.opacity(0.35), lineWidth: 1))
                    }
                    .accessibilityHidden(true)
                    if let status {
                        IRLIndicator(state: status.state, label: status.label)
                    }
                }
                if let trailing { key(trailing) }
            }
        }
        .overlay(alignment: .topLeading) { IRLScrew().offset(x: 6, y: 6) }
        .overlay(alignment: .bottomTrailing) { IRLScrew().offset(x: -6, y: -6) }
    }

    private func key(_ action: IRLHeaderAction) -> some View {
        Button(action: action.action) {
            Image(systemName: action.systemImage)
        }
        .buttonStyle(IRLRoundButtonStyle(diameter: 44))
        .accessibilityLabel(action.label)
    }
}

/// A status LED value and the text that always accompanies it.
struct IRLStatus {
    let state: IRLIndicatorState
    let label: String
}

// MARK: - Step pills

/// Shows where the current job is in the workflow. These pills are indicators, not buttons.
struct IRLStepPills: View {
    let steps: [String]
    let active: Int

    var body: some View {
        HStack(spacing: 8) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, title in
                let isActive = index == active
                let isDone = index < active
                HStack(spacing: 6) {
                    Circle()
                        .fill(isActive ? IRLTheme.ink : (isDone ? IRLTheme.ledGreen : IRLTheme.pale.opacity(0.35)))
                        .frame(width: 7, height: 7)
                    Text(title)
                        .font(IRLTheme.mono(.caption, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                .foregroundStyle(isActive ? IRLTheme.ink : IRLTheme.pale)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: 34)
                .background {
                    Capsule()
                        .fill(isActive ? AnyShapeStyle(IRLTheme.lavender) : AnyShapeStyle(IRLTheme.navy.opacity(0.35)))
                        .overlay(Capsule().strokeBorder(IRLTheme.pale.opacity(isActive ? 0.8 : 0.3), lineWidth: 1))
                        .shadow(color: isActive ? IRLTheme.lavender.opacity(0.6) : .clear, radius: 6)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(title)
                .accessibilityValue(isActive ? "current step" : (isDone ? "done" : "not started"))
            }
        }
        .padding(5)
        .background {
            Capsule()
                .fill(IRLTheme.casing.opacity(0.35))
                .overlay(Capsule().strokeBorder(IRLTheme.pale.opacity(0.3), lineWidth: 1))
        }
    }
}

// MARK: - Bottom navigation

enum IRLNavKey {
    case library, newScan, settings
}

/// LIBRARY / NEW SCAN / SETTINGS keys (references 02 and 06). The key for the current screen is lit.
struct IRLBottomNav: View {
    var current: IRLNavKey?
    var newScanEnabled = true
    let onSelect: (IRLNavKey) -> Void

    var body: some View {
        IRLPlate(padding: 8) {
            HStack(spacing: 8) {
                key(.library, title: "Library", systemImage: "folder")
                key(.newScan, title: "New Scan", systemImage: "scope")
                    .disabled(!newScanEnabled)
                key(.settings, title: "Settings", systemImage: "gearshape")
            }
        }
    }

    private func key(_ key: IRLNavKey, title: String, systemImage: String) -> some View {
        Button {
            onSelect(key)
        } label: {
            VStack(spacing: 3) {
                Image(systemName: systemImage)
                    .font(.system(size: 17, weight: .semibold))
                Text(title)
                    .font(IRLTheme.mono(.caption2, weight: .semibold))
            }
        }
        .buttonStyle(IRLHardwareButtonStyle(selected: current == key, compact: true))
        .accessibilityAddTraits(current == key ? .isSelected : [])
    }
}

// MARK: - D-pad

/// Functional D-pad: up/down move the list selection and the centre key opens the selected item.
/// Left and right are moulded plastic only and are not interactive.
struct IRLDPad: View {
    let canMove: Bool
    let canConfirm: Bool
    let onUp: () -> Void
    let onDown: () -> Void
    let onConfirm: () -> Void
    var confirmLabel = "Open selected item"

    private static let keySize: CGFloat = 46

    var body: some View {
        VStack(spacing: 2) {
            Button(action: onUp) { Image(systemName: "arrowtriangle.up.fill") }
                .buttonStyle(IRLHardwareButtonStyle(compact: true))
                .frame(width: Self.keySize, height: Self.keySize)
                .disabled(!canMove)
                .accessibilityLabel("Select previous")
            HStack(spacing: 2) {
                blank
                Button(action: onConfirm) { Image(systemName: "circle.fill").font(.system(size: 9)) }
                    .buttonStyle(IRLHardwareButtonStyle(compact: true))
                    .frame(width: Self.keySize, height: Self.keySize)
                    .disabled(!canConfirm)
                    .accessibilityLabel(confirmLabel)
                blank
            }
            Button(action: onDown) { Image(systemName: "arrowtriangle.down.fill") }
                .buttonStyle(IRLHardwareButtonStyle(compact: true))
                .frame(width: Self.keySize, height: Self.keySize)
                .disabled(!canMove)
                .accessibilityLabel("Select next")
        }
        .padding(8)
        .background {
            Circle()
                .fill(IRLTheme.casing.opacity(0.35))
                .overlay(Circle().strokeBorder(IRLTheme.pale.opacity(0.35), lineWidth: 1))
                .allowsHitTesting(false)
        }
    }

    /// Non-interactive side arm of the moulding.
    private var blank: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(IRLTheme.lavender.opacity(0.35))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(IRLTheme.pale.opacity(0.3), lineWidth: 1))
            .frame(width: Self.keySize, height: Self.keySize)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}

// MARK: - Decorations

/// Speaker grille moulding. Decoration only.
struct IRLSpeakerGrille: View {
    var body: some View {
        Canvas { context, size in
            let spacing: CGFloat = 11
            let radius: CGFloat = 3
            var y = spacing
            while y < size.height - radius {
                var x = spacing
                while x < size.width - radius {
                    context.fill(Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)),
                                 with: .color(IRLTheme.navy.opacity(0.75)))
                    x += spacing
                }
                y += spacing
            }
        }
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(IRLTheme.lavender.opacity(0.35))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(IRLTheme.pale.opacity(0.35), lineWidth: 1))
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

// MARK: - LCD content helpers

/// Section title on an LCD, with an optional right-aligned value.
struct IRLLCDTitle: View {
    let text: String
    var trailing: String?
    var systemImage: String?

    var body: some View {
        HStack(spacing: 8) {
            if let systemImage {
                Image(systemName: systemImage).accessibilityHidden(true)
            } else {
                Image(systemName: "play.fill").font(.system(size: 10)).accessibilityHidden(true)
            }
            Text(text)
                .font(IRLTheme.mono(.headline, weight: .semibold))
                .textCase(.uppercase)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 6)
            if let trailing {
                Text(trailing)
                    .font(IRLTheme.mono(.subheadline, weight: .semibold))
                    .monospacedDigit()
                    .lineLimit(1)
            }
        }
    }
}

/// Label / value line on an LCD.
struct IRLLCDRow: View {
    let label: String
    let value: String
    var warning = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label)
                .font(IRLTheme.mono(.caption))
                .textCase(.uppercase)
                .opacity(0.75)
            Spacer(minLength: 8)
            HStack(spacing: 4) {
                if warning {
                    Image(systemName: "exclamationmark.triangle.fill").font(.caption2).accessibilityLabel("Warning")
                }
                Text(value)
                    .font(IRLTheme.mono(.callout, weight: .semibold))
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
            }
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .combine)
    }
}

struct IRLLCDDivider: View {
    var body: some View {
        Rectangle()
            .fill(IRLTheme.ink.opacity(0.35))
            .frame(height: 1)
            .accessibilityHidden(true)
    }
}

/// A notice printed on an LCD strip with a matching LED.
struct IRLNotice: View {
    let text: String
    var state: IRLIndicatorState = .warning
    var onDismiss: (() -> Void)?

    var body: some View {
        IRLLCD(padding: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(ledAsset)
                    .resizable()
                    .frame(width: 18, height: 18)
                    .accessibilityHidden(true)
                Text(text)
                    .font(.footnote.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let onDismiss {
                    Button(action: onDismiss) {
                        Image(systemName: "xmark").font(.footnote.weight(.bold))
                    }
                    .buttonStyle(.plain)
                    .frame(width: 32, height: 32)
                    .accessibilityLabel("Dismiss")
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var ledAsset: String {
        switch state {
        case .off: return "IRL_LEDOff"
        case .ready: return "IRL_LEDGreen"
        case .warning: return "IRL_LEDAmber"
        case .error: return "IRL_LEDRed"
        }
    }
}

/// Paragraph text printed on plastic (not on an LCD), in readable system type.
struct IRLCaption: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(IRLTheme.pale.opacity(0.9))
            .shadow(color: IRLTheme.navy.opacity(0.8), radius: 2)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Real storage bar drawn as LCD segments. `fraction` is the used share of the device.
struct IRLStorageSegments: View {
    let fraction: Double?
    var segments = 10

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<segments, id: \.self) { index in
                let filled = fraction.map { Double(index) < ($0 * Double(segments)).rounded() } ?? false
                RoundedRectangle(cornerRadius: 1)
                    .fill(filled ? IRLTheme.ink : Color.clear)
                    .overlay(RoundedRectangle(cornerRadius: 1).stroke(IRLTheme.ink, lineWidth: 1))
                    .frame(width: 9, height: 12)
            }
        }
        .accessibilityHidden(true)
    }
}
