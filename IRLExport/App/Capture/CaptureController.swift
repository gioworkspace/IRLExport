import Foundation
import Observation
import RealityKit
// ObjectCaptureSession ships in RealityKit's SwiftUI cross-import overlay, so SwiftUI must be imported too.
import SwiftUI

/// Mirror of `ObjectCaptureSession.CaptureState` that is Equatable and UI-friendly.
enum CaptureStage: Equatable {
    case notStarted
    case initializing
    case ready
    case detecting
    case capturing
    case finishing
    case completed
    case failed(String)

    var title: String {
        switch self {
        case .notStarted: return "Starting"
        case .initializing: return "Initialising camera"
        case .ready: return "Ready"
        case .detecting: return "Framing object"
        case .capturing: return "Capturing"
        case .finishing: return "Saving images"
        case .completed: return "Capture complete"
        case .failed: return "Capture failed"
        }
    }
}

enum TrackingQuality: Equatable {
    case normal
    case notAvailable
    case limited(String)

    var guidance: String? {
        switch self {
        case .normal: return nil
        case .notAvailable: return "Camera tracking is starting. Hold the iPhone steady and point it at the object."
        case .limited(let reason): return reason
        }
    }
}

/// Owns the single `ObjectCaptureSession`. It never creates an ARKit or AVFoundation session of
/// its own: ObjectCaptureSession manages the camera, LiDAR depth and tracking internally.
@MainActor
@Observable
final class CaptureController {
    private(set) var session: ObjectCaptureSession?
    private(set) var stage: CaptureStage = .notStarted
    private(set) var shotCount = 0
    private(set) var feedback: [CaptureFeedbackItem] = []
    private(set) var tracking: TrackingQuality = .notAvailable
    private(set) var userCompletedScanPass = false
    private(set) var isPaused = false
    private(set) var canRequestImageCapture = false
    private(set) var maximumImages = 0
    private(set) var lastControlMessage: String?

    /// Called on every capture-state change. The error is set only for `.failed`.
    @ObservationIgnored var onStageChange: ((CaptureStage, Error?) -> Void)?
    @ObservationIgnored var onScanPassCompleted: (() -> Void)?
    @ObservationIgnored private var observationTask: Task<Void, Never>?

    var isActive: Bool { session != nil }

    /// Starts the capture. `ObjectCaptureSession.isSupported` must be checked by the caller.
    func start(workspace: CaptureWorkspace, playHaptics: Bool) {
        guard session == nil else { return } // never two sessions
        let session = ObjectCaptureSession()
        session.shouldPlayHaptics = playHaptics

        var configuration = ObjectCaptureSession.Configuration()
        // Checkpoint data speeds up on-device reconstruction later.
        configuration.checkpointDirectory = workspace.checkpointDirectory
        // Shots beyond the on-device limit would be unused on iPhone and only waste storage.
        configuration.isOverCaptureEnabled = false

        self.session = session
        stage = .initializing
        observe(session)
        session.start(imagesDirectory: workspace.imagesDirectory, configuration: configuration)
        maximumImages = session.maximumNumberOfInputImages
    }

    // MARK: Controls (each guarded by the current native state)

    func startDetecting() {
        guard let session, stage == .ready else { return }
        if !session.startDetecting() {
            lastControlMessage = "The scanner could not start detecting. Point the camera at the object and try again."
        } else {
            lastControlMessage = nil
        }
    }

    func resetDetection() {
        guard let session, stage == .detecting else { return }
        session.resetDetection()
    }

    func startCapturing() {
        guard let session, stage == .detecting else { return }
        session.startCapturing()
    }

    func beginNewScanPass() {
        guard let session, stage == .capturing else { return }
        session.beginNewScanPass()
        if session.isPaused { session.resume() }
    }

    func beginNewScanPassAfterFlip() {
        guard let session, stage == .capturing else { return }
        session.beginNewScanPassAfterFlip()
        if session.isPaused { session.resume() }
    }

    func requestManualShot() {
        guard let session, stage == .capturing, session.canRequestImageCapture else { return }
        session.requestImageCapture()
    }

    func pause() {
        guard let session, stage == .capturing, !session.isPaused else { return }
        session.pause()
    }

    func resume() {
        guard let session, stage == .capturing, session.isPaused else { return }
        session.resume()
    }

    /// Asks the session to save outstanding data. Completion arrives as `.completed`.
    func finish() {
        guard let session else { return }
        switch stage {
        case .ready, .detecting, .capturing:
            session.finish()
        default:
            break
        }
    }

    /// Asks the session to cancel. It then reports `.failed(ObjectCaptureSession.Error.cancelled)`.
    func cancel() {
        guard let session else { return }
        switch stage {
        case .completed, .failed:
            break
        default:
            session.cancel()
        }
    }

    /// Releases the session. Must be called after `.completed` or `.failed` and before
    /// reconstruction begins, so the camera pipeline is torn down first.
    func tearDown() {
        observationTask?.cancel()
        observationTask = nil
        onStageChange = nil
        onScanPassCompleted = nil
        session = nil
    }

    // MARK: Observation via the session's AsyncSequence update streams

    private func observe(_ session: ObjectCaptureSession) {
        observationTask?.cancel()
        observationTask = Task { [weak self] in
            await withTaskGroup(of: Void.self) { group in
                group.addTask { @MainActor [weak self] in
                    for await state in session.stateUpdates {
                        self?.apply(state: state)
                    }
                }
                group.addTask { @MainActor [weak self] in
                    for await feedback in session.feedbackUpdates {
                        self?.apply(feedback: feedback)
                    }
                }
                group.addTask { @MainActor [weak self] in
                    for await count in session.numberOfShotsTakenUpdates {
                        self?.shotCount = count
                    }
                }
                group.addTask { @MainActor [weak self] in
                    for await completed in session.userCompletedScanPassUpdates {
                        self?.apply(scanPassCompleted: completed)
                    }
                }
                group.addTask { @MainActor [weak self] in
                    for await tracking in session.cameraTrackingUpdates {
                        self?.apply(tracking: tracking)
                    }
                }
                group.addTask { @MainActor [weak self] in
                    for await paused in session.isPausedUpdates {
                        self?.isPaused = paused
                    }
                }
                group.addTask { @MainActor [weak self] in
                    for await canCapture in session.canRequestImageCaptureUpdates {
                        self?.canRequestImageCapture = canCapture
                    }
                }
            }
        }
    }

    private func apply(state: ObjectCaptureSession.CaptureState) {
        var failure: Error?
        switch state {
        case .initializing: stage = .initializing
        case .ready: stage = .ready
        case .detecting: stage = .detecting
        case .capturing: stage = .capturing
        case .finishing: stage = .finishing
        case .completed: stage = .completed
        case .failed(let error):
            failure = error
            stage = .failed(Self.describe(error))
        @unknown default:
            return
        }
        onStageChange?(stage, failure)
    }

    private func apply(scanPassCompleted: Bool) {
        let wasCompleted = userCompletedScanPass
        userCompletedScanPass = scanPassCompleted
        if scanPassCompleted && !wasCompleted {
            onScanPassCompleted?()
        }
    }

    private func apply(feedback: Set<ObjectCaptureSession.Feedback>) {
        self.feedback = feedback
            .compactMap(CaptureFeedbackItem.init(feedback:))
            .sorted { $0.severity.rawValue > $1.severity.rawValue }
    }

    private func apply(tracking: ObjectCaptureSession.Tracking) {
        switch tracking {
        case .normal:
            self.tracking = .normal
        case .notAvailable:
            self.tracking = .notAvailable
        case .limited(let reason):
            let text: String
            switch reason {
            case .excessiveMotion: text = "Tracking limited: you are moving too fast. Slow down."
            case .initializing: text = "Tracking is initialising. Move the iPhone slowly."
            case .insufficientFeatures: text = "Tracking limited: the scene lacks detail. Add texture around the object (a patterned cloth or newspaper under it helps)."
            case .relocalizing: text = "Recovering tracking after an interruption. Point the camera back at where you were."
            @unknown default: text = "Tracking is limited. Move slowly and keep the object in view."
            }
            self.tracking = .limited(text)
        @unknown default:
            self.tracking = .limited("Tracking is limited. Move slowly and keep the object in view.")
        }
    }

    static func isCancellation(_ error: Error?) -> Bool {
        guard let captureError = error as? ObjectCaptureSession.Error else { return false }
        if case .cancelled = captureError { return true }
        return false
    }

    static func describe(_ error: Error) -> String {
        guard let captureError = error as? ObjectCaptureSession.Error else {
            return error.localizedDescription
        }
        switch captureError {
        case .cancelled:
            return "The capture was cancelled."
        case .directoryNotEmpty:
            return "The capture folder already contained files, so a new capture could not start there."
        case .insufficientStorage(let required):
            return "Not enough free storage to capture. About \(ByteCountFormatter.string(fromByteCount: required, countStyle: .file)) more is needed."
        case .sensorFailed:
            return "A camera or depth sensor failed. Close other camera apps, then try again."
        case .trackingFailed:
            return "Tracking was lost and could not recover. Use brighter, even lighting and a textured surface under the object."
        @unknown default:
            return captureError.localizedDescription
        }
    }
}

/// One piece of native scanning feedback translated into an instruction.
struct CaptureFeedbackItem: Identifiable, Equatable {
    enum Severity: Int { case info = 0, warning = 1, blocking = 2 }

    let id: String
    let message: String
    let systemImage: String
    let severity: Severity

    init?(feedback: ObjectCaptureSession.Feedback) {
        switch feedback {
        case .environmentLowLight:
            self.init(id: "lowLight", message: "Lighting is low. Add soft, even light for cleaner textures.", systemImage: "sun.min", severity: .warning)
        case .environmentTooDark:
            self.init(id: "tooDark", message: "Too dark to capture. Turn on more lights.", systemImage: "moon.fill", severity: .blocking)
        case .movingTooFast:
            self.init(id: "tooFast", message: "Moving too fast. Slow down.", systemImage: "hare", severity: .warning)
        case .objectNotDetected:
            self.init(id: "notDetected", message: "Object not detected automatically. Drag the box edges to fit it.", systemImage: "viewfinder", severity: .warning)
        case .objectNotFlippable:
            self.init(id: "notFlippable", message: "This object is unlikely to align if flipped. Keep it upright and add another height pass instead.", systemImage: "arrow.uturn.down", severity: .info)
        case .objectTooClose:
            self.init(id: "tooClose", message: "Too close. Step back.", systemImage: "arrow.down.backward.and.arrow.up.forward", severity: .warning)
        case .objectTooFar:
            self.init(id: "tooFar", message: "Too far. Move closer.", systemImage: "arrow.up.forward.and.arrow.down.backward", severity: .warning)
        case .outOfFieldOfView:
            self.init(id: "outOfView", message: "Object out of view. Aim at the box.", systemImage: "scope", severity: .blocking)
        case .overCapturing:
            self.init(id: "overCapturing", message: "Image limit reached. Extra shots are not used on iPhone. Finish the scan.", systemImage: "photo.stack", severity: .info)
        @unknown default:
            return nil
        }
    }

    private init(id: String, message: String, systemImage: String, severity: Severity) {
        self.id = id
        self.message = message
        self.systemImage = systemImage
        self.severity = severity
    }
}
