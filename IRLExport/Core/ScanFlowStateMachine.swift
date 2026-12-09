import Foundation

/// Why a scan flow stopped. `recovery` tells the UI which retry is genuinely possible.
struct ScanFailure: Equatable, Sendable {
    enum Kind: String, Equatable, Sendable {
        case permissionDenied
        case unsupportedDevice
        case insufficientStorage
        case captureFailed
        case reconstructionFailed
        case invalidOutput
        case interrupted
        case fileSystem
    }

    enum Recovery: Equatable, Sendable {
        /// Nothing can be retried (e.g. unsupported hardware).
        case none
        /// A fresh capture can be started.
        case restartCapture
        /// The capture images are intact; reconstruction can be retried without rescanning.
        case retryReconstruction
        /// The user must change something in Settings (camera permission).
        case openSettings
    }

    var kind: Kind
    var message: String
    var recovery: Recovery
}

/// The phases of one scan → reconstruct → validate flow.
enum ScanPhase: Equatable, Sendable {
    case idle
    case preparing
    case capturing
    case finishingCapture
    case reconstructing
    case validating
    case completed(UUID)
    case cancelling
    case cancelled
    case failed(ScanFailure)

    var name: String {
        switch self {
        case .idle: return "idle"
        case .preparing: return "preparing"
        case .capturing: return "capturing"
        case .finishingCapture: return "finishingCapture"
        case .reconstructing: return "reconstructing"
        case .validating: return "validating"
        case .completed: return "completed"
        case .cancelling: return "cancelling"
        case .cancelled: return "cancelled"
        case .failed: return "failed"
        }
    }

    /// Phases during which the camera or the reconstruction engine is active.
    var isBusy: Bool {
        switch self {
        case .preparing, .capturing, .finishingCapture, .reconstructing, .validating, .cancelling:
            return true
        case .idle, .completed, .cancelled, .failed:
            return false
        }
    }
}

/// Opaque token handed to asynchronous work. A callback whose token is no longer current
/// belongs to a superseded phase and must be ignored.
struct PhaseToken: Equatable, Sendable {
    fileprivate let value: UInt64
}

enum ScanFlowTransitionError: LocalizedError, Equatable {
    case invalid(from: String, to: String)

    var errorDescription: String? {
        switch self {
        case let .invalid(from, to):
            return "Internal state error: cannot move from \(from) to \(to)."
        }
    }
}

/// A strict state machine for the scan flow. It rejects invalid transitions and issues a new
/// token on every accepted transition so stale asynchronous callbacks can be detected.
struct ScanFlowStateMachine: Sendable {
    private(set) var phase: ScanPhase = .idle
    private var generation: UInt64 = 0

    var token: PhaseToken { PhaseToken(value: generation) }

    func isCurrent(_ token: PhaseToken) -> Bool { token.value == generation }

    static func canTransition(from: ScanPhase, to: ScanPhase) -> Bool {
        switch (from, to) {
        case (.idle, .preparing),
             (.idle, .reconstructing),
             // A resumed reconstruction can fail its pre-flight checks immediately.
             (.idle, .failed):
            return true
        case (.preparing, .capturing),
             (.preparing, .failed),
             (.preparing, .cancelled):
            return true
        case (.capturing, .finishingCapture),
             (.capturing, .cancelling),
             (.capturing, .failed):
            return true
        case (.finishingCapture, .reconstructing),
             (.finishingCapture, .cancelling),
             (.finishingCapture, .failed):
            return true
        case (.reconstructing, .validating),
             (.reconstructing, .cancelling),
             (.reconstructing, .failed):
            return true
        case (.validating, .completed),
             (.validating, .failed):
            return true
        case (.cancelling, .cancelled),
             (.cancelling, .failed),
             // Cancel arrived after the model was already written: keep and validate it.
             (.cancelling, .validating):
            return true
        case (.failed, .preparing),
             (.failed, .reconstructing),
             (.failed, .idle),
             // A retry that fails its pre-flight checks replaces the previous failure.
             (.failed, .failed):
            return true
        case (.cancelled, .idle),
             (.completed, .idle):
            return true
        default:
            return false
        }
    }

    @discardableResult
    mutating func transition(to next: ScanPhase) throws -> PhaseToken {
        guard Self.canTransition(from: phase, to: next) else {
            throw ScanFlowTransitionError.invalid(from: phase.name, to: next.name)
        }
        phase = next
        generation &+= 1
        return token
    }

    /// Unconditionally returns to idle and invalidates all outstanding tokens.
    mutating func reset() {
        phase = .idle
        generation &+= 1
    }
}
