import SwiftUI

/// Persistent local model library (reference 02), including captures that still need reconstruction.
struct LibraryView: View {
    @Environment(AppModel.self) private var app
    @Environment(Navigator.self) private var navigator
    @Environment(\.dismiss) private var dismiss

    @State private var selectedID: UUID?
    @State private var renameTarget: ProjectMetadata?
    @State private var renameText = ""
    @State private var deleteTarget: ProjectMetadata?
    @State private var shareItem: ShareItem?
    @State private var errorMessage: String?

    var body: some View {
        IRLChassis {
            VStack(spacing: 10) {
                IRLHeader(
                    tagLines: ["REAL → 3D → GAME"],
                    leading: IRLHeaderAction(systemImage: "chevron.left", label: "Back") { dismiss() }
                )
                libraryScreen
                controls
                IRLBottomNav(current: .library, newScanEnabled: DeviceCapabilities.objectCaptureSupported) { key in
                    IRLNavigation.handle(key, navigator: navigator)
                }
            }
            .padding(.vertical, 6)
        }
        .onAppear { normaliseSelection() }
        .onChange(of: completed.map(\.id)) { _, _ in normaliseSelection() }
        .alert("Rename model", isPresented: Binding(get: { renameTarget != nil }, set: { if !$0 { renameTarget = nil } })) {
            TextField("Name", text: $renameText)
            Button("Save") {
                if let target = renameTarget {
                    Task { await rename(target.id) }
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(
            deleteTarget?.isCompleted == true ? "Delete this model?" : "Discard this capture?",
            isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } }),
            titleVisibility: .visible,
            presenting: deleteTarget
        ) { project in
            Button(project.isCompleted ? "Delete Model Permanently" : "Discard Capture", role: .destructive) {
                Task { await delete(project) }
            }
            Button("Keep", role: .cancel) {}
        } message: { project in
            Text(project.isCompleted
                 ? "“\(project.name)” and its USDZ file will be removed from this iPhone."
                 : "The \(project.capturedImageCount) capture images of “\(project.name)” will be deleted.")
        }
        .sheet(item: $shareItem, onDismiss: { ExportService.cleanupAllStaging() }) { item in
            ActivityShareSheet(items: item.urls) { shareItem = nil }
                .presentationDetents([.medium, .large])
        }
        .alert("Something went wrong", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: LCD

    private var libraryScreen: some View {
        IRLLCD(padding: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 10) {
                    Image(systemName: "folder")
                        .font(.title3)
                        .accessibilityHidden(true)
                    Text("MODEL LIBRARY")
                        .font(IRLTheme.mono(.headline, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 6)
                    VStack(alignment: .trailing, spacing: 1) {
                        Text("\(completed.count) ITEMS")
                        Text("\(Format.bytes(app.storage.availableBytes)) FREE")
                    }
                    .font(IRLTheme.mono(.caption, weight: .semibold))
                    .monospacedDigit()
                }
                IRLLCDDivider()
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            if app.projects.isEmpty {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("NO MODELS YET.")
                                        .font(IRLTheme.mono(.callout, weight: .semibold))
                                    Text("Press Scan or New Scan to capture an object. Everything stays on this iPhone.")
                                        .font(.footnote)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .padding(.vertical, 12)
                            }
                            ForEach(completed) { project in
                                Button {
                                    selectedID = project.id
                                    navigator.push(.model(project.id))
                                } label: {
                                    LCDProjectRow(project: project, isSelected: selectedID == project.id)
                                }
                                .buttonStyle(.plain)
                                .id(project.id)
                                .accessibilityAddTraits(selectedID == project.id ? .isSelected : [])
                                .contextMenu {
                                    Button { navigator.push(.model(project.id)) } label: { Label("Preview", systemImage: "cube") }
                                    Button { share(project) } label: { Label("Share USDZ", systemImage: "square.and.arrow.up") }
                                    Button { beginRename(project) } label: { Label("Rename", systemImage: "pencil") }
                                    Button(role: .destructive) { deleteTarget = project } label: { Label("Delete", systemImage: "trash") }
                                }
                            }
                            if !recoverable.isEmpty {
                                IRLLCDDivider().padding(.vertical, 6)
                                Text("AWAITING RECONSTRUCTION")
                                    .font(IRLTheme.mono(.caption, weight: .semibold))
                                Text("These captures kept their images after an interruption or failure. Reconstruct them without rescanning, or discard them to free space.")
                                    .font(.caption)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .padding(.bottom, 4)
                                ForEach(recoverable) { project in
                                    RecoverableRow(project: project, canReconstruct: !app.hasBusyFlow) {
                                        reconstruct(project)
                                    } onDiscard: {
                                        deleteTarget = project
                                    }
                                }
                            }
                        }
                    }
                    .scrollIndicators(.visible)
                    .refreshable { await app.reloadProjects() }
                    .onChange(of: selectedID) { _, id in
                        guard let id else { return }
                        withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(id) }
                    }
                }
                .frame(maxHeight: .infinity)
                IRLLCDDivider()
                HStack(spacing: 8) {
                    Text("STORAGE")
                        .font(IRLTheme.mono(.caption, weight: .semibold))
                    IRLStorageSegments(fraction: app.storage.usedFraction, segments: 10)
                    Spacer(minLength: 4)
                    Text("\(Format.bytes(app.storage.availableBytes)) FREE")
                        .font(IRLTheme.mono(.caption, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Device storage, \(Format.bytes(app.storage.availableBytes)) free")
            }
        }
        .frame(maxHeight: .infinity)
    }

    // MARK: Controls

    private var selectedProject: ProjectMetadata? {
        completed.first { $0.id == selectedID }
    }

    private var controls: some View {
        HStack(alignment: .center, spacing: 12) {
            IRLDPad(
                canMove: completed.count > 1,
                canConfirm: selectedProject != nil,
                onUp: { moveSelection(by: -1) },
                onDown: { moveSelection(by: 1) },
                onConfirm: {
                    if let selectedProject { navigator.push(.model(selectedProject.id)) }
                },
                confirmLabel: "Open selected model"
            )
            Spacer(minLength: 0)
            VStack(spacing: 10) {
                Button {
                    navigator.push(.setup)
                } label: {
                    Label("Scan", systemImage: "viewfinder")
                }
                .buttonStyle(IRLHardwareButtonStyle())
                .disabled(!DeviceCapabilities.objectCaptureSupported || app.hasBusyFlow)
                Button {
                    if let selectedProject { share(selectedProject) }
                } label: {
                    Label("Export", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(IRLHardwareButtonStyle(selected: selectedProject != nil))
                .disabled(selectedProject == nil)
                .accessibilityHint("Shares the selected model's USDZ file")
            }
            .frame(maxWidth: 190)
        }
    }

    private func moveSelection(by offset: Int) {
        guard !completed.isEmpty else { return }
        let current = completed.firstIndex { $0.id == selectedID } ?? 0
        let next = min(max(current + offset, 0), completed.count - 1)
        selectedID = completed[next].id
    }

    private func normaliseSelection() {
        if selectedID == nil || !completed.contains(where: { $0.id == selectedID }) {
            selectedID = completed.first?.id
        }
    }

    private var completed: [ProjectMetadata] { app.projects.filter(\.isCompleted) }
    private var recoverable: [ProjectMetadata] { app.projects.filter { !$0.isCompleted && $0.status.isRecoverable } }

    private func beginRename(_ project: ProjectMetadata) {
        renameText = project.name
        renameTarget = project
    }

    private func rename(_ id: UUID) async {
        do {
            try await app.rename(id, to: renameText)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func delete(_ project: ProjectMetadata) async {
        let url = app.modelURL(for: project)
        do {
            // The destructive confirmation above is the explicit consent for completed models.
            try await app.delete(project.id, confirmed: true)
            ThumbnailCache.shared.invalidate(url)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func share(_ project: ProjectMetadata) {
        guard let url = app.modelURL(for: project) else { return }
        do {
            let staged = try ExportService.stageForSharing(modelURL: url, displayName: project.name)
            shareItem = ShareItem(urls: [staged], stagingURL: staged)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func reconstruct(_ project: ProjectMetadata) {
        do {
            _ = try app.beginReconstruction(of: project)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct RecoverableRow: View {
    let project: ProjectMetadata
    let canReconstruct: Bool
    let onReconstruct: () -> Void
    let onDiscard: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(project.name)
                    .font(IRLTheme.mono(.callout, weight: .semibold))
                    .lineLimit(1)
                Spacer()
                Text("\(project.capturedImageCount) PHOTOS")
                    .font(IRLTheme.mono(.caption))
            }
            if let error = project.lastErrorDescription {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                Button(action: onReconstruct) {
                    Label("Reconstruct", systemImage: "cube")
                }
                .buttonStyle(IRLHardwareButtonStyle(selected: canReconstruct, compact: true))
                .disabled(!canReconstruct)
                Button(role: .destructive, action: onDiscard) {
                    Label("Discard", systemImage: "trash")
                }
                .buttonStyle(IRLHardwareButtonStyle(compact: true))
            }
        }
        .padding(.vertical, 8)
    }
}
