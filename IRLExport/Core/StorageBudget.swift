import Foundation

/// User-selectable low-storage profiles. All are conservative because Object Capture
/// writes large HEIC images and reconstruction needs scratch space.
enum StorageProfile: String, Codable, CaseIterable, Identifiable, Sendable {
    case compact
    case standard
    case cautious

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .compact: return "Compact"
        case .standard: return "Standard"
        case .cautious: return "Cautious"
        }
    }

    var thresholds: StorageThresholds {
        switch self {
        case .compact:
            return StorageThresholds(captureMinimum: StorageBudget.appleCaptureMinimum, reconstructionMinimum: 1_000 * Int64.mb, critical: 300 * Int64.mb)
        case .standard:
            return StorageThresholds(captureMinimum: 4_500 * Int64.mb, reconstructionMinimum: 1_500 * Int64.mb, critical: 400 * Int64.mb)
        case .cautious:
            return StorageThresholds(captureMinimum: 6_000 * Int64.mb, reconstructionMinimum: 2_000 * Int64.mb, critical: 600 * Int64.mb)
        }
    }
}

struct StorageThresholds: Equatable, Sendable {
    /// Free space required before a new capture may start.
    var captureMinimum: Int64
    /// Free space required before reconstruction may start.
    var reconstructionMinimum: Int64
    /// While capturing, if free space drops below this the capture is finished early
    /// so that the images already taken are saved safely.
    var critical: Int64
}

enum StorageVerdict: Equatable, Sendable {
    case sufficient
    case insufficient(available: Int64, required: Int64)

    var isSufficient: Bool {
        if case .sufficient = self { return true }
        return false
    }
}

enum StorageBudget {
    /// Apple's ObjectCaptureSession refuses to start below about 4 GB free
    /// (`insufficientStorage(requiredBytes: 4000000000)`), so no profile may go lower.
    static let appleCaptureMinimum: Int64 = 4_000_000_000

    /// Below this, a scan may still start but the app warns that space is low.
    static let recommendedForCapture: Int64 = 6_000 * Int64.mb

    static func isTight(available: Int64?) -> Bool {
        guard let available else { return false }
        return available < recommendedForCapture
    }

    static func checkCapture(available: Int64?, thresholds: StorageThresholds) -> StorageVerdict {
        check(available: available, required: thresholds.captureMinimum)
    }

    static func checkReconstruction(available: Int64?, thresholds: StorageThresholds) -> StorageVerdict {
        check(available: available, required: thresholds.reconstructionMinimum)
    }

    static func isCritical(available: Int64?, thresholds: StorageThresholds) -> Bool {
        guard let available else { return false }
        return available < thresholds.critical
    }

    /// Estimated bytes a capture could consume if it reaches `maximumImages`.
    static func estimatedCaptureBytes(maximumImages: Int) -> Int64 {
        Int64(max(maximumImages, 0)) * ScanPreset.estimatedBytesPerImage
    }

    /// An unknown available-capacity value is treated as insufficient: it is safer to
    /// refuse a capture than to fill the device.
    private static func check(available: Int64?, required: Int64) -> StorageVerdict {
        guard let available else { return .insufficient(available: 0, required: required) }
        return available >= required ? .sufficient : .insufficient(available: available, required: required)
    }
}

extension Int64 {
    static let mb: Int64 = 1_000_000
}
