import CoreText
import SwiftUI
import UIKit

// The IRL Export device: every screen is the kit's approved Home mockup photo (casing, circuit board,
// screens, keys, D-pad). Only the screen contents and key labels are drawn live on top of it, at the
// mockup's own pixel positions.

// MARK: - Chassis

enum IRLChassisKind {
    /// The Home mockup as approved, menu and recent list emptied for live text.
    case home
    /// Same device with blank screens and unlabeled keys.
    case standard
    /// Main screen grown downwards; the lower screen is removed.
    case tall
    /// Main screen grown to the bottom keys, for the camera. No D-pad or speaker.
    case scan

    var imageName: String {
        switch self {
        case .home: return "Chassis_Home"
        case .standard: return "Chassis_Standard"
        case .tall: return "Chassis_Tall"
        case .scan: return "Chassis_Scan"
        }
    }

    /// Mockup pixels by which the main screen grew, and everything under it moved down.
    var drop: CGFloat {
        switch self {
        case .home, .standard: return 0
        case .tall: return 380
        case .scan: return 648
        }
    }

    var mainGlassBottom: CGFloat {
        switch self {
        case .home, .standard: return 800
        case .tall: return 1180
        case .scan: return 1448
        }
    }
}

/// Maps mockup pixel coordinates (the kit's 887 x 1774 Home reference) onto the screen.
struct IRLMap {
    let size: CGSize

    private static let imageWidth: CGFloat = 1320
    private static let imageHeight: CGFloat = 2868
    /// Mockup pixels to chassis-image pixels.
    private static let s: CGFloat = 2868.0 / 1734.0

    private var f: CGFloat { max(size.width / Self.imageWidth, size.height / Self.imageHeight) }
    private var ox: CGFloat { (size.width - Self.imageWidth * f) / 2 }
    private var oy: CGFloat { (size.height - Self.imageHeight * f) / 2 }

    /// Screen points per mockup pixel.
    var unit: CGFloat { Self.s * f }

    func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: ox + ((x - 40) * Self.s - 7) * f, y: oy + (y - 20) * Self.s * f)
    }

    func rect(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat) -> CGRect {
        let a = point(x0, y0)
        let b = point(x1, y1)
        return CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)
    }

    func len(_ px: CGFloat) -> CGFloat { px * unit }

    func font(_ px: CGFloat, bold: Bool = false) -> Font { LCDFont.font(size: px * unit, bold: bold) }

    // Slots, in mockup pixels.
    func mainGlass(_ kind: IRLChassisKind) -> CGRect { rect(101, 416, 786, kind.mainGlassBottom) }
    var lowerGlass: CGRect { rect(113, 1036, 762, 1347) }
    func leftKey(_ kind: IRLChassisKind) -> CGRect { rect(122, 848 + kind.drop, 242, 968 + kind.drop) }
    func pill(_ kind: IRLChassisKind) -> CGRect { rect(284, 852 + kind.drop, 630, 964 + kind.drop) }
    func rightKey(_ kind: IRLChassisKind) -> CGRect { rect(665, 848 + kind.drop, 785, 968 + kind.drop) }
}

extension View {
    /// Places a view exactly over a slot of the device.
    func place(_ r: CGRect) -> some View {
        frame(width: max(r.width, 0), height: max(r.height, 0)).position(x: r.midX, y: r.midY)
    }
}

/// Full-screen device photo with live content laid over its slots.
struct IRLDevice<Content: View>: View {
    let kind: IRLChassisKind
    @ViewBuilder var content: (IRLMap) -> Content

    var body: some View {
        GeometryReader { geo in
            let map = IRLMap(size: geo.size)
            ZStack(alignment: .topLeading) {
                Image(kind.imageName)
                    .resizable()
                    .scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                    .accessibilityHidden(true)
                content(map)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .ignoresSafeArea()
        .background(Color.black)
        .preferredColorScheme(.dark)
    }
}

// MARK: - LCD look

enum LCD {
    static let ink = Color(red: 14 / 255, green: 22 / 255, blue: 18 / 255)
    static let glass = Color(red: 156 / 255, green: 180 / 255, blue: 150 / 255)
    /// Label colour printed on the translucent keys.
    static let keyInk = Color(red: 22 / 255, green: 26 / 255, blue: 40 / 255)
}

/// The bundled LCD typeface (JetBrains Mono), with the system monospaced font as a fallback.
enum LCDFont {
    private static let registered: Bool = {
        for name in ["LCDFont_Medium", "LCDFont_Bold"] {
            guard let asset = NSDataAsset(name: name),
                  let provider = CGDataProvider(data: asset.data as CFData),
                  let font = CGFont(provider) else { continue }
            CTFontManagerRegisterGraphicsFont(font, nil)
        }
        return true
    }()

    private static var available: [String: Bool] = [:]

    static func font(size: CGFloat, bold: Bool) -> Font {
        _ = registered
        let name = bold ? "JetBrainsMono-Bold" : "JetBrainsMono-Medium"
        let ok: Bool
        if let cached = available[name] {
            ok = cached
        } else {
            ok = UIFont(name: name, size: 12) != nil
            available[name] = ok
        }
        if ok { return .custom(name, fixedSize: size) }
        return .system(size: size, weight: bold ? .bold : .medium, design: .monospaced)
    }
}

/// A printed line across the LCD.
struct LCDRule: View {
    let map: IRLMap
    var weight: CGFloat = 2

    var body: some View {
        Rectangle().fill(LCD.ink).frame(height: max(1, map.len(weight))).accessibilityHidden(true)
    }
}

/// Segmented LCD bar. With no fraction, a block sweeps to show work without inventing a number.
struct LCDSegments: View {
    let map: IRLMap
    let fraction: Double?
    var count = 20
    var height: CGFloat = 24

    var body: some View {
        if let fraction {
            bar(filled: { $0 < Int((fraction * Double(count)).rounded()) })
        } else {
            TimelineView(.periodic(from: .now, by: 0.12)) { context in
                let step = Int(context.date.timeIntervalSinceReferenceDate / 0.12) % (count + 3)
                bar(filled: { $0 <= step && $0 > step - 3 })
            }
        }
    }

    private func bar(filled: @escaping (Int) -> Bool) -> some View {
        HStack(spacing: map.len(4)) {
            ForEach(0..<count, id: \.self) { index in
                Rectangle()
                    .fill(filled(index) ? LCD.ink : Color.clear)
                    .overlay(Rectangle().stroke(LCD.ink, lineWidth: max(1, map.len(1.5))))
            }
        }
        .frame(height: map.len(height))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(fraction.map { "\(Int($0 * 100)) percent" } ?? "Working")
    }
}

// MARK: - Keys

enum IRLKeyShape {
    case round, pill, pad
}

private struct IRLKeyPressStyle: ButtonStyle {
    let shape: IRLKeyShape
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(isEnabled ? 1 : 0.35)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { pressShade(configuration.isPressed) }
            .contentShape(outline)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }

    private var outline: AnyShape {
        switch shape {
        case .round: return AnyShape(Circle())
        case .pill: return AnyShape(Capsule())
        case .pad: return AnyShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    private func pressShade(_ pressed: Bool) -> some View {
        outline.fill(Color.black.opacity(pressed ? 0.22 : 0))
    }
}

/// An invisible touch area over a key in the photo, with an optional printed label.
struct IRLKey<Label: View>: View {
    let shape: IRLKeyShape
    var enabled = true
    let accessibility: String
    let action: () -> Void
    @ViewBuilder var label: () -> Label

    var body: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            label()
        }
        .buttonStyle(IRLKeyPressStyle(shape: shape))
        .disabled(!enabled)
        .accessibilityLabel(accessibility)
    }
}

/// The long key under the main screen, with its printed label.
struct IRLPillKey: View {
    let map: IRLMap
    let kind: IRLChassisKind
    let title: String
    var enabled = true
    let action: () -> Void

    var body: some View {
        IRLKey(shape: .pill, enabled: enabled, accessibility: title.capitalized, action: action) {
            Text(title)
                .font(map.font(30, bold: true))
                .foregroundStyle(LCD.keyInk)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, map.len(24))
        }
        .place(map.pill(kind))
    }
}

/// One of the two round keys beside the long key.
struct IRLRoundKey: View {
    enum Side { case left, right }
    let map: IRLMap
    let kind: IRLChassisKind
    let side: Side
    let symbol: String?
    var text: String? = nil
    let accessibility: String
    var enabled = true
    let action: () -> Void

    var body: some View {
        IRLKey(shape: .round, enabled: enabled, accessibility: accessibility, action: action) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: map.len(34), weight: .bold))
                    .foregroundStyle(LCD.keyInk)
            } else if let text {
                Text(text)
                    .font(map.font(28, bold: true))
                    .foregroundStyle(LCD.keyInk)
            }
        }
        .place(side == .left ? map.leftKey(kind) : map.rightKey(kind))
    }
}

/// Touch areas over the photographed D-pad.
struct IRLDPadKeys: View {
    let map: IRLMap
    var onUp: (() -> Void)?
    var onDown: (() -> Void)?
    var onLeft: (() -> Void)?
    var onRight: (() -> Void)?
    var onCenter: (() -> Void)?

    var body: some View {
        key(onUp, "Up", map.rect(565, 1388, 660, 1478))
        key(onDown, "Down", map.rect(565, 1548, 660, 1640))
        key(onLeft, "Left", map.rect(468, 1466, 563, 1560))
        key(onRight, "Right", map.rect(662, 1466, 757, 1560))
        key(onCenter, "Select", map.rect(578, 1482, 647, 1546))
    }

    @ViewBuilder
    private func key(_ action: (() -> Void)?, _ label: String, _ r: CGRect) -> some View {
        IRLKey(shape: .pad, enabled: action != nil, accessibility: label, action: { action?() }) {
            Color.clear
        }
        .place(r)
    }
}

// MARK: - LCD menu

/// One line of an LCD menu: a section header, a note, or a selectable row.
struct LCDMenuItem: Identifiable {
    enum Kind { case header, row, note }

    let id: String
    var kind: Kind = .row
    var title: String
    var value: String?
    var help: String?
    var enabled = true
    /// Runs on tap or D-pad centre.
    var action: (() -> Void)?
    /// Runs on D-pad left (-1) or right (+1). A row with only this cycles forward on tap.
    var adjust: ((Int) -> Void)?

    var isSelectable: Bool { kind == .row && enabled && (action != nil || adjust != nil) }

    static func header(_ title: String) -> LCDMenuItem {
        LCDMenuItem(id: "h:" + title, kind: .header, title: title)
    }

    static func note(_ id: String, _ text: String) -> LCDMenuItem {
        LCDMenuItem(id: "n:" + id, kind: .note, title: text)
    }

    static func info(_ title: String, _ value: String) -> LCDMenuItem {
        LCDMenuItem(id: "i:" + title, title: title, value: value)
    }
}

/// Scrolling menu printed on an LCD, driven by touch or the D-pad.
struct LCDMenuList: View {
    let map: IRLMap
    let items: [LCDMenuItem]
    @Binding var selection: String?
    var textSize: CGFloat = 21

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: map.len(6)) {
                    ForEach(items) { item in
                        line(item).id(item.id)
                    }
                }
                .padding(.vertical, map.len(4))
            }
            .scrollIndicators(.hidden)
            .onChange(of: selection) { _, id in
                guard let id else { return }
                withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }

    @ViewBuilder
    private func line(_ item: LCDMenuItem) -> some View {
        switch item.kind {
        case .header:
            HStack(spacing: map.len(10)) {
                Text(item.title.uppercased()).font(map.font(textSize - 1, bold: true))
                LCDRule(map: map, weight: 1)
            }
            .foregroundStyle(LCD.ink)
            .padding(.top, map.len(8))
            .accessibilityAddTraits(.isHeader)
        case .note:
            Text(item.title)
                .font(map.font(textSize - 3))
                .foregroundStyle(LCD.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, map.len(10))
        case .row:
            if item.action != nil || item.adjust != nil {
                Button {
                    selection = item.id
                    if let action = item.action {
                        action()
                    } else {
                        item.adjust?(1)
                    }
                } label: {
                    rowLabel(item, selected: selection == item.id)
                }
                .buttonStyle(.plain)
                .disabled(!item.isSelectable)
                .accessibilityAddTraits(selection == item.id ? .isSelected : [])
            } else {
                rowLabel(item, selected: false)
                    .accessibilityElement(children: .combine)
            }
        }
    }

    private func rowLabel(_ item: LCDMenuItem, selected: Bool) -> some View {
        HStack(spacing: map.len(10)) {
            Text(item.title.uppercased())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer(minLength: map.len(8))
            if let value = displayValue(item) {
                Text(value)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .font(map.font(textSize))
        .foregroundStyle(selected ? LCD.glass : LCD.ink)
        .padding(.horizontal, map.len(10))
        .padding(.vertical, map.len(5))
        .background(selected ? LCD.ink : Color.clear)
        .opacity(item.enabled ? 1 : 0.45)
        .contentShape(Rectangle())
    }

    private func displayValue(_ item: LCDMenuItem) -> String? {
        if item.adjust != nil, let value = item.value { return "< " + value.uppercased() + " >" }
        if let value = item.value { return value.uppercased() }
        return item.action != nil ? "▶" : nil
    }

    // D-pad helpers

    static func move(_ items: [LCDMenuItem], from selection: String?, by offset: Int) -> String? {
        let ids = items.filter(\.isSelectable).map(\.id)
        guard !ids.isEmpty else { return nil }
        guard let current = selection, let index = ids.firstIndex(of: current) else { return ids.first }
        return ids[min(max(index + offset, 0), ids.count - 1)]
    }

    static func activate(_ items: [LCDMenuItem], _ selection: String?) {
        guard let item = items.first(where: { $0.id == selection }), item.isSelectable else { return }
        if let action = item.action { action() } else { item.adjust?(1) }
    }

    static func adjust(_ items: [LCDMenuItem], _ selection: String?, by offset: Int) {
        guard let item = items.first(where: { $0.id == selection }), item.isSelectable else { return }
        item.adjust?(offset)
    }
}

/// Header line printed at the top of an LCD: "▶ TITLE ............ TRAILING".
struct LCDTitleLine: View {
    let map: IRLMap
    let title: String
    var trailing: String?
    var size: CGFloat = 26

    var body: some View {
        VStack(spacing: map.len(8)) {
            HStack {
                Text("▶ " + title.uppercased()).font(map.font(size, bold: true))
                    .lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: map.len(8))
                if let trailing {
                    Text(trailing.uppercased()).font(map.font(size - 4))
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            LCDRule(map: map)
        }
        .foregroundStyle(LCD.ink)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Lays out LCD content inside a glass slot with the screen's margins.
struct LCDScreen<Content: View>: View {
    let map: IRLMap
    let glass: CGRect
    var inset: CGFloat = 24
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .foregroundStyle(LCD.ink)
        .padding(.horizontal, map.len(inset))
        .padding(.vertical, map.len(inset - 4))
        .frame(width: glass.width, height: glass.height, alignment: .topLeading)
        .position(x: glass.midX, y: glass.midY)
    }
}
