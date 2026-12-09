import Foundation

/// User preferences. Persisted as JSON in UserDefaults (local only; never synced).
struct AppPreferences: Codable, Equatable, Sendable {
    var retainSourceImages: Bool = false
    var storageProfile: StorageProfile = .standard
    var keepScreenAwake: Bool = true
    var playCaptureHaptics: Bool = true
    var defaultPreset: ScanPreset = .gameProp

    static let defaultsKey = "IRLExport.preferences.v1"

    static func load(from defaults: UserDefaults) -> AppPreferences {
        guard let data = defaults.data(forKey: defaultsKey),
              let decoded = try? JSONDecoder().decode(AppPreferences.self, from: data) else {
            return AppPreferences()
        }
        return decoded
    }

    func save(to defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.defaultsKey)
        }
    }

    // Tolerant decoding so that adding fields later never wipes saved preferences.
    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = AppPreferences()
        retainSourceImages = try container.decodeIfPresent(Bool.self, forKey: .retainSourceImages) ?? fallback.retainSourceImages
        storageProfile = (try? container.decodeIfPresent(StorageProfile.self, forKey: .storageProfile)) ?? fallback.storageProfile
        keepScreenAwake = try container.decodeIfPresent(Bool.self, forKey: .keepScreenAwake) ?? fallback.keepScreenAwake
        playCaptureHaptics = try container.decodeIfPresent(Bool.self, forKey: .playCaptureHaptics) ?? fallback.playCaptureHaptics
        defaultPreset = (try? container.decodeIfPresent(ScanPreset.self, forKey: .defaultPreset)) ?? fallback.defaultPreset
    }
}
