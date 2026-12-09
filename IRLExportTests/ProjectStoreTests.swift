import XCTest

final class ProjectStoreTests: XCTestCase {
    private var temp: TemporaryDirectory!
    private var store: ProjectStore!

    override func setUp() async throws {
        temp = try TemporaryDirectory()
        store = ProjectStore(rootDirectory: temp.url.appendingPathComponent("IRLExport", isDirectory: true))
        try await store.prepare()
    }

    override func tearDown() async throws {
        temp.remove()
    }

    // MARK: Creation and metadata

    func testCreateProjectMakesSeparateWorkspaceAndLibraryDirectories() async throws {
        let (metadata, workspace) = try await store.createProject(name: "Chair", preset: .gameProp, retainImages: false)
        let fm = FileManager.default
        XCTAssertTrue(fm.fileExists(atPath: store.metadataURL(for: metadata.id).path))
        XCTAssertTrue(fm.fileExists(atPath: workspace.imagesDirectory.path))
        XCTAssertTrue(fm.fileExists(atPath: workspace.checkpointDirectory.path))
        XCTAssertNotEqual(workspace.root.deletingLastPathComponent(), store.projectDirectory(for: metadata.id).deletingLastPathComponent())
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: workspace.imagesDirectory.path).count, 0,
                       "ObjectCaptureSession requires an empty images directory")
        XCTAssertEqual(metadata.status, .capturing)
    }

    func testProjectDirectoriesAreUnique() async throws {
        let (a, _) = try await store.createProject(name: "A", preset: .gameProp, retainImages: false)
        let (b, _) = try await store.createProject(name: "A", preset: .gameProp, retainImages: false)
        XCTAssertNotEqual(a.id, b.id)
        XCTAssertNotEqual(store.projectDirectory(for: a.id), store.projectDirectory(for: b.id))
    }

    func testMetadataRoundTripsAndPersistsAcrossStoreInstances() async throws {
        let (metadata, _) = try await store.createProject(name: "Lamp", preset: .detailedAsset, retainImages: true)
        let reopened = ProjectStore(rootDirectory: store.rootDirectory)
        let loaded = try await reopened.load(metadata.id)
        XCTAssertEqual(loaded.name, "Lamp")
        XCTAssertEqual(loaded.preset, .detailedAsset)
        XCTAssertTrue(loaded.retainsSourceImages)
        XCTAssertEqual(loaded.schemaVersion, ProjectMetadata.currentSchemaVersion)
    }

    func testSaveLeavesNoTemporaryFilesBehind() async throws {
        let (metadata, _) = try await store.createProject(name: "Box", preset: .gameProp, retainImages: false)
        for index in 0..<5 {
            try await store.update(metadata.id) { $0.capturedImageCount = index }
        }
        let files = try FileManager.default.contentsOfDirectory(atPath: store.projectDirectory(for: metadata.id).path)
        XCTAssertEqual(files, ["project.json"])
        let loaded = try await store.load(metadata.id)
        XCTAssertEqual(loaded.capturedImageCount, 4)
    }

    func testLoadAllSortsNewestFirstAndReportsUnreadableFiles() async throws {
        let old = Date(timeIntervalSince1970: 1_000)
        let new = Date(timeIntervalSince1970: 2_000)
        let (a, _) = try await store.createProject(name: "Old", preset: .gameProp, retainImages: false, now: old)
        let (b, _) = try await store.createProject(name: "New", preset: .gameProp, retainImages: false, now: new)
        try await store.update(a.id, now: old) { _ in }
        try await store.update(b.id, now: new) { _ in }

        let corruptDirectory = store.libraryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: corruptDirectory, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: corruptDirectory.appendingPathComponent("project.json"))

        let result = await store.loadAll()
        XCTAssertEqual(result.projects.map(\.name), ["New", "Old"])
        XCTAssertEqual(result.unreadable, [corruptDirectory.lastPathComponent])
        XCTAssertTrue(FileManager.default.fileExists(atPath: corruptDirectory.path), "Unreadable data must never be deleted")
    }

    func testRenameValidatesAndPersists() async throws {
        let (metadata, _) = try await store.createProject(name: "Rock", preset: .gameProp, retainImages: false)
        let renamed = try await store.rename(metadata.id, to: "  Mossy   Rock ")
        XCTAssertEqual(renamed.name, "Mossy Rock")
        do {
            _ = try await store.rename(metadata.id, to: "   ")
            XCTFail("Empty names must be rejected")
        } catch let error as FileNameSanitizer.ValidationError {
            XCTAssertEqual(error, .empty)
        }
    }

    // MARK: Completion, cleanup and protection

    private func makeCompletedProject(retainImages: Bool, imageCount: Int = 12) async throws -> ProjectMetadata {
        let (metadata, workspace) = try await store.createProject(name: "Vase", preset: .gameProp, retainImages: retainImages)
        try Fixtures.writeImages(count: imageCount, to: workspace.imagesDirectory)
        try Data("checkpoint".utf8).write(to: workspace.checkpointDirectory.appendingPathComponent("state.bin"))
        let usdz = Fixtures.makeStoredZip(entries: [("model.usdc", Data(repeating: 1, count: 128))])
        try usdz.write(to: workspace.pendingModelURL)
        _ = try await store.commitModel(for: metadata.id, statistics: ModelStatistics(meshCount: 1, vertexCount: 10, triangleCount: 8))
        try await store.cleanupWorkspaceAfterSuccess(for: metadata.id, retainImages: retainImages)
        return try await store.load(metadata.id)
    }

    func testCommitAndCleanupRemovesTemporaryImagesAndCheckpoints() async throws {
        let project = try await makeCompletedProject(retainImages: false)
        XCTAssertTrue(project.isCompleted)
        XCTAssertEqual(project.modelFileName, "model.usdz")
        XCTAssertGreaterThan(project.modelByteCount ?? 0, 0)
        let modelURL = try XCTUnwrap(store.modelURL(for: project))
        XCTAssertTrue(FileManager.default.fileExists(atPath: modelURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.workspace(for: project.id).root.path))
        XCTAssertFalse(project.hasRetainedImages)
    }

    func testRetentionMovesImagesIntoProjectInsteadOfCopying() async throws {
        let project = try await makeCompletedProject(retainImages: true, imageCount: 7)
        XCTAssertTrue(project.hasRetainedImages)
        XCTAssertEqual(store.countImages(in: store.retainedImagesDirectory(for: project.id)), 7)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.workspace(for: project.id).root.path))
    }

    func testCompletedModelsAreProtectedFromDeletionWithoutConfirmation() async throws {
        let project = try await makeCompletedProject(retainImages: false)
        do {
            try await store.deleteProject(project.id, allowCompletedModel: false)
            XCTFail("Deleting a completed model without confirmation must fail")
        } catch let error as ProjectStoreError {
            XCTAssertEqual(error, .protectedModel)
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: try XCTUnwrap(store.modelURL(for: project)).path))
        try await store.deleteProject(project.id, allowCompletedModel: true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.projectDirectory(for: project.id).path))
    }

    func testDiscardIncompleteProjectNeverDeletesACompletedModel() async throws {
        let project = try await makeCompletedProject(retainImages: false)
        try await store.discardIncompleteProject(project.id)
        XCTAssertTrue(FileManager.default.fileExists(atPath: try XCTUnwrap(store.modelURL(for: project)).path))
    }

    func testBusyWorkspaceCannotBeDeletedOrCleaned() async throws {
        let (metadata, workspace) = try await store.createProject(name: "Mug", preset: .gameProp, retainImages: false)
        try Fixtures.writeImages(count: 3, to: workspace.imagesDirectory)
        await store.markBusy(metadata.id)
        do {
            try await store.discardIncompleteProject(metadata.id)
            XCTFail("Busy workspaces must not be deleted")
        } catch let error as ProjectStoreError {
            XCTAssertEqual(error, .workspaceInUse)
        }
        XCTAssertEqual(store.countImages(in: workspace.imagesDirectory), 3)
        await store.markIdle(metadata.id)
        try await store.discardIncompleteProject(metadata.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: workspace.root.path))
    }

    func testCommitFailsWhenModelMissing() async throws {
        let (metadata, _) = try await store.createProject(name: "Ghost", preset: .gameProp, retainImages: false)
        do {
            _ = try await store.commitModel(for: metadata.id, statistics: nil)
            XCTFail("Commit without a model must fail")
        } catch let error as ProjectStoreError {
            XCTAssertEqual(error, .modelMissing)
        }
    }

    func testReconstructionInputRestoresRetainedImages() async throws {
        let (metadata, workspace) = try await store.createProject(name: "Shoe", preset: .gameProp, retainImages: true)
        let retained = store.retainedImagesDirectory(for: metadata.id)
        try Fixtures.writeImages(count: 15, to: retained)
        try FileManager.default.removeItem(at: workspace.root)
        try await store.update(metadata.id) { $0.status = .reconstructionFailed; $0.hasRetainedImages = true }

        let input = try await store.reconstructionInput(for: metadata.id)
        XCTAssertEqual(store.countImages(in: input.imagesDirectory), 15)
        XCTAssertFalse(FileManager.default.fileExists(atPath: retained.path), "Images are moved, not duplicated")
        let reloaded = try await store.load(metadata.id)
        XCTAssertFalse(reloaded.hasRetainedImages)
    }

    func testReconstructionInputFailsWithoutImages() async throws {
        let (metadata, _) = try await store.createProject(name: "Empty", preset: .gameProp, retainImages: false)
        do {
            _ = try await store.reconstructionInput(for: metadata.id)
            XCTFail("Expected noCaptureImages")
        } catch let error as ProjectStoreError {
            XCTAssertEqual(error, .noCaptureImages)
        }
    }

    // MARK: Launch recovery

    func testRecoveryKeepsInterruptedCaptureWithEnoughImages() async throws {
        let (metadata, workspace) = try await store.createProject(name: "Statue", preset: .detailedAsset, retainImages: false)
        try Fixtures.writeImages(count: ProjectStore.minimumUsefulImageCount + 5, to: workspace.imagesDirectory)
        let report = await store.recoverAfterLaunch()
        XCTAssertEqual(report.recoverableProjects, [metadata.id])
        let reloaded = try await store.load(metadata.id)
        XCTAssertEqual(reloaded.status, .captured)
        XCTAssertEqual(reloaded.capturedImageCount, ProjectStore.minimumUsefulImageCount + 5)
    }

    func testRecoveryRemovesInterruptedCaptureWithTooFewImages() async throws {
        let (metadata, workspace) = try await store.createProject(name: "Tiny", preset: .gameProp, retainImages: false)
        try Fixtures.writeImages(count: 2, to: workspace.imagesDirectory)
        let report = await store.recoverAfterLaunch()
        XCTAssertEqual(report.removedEmptyProjects, [metadata.id])
        XCTAssertFalse(FileManager.default.fileExists(atPath: workspace.root.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.projectDirectory(for: metadata.id).path))
    }

    func testRecoveryMarksInterruptedReconstructionAsFailedAndClearsPartialOutput() async throws {
        let (metadata, workspace) = try await store.createProject(name: "Bust", preset: .gameProp, retainImages: false)
        try Fixtures.writeImages(count: 20, to: workspace.imagesDirectory)
        try Data("partial".utf8).write(to: workspace.pendingModelURL)
        try await store.update(metadata.id) { $0.status = .reconstructing }

        let report = await store.recoverAfterLaunch()
        XCTAssertEqual(report.recoverableProjects, [metadata.id])
        let reloaded = try await store.load(metadata.id)
        XCTAssertEqual(reloaded.status, .reconstructionFailed)
        XCTAssertFalse(FileManager.default.fileExists(atPath: workspace.pendingModelURL.path))
        XCTAssertEqual(store.countImages(in: workspace.imagesDirectory), 20, "Capture images must survive recovery")
    }

    func testRecoveryDeletesOrphanWorkspaces() async throws {
        let orphan = store.workspacesDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try Fixtures.writeImages(count: 4, to: orphan.appendingPathComponent("Images"))
        let report = await store.recoverAfterLaunch()
        XCTAssertEqual(report.removedOrphanWorkspaces, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: orphan.path))
    }

    func testRecoveryDetectsMissingModelFile() async throws {
        let project = try await makeCompletedProject(retainImages: true)
        try FileManager.default.removeItem(at: try XCTUnwrap(store.modelURL(for: project)))
        let report = await store.recoverAfterLaunch()
        let reloaded = try await store.load(project.id)
        XCTAssertEqual(reloaded.status, .reconstructionFailed)
        XCTAssertNil(reloaded.modelFileName)
        XCTAssertEqual(report.recoverableProjects, [project.id], "Retained images make it recoverable")
    }

    func testRecoveryLeavesCompletedProjectsUntouched() async throws {
        let project = try await makeCompletedProject(retainImages: false)
        _ = await store.recoverAfterLaunch()
        let reloaded = try await store.load(project.id)
        XCTAssertEqual(reloaded, project)
    }

    func testStorageUsageSeparatesWorkspacesFromLibrary() async throws {
        let (_, workspace) = try await store.createProject(name: "Usage", preset: .gameProp, retainImages: false)
        try Fixtures.writeImages(count: 5, to: workspace.imagesDirectory)
        let usage = await store.storageUsage()
        XCTAssertGreaterThan(usage.workspaceBytes, 0)
        XCTAssertEqual(usage.retainedImageBytes, 0)
    }
}
