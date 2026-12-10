import QuickLook
import SwiftUI

/// Model preview, statistics and export (reference 06). The viewport always shows the model in
/// full colour; the LCD styling never touches it.
struct ModelDetailView: View {
    enum Context {
        /// Opened from Home or the Library.
        case library
        /// The validated result of the scan flow that just finished.
        case scanResult
    }

    @Environment(AppModel.self) private var app
    @Environment(Navigator.self) private var navigator
    @Environment(\.dismiss) private var dismiss
    let projectID: UUID
    var context: Context = .library
    var onDeleted: () -> Void

    @State private var shareItem: ShareItem?
    @State private var quickLookURL: URL?
    @State private var renameText = ""
    @State private var isRenaming = false
    @State private var confirmDelete = false
    @State private var confirmDeleteImages = false
    @State private var message: String?
    @State private var errorMessage: String?
    @State private var isExportingOBJ = false
    @State private var lastOBJExport: OBJExportResult?
    @State private var selection: String? = "share"

    private var project: ProjectMetadata? { app.project(with: projectID) }

    var body: some View {
        IRLDevice(kind: .standard) { map in
            if let project, project.isCompleted, let url = app.modelURL(for: project) {
                modelScreen(map, project: project, url: url)
                LCDScreen(map: map, glass: map.lowerGlass, inset: 22) {
                    LCDTitleLine(map: map, title: context == .scanResult ? "Scan complete" : "Export as", size: 24)
                    LCDMenuList(map: map, items: menuItems(project: project, url: url), selection: $selection, textSize: 21)
                }
                IRLRoundKey(map: map, kind: .standard, side: .left, symbol: context == .scanResult ? "checkmark" : "chevron.left",
                            accessibility: context == .scanResult ? "Done" : "Back") { leave() }
                IRLPillKey(map: map, kind: .standard, title: "EXPORT  ▶") { shareUSDZ(project: project, url: url) }
                IRLRoundKey(map: map, kind: .standard, side: .right, symbol: nil, text: "3D", accessibility: "View in 3D and AR") {
                    quickLookURL = url
                }
                let items = menuItems(project: project, url: url)
                IRLDPadKeys(
                    map: map,
                    onUp: { selection = LCDMenuList.move(items, from: selection, by: -1) },
                    onDown: { selection = LCDMenuList.move(items, from: selection, by: 1) },
                    onLeft: { leave() },
                    onCenter: { LCDMenuList.activate(items, selection) }
                )
            } else {
                LCDScreen(map: map, glass: map.mainGlass(.standard)) {
                    LCDTitleLine(map: map, title: "Model unavailable")
                    Text("THIS MODEL IS NOT IN THE LIBRARY ANY MORE.").font(map.font(20)).padding(.top, map.len(12))
                }
                IRLRoundKey(map: map, kind: .standard, side: .left, symbol: "chevron.left", accessibility: "Back") { leave() }
                IRLPillKey(map: map, kind: .standard, title: "BACK") { leave() }
            }
        }
        .quickLookPreview($quickLookURL)
        .sheet(item: $shareItem, onDismiss: { cleanupShare() }) { item in
            ActivityShareSheet(items: item.urls) { shareItem = nil }
                .presentationDetents([.medium, .large])
        }
        .alert("Rename model", isPresented: $isRenaming) {
            TextField("Name", text: $renameText)
                .textInputAutocapitalization(.words)
            Button("Save") { Task { await rename() } }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete this model?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Model Permanently", role: .destructive) { Task { await delete() } }
            Button("Keep", role: .cancel) {}
        } message: {
            Text("The USDZ file and its project data will be removed from this iPhone. Files already exported are not affected.")
        }
        .confirmationDialog("Delete kept source images?", isPresented: $confirmDeleteImages, titleVisibility: .visible) {
            Button("Delete Images", role: .destructive) { Task { await deleteImages() } }
            Button("Keep", role: .cancel) {}
        } message: {
            Text("The model stays. Without the images, this model cannot be reconstructed again.")
        }
        .alert("Export", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            if let lastOBJExport {
                Button("Share OBJ Files") {
                    shareItem = ShareItem(urls: lastOBJExport.files, stagingURL: nil)
                }
            }
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
        .alert("Something went wrong", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func leave() {
        switch context {
        case .scanResult: app.closeFlow()
        case .library: dismiss()
        }
    }

    // MARK: Main screen: the model in full colour, with its real statistics

    @ViewBuilder
    private func modelScreen(_ map: IRLMap, project: ProjectMetadata, url: URL) -> some View {
        ModelPreviewView(url: url)
            .id(url)
            .clipShape(RoundedRectangle(cornerRadius: map.len(14), style: .continuous))
            .overlay(alignment: .bottom) {
                Text("DRAG · PINCH · DOUBLE-TAP")
                    .font(map.font(15))
                    .foregroundStyle(.white.opacity(0.8))
                    .padding(.bottom, map.len(8))
                    .allowsHitTesting(false)
            }
            .place(map.rect(112, 427, 560, 790))
        VStack(alignment: .leading, spacing: map.len(6)) {
            Button {
                renameText = project.name
                isRenaming = true
            } label: {
                Text(project.name.uppercased())
                    .font(map.font(22, bold: true))
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Rename")
            LCDRule(map: map, weight: 1.5)
            stat(map, "Vertices", Format.count(project.statistics?.vertexCount))
            stat(map, "Triangles", Format.count(project.statistics?.triangleCount))
            stat(map, "Size", Format.dimensions(project.statistics?.dimensions))
            stat(map, "File", usdzCaption(project))
            Spacer(minLength: 0)
        }
        .foregroundStyle(LCD.ink)
        .place(map.rect(574, 432, 772, 790))
    }

    private func stat(_ map: IRLMap, _ caption: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: map.len(2)) {
            Text(caption.uppercased()).font(map.font(16))
            Text(value.uppercased()).font(map.font(20)).lineLimit(1).minimumScaleFactor(0.5)
        }
        .padding(.top, map.len(8))
        .accessibilityElement(children: .combine)
    }

    // MARK: Lower screen: export options and details

    private func menuItems(project: ProjectMetadata, url: URL) -> [LCDMenuItem] {
        var items: [LCDMenuItem] = [
            LCDMenuItem(id: "share", title: "Share USDZ", value: "AR / FILES", action: { shareUSDZ(project: project, url: url) }),
            LCDMenuItem(id: "save", title: "Save USDZ to Files", value: "EXPORTS", action: { saveToExports(project: project, url: url) }),
            LCDMenuItem(id: "obj", title: isExportingOBJ ? "Exporting OBJ…" : "OBJ + MTL (beta)", value: "BLENDER / GODOT",
                        enabled: !isExportingOBJ, action: { Task { await exportOBJ(project: project, url: url) } }),
            LCDMenuItem(id: "view", title: "View in 3D / AR", action: { quickLookURL = url }),
            LCDMenuItem(id: "rename", title: "Rename", action: { renameText = project.name; isRenaming = true }),
        ]
        if project.hasRetainedImages {
            items.append(LCDMenuItem(id: "images", title: "Delete kept photos", action: { confirmDeleteImages = true }))
        }
        items.append(LCDMenuItem(id: "delete", title: "Delete model", action: { confirmDelete = true }))
        items.append(.header("Details"))
        items.append(.info("Format", "USDZ"))
        items.append(.info("File size", Format.bytes(project.modelByteCount)))
        items.append(.info("Meshes", Format.count(project.statistics?.meshCount)))
        items.append(.info("Texture maps", Format.count(project.statistics?.textureCount)))
        items.append(.info("Preset", project.preset.displayName))
        items.append(.info("Photos · passes", "\(project.capturedImageCount) · \(project.completedPasses)"))
        items.append(.info("Detail", "Reduced"))
        items.append(.info("Created", Format.date(project.createdAt)))
        return items
    }

    private func usdzCaption(_ project: ProjectMetadata) -> String {
        let size = Format.bytes(project.modelByteCount)
        if let textures = project.statistics?.textureCount, textures > 0 {
            return "Textured · \(size)"
        }
        return size
    }

    // MARK: Actions

    private func shareUSDZ(project: ProjectMetadata, url: URL) {
        do {
            let staged = try ExportService.stageForSharing(modelURL: url, displayName: project.name)
            shareItem = ShareItem(urls: [staged], stagingURL: staged)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func cleanupShare() {
        // Staging folders are also cleared at every launch.
        if let staging = shareItem?.stagingURL {
            ExportService.cleanupStaging(staging)
        }
        shareItem = nil
        ExportService.cleanupAllStaging()
    }

    private func saveToExports(project: ProjectMetadata, url: URL) {
        do {
            let saved = try ExportService.saveUSDZToExports(modelURL: url, displayName: project.name)
            lastOBJExport = nil
            message = "Saved \(saved.lastPathComponent) to the Exports folder."
            Task { await app.reloadProjects() }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func exportOBJ(project: ProjectMetadata, url: URL) async {
        isExportingOBJ = true
        defer { isExportingOBJ = false }
        let name = project.name
        do {
            let result = try await Task.detached(priority: .userInitiated) {
                try ExportService.exportOBJ(modelURL: url, displayName: name)
            }.value
            lastOBJExport = result
            message = """
            \(result.label)
            \(Format.count(result.summary.vertexCount)) vertices · \(Format.count(result.summary.faceCount)) faces
            Saved in Exports/\(result.folder.lastPathComponent). Keep the .obj, .mtl and texture files together.
            """
            await app.reloadProjects()
        } catch {
            lastOBJExport = nil
            errorMessage = error.localizedDescription
        }
    }

    private func rename() async {
        do {
            try await app.rename(projectID, to: renameText)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func delete() async {
        let url = project.flatMap { app.modelURL(for: $0) }
        do {
            try await app.delete(projectID, confirmed: true)
            ThumbnailCache.shared.invalidate(url)
            onDeleted()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deleteImages() async {
        do {
            try await app.deleteRetainedImages(projectID)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
