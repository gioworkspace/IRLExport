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

    private let kind = IRLChassisKind.tall

    var body: some View {
        IRLDevice(kind: kind) { map in
            LCDScreen(map: map, glass: map.mainGlass(kind)) {
                LCDTitleLine(map: map, title: "Model library", trailing: "\(completed.count) items")
                list(map)
                LCDRule(map: map)
                HStack(spacing: map.len(12)) {
                    Text("STORAGE")
                    LCDSegments(map: map, fraction: app.storage.usedFraction ?? 0, count: 10, height: 22)
                        .frame(maxWidth: map.len(260))
                    Spacer(minLength: map.len(4))
                    Text("\(Format.bytes(app.storage.availableBytes)) FREE").lineLimit(1).minimumScaleFactor(0.7)
                }
                .font(map.font(19))
                .padding(.top, map.len(10))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Device storage, \(Format.bytes(app.storage.availableBytes)) free")
            }
            IRLRoundKey(map: map, kind: kind, side: .left, symbol: "chevron.left", accessibility: "Back") { dismiss() }
            IRLPillKey(map: map, kind: kind, title: "OPEN  ▶", enabled: selectedProject != nil) {
                if let selectedProject { navigator.push(.model(selectedProject.id)) }
            }
            IRLRoundKey(map: map, kind: kind, side: .right, symbol: "square.and.arrow.up", accessibility: "Export selected model",
                        enabled: selectedProject != nil) {
                if let selectedProject { share(selectedProject) }
            }
            IRLDPadKeys(
                map: map,
                onUp: { moveSelection(by: -1) },
                onDown: { moveSelection(by: 1) },
                onLeft: { dismiss() },
                onRight: { if let selectedProject { navigator.push(.model(selectedProject.id)) } },
                onCenter: { if let selectedProject { navigator.push(.model(selectedProject.id)) } }
            )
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

    // MARK: LCD list

    private func list(_ map: IRLMap) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if app.projects.isEmpty {
                        VStack(alignment: .leading, spacing: map.len(10)) {
                            Text("NO MODELS YET.").font(map.font(24, bold: true))
                            Text("GO BACK AND PRESS NEW SCAN TO CAPTURE AN OBJECT. EVERYTHING STAYS ON THIS IPHONE.")
                                .font(map.font(19)).fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.vertical, map.len(20))
                    }
                    ForEach(Array(completed.enumerated()), id: \.element.id) { index, project in
                        if index > 0 { LCDRule(map: map, weight: 1.5) }
                        Button {
                            selectedID = project.id
                            navigator.push(.model(project.id))
                        } label: {
                            LCDProjectRow(map: map, project: project, isSelected: selectedID == project.id, nameSize: 24, detailSize: 20)
                                .frame(height: map.len(96))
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
                        LCDRule(map: map).padding(.vertical, map.len(10))
                        Text("AWAITING BUILD").font(map.font(21, bold: true))
                        Text("THESE CAPTURES KEPT THEIR PHOTOS AFTER AN INTERRUPTION. BUILD THEM WITHOUT RESCANNING, OR DISCARD THEM TO FREE SPACE.")
                            .font(map.font(17)).fixedSize(horizontal: false, vertical: true)
                            .padding(.bottom, map.len(8))
                        ForEach(recoverable) { project in
                            RecoverableRow(map: map, project: project, canReconstruct: !app.hasBusyFlow) {
                                reconstruct(project)
                            } onDiscard: {
                                deleteTarget = project
                            }
                        }
                    }
                }
                .padding(.vertical, map.len(6))
            }
            .scrollIndicators(.hidden)
            .refreshable { await app.reloadProjects() }
            .onChange(of: selectedID) { _, id in
                guard let id else { return }
                withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(id) }
            }
        }
        .frame(maxHeight: .infinity)
    }

    // MARK: Controls

    private var selectedProject: ProjectMetadata? {
        completed.first { $0.id == selectedID }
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
    let map: IRLMap
    let project: ProjectMetadata
    let canReconstruct: Bool
    let onReconstruct: () -> Void
    let onDiscard: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: map.len(8)) {
            HStack {
                Text(project.name.uppercased()).font(map.font(21)).lineLimit(1)
                Spacer()
                Text("\(project.capturedImageCount) PHOTOS").font(map.font(18))
            }
            if let error = project.lastErrorDescription {
                Text("! " + error.uppercased()).font(map.font(17)).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: map.len(14)) {
                lcdButton("▶ BUILD", enabled: canReconstruct, action: onReconstruct)
                lcdButton("✕ DISCARD", enabled: true, action: onDiscard)
            }
        }
        .foregroundStyle(LCD.ink)
        .padding(.vertical, map.len(8))
    }

    private func lcdButton(_ title: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(map.font(20, bold: true))
                .foregroundStyle(LCD.glass)
                .padding(.horizontal, map.len(12))
                .padding(.vertical, map.len(5))
                .background(LCD.ink)
                .opacity(enabled ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}
