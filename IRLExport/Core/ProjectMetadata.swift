import Foundation

/// Lifecycle of a scan project on disk.
enum ProjectStatus: String, Codable, Sendable {
    /// The capture workspace is being written by ObjectCaptureSession.
    case capturing
    /// Capture finished and all images are on disk; reconstruction has not succeeded yet.
    case captured
    /// PhotogrammetrySession is (or was, if the app died) processing the images.
    case reconstructing
    /// Reconstruction failed; the capture images are kept so it can be retried.
    case reconstructionFailed
    /// A validated USDZ model exists in the library.
    case completed

    var isRecoverable: Bool {
        switch self {
        case .captured, .reconstructionFailed, .reconstructing: return true
        case .capturing, .completed: return false
        }
    }
}

/// Size of the model's axis-aligned bounding box, in metres (Object Capture outputs real-world scale).
struct ModelDimensions: Codable, Equatable, Sendable {
    var width: Double
    var height: Double
    var depth: Double
}

/// Statistics gathered from the validated model. Every field is optional because
/// it is only filled in when it could be read reliably.
struct ModelStatistics: Codable, Equatable, Sendable {
    var meshCount: Int?
    var vertexCount: Int?
    var triangleCount: Int?
    var textureCount: Int?
    var dimensions: ModelDimensions?
}

/// Persistent description of one scan project. Stored as `project.json` in the project's
/// library directory and always written atomically.
struct ProjectMetadata: Codable, Identifiable, Equatable, Sendable {
    static let currentSchemaVersion = 1

    var schemaVersion: Int
    let id: UUID
    var name: String
    var preset: ScanPreset
    var status: ProjectStatus
    let createdAt: Date
    var updatedAt: Date
    var capturedImageCount: Int
    var completedPasses: Int
    var modelFileName: String?
    var modelByteCount: Int64?
    var statistics: ModelStatistics?
    var retainsSourceImages: Bool
    var hasRetainedImages: Bool
    var lastErrorDescription: String?

    init(
        id: UUID = UUID(),
        name: String,
        preset: ScanPreset,
        retainsSourceImages: Bool,
        now: Date = Date()
    ) {
        self.schemaVersion = Self.currentSchemaVersion
        self.id = id
        self.name = name
        self.preset = preset
        self.status = .capturing
        self.createdAt = now
        self.updatedAt = now
        self.capturedImageCount = 0
        self.completedPasses = 0
        self.modelFileName = nil
        self.modelByteCount = nil
        self.statistics = nil
        self.retainsSourceImages = retainsSourceImages
        self.hasRetainedImages = false
        self.lastErrorDescription = nil
    }

    var isCompleted: Bool { status == .completed && modelFileName != nil }

    static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
