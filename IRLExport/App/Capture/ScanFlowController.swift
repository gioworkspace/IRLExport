import Foundation
import Observation
import SwiftUI

/// Orchestrates one project's capture → reconstruction → validation → save pipeline.
///
/// Guarantees:
/// * Only one ObjectCaptureSession or PhotogrammetrySession exists at a time (owned here).
/// * Reconstruction starts only after the capture session reports `.completed` and has been released.
/// * Every transition goes through `ScanFlowStateMachine`; stale async results are discarded.
/// * Files are marked busy in `ProjectStore` while RealityKit uses them, so they cannot be deleted.
@MainActor
@Observable
final class ScanFlowController: Identifiable {
    let id = UUID()
    let capture = CaptureController()
    let reconstruction = ReconstructionController()

    private(set) var machine = ScanFlowStateMachine()
    private(set) var project: ProjectMetadata
    private(set) var currentPass = 1
    private(set) var completedPasses = 0
    private(set) var notice: String?
    private(set) var captureStartedAt: Date?
    var showPassReview = false

    var phase: ScanPhase { machine.phase }

    private unowned let app: AppModel
    private let workspace: CaptureWorkspace
    @ObservationIgnored private var storageWatchTask: Task<Void, Never>?
    @ObservationIgnored private var cancelTimeoutTask: Task<Void, Never>?
    @ObservationIgnored private var discardCaptureOnCancel = true
    @ObservationIgnored private var pausedForBackground = false

    init(app: AppModel, project: ProjectMetadata, workspace: CaptureWorkspace) {
        self.app = app
        self.project = project
        self.workspace = workspace
    }

    // MARK: Capture

    func startCapture() async {
        guard (try? machine.transition(to: .preparing)) != nil else { return }
        let token = machine.token

        guard DeviceCapabilities.objectCaptureSupported, DeviceCapabilities.photogrammetrySupported else {
            await failBeforeCapture(ScanFailure(
                kind: .unsupportedDevice,
                message: "This iPhone does not support Object Capture. It requires a LiDAR-equipped iPhone or iPad running iOS 17 or later.",
                recovery: .none
            ))
            return
        }

        let granted = await DeviceCapabilities.ensureCameraAccess()
        guard machine.isCurrent(token) else { return }
        guard granted else {
            await failBeforeCapture(ScanFailure(
                kind: .permissionDenied,
                message: "IRL Export needs the camera to scan objects. Allow camera access in Settings › IRL Export, then try again.",
                recovery: .openSettings
            ))
            return
        }

        app.storage.refresh()
        let thresholds = app.preferences.storageProfile.thresholds
        if case let .insufficient(available, required) = StorageBudget.checkCapture(available: app.storage.availableBytes, thresholds: thresholds) {
            await failBeforeCapture(ScanFailure(
                kind: .insufficientStorage,
                message: "Only \(Format.bytes(available)) is free. Scanning needs at least \(Format.bytes(required)) with the current storage profile. Delete unused models or captures, or change the profile in Settings.",
                recovery: .none
            ))
            return
        }

        await app.store.markBusy(project.id)
        guard machine.isCurrent(token) else {
            await app.store.markIdle(project.id)
            return
        }

        capture.onStageChange = { [weak self] stage, error in
            self?.captureStageChanged(stage, error: error)
        }
        capture.onScanPassCompleted = { [weak self] in
            self?.scanPassCompleted()
        }
        capture.start(workspace: workspace, playHaptics: app.preferences.playCaptureHaptics)
        try? machine.transition(to: .capturing)
        captureStartedAt = Date()
        app.conditions.keepAwake(app.preferences.keepScreenAwake, reason: "capture")
        startStorageWatch()
    }

    func finishCapture() {
        guard phase == .capturing else { return }
        let finishableStages: [CaptureStage] = [.ready, .detecting, .capturing]
        guard finishableStages.contains(capture.stage), capture.shotCount > 0 else {
            notice = "Capture some images before finishing, or cancel the scan."
            return
        }
        completedPasses = max(completedPasses, capture.userCompletedScanPass ? currentPass : currentPass - 1)
        showPassReview = false
        try? machine.transition(to: .finishingCapture)
        capture.finish()
    }

    // MARK: Scan passes

    private func scanPassCompleted() {
        guard phase == .capturing else { return }
        completedPasses = max(completedPasses, currentPass)
        capture.pause()
        showPassReview = true
    }

    func continueWithNewPass() {
        guard phase == .capturing else { return }
        currentPass += 1
        showPassReview = false
        capture.beginNewScanPass()
    }

    func continueAfterFlip() {
        guard phase == .capturing else { return }
        currentPass += 1
        showPassReview = false
        capture.beginNewScanPassAfterFlip()
    }

    func keepScanningCurrentPass() {
        showPassReview = false
        capture.resume()
    }

    // MARK: Capture state handling

    private func captureStageChanged(_ stage: CaptureStage, error: Error?) {
        switch stage {
        case .completed:
            Task { await handleCaptureCompleted() }
        case .failed:
            Task { await handleCaptureFailed(error) }
        default:
            break
        }
    }

    private func handleCaptureCompleted() async {
        if phase == .capturing { try? machine.transition(to: .finishingCapture) }
        guard phase == .finishingCapture else {
            if phase == .cancelling { await finalizeCaptureCancellation() }
            return
        }
        stopStorageWatch()
        // `.completed` means ObjectCaptureSession has written all images. Release it (and the
        // camera pipeline) before PhotogrammetrySession is created.
        capture.tearDown()
        app.conditions.keepAwake(false, reason: "capture")

        let count = await app.store.imageCount(for: project.id)
        let passes = max(completedPasses, 1)
        if let updated = try? await app.store.update(project.id, { metadata in
            metadata.status = .captured
            metadata.capturedImageCount = count
            metadata.completedPasses = passes
        }) {
            project = updated
        }

        guard count > 0 else {
            await app.store.markIdle(project.id)
            try? await app.store.discardIncompleteProject(project.id)
            try? machine.transition(to: .failed(ScanFailure(
                kind: .captureFailed,
                message: "The capture finished without saving any images.",
                recovery: .restartCapture
            )))
            await app.reloadProjects()
            return
        }
        await Task.yield()
        await runReconstruction()
    }

    private func handleCaptureFailed(_ error: Error?) async {
        stopStorageWatch()
        app.conditions.keepAwake(false, reason: "capture")
        capture.tearDown()

        if phase == .cancelling || CaptureController.isCancellation(error) {
            if phase != .cancelling { try? machine.transition(to: .cancelling) }
            await finalizeCaptureCancellation()
            return
        }
        guard phase == .capturing || phase == .finishingCapture else { return }

        let message = error.map(CaptureController.describe) ?? "The capture stopped unexpectedly."
        let count = await app.store.imageCount(for: project.id)
        await app.store.markIdle(project.id)

        if count >= ProjectStore.minimumUsefulImageCount {
            let passes = max(completedPasses, 1)
            if let updated = try? await app.store.update(project.id, { metadata in
                metadata.status = .captured
                metadata.capturedImageCount = count
                metadata.completedPasses = passes
                metadata.lastErrorDescription = message
            }) {
                project = updated
            }
            try? machine.transition(to: .failed(ScanFailure(
                kind: .captureFailed,
                message: "\(message) \(count) images were saved. You can reconstruct them now, or start a new scan.",
                recovery: .retryReconstruction
            )))
        } else {
            try? await app.store.discardIncompleteProject(project.id)
            try? machine.transition(to: .failed(ScanFailure(
                kind: .captureFailed,
                message: message,
                recovery: .restartCapture
            )))
        }
        await app.reloadProjects()
    }

    // MARK: Reconstruction

    /// Starts (or retries) reconstruction. Valid after capture completion, after a failure,
    /// or from idle when resuming a recoverable project from the library.
    func runReconstruction() async {
        switch phase {
        case .finishingCapture, .failed, .idle: break
        default: return
        }
        guard DeviceCapabilities.photogrammetrySupported else {
            try? machine.transition(to: .failed(ScanFailure(
                kind: .unsupportedDevice,
                message: "This iPhone does not support on-device photogrammetry.",
                recovery: .none
            )))
            return
        }

        app.storage.refresh()
        let thresholds = app.preferences.storageProfile.thresholds
        if case let .insufficient(available, required) = StorageBudget.checkReconstruction(available: app.storage.availableBytes, thresholds: thresholds) {
            await app.store.markIdle(project.id)
            try? machine.transition(to: .failed(ScanFailure(
                kind: .insufficientStorage,
                message: "Only \(Format.bytes(available)) is free; reconstruction needs \(Format.bytes(required)). Your capture is saved. Free some space, then retry.",
                recovery: .retryReconstruction
            )))
            await app.reloadProjects()
            return
        }

        let input: CaptureWorkspace
        do {
            input = try await app.store.reconstructionInput(for: project.id)
            try await app.store.clearPendingOutput(for: project.id)
        } catch {
            await app.store.markIdle(project.id)
            try? machine.transition(to: .failed(ScanFailure(
                kind: .fileSystem,
                message: error.localizedDescription,
                recovery: .restartCapture
            )))
            return
        }

        await app.store.markBusy(project.id)
        guard (try? machine.transition(to: .reconstructing)) != nil else {
            await app.store.markIdle(project.id)
            return
        }
        notice = nil
        if let updated = try? await app.store.update(project.id, { $0.status = .reconstructing; $0.lastErrorDescription = nil }) {
            project = updated
        }

        app.conditions.keepAwake(app.preferences.keepScreenAwake, reason: "reconstruction")
        app.storage.startPolling()
        let outcome = await reconstruction.run(
            imagesDirectory: input.imagesDirectory,
            checkpointDirectory: input.checkpointDirectory,
            outputURL: input.pendingModelURL,
            preset: project.preset
        )
        app.conditions.keepAwake(false, reason: "reconstruction")
        app.conditions.endBackgroundGrace()
        app.storage.stopPolling()

        switch outcome {
        case .succeeded(let url):
            await validateAndCommit(url)
        case .failed(let message):
            await app.store.markIdle(project.id)
            if let updated = try? await app.store.update(project.id, { $0.status = .reconstructionFailed; $0.lastErrorDescription = message }) {
                project = updated
            }
            let wasCancelling = phase == .cancelling
            try? machine.transition(to: .failed(ScanFailure(
                kind: .reconstructionFailed,
                message: wasCancelling ? "Reconstruction stopped: \(message)" : message,
                recovery: .retryReconstruction
            )))
            await app.reloadProjects()
        case .cancelled:
            await app.store.markIdle(project.id)
            if phase == .cancelling {
                if discardCaptureOnCancel {
                    try? await app.store.discardIncompleteProject(project.id)
                } else if let updated = try? await app.store.update(project.id, { $0.status = .captured; $0.lastErrorDescription = "Reconstruction was cancelled. The capture is kept so you can reconstruct it later." }) {
                    project = updated
                }
                try? machine.transition(to: .cancelled)
            } else {
                // Cancelled by the system (e.g. the app was suspended), not by the user.
                if let updated = try? await app.store.update(project.id, { $0.status = .reconstructionFailed; $0.lastErrorDescription = "Reconstruction was interrupted." }) {
                    project = updated
                }
                try? machine.transition(to: .failed(ScanFailure(
                    kind: .interrupted,
                    message: "Reconstruction was interrupted, probably because IRL Export left the foreground. Your capture is saved.",
                    recovery: .retryReconstruction
                )))
            }
            await app.reloadProjects()
        }
    }

    private func validateAndCommit(_ url: URL) async {
        guard (try? machine.transition(to: .validating)) != nil else {
            await app.store.markIdle(project.id)
            return
        }
        let statistics: ModelStatistics
        do {
            statistics = try await ModelInspector.validate(url)
        } catch {
            await app.store.markIdle(project.id)
            if let updated = try? await app.store.update(project.id, { $0.status = .reconstructionFailed; $0.lastErrorDescription = error.localizedDescription }) {
                project = updated
            }
            try? machine.transition(to: .failed(ScanFailure(
                kind: .invalidOutput,
                message: error.localizedDescription,
                recovery: .retryReconstruction
            )))
            await app.reloadProjects()
            return
        }

        // RealityKit has finished with the files; they may now be moved and cleaned up.
        await app.store.markIdle(project.id)
        do {
            project = try await app.store.commitModel(for: project.id, statistics: statistics)
        } catch {
            try? machine.transition(to: .failed(ScanFailure(
                kind: .fileSystem,
                message: "The model was created but could not be saved: \(error.localizedDescription)",
                recovery: .retryReconstruction
            )))
            await app.reloadProjects()
            return
        }
        // Temporary images and checkpoint data are removed only after the model is validated and committed.
        try? await app.store.cleanupWorkspaceAfterSuccess(for: project.id, retainImages: project.retainsSourceImages)
        if let reloaded = try? await app.store.load(project.id) { project = reloaded }
        try? machine.transition(to: .completed(project.id))
        await app.reloadProjects()
    }

    // MARK: Cancellation

    /// Cancels the current phase.
    /// - Parameter discardCapture: during reconstruction, whether to delete the capture images
    ///   (true) or keep them as a recoverable project (false). Captures cancelled during
    ///   scanning are always discarded.
    func cancel(discardCapture: Bool = true) {
        switch phase {
        case .preparing:
            try? machine.transition(to: .cancelled)
            Task {
                await app.store.markIdle(project.id)
                try? await app.store.discardIncompleteProject(project.id)
                await app.reloadProjects()
            }
        case .capturing, .finishingCapture:
            discardCaptureOnCancel = true
            showPassReview = false
            try? machine.transition(to: .cancelling)
            capture.cancel()
            // If the session never reports back, tear down anyway after a grace period.
            cancelTimeoutTask?.cancel()
            cancelTimeoutTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(6))
                guard !Task.isCancelled else { return }
                await self?.finalizeCaptureCancellation()
            }
        case .reconstructing:
            discardCaptureOnCancel = discardCapture
            try? machine.transition(to: .cancelling)
            reconstruction.cancel()
        default:
            break
        }
    }

    private func finalizeCaptureCancellation() async {
        guard phase == .cancelling else { return }
        cancelTimeoutTask?.cancel()
        cancelTimeoutTask = nil
        stopStorageWatch()
        capture.tearDown()
        app.conditions.keepAwake(false, reason: "capture")
        // Give the released session a moment to close its files before deleting them.
        try? await Task.sleep(for: .milliseconds(500))
        await app.store.markIdle(project.id)
        try? await app.store.discardIncompleteProject(project.id)
        try? machine.transition(to: .cancelled)
        await app.reloadProjects()
    }

    // MARK: Environment events

    func scenePhaseChanged(_ newPhase: ScenePhase) {
        switch newPhase {
        case .background:
            if phase == .capturing, capture.stage == .capturing, !capture.isPaused {
                capture.pause()
                pausedForBackground = true
            }
            if phase == .reconstructing || phase == .validating {
                app.conditions.beginBackgroundGrace(named: "IRL Export reconstruction")
                notice = "IRL Export went to the background. Keep the app open while reconstructing: iOS may stop the work in the background."
            }
        case .active:
            app.conditions.endBackgroundGrace()
            if pausedForBackground {
                pausedForBackground = false
                if !showPassReview { capture.resume() }
            }
            app.storage.refresh()
        default:
            break
        }
    }

    private func startStorageWatch() {
        storageWatchTask?.cancel()
        storageWatchTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard let self, !Task.isCancelled else { return }
                self.app.storage.refresh()
                let thresholds = self.app.preferences.storageProfile.thresholds
                if StorageBudget.isCritical(available: self.app.storage.availableBytes, thresholds: thresholds),
                   self.phase == .capturing {
                    if self.capture.stage == .capturing, self.capture.shotCount > 0 {
                        self.notice = "Storage is critically low. The capture was finished early to keep the images already taken."
                        self.finishCapture()
                    } else {
                        self.notice = "Storage is critically low. Free space before capturing."
                    }
                }
            }
        }
    }

    private func stopStorageWatch() {
        storageWatchTask?.cancel()
        storageWatchTask = nil
    }

    private func failBeforeCapture(_ failure: ScanFailure) async {
        await app.store.markIdle(project.id)
        try? await app.store.discardIncompleteProject(project.id)
        try? machine.transition(to: .failed(failure))
        await app.reloadProjects()
    }

    func clearNotice() { notice = nil }
}
