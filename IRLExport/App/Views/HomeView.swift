import SwiftUI

/// Home (reference 04): menu LCD, NEW SCAN key, recent models LCD and a working D-pad.
struct HomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(Navigator.self) private var navigator

    /// D-pad selection across the menu entries and the recent model rows.
    @State private var selection = 0

    private enum Entry: Hashable {
        case scan, library, settings
        case project(UUID)
    }

    private var recent: [ProjectMetadata] { Array(app.projects.prefix(3)) }
    private var entries: [Entry] { [.scan, .library, .settings] + recent.map { .project($0.id) } }
    private var canScan: Bool { DeviceCapabilities.objectCaptureSupported && !app.hasBusyFlow }

    var body: some View {
        IRLChassis {
            ScrollView {
                VStack(spacing: 12) {
                    IRLHeader(
                        tagLines: ["3D SCAN SYSTEM", "v\(DeviceCapabilities.appVersion)"],
                        status: readiness,
                        trailing: IRLHeaderAction(systemImage: "gearshape", label: "Settings") { navigator.push(.settings) }
                    )
                    if let notice = app.recoveryNotice {
                        IRLNotice(text: notice, state: .warning) { app.recoveryNotice = nil }
                    }
                    menuScreen
                    actionRow
                    recentScreen
                    lowerDeck
                }
                .padding(.vertical, 8)
            }
            .scrollIndicators(.hidden)
            .refreshable { await app.reloadProjects() }
        }
        .onChange(of: entries.count) { _, count in
            selection = min(selection, max(0, count - 1))
        }
    }

    private var readiness: IRLStatus {
        if !DeviceCapabilities.objectCaptureSupported {
            return IRLStatus(state: .error, label: "UNSUPPORTED")
        }
        if isStorageLow {
            return IRLStatus(state: .warning, label: "LOW STORAGE")
        }
        return IRLStatus(state: .ready, label: "READY")
    }

    private var isStorageLow: Bool {
        !StorageBudget.checkCapture(available: app.storage.availableBytes, thresholds: app.preferences.storageProfile.thresholds).isSufficient
    }

    // MARK: Menu LCD

    private var menuScreen: some View {
        IRLLCD(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        menuItem("Scan", entry: .scan, enabled: canScan) { navigator.push(.setup) }
                        menuItem("Library", entry: .library, enabled: true) { navigator.push(.library) }
                        menuItem("Settings", entry: .settings, enabled: true) { navigator.push(.settings) }
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    ZStack {
                        IRLWireCubeIllustration()
                            .padding(14)
                        IRLCornerBrackets()
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 140)
                }
                IRLLCDDivider()
                HStack(spacing: 8) {
                    Image(systemName: isStorageLow ? "exclamationmark.triangle.fill" : "internaldrive")
                        .accessibilityHidden(true)
                    Text("FREE \(Format.bytes(app.storage.availableBytes))")
                        .font(IRLTheme.mono(.callout, weight: .semibold))
                        .monospacedDigit()
                    Spacer(minLength: 6)
                    IRLStorageSegments(fraction: app.storage.usedFraction, segments: 8)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Free storage \(Format.bytes(app.storage.availableBytes))")
                if isStorageLow {
                    Text("Below the \(Format.bytes(app.preferences.storageProfile.thresholds.captureMinimum)) needed to start a scan.")
                        .font(.footnote.weight(.medium))
                }
                if !DeviceCapabilities.objectCaptureSupported {
                    Text("Object Capture needs a LiDAR iPhone Pro or iPad Pro. Scanning is unavailable on this device.")
                        .font(.footnote.weight(.medium))
                }
            }
        }
    }

    private func menuItem(_ title: String, entry: Entry, enabled: Bool, action: @escaping () -> Void) -> some View {
        let isSelected = entries.firstIndex(of: entry) == selection
        return Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "play.fill")
                    .font(.system(size: 10))
                    .opacity(isSelected ? 1 : 0)
                Text(title.uppercased())
                    .font(IRLTheme.mono(.title3, weight: .semibold))
                    .padding(.horizontal, 4)
                    .foregroundStyle(isSelected ? IRLTheme.lcd : IRLTheme.ink)
                    .background(isSelected ? IRLTheme.ink : Color.clear)
            }
            .opacity(enabled ? 1 : 0.45)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: Keys

    private var actionRow: some View {
        HStack(spacing: 12) {
            Button {
                if let latest = app.projects.first(where: \.isCompleted) {
                    navigator.push(.model(latest.id))
                }
            } label: {
                Image(systemName: "cube")
            }
            .buttonStyle(IRLRoundButtonStyle(diameter: 60))
            .disabled(!app.projects.contains(where: \.isCompleted))
            .accessibilityLabel("Open latest model")

            Button {
                navigator.push(.setup)
            } label: {
                HStack(spacing: 10) {
                    Text("New Scan")
                    Image(systemName: "play.fill")
                }
            }
            .buttonStyle(IRLHardwareButtonStyle(selected: canScan))
            .disabled(!canScan)

            Button {
                navigator.push(.library)
            } label: {
                Image(systemName: "folder")
            }
            .buttonStyle(IRLRoundButtonStyle(diameter: 60))
            .accessibilityLabel("Library")
        }
    }

    // MARK: Recent models LCD

    private var recentScreen: some View {
        IRLLCD(padding: 14) {
            VStack(alignment: .leading, spacing: 8) {
                IRLLCDTitle(text: "Recent models", trailing: "\(recent.count)/\(app.projects.count)")
                IRLLCDDivider()
                if recent.isEmpty {
                    Text("NO SCANS YET.")
                        .font(IRLTheme.mono(.callout, weight: .semibold))
                    Text("Press New Scan to capture your first object. Models are stored only on this iPhone.")
                        .font(.footnote)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ForEach(recent) { project in
                        let isSelected = entries.firstIndex(of: .project(project.id)) == selection
                        Button {
                            open(project)
                        } label: {
                            LCDProjectRow(project: project, isSelected: isSelected)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                        if project.id != recent.last?.id { IRLLCDDivider() }
                    }
                }
            }
        }
    }

    // MARK: Lower deck

    private var lowerDeck: some View {
        HStack(alignment: .center, spacing: 16) {
            IRLSpeakerGrille()
                .frame(width: 110, height: 110)
            Spacer(minLength: 0)
            IRLDPad(
                canMove: entries.count > 1,
                canConfirm: isEnabled(entries[safe: selection]),
                onUp: { selection = max(0, selection - 1) },
                onDown: { selection = min(entries.count - 1, selection + 1) },
                onConfirm: { activate(entries[safe: selection]) }
            )
        }
        .padding(.top, 4)
    }

    private func isEnabled(_ entry: Entry?) -> Bool {
        guard let entry else { return false }
        if entry == .scan { return canScan }
        return true
    }

    private func activate(_ entry: Entry?) {
        guard let entry, isEnabled(entry) else { return }
        switch entry {
        case .scan: navigator.push(.setup)
        case .library: navigator.push(.library)
        case .settings: navigator.push(.settings)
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

/// A project line printed on an LCD. Thumbnails of real models get the monochrome LCD treatment.
struct LCDProjectRow: View {
    let project: ProjectMetadata
    var isSelected = false
    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(spacing: 12) {
            ModelThumbnailView(url: project.isCompleted ? app.modelURL(for: project) : nil, lcdTreatment: true)
                .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 3) {
                Text(project.isCompleted ? FileNameSanitizer.fileBaseName(for: project.name) + ".usdz" : project.name)
                    .font(IRLTheme.mono(.callout, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(subtitle)
                    .font(IRLTheme.mono(.caption))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 6)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .accessibilityHidden(true)
        }
        .foregroundStyle(isSelected ? IRLTheme.lcd : IRLTheme.ink)
        .padding(.vertical, 6)
        .padding(.horizontal, 6)
        .background(isSelected ? IRLTheme.ink : Color.clear, in: RoundedRectangle(cornerRadius: 4))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var subtitle: String {
        switch project.status {
        case .completed:
            return "USDZ · \(Format.bytes(project.modelByteCount))"
        case .captured, .reconstructionFailed, .reconstructing:
            return "\(project.capturedImageCount) PHOTOS · NEEDS RECONSTRUCT"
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
