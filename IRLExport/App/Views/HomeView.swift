import SwiftUI

/// Home: the approved mockup itself. The menu, recent models, keys and D-pad on it all work.
struct HomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(Navigator.self) private var navigator

    /// D-pad selection across the menu entries and the recent model rows.
    @State private var selection = 0
    @State private var unavailableMessage: String?

    private enum Entry: Hashable {
        case scan, library, export, settings
        case project(UUID)
    }

    private static let menu: [(Entry, String)] = [(.scan, "SCAN"), (.library, "LIBRARY"), (.export, "EXPORT"), (.settings, "SETTINGS")]

    private var recent: [ProjectMetadata] { Array(app.projects.prefix(3)) }
    private var entries: [Entry] { Self.menu.map(\.0) + recent.map { .project($0.id) } }
    private var canScan: Bool { DeviceCapabilities.objectCaptureSupported && !app.hasBusyFlow }

    var body: some View {
        IRLDevice(kind: .home) { map in
            menu(map)
            recentList(map)

            // The keys in the photo already carry their printed icons and label.
            IRLKey(shape: .round, accessibility: "Scan", action: { activate(.scan) }) { Color.clear }
                .place(map.leftKey(.home))
            IRLKey(shape: .pill, accessibility: "New scan", action: { activate(.scan) }) { Color.clear }
                .place(map.pill(.home))
            IRLKey(shape: .round, accessibility: "Library", action: { activate(.library) }) { Color.clear }
                .place(map.rightKey(.home))

            IRLDPadKeys(
                map: map,
                onUp: { selection = max(0, selection - 1) },
                onDown: { selection = min(entries.count - 1, selection + 1) },
                onRight: { activate(entries[safe: selection]) },
                onCenter: { activate(entries[safe: selection]) }
            )
        }
        .onChange(of: entries.count) { _, count in
            selection = min(selection, max(0, count - 1))
        }
        .alert("Notice", isPresented: Binding(get: { app.recoveryNotice != nil }, set: { if !$0 { app.recoveryNotice = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(app.recoveryNotice ?? "")
        }
        .alert("Scanning unavailable", isPresented: Binding(get: { unavailableMessage != nil }, set: { if !$0 { unavailableMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(unavailableMessage ?? "")
        }
    }

    // MARK: Menu (main screen, left of the lantern)

    @ViewBuilder
    private func menu(_ map: IRLMap) -> some View {
        ForEach(Array(Self.menu.enumerated()), id: \.offset) { index, item in
            let y = 480 + CGFloat(index) * 44.5
            let isSelected = selection == index
            Button {
                selection = index
                activate(item.0)
            } label: {
                HStack(spacing: map.len(6)) {
                    Text("▶")
                        .font(map.font(26))
                        .opacity(isSelected ? 1 : 0)
                        .frame(width: map.len(24), alignment: .leading)
                    Text(item.1)
                        .font(map.font(27))
                        .foregroundStyle(isSelected ? LCD.glass : LCD.ink)
                        .padding(.horizontal, map.len(4))
                        .background(isSelected ? LCD.ink : Color.clear)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(LCD.ink)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .place(map.rect(150, y - 21, 335, y + 21))
        }
        if let warning {
            Text(warning)
                .font(map.font(17, bold: true))
                .foregroundStyle(LCD.ink)
                .padding(.horizontal, map.len(4))
                .background(LCD.glass)
                .place(map.rect(150, 640, 340, 666))
        }
    }

    private var warning: String? {
        if !DeviceCapabilities.objectCaptureSupported { return "! NO LIDAR SCANNER" }
        if !captureVerdict.isSufficient { return "! STORAGE FULL" }
        if StorageBudget.isTight(available: app.storage.availableBytes) { return "! LOW SPACE" }
        return nil
    }

    private var captureVerdict: StorageVerdict {
        StorageBudget.checkCapture(available: app.storage.availableBytes, thresholds: app.preferences.storageProfile.thresholds)
    }

    // MARK: Recent models (lower screen)

    @ViewBuilder
    private func recentList(_ map: IRLMap) -> some View {
        HStack {
            Text("▶").font(map.font(22))
            Text("RECENT MODELS").font(map.font(27))
            Spacer()
            Text(recent.isEmpty ? "0" : "\(recent.count)/\(app.projects.count)").font(map.font(27))
        }
        .foregroundStyle(LCD.ink)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .place(map.rect(136, 1050, 742, 1088))
        LCDRule(map: map).place(map.rect(135, 1096, 740, 1098))

        if recent.isEmpty {
            VStack(spacing: map.len(14)) {
                Text("NO MODELS YET").font(map.font(26))
                Text("PRESS NEW SCAN TO START").font(map.font(21))
            }
            .foregroundStyle(LCD.ink)
            .place(map.rect(135, 1150, 740, 1280))
        } else {
            ForEach(Array(recent.enumerated()), id: \.element.id) { index, project in
                let y = 1097 + CGFloat(index) * 80
                let entryIndex = Self.menu.count + index
                Button {
                    selection = entryIndex
                    open(project)
                } label: {
                    LCDProjectRow(map: map, project: project, isSelected: selection == entryIndex, nameSize: 25, detailSize: 23, gap: 50)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == entryIndex ? .isSelected : [])
                .place(map.rect(140, y + 3, 742, y + 77))
                if index < recent.count - 1 {
                    LCDRule(map: map, weight: 1.5).place(map.rect(135, y + 79, 740, y + 81))
                }
            }
        }
    }

    // MARK: Actions

    private func activate(_ entry: Entry?) {
        guard let entry else { return }
        switch entry {
        case .scan:
            if canScan {
                navigator.push(.setup)
            } else {
                unavailableMessage = DeviceCapabilities.objectCaptureSupported
                    ? "Another scan or reconstruction is still running. Finish or cancel it first."
                    : "Object Capture needs a LiDAR iPhone Pro or iPad Pro. Scanning is unavailable on this device."
            }
        case .library, .export:
            navigator.push(.library)
        case .settings:
            navigator.push(.settings)
        case .project(let id):
            if let project = app.project(with: id) { open(project) }
        }
    }

    private func open(_ project: ProjectMetadata) {
        if project.isCompleted {
            navigator.push(.model(project.id))
        } else {
            navigator.push(.library)
        }
    }
}

/// A project line printed on an LCD: thumbnail, file name, size and a chevron.
struct LCDProjectRow: View {
    let map: IRLMap
    let project: ProjectMetadata
    var isSelected = false
    var nameSize: CGFloat = 24
    var detailSize: CGFloat = 20
    var gap: CGFloat = 26
    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(spacing: map.len(gap)) {
            ModelThumbnailView(url: project.isCompleted ? app.modelURL(for: project) : nil, lcdTreatment: true, inverted: isSelected)
                .frame(width: map.len(72), height: map.len(68))
                .padding(.leading, map.len(16))
            VStack(alignment: .leading, spacing: map.len(6)) {
                Text(project.isCompleted ? FileNameSanitizer.fileBaseName(for: project.name) + ".usdz" : project.name)
                    .font(map.font(nameSize))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(subtitle)
                    .font(map.font(detailSize))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Spacer(minLength: map.len(6))
            Text(">")
                .font(map.font(30))
                .padding(.trailing, map.len(14))
                .accessibilityHidden(true)
        }
        .foregroundStyle(isSelected ? LCD.glass : LCD.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(isSelected ? LCD.ink : Color.clear)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var subtitle: String {
        switch project.status {
        case .completed:
            return Format.bytes(project.modelByteCount)
        case .captured, .reconstructionFailed, .reconstructing:
            return "\(project.capturedImageCount) PHOTOS · NOT BUILT"
        case .capturing:
            return "CAPTURING"
        }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
