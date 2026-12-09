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

    private var project: ProjectMetadata? { app.project(with: projectID) }

    var body: some View {
        IRLChassis {
            ScrollView {
                VStack(spacing: 12) {
                    IRLHeader(
                        tagLines: ["REAL → 3D → GAME"],
                        status: context == .scanResult ? IRLStatus(state: .ready, label: "SAVED") : nil,
                        leading: headerAction
                    )
                    if let project, project.isCompleted, let url = app.modelURL(for: project) {
                        content(project: project, url: url)
                    } else {
                        IRLLCD(padding: 18) {
                            VStack(alignment: .leading, spacing: 8) {
                                IRLLCDTitle(text: "Model unavailable", systemImage: "cube.transparent")
                                Text("This model is not in the library any more.")
                                    .font(.footnote)
                            }
                        }
                    }
                    IRLBottomNav(current: context == .scanResult ? .newScan : .library, newScanEnabled: DeviceCapabilities.objectCaptureSupported) { key in
                        navigate(key)
                    }
                    .padding(.bottom, 8)
                }
                .padding(.vertical, 8)
            }
            .scrollIndicators(.hidden)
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

    private var headerAction: IRLHeaderAction {
        switch context {
        case .scanResult:
            return IRLHeaderAction(systemImage: "checkmark", label: "Done", action: { app.closeFlow() })
        case .library:
            return IRLHeaderAction(systemImage: "chevron.left", label: "Back", action: { dismiss() })
        }
    }

    private func navigate(_ key: IRLNavKey) {
        if context == .scanResult {
            app.closeFlow()
        }
        IRLNavigation.handle(key, navigator: navigator)
    }

    @ViewBuilder
    private func content(project: ProjectMetadata, url: URL) -> some View {
        IRLLCD(padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                IRLLCDTitle(
                    text: context == .scanResult ? "Scan complete" : "Model",
                    systemImage: context == .scanResult ? "checkmark.square.fill" : "cube"
                )
                IRLViewport {
                    ModelPreviewView(url: url)
                        .id(url)
                }
                .frame(height: 380)
                .overlay {
                    IRLCornerBrackets(color: IRLTheme.pale.opacity(0.8), length: 20)
                        .padding(14)
                }
                Text("DRAG ROTATE · PINCH ZOOM · DOUBLE-TAP RESET")
                    .font(IRLTheme.mono(.caption2))
                    .frame(maxWidth: .infinity)
                Text(project.name)
                    .font(IRLTheme.mono(.headline, weight: .semibold))
                    .lineLimit(2)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(IRLTheme.ink, lineWidth: 1.5))
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12, alignment: .topLeading), GridItem(.flexible(), alignment: .topLeading)], spacing: 10) {
                    stat("triangle", Format.count(project.statistics?.vertexCount), "Vertices")
                    stat("triangle.fill", Format.count(project.statistics?.triangleCount), "Triangles")
                    stat("cube", Format.dimensions(project.statistics?.dimensions), "Dimensions (approx.)")
                    stat("doc", "USDZ", usdzCaption(project))
                }
                HStack(spacing: 10) {
                    Button {
                        quickLookURL = url
                    } label: {
                        Label("View 3D", systemImage: "cube")
                    }
                    .buttonStyle(IRLHardwareButtonStyle())
                    .accessibilityHint("Opens the system viewer with object and AR modes")
                    Button {
                        shareUSDZ(project: project, url: url)
                    } label: {
                        Label("Export", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(IRLHardwareButtonStyle(selected: true))
                }
            }
        }
        optionsScreen(project: project, url: url)
        detailsScreen(project: project)
    }

    private func usdzCaption(_ project: ProjectMetadata) -> String {
        let size = Format.bytes(project.modelByteCount)
        if let textures = project.statistics?.textureCount, textures > 0 {
            return "Textured · \(size)"
        }
        return size
    }

    private func stat(_ systemImage: String, _ value: String, _ caption: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: systemImage)
                .font(.callout)
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(value)
                    .font(IRLTheme.mono(.callout, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(caption)
                    .font(.caption)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func optionsScreen(project: ProjectMetadata, url: URL) -> some View {
        IRLLCD(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                IRLLCDTitle(text: "Options", systemImage: "slider.horizontal.3")
                HStack(spacing: 8) {
                    Button {
                        saveToExports(project: project, url: url)
                    } label: {
                        Label("Save USDZ", systemImage: "folder")
                    }
                    .buttonStyle(IRLHardwareButtonStyle(compact: true))
                    Button {
                        Task { await exportOBJ(project: project, url: url) }
                    } label: {
                        if isExportingOBJ {
                            ProgressView().tint(IRLTheme.ink)
                        } else {
                            Label("OBJ (Beta)", systemImage: "shippingbox")
                        }
                    }
                    .buttonStyle(IRLHardwareButtonStyle(compact: true))
                    .disabled(isExportingOBJ)
                    .accessibilityLabel("Export OBJ, experimental")
                }
                HStack(spacing: 8) {
                    Button {
                        renameText = project.name
                        isRenaming = true
                    } label: {
                        Label("Rename", systemImage: "pencil")
                    }
                    .buttonStyle(IRLHardwareButtonStyle(compact: true))
                    Button(role: .destructive) {
                        confirmDelete = true
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                    .buttonStyle(IRLHardwareButtonStyle(compact: true))
                }
                if project.hasRetainedImages {
                    Button {
                        confirmDeleteImages = true
                    } label: {
                        Label("Delete Kept Source Images", systemImage: "photo.stack")
                    }
                    .buttonStyle(IRLHardwareButtonStyle(compact: true))
                }
                Text("USDZ is the primary format and keeps geometry, UVs, textures, materials and real-world scale exactly as reconstructed. Save USDZ copies the file to the Exports folder, visible in the Files app under On My iPhone › IRL Export and in the Apple Devices app on Windows.")
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func detailsScreen(project: ProjectMetadata) -> some View {
        IRLLCD(padding: 14) {
            VStack(alignment: .leading, spacing: 0) {
                IRLLCDTitle(text: "Details", systemImage: "info.circle")
                    .padding(.bottom, 6)
                IRLLCDRow(label: "Format", value: "USDZ")
                IRLLCDRow(label: "File size", value: Format.bytes(project.modelByteCount))
                IRLLCDRow(label: "Meshes", value: Format.count(project.statistics?.meshCount))
                IRLLCDRow(label: "Texture maps", value: Format.count(project.statistics?.textureCount))
                IRLLCDRow(label: "Preset", value: project.preset.displayName)
                IRLLCDRow(label: "Photos · passes", value: "\(project.capturedImageCount) · \(project.completedPasses)")
                IRLLCDRow(label: "Detail level", value: "Reduced (on-device)")
                IRLLCDRow(label: "Created", value: Format.date(project.createdAt))
                Text("Dimensions come from the model's bounding box in metres. Values that could not be read reliably show “Unavailable”.")
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
            }
        }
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
