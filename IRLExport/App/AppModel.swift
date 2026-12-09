import Foundation
import Observation

/// Root application state: the project library, preferences, monitors and the single active scan flow.
@MainActor
@Observable
final class AppModel {
    let store: ProjectStore
    let storage: StorageMonitor
    let conditions: SystemConditionsMonitor

    private(set) var projects: [ProjectMetadata] = []
    private(set) var unreadableProjects: [String] = []
    private(set) var usage: StorageUsage?
    private(set) var exportsBytes: Int64 = 0
    private(set) var isBootstrapped = false
    private(set) var activeFlow: ScanFlowController?
    var recoveryNotice: String?

    private(set) var preferences: AppPreferences

    func updatePreferences(_ change: (inout AppPreferences) -> Void) {
        var updated = preferences
        change(&updated)
        guard updated != preferences else { return }
        preferences = updated
        updated.save(to: .standard)
    }

    init() {
        let root = URL.applicationSupportDirectory.appendingPathComponent("IRLExport", isDirectory: true)
        store = ProjectStore(rootDirectory: root)
        storage = StorageMonitor()
        conditions = SystemConditionsMonitor()
        preferences = AppPreferences.load(from: .standard)
    }

    // MARK: Launch

    func bootstrap() async {
        guard !isBootstrapped else { return }
        isBootstrapped = true
        do {
            try await store.prepare()
        } catch {
            recoveryNotice = "IRL Export could not create its storage folders: \(error.localizedDescription)"
        }
        ExportService.cleanupAllStaging()
        let report = await store.recoverAfterLaunch()
        if report.hasNotice {
            var parts: [String] = []
            if !report.recoverableProjects.isEmpty {
                parts.append("\(report.recoverableProjects.count) interrupted scan(s) can be reconstructed from the Library.")
            }
            if !report.removedEmptyProjects.isEmpty {
                parts.append("\(report.removedEmptyProjects.count) interrupted scan(s) had too few images and were removed.")
            }
            if !report.unreadableMetadataFiles.isEmpty {
                parts.append("\(report.unreadableMetadataFiles.count) project file(s) could not be read and were left untouched.")
            }
            recoveryNotice = parts.joined(separator: " ")
        }
        await reloadProjects()
    }

    func reloadProjects() async {
        let result = await store.loadAll()
        projects = result.projects
        unreadableProjects = result.unreadable
        usage = await store.storageUsage()
        exportsBytes = await Task.detached(priority: .utility) { ExportService.exportsFolderSize() }.value
        storage.refresh()
    }

    var completedProjects: [ProjectMetadata] { projects.filter(\.isCompleted) }

    func project(with id: UUID) -> ProjectMetadata? { projects.first { $0.id == id } }

    func modelURL(for project: ProjectMetadata) -> URL? { store.modelURL(for: project) }

    // MARK: Scan flows (only one at a time)

    var hasBusyFlow: Bool { activeFlow?.phase.isBusy ?? false }

    func beginNewScan(name rawName: String, preset: ScanPreset) async throws -> ScanFlowController {
        if let activeFlow {
            guard !activeFlow.phase.isBusy else { throw AppModelError.scanInProgress }
            self.activeFlow = nil
        }
        let name = try FileNameSanitizer.validatedDisplayName(rawName)
        let (metadata, workspace) = try await store.createProject(
            name: name,
            preset: preset,
            retainImages: preferences.retainSourceImages
        )
        let flow = ScanFlowController(app: self, project: metadata, workspace: workspace)
        activeFlow = flow
        await reloadProjects()
        return flow
    }

    /// Opens a flow that reconstructs an existing, recoverable capture (no rescanning).
    func beginReconstruction(of project: ProjectMetadata) throws -> ScanFlowController {
        if let activeFlow {
            guard !activeFlow.phase.isBusy else { throw AppModelError.scanInProgress }
            self.activeFlow = nil
        }
        guard project.status.isRecoverable else { throw AppModelError.notRecoverable }
        let flow = ScanFlowController(app: self, project: project, workspace: store.workspace(for: project.id))
        activeFlow = flow
        return flow
    }

    /// Releases the active flow once it is no longer busy.
    func closeFlow() {
        guard let activeFlow, !activeFlow.phase.isBusy else { return }
        self.activeFlow = nil
        conditions.releaseAllKeepAwake()
        Task { await reloadProjects() }
    }

    // MARK: Library operations

    func rename(_ id: UUID, to name: String) async throws {
        _ = try await store.rename(id, to: name)
        await reloadProjects()
    }

    /// Deletes a project. `confirmed` must come from an explicit destructive confirmation.
    func delete(_ id: UUID, confirmed: Bool) async throws {
        if let activeFlow, activeFlow.project.id == id, activeFlow.phase.isBusy {
            throw AppModelError.scanInProgress
        }
        try await store.deleteProject(id, allowCompletedModel: confirmed)
        await reloadProjects()
    }

    func deleteRetainedImages(_ id: UUID) async throws {
        try await store.deleteRetainedImages(for: id)
        await reloadProjects()
    }

    /// Removes every project without a finished model (recoverable captures). Completed models are untouched.
    func discardIncompleteCaptures() async -> Int {
        var removed = 0
        for project in projects where !project.isCompleted {
            if let activeFlow, activeFlow.project.id == project.id, activeFlow.phase.isBusy { continue }
            if (try? await store.discardIncompleteProject(project.id)) != nil { removed += 1 }
        }
        await reloadProjects()
        return removed
    }

    func clearExports() async throws {
        try await Task.detached(priority: .utility) { try ExportService.clearExportsFolder() }.value
        await reloadProjects()
    }
}

enum AppModelError: LocalizedError {
    case scanInProgress
    case notRecoverable

    var errorDescription: String? {
        switch self {
        case .scanInProgress: return "A scan or reconstruction is already running. Finish or cancel it first."
        case .notRecoverable: return "This project has no capture images to reconstruct."
        }
    }
}
