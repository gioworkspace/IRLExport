import Foundation

/// Capture presets. Both presets reconstruct at `PhotogrammetrySession.Request.Detail.reduced`,
/// the only detail level Apple documents as supported on iOS. They differ in how much the
/// operator is guided to capture (number of scan passes) and in landmark sensitivity.
enum ScanPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case gameProp
    case detailedAsset

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .gameProp: return "Game Prop"
        case .detailedAsset: return "Detailed Asset"
        }
    }

    var summary: String {
        switch self {
        case .gameProp:
            return "Two guided passes. Smaller capture footprint and faster processing. Suited to background and mid-ground props."
        case .detailedAsset:
            return "Three guided passes plus an optional flip pass. More surface coverage and higher feature sensitivity. Uses more storage and time."
        }
    }

    /// Number of guided orbit passes the scanner recommends before finishing.
    var recommendedPasses: Int {
        switch self {
        case .gameProp: return 2
        case .detailedAsset: return 3
        }
    }

    /// Whether the scanner offers the "flip object" pass in its guidance.
    var offersFlipPass: Bool {
        switch self {
        case .gameProp: return false
        case .detailedAsset: return true
        }
    }

    /// Whether reconstruction uses the slower, more sensitive landmark detector.
    var usesHighFeatureSensitivity: Bool {
        switch self {
        case .gameProp: return false
        case .detailedAsset: return true
        }
    }

    /// Rough per-image disk cost used only for pre-flight storage estimates.
    /// Object Capture writes HEIC images with embedded depth and gravity data;
    /// this value is deliberately pessimistic.
    static let estimatedBytesPerImage: Int64 = 5 * 1_024 * 1_024

    /// Guidance text for a given (1-based) pass number.
    func instruction(forPass pass: Int) -> String {
        switch pass {
        case 1:
            return "Pass 1 · Hold the iPhone level with the middle of the object and walk one slow, full circle around it."
        case 2:
            return "Pass 2 · Raise the iPhone about 30–45° above the object and circle again, looking down at it."
        case 3:
            return "Pass 3 · Lower the iPhone close to the surface the object rests on and circle once more, looking slightly up."
        default:
            if offersFlipPass {
                return "Extra pass · If the object is rigid and textured, flip it onto its side to capture the underside, then circle again."
            }
            return "Extra pass · Circle the object at a new height to fill any gaps shown in the coverage dial."
        }
    }
}
