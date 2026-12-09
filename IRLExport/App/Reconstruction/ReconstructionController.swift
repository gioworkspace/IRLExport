import Foundation
import Observation
import RealityKit

/// Outcome of one reconstruction run.
enum ReconstructionOutcome: Equatable {
    case succeeded(URL)
    case failed(String)
    case cancelled
}

/// Wraps one `PhotogrammetrySession`. Progress values come only from the session's output stream.
@MainActor
@Observable
final class ReconstructionController {
    private(set) var isRunning = false
    private(set) var fractionComplete: Double = 0
    private(set) var stageDescription: String?
    private(set) var estimatedRemainingTime: TimeInterval?
    private(set) var startedAt: Date?
    private(set) var inputComplete = false
    private(set) var invalidSampleCount = 0
    private(set) var skippedSampleCount = 0
    private(set) var downsampled = false
    private(set) var stitchingIncomplete = false

    @ObservationIgnored private var session: PhotogrammetrySession?
    @ObservationIgnored private var cancelRequested = false

    /// Runs reconstruction to completion. Only one run may be active; a second call returns `.failed`.
    func run(imagesDirectory: URL, checkpointDirectory: URL?, outputURL: URL, preset: ScanPreset) async -> ReconstructionOutcome {
        guard !isRunning else { return .failed("A reconstruction is already running.") }
        guard PhotogrammetrySession.isSupported else {
            return .failed("This iPhone does not support on-device photogrammetry.")
        }

        resetProgress()
        isRunning = true
        startedAt = Date()
        defer {
            isRunning = false
            session = nil
        }

        var configuration = PhotogrammetrySession.Configuration()
        configuration.sampleOrdering = .sequential
        configuration.featureSensitivity = preset.usesHighFeatureSensitivity ? .high : .normal
        configuration.isObjectMaskingEnabled = true
        if let checkpointDirectory {
            configuration.checkpointDirectory = checkpointDirectory
        }

        let session: PhotogrammetrySession
        do {
            session = try PhotogrammetrySession(input: imagesDirectory, configuration: configuration)
        } catch {
            return .failed("Could not open the capture images: \(error.localizedDescription)")
        }
        self.session = session
        if cancelRequested {
            return .cancelled
        }

        do {
            // `.reduced` is the only detail level Apple documents as supported on iOS.
            try session.process(requests: [.modelFile(url: outputURL, detail: .reduced)])
        } catch {
            return .failed("Reconstruction could not start: \(error.localizedDescription)")
        }

        var outcome: ReconstructionOutcome?
        do {
            for try await output in session.outputs {
                switch output {
                case .inputComplete:
                    inputComplete = true
                case .requestProgress(_, let fraction):
                    fractionComplete = min(max(fraction, 0), 1)
                case .requestProgressInfo(_, let info):
                    estimatedRemainingTime = info.estimatedRemainingTime
                    if let stage = info.processingStage {
                        stageDescription = Self.describe(stage)
                    }
                case .requestComplete(_, let result):
                    if case .modelFile(let url) = result {
                        outcome = .succeeded(url)
                    }
                case .requestError(_, let error):
                    outcome = .failed(Self.describe(error))
                case .processingComplete:
                    if outcome == nil {
                        outcome = .failed("Processing finished without producing a model.")
                    }
                case .processingCancelled:
                    outcome = .cancelled
                case .invalidSample:
                    invalidSampleCount += 1
                case .skippedSample:
                    skippedSampleCount += 1
                case .automaticDownsampling:
                    downsampled = true
                case .stitchingIncomplete:
                    stitchingIncomplete = true
                @unknown default:
                    break
                }
                if case .processingComplete = output { break }
                if case .processingCancelled = output { break }
            }
        } catch {
            if outcome == nil {
                outcome = cancelRequested ? .cancelled : .failed(Self.describe(error))
            }
        }

        // A model that finished is kept even if cancel arrived at the last moment.
        if let outcome { return outcome }
        return cancelRequested ? .cancelled : .failed("Reconstruction stopped unexpectedly.")
    }

    func cancel() {
        cancelRequested = true
        session?.cancel()
    }

    private func resetProgress() {
        fractionComplete = 0
        stageDescription = nil
        estimatedRemainingTime = nil
        inputComplete = false
        invalidSampleCount = 0
        skippedSampleCount = 0
        downsampled = false
        stitchingIncomplete = false
        cancelRequested = false
    }

    static func describe(_ stage: PhotogrammetrySession.Output.ProcessingStage) -> String {
        switch stage {
        case .preProcessing: return "Pre-processing images"
        case .imageAlignment: return "Aligning images"
        case .pointCloudGeneration: return "Building point cloud"
        case .meshGeneration: return "Generating mesh"
        case .textureMapping: return "Baking textures"
        case .optimization: return "Optimising model"
        @unknown default: return "Processing"
        }
    }

    static func describe(_ error: Error) -> String {
        if let error = error as? PhotogrammetrySession.Error {
            switch error {
            case .insufficientStorage(let required):
                return "Not enough free storage to reconstruct. About \(ByteCountFormatter.string(fromByteCount: required, countStyle: .file)) more is needed."
            case .invalidImages:
                return "The capture images could not be used. Try scanning again with better lighting and coverage."
            case .invalidOutput:
                return "The model could not be written to storage."
            @unknown default:
                return error.localizedDescription
            }
        }
        return error.localizedDescription
    }
}
