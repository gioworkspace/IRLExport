import Foundation

/// Paths used by one capture. Lives under `Workspaces/<id>/` and is temporary:
/// it is removed once the model has been validated (unless images are retained).
struct CaptureWorkspace: Equatable, Sendable {
    let projectID: UUID
    let root: URL
    var imagesDirectory: URL { root.appendingPathComponent("Images", isDirectory: true) }
    var checkpointDirectory: URL { root.appendingPathComponent("Checkpoint", isDirectory: true) }
    var outputDirectory: URL { root.appendingPathComponent("Output", isDirectory: true) }
    var pendingModelURL: URL { outputDirectory.appendingPathComponent("model.usdz") }
}

enum ProjectStoreError: LocalizedError, Equatable {
    case notFound(UUID)
    case protectedModel
    case workspaceInUse
    case modelMissing
    case corruptMetadata(String)
    case noCaptureImages

    var errorDescription: String? {
        switch self {
        case .notFound:
            return "That project no longer exists on this iPhone."
        case .protectedModel:
            return "This project contains a finished model. Confirm deletion explicitly to remove it."
        case .workspaceInUse:
            return "These capture files are being used by the scanner or reconstruction right now."
        case .modelMissing:
            return "The model file for this project is missing."
        case .corruptMetadata(let name):
            return "The project file \(name) could not be read."
        case .noCaptureImages:
            return "No capture images were found for this project."
        }
    }
}

/// Summary of what launch-time recovery found and did.
struct RecoveryReport: Equatable, Sendable {
    var recoverableProjects: [UUID] = []
    var removedEmptyProjects: [UUID] = []
    var removedOrphanWorkspaces: Int = 0
    var unreadableMetadataFiles: [String] = []

    var hasNotice: Bool {
        !recoverableProjects.isEmpty || !removedEmptyProjects.isEmpty || !unreadableMetadataFiles.isEmpty
    }
}

struct StorageUsage: Equatable, Sendable {
    var libraryBytes: Int64
    var workspaceBytes: Int64
    var retainedImageBytes: Int64
}

/// Owns every file the app writes. Being an actor serialises all file-system access, and the
/// `busyWorkspaces` set prevents deletion of files RealityKit is still reading or writing.
actor ProjectStore {
    /// Minimum images below which an interrupted capture is not worth keeping.
    static let minimumUsefulImageCount = 10

    let rootDirectory: URL
    private var busyWorkspaces: Set<UUID> = []

    init(rootDirectory: URL) {
        self.rootDirectory = rootDirectory
    }

    nonisolated var libraryDirectory: URL { rootDirectory.appendingPathComponent("Library", isDirectory: true) }
    nonisolated var workspacesDirectory: URL { rootDirectory.appendingPathComponent("Workspaces", isDirectory: true) }

    private var fileManager: FileManager { FileManager.default }

    // MARK: Setup

    func prepare() throws {
        try fileManager.createDirectory(at: libraryDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: workspacesDirectory, withIntermediateDirectories: true)
        // Everything IRL Export stores stays on this iPhone: it is excluded from iCloud/device
        // backups as well. Export models (Share or the Exports folder) to keep copies elsewhere.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var root = rootDirectory
        try? root.setResourceValues(values)
    }

    // MARK: Busy tracking

    func markBusy(_ id: UUID) { busyWorkspaces.insert(id) }
    func markIdle(_ id: UUID) { busyWorkspaces.remove(id) }
    func isBusy(_ id: UUID) -> Bool { busyWorkspaces.contains(id) }

    // MARK: Paths

    nonisolated func projectDirectory(for id: UUID) -> URL {
        libraryDirectory.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    nonisolated func metadataURL(for id: UUID) -> URL {
        projectDirectory(for: id).appendingPathComponent("project.json")
    }

    nonisolated func workspace(for id: UUID) -> CaptureWorkspace {
        CaptureWorkspace(projectID: id, root: workspacesDirectory.appendingPathComponent(id.uuidString, isDirectory: true))
    }

    nonisolated func retainedImagesDirectory(for id: UUID) -> URL {
        projectDirectory(for: id).appendingPathComponent("SourceImages", isDirectory: true)
    }

    nonisolated func modelURL(for metadata: ProjectMetadata) -> URL? {
        guard let name = metadata.modelFileName else { return nil }
        return projectDirectory(for: metadata.id).appendingPathComponent(name)
    }

    // MARK: Create / read / write

    /// Creates the project directory, its metadata and an empty capture workspace.
    /// ObjectCaptureSession requires an empty (or absent) images directory.
    func createProject(name: String, preset: ScanPreset, retainImages: Bool, now: Date = Date()) throws -> (ProjectMetadata, CaptureWorkspace) {
        let metadata = ProjectMetadata(name: name, preset: preset, retainsSourceImages: retainImages, now: now)
        let workspace = self.workspace(for: metadata.id)
        try fileManager.createDirectory(at: projectDirectory(for: metadata.id), withIntermediateDirectories: true)
        try fileManager.createDirectory(at: workspace.imagesDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: workspace.checkpointDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: workspace.outputDirectory, withIntermediateDirectories: true)
        try save(metadata)
        return (metadata, workspace)
    }

    /// Atomically writes metadata (write to a temporary file, then rename).
    func save(_ metadata: ProjectMetadata) throws {
        let directory = projectDirectory(for: metadata.id)
        if !fileManager.fileExists(atPath: directory.path) {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        let data = try ProjectMetadata.makeEncoder().encode(metadata)
        try data.write(to: metadataURL(for: metadata.id), options: [.atomic])
    }

    func load(_ id: UUID) throws -> ProjectMetadata {
        let url = metadataURL(for: id)
        guard fileManager.fileExists(atPath: url.path) else { throw ProjectStoreError.notFound(id) }
        do {
            let data = try Data(contentsOf: url)
            return try ProjectMetadata.makeDecoder().decode(ProjectMetadata.self, from: data)
        } catch {
            throw ProjectStoreError.corruptMetadata(url.lastPathComponent)
        }
    }

    /// Loads every readable project, newest first. Unreadable files are reported, never deleted.
    func loadAll() -> (projects: [ProjectMetadata], unreadable: [String]) {
        guard let entries = try? fileManager.contentsOfDirectory(at: libraryDirectory, includingPropertiesForKeys: nil) else {
            return ([], [])
        }
        var projects: [ProjectMetadata] = []
        var unreadable: [String] = []
        let decoder = ProjectMetadata.makeDecoder()
        for entry in entries where entry.hasDirectoryPath || isDirectory(entry) {
            let url = entry.appendingPathComponent("project.json")
            guard fileManager.fileExists(atPath: url.path) else { continue }
            if let data = try? Data(contentsOf: url),
               let metadata = try? decoder.decode(ProjectMetadata.self, from: data) {
                projects.append(metadata)
            } else {
                unreadable.append(entry.lastPathComponent)
            }
        }
        projects.sort { $0.updatedAt > $1.updatedAt }
        return (projects, unreadable)
    }

    @discardableResult
    func update(_ id: UUID, now: Date = Date(), _ change: (inout ProjectMetadata) -> Void) throws -> ProjectMetadata {
        var metadata = try load(id)
        change(&metadata)
        metadata.updatedAt = now
        try save(metadata)
        return metadata
    }

    func rename(_ id: UUID, to rawName: String) throws -> ProjectMetadata {
        let name = try FileNameSanitizer.validatedDisplayName(rawName)
        return try update(id) { $0.name = name }
    }

    // MARK: Delete

    /// Deletes a project. Completed models are protected: `allowCompletedModel` must be
    /// passed explicitly (the UI does this only after a destructive confirmation).
    func deleteProject(_ id: UUID, allowCompletedModel: Bool) throws {
        guard !busyWorkspaces.contains(id) else { throw ProjectStoreError.workspaceInUse }
        let metadata = try? load(id)
        if let metadata, metadata.isCompleted, !allowCompletedModel {
            throw ProjectStoreError.protectedModel
        }
        let workspaceRoot = workspace(for: id).root
        if fileManager.fileExists(atPath: workspaceRoot.path) {
            try fileManager.removeItem(at: workspaceRoot)
        }
        let directory = projectDirectory(for: id)
        if fileManager.fileExists(atPath: directory.path) {
            try fileManager.removeItem(at: directory)
        }
    }

    // MARK: Capture workspace

    /// Counts capture images without loading them.
    func imageCount(for id: UUID) -> Int {
        countImages(in: workspace(for: id).imagesDirectory)
    }

    nonisolated func countImages(in directory: URL) -> Int {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return 0 }
        let imageExtensions: Set<String> = ["heic", "heif", "jpg", "jpeg", "png", "tif", "tiff", "dng"]
        return names.filter { imageExtensions.contains(($0 as NSString).pathExtension.lowercased()) }.count
    }

    /// Returns an images directory that can be fed to PhotogrammetrySession for a retry:
    /// the workspace images, or retained source images if the workspace is gone.
    func reconstructionInput(for id: UUID) throws -> CaptureWorkspace {
        let workspace = self.workspace(for: id)
        if countImages(in: workspace.imagesDirectory) > 0 {
            try fileManager.createDirectory(at: workspace.outputDirectory, withIntermediateDirectories: true)
            try fileManager.createDirectory(at: workspace.checkpointDirectory, withIntermediateDirectories: true)
            return workspace
        }
        let retained = retainedImagesDirectory(for: id)
        if countImages(in: retained) > 0 {
            // Move (not copy) retained images back into a fresh workspace.
            try fileManager.createDirectory(at: workspace.root, withIntermediateDirectories: true)
            if fileManager.fileExists(atPath: workspace.imagesDirectory.path) {
                try fileManager.removeItem(at: workspace.imagesDirectory)
            }
            try fileManager.moveItem(at: retained, to: workspace.imagesDirectory)
            try fileManager.createDirectory(at: workspace.outputDirectory, withIntermediateDirectories: true)
            try fileManager.createDirectory(at: workspace.checkpointDirectory, withIntermediateDirectories: true)
            try update(id) { $0.hasRetainedImages = false }
            return workspace
        }
        throw ProjectStoreError.noCaptureImages
    }

    /// Removes any partial output before a reconstruction attempt.
    func clearPendingOutput(for id: UUID) throws {
        let output = workspace(for: id).outputDirectory
        if fileManager.fileExists(atPath: output.path) {
            try fileManager.removeItem(at: output)
        }
        try fileManager.createDirectory(at: output, withIntermediateDirectories: true)
    }

    /// Moves a validated model from the workspace into the library and marks the project complete.
    func commitModel(for id: UUID, statistics: ModelStatistics?, now: Date = Date()) throws -> ProjectMetadata {
        guard !busyWorkspaces.contains(id) else { throw ProjectStoreError.workspaceInUse }
        let source = workspace(for: id).pendingModelURL
        guard fileManager.fileExists(atPath: source.path) else { throw ProjectStoreError.modelMissing }
        let destination = projectDirectory(for: id).appendingPathComponent("model.usdz")
        if fileManager.fileExists(atPath: destination.path) {
            try fileManager.removeItem(at: destination)
        }
        // Same volume: this is a rename, not a copy.
        try fileManager.moveItem(at: source, to: destination)
        let size = (try? fileManager.attributesOfItem(atPath: destination.path)[.size] as? NSNumber)?.int64Value
        return try update(id, now: now) { metadata in
            metadata.status = .completed
            metadata.modelFileName = destination.lastPathComponent
            metadata.modelByteCount = size
            metadata.statistics = statistics
            metadata.lastErrorDescription = nil
        }
    }

    /// Deletes the temporary capture workspace after a model has been committed.
    /// When `retainImages` is true the images are moved (not copied) into the project.
    func cleanupWorkspaceAfterSuccess(for id: UUID, retainImages: Bool) throws {
        guard !busyWorkspaces.contains(id) else { throw ProjectStoreError.workspaceInUse }
        let metadata = try load(id)
        guard metadata.isCompleted else { return }
        let workspace = self.workspace(for: id)
        if retainImages, countImages(in: workspace.imagesDirectory) > 0 {
            let destination = retainedImagesDirectory(for: id)
            if fileManager.fileExists(atPath: destination.path) {
                try fileManager.removeItem(at: destination)
            }
            try fileManager.moveItem(at: workspace.imagesDirectory, to: destination)
            try update(id) { $0.hasRetainedImages = true }
        }
        if fileManager.fileExists(atPath: workspace.root.path) {
            try fileManager.removeItem(at: workspace.root)
        }
    }

    /// Deletes images kept with a completed model. The model itself is untouched.
    func deleteRetainedImages(for id: UUID) throws {
        let directory = retainedImagesDirectory(for: id)
        if fileManager.fileExists(atPath: directory.path) {
            try fileManager.removeItem(at: directory)
        }
        try update(id) { $0.hasRetainedImages = false }
    }

    /// Discards the capture of a project that has no finished model (user cancelled or gave up).
    /// Completed projects are never touched by this method.
    func discardIncompleteProject(_ id: UUID) throws {
        guard !busyWorkspaces.contains(id) else { throw ProjectStoreError.workspaceInUse }
        if let metadata = try? load(id), metadata.isCompleted {
            // Only clean the temporary workspace; keep the model.
            let root = workspace(for: id).root
            if fileManager.fileExists(atPath: root.path) { try fileManager.removeItem(at: root) }
            return
        }
        try deleteProject(id, allowCompletedModel: false)
    }

    // MARK: Recovery

    /// Run once at launch, before any session starts. Reconciles metadata with what is on disk.
    func recoverAfterLaunch() -> RecoveryReport {
        var report = RecoveryReport()
        let (projects, unreadable) = loadAll()
        report.unreadableMetadataFiles = unreadable
        let knownIDs = Set(projects.map(\.id))

        for project in projects where !busyWorkspaces.contains(project.id) {
            switch project.status {
            case .completed:
                if let url = modelURL(for: project), !fileManager.fileExists(atPath: url.path) {
                    _ = try? update(project.id) {
                        $0.status = .reconstructionFailed
                        $0.modelFileName = nil
                        $0.modelByteCount = nil
                        $0.lastErrorDescription = ProjectStoreError.modelMissing.errorDescription
                    }
                    if countImages(in: workspace(for: project.id).imagesDirectory) > 0
                        || countImages(in: retainedImagesDirectory(for: project.id)) > 0 {
                        report.recoverableProjects.append(project.id)
                    }
                } else {
                    // A leftover workspace from a crash between commit and cleanup.
                    let root = workspace(for: project.id).root
                    if fileManager.fileExists(atPath: root.path) {
                        try? cleanupWorkspaceAfterSuccess(for: project.id, retainImages: project.retainsSourceImages)
                    }
                }
            case .capturing:
                // The app ended mid-capture. ObjectCaptureSession cannot resume into a
                // non-empty directory, but the images written so far can still be reconstructed.
                let count = imageCount(for: project.id)
                if count >= Self.minimumUsefulImageCount {
                    _ = try? update(project.id) {
                        $0.status = .captured
                        $0.capturedImageCount = count
                        $0.lastErrorDescription = "The capture was interrupted. \(count) images were saved and can be reconstructed."
                    }
                    report.recoverableProjects.append(project.id)
                } else {
                    try? deleteProject(project.id, allowCompletedModel: false)
                    report.removedEmptyProjects.append(project.id)
                }
            case .reconstructing:
                _ = try? update(project.id) {
                    $0.status = .reconstructionFailed
                    $0.lastErrorDescription = "Reconstruction was interrupted because the app was closed or suspended."
                }
                report.recoverableProjects.append(project.id)
            case .captured, .reconstructionFailed:
                if imageCount(for: project.id) > 0 || countImages(in: retainedImagesDirectory(for: project.id)) > 0 {
                    report.recoverableProjects.append(project.id)
                } else {
                    try? deleteProject(project.id, allowCompletedModel: false)
                    report.removedEmptyProjects.append(project.id)
                }
            }
            // Partial outputs are never valid after a restart.
            let pending = workspace(for: project.id).outputDirectory
            if project.status != .completed, fileManager.fileExists(atPath: pending.path) {
                try? fileManager.removeItem(at: pending)
            }
        }

        // Workspaces without a project file are orphans (e.g. crash during creation).
        if let workspaceEntries = try? fileManager.contentsOfDirectory(at: workspacesDirectory, includingPropertiesForKeys: nil) {
            for entry in workspaceEntries {
                guard let id = UUID(uuidString: entry.lastPathComponent) else { continue }
                if !knownIDs.contains(id), !busyWorkspaces.contains(id),
                   !unreadable.contains(entry.lastPathComponent) {
                    try? fileManager.removeItem(at: entry)
                    report.removedOrphanWorkspaces += 1
                }
            }
        }
        return report
    }

    // MARK: Usage

    func storageUsage() -> StorageUsage {
        var retained: Int64 = 0
        if let entries = try? fileManager.contentsOfDirectory(at: libraryDirectory, includingPropertiesForKeys: nil) {
            for entry in entries {
                retained += directorySize(entry.appendingPathComponent("SourceImages", isDirectory: true))
            }
        }
        return StorageUsage(
            libraryBytes: directorySize(libraryDirectory),
            workspaceBytes: directorySize(workspacesDirectory),
            retainedImageBytes: retained
        )
    }

    nonisolated func directorySize(_ url: URL) -> Int64 {
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: [.totalFileAllocatedSizeKey, .fileSizeKey, .isRegularFileKey]
        ) else { return 0 }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard let values = try? fileURL.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileSizeKey, .isRegularFileKey]),
                  values.isRegularFile == true else { continue }
            total += Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
        }
        return total
    }

    private func isDirectory(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }
}
