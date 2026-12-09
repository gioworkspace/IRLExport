import XCTest

final class OBJMaterialWriterTests: XCTestCase {
    func testClassifiesObjectCaptureTextureNames() {
        XCTAssertEqual(TextureRole.classify(fileName: "0/baked_mesh_tex0.png"), .diffuse)
        XCTAssertEqual(TextureRole.classify(fileName: "0/baked_mesh_norm0.png"), .normal)
        XCTAssertEqual(TextureRole.classify(fileName: "0/baked_mesh_ao0.png"), .ambientOcclusion)
        XCTAssertEqual(TextureRole.classify(fileName: "roughness.png"), .roughness)
        XCTAssertEqual(TextureRole.classify(fileName: "baked_mesh_disp0.exr"), .displacement)
        XCTAssertEqual(TextureRole.classify(fileName: "Albedo.jpg"), .diffuse)
        XCTAssertEqual(TextureRole.classify(fileName: "random.png"), .unknown)
        XCTAssertEqual(TextureRole.classify(fileName: "chaos.png"), .unknown, "Substring 'ao' inside a word must not match")
    }

    func testRewriteInsertsLibraryAndMaterial() {
        let obj = """
        # exported
        v 0 0 0
        v 1 0 0
        v 0 1 0
        vt 0 0
        f 1/1 2/1 3/1
        """
        let rewritten = OBJMaterialWriter.rewriteOBJ(obj, mtlFileName: "Rock.mtl")
        let lines = rewritten.components(separatedBy: "\n")
        XCTAssertEqual(lines.first, "# exported")
        XCTAssertEqual(lines[1], "mtllib Rock.mtl")
        let useIndex = try? XCTUnwrap(lines.firstIndex(of: "usemtl \(OBJMaterialWriter.materialName)"))
        let faceIndex = try? XCTUnwrap(lines.firstIndex { $0.hasPrefix("f ") })
        XCTAssertNotNil(useIndex)
        XCTAssertLessThan(useIndex ?? .max, faceIndex ?? .min)
    }

    func testRewriteReplacesExistingReferences() {
        let obj = "mtllib old.mtl\r\nv 0 0 0\r\nusemtl material_0\r\nf 1 1 1\r\nusemtl material_1\r\nf 1 1 1"
        let rewritten = OBJMaterialWriter.rewriteOBJ(obj, mtlFileName: "new.mtl")
        XCTAssertFalse(rewritten.contains("old.mtl"))
        XCTAssertFalse(rewritten.contains("\r"))
        XCTAssertEqual(rewritten.components(separatedBy: "mtllib ").count - 1, 1)
        XCTAssertEqual(rewritten.components(separatedBy: "usemtl \(OBJMaterialWriter.materialName)").count - 1, 2)
    }

    func testMTLReferencesTexturesByBareFileName() {
        let mtl = OBJMaterialWriter.makeMTL(diffuse: "Rock_diffuse.png", normal: "Rock_normal.png", roughness: nil, ambientOcclusion: "Rock_ao.png")
        XCTAssertTrue(mtl.contains("newmtl \(OBJMaterialWriter.materialName)"))
        XCTAssertTrue(mtl.contains("map_Kd Rock_diffuse.png"))
        XCTAssertTrue(mtl.contains("map_Bump Rock_normal.png"))
        XCTAssertFalse(mtl.contains("map_Pr"))
    }

    func testSummaryCountsGeometry() {
        let summary = OBJMaterialWriter.summarize("v 0 0 0\nv 1 0 0\nv 0 1 0\nvt 0 0\nvn 0 0 1\nf 1/1/1 2/1/1 3/1/1\n")
        XCTAssertEqual(summary, .init(vertexCount: 3, textureCoordinateCount: 1, normalCount: 1, faceCount: 1))
        XCTAssertTrue(summary.hasGeometry)
        XCTAssertTrue(summary.hasUVs)
        XCTAssertFalse(OBJMaterialWriter.summarize("v 0 0 0\n").hasGeometry)
    }
}

final class FileNameSanitizerTests: XCTestCase {
    func testDisplayNameCollapsesWhitespace() throws {
        XCTAssertEqual(try FileNameSanitizer.validatedDisplayName("  Old \n  Boot "), "Old Boot")
    }

    func testDisplayNameRejectsEmptyAndTooLong() {
        XCTAssertThrowsError(try FileNameSanitizer.validatedDisplayName(" \t "))
        XCTAssertThrowsError(try FileNameSanitizer.validatedDisplayName(String(repeating: "a", count: 61)))
        XCTAssertNoThrow(try FileNameSanitizer.validatedDisplayName(String(repeating: "a", count: 60)))
    }

    func testFileBaseNameIsEngineFriendly() {
        XCTAssertEqual(FileNameSanitizer.fileBaseName(for: "Mossy Rock #2"), "Mossy_Rock_2")
        XCTAssertEqual(FileNameSanitizer.fileBaseName(for: "a/b\\c:d"), "a_b_c_d")
        XCTAssertEqual(FileNameSanitizer.fileBaseName(for: "Café crème"), "Caf_cr_me")
        XCTAssertEqual(FileNameSanitizer.fileBaseName(for: "!!!"), FileNameSanitizer.fallbackName)
        XCTAssertEqual(FileNameSanitizer.fileBaseName(for: "keep-dash_and_underscore"), "keep-dash_and_underscore")
    }
}

final class StorageBudgetTests: XCTestCase {
    private let thresholds = StorageProfile.standard.thresholds

    func testCaptureRequiresProfileMinimum() {
        XCTAssertEqual(StorageBudget.checkCapture(available: thresholds.captureMinimum, thresholds: thresholds), .sufficient)
        XCTAssertEqual(
            StorageBudget.checkCapture(available: thresholds.captureMinimum - 1, thresholds: thresholds),
            .insufficient(available: thresholds.captureMinimum - 1, required: thresholds.captureMinimum)
        )
    }

    func testUnknownCapacityIsTreatedAsInsufficient() {
        XCTAssertFalse(StorageBudget.checkCapture(available: nil, thresholds: thresholds).isSufficient)
        XCTAssertFalse(StorageBudget.checkReconstruction(available: nil, thresholds: thresholds).isSufficient)
        XCTAssertFalse(StorageBudget.isCritical(available: nil, thresholds: thresholds))
    }

    func testCriticalThreshold() {
        XCTAssertTrue(StorageBudget.isCritical(available: thresholds.critical - 1, thresholds: thresholds))
        XCTAssertFalse(StorageBudget.isCritical(available: thresholds.critical, thresholds: thresholds))
    }

    func testProfilesAreOrderedAndInternallyConsistent() {
        let profiles = StorageProfile.allCases.map(\.thresholds)
        for t in profiles {
            XCTAssertGreaterThan(t.captureMinimum, t.reconstructionMinimum)
            XCTAssertGreaterThan(t.reconstructionMinimum, t.critical)
        }
        XCTAssertLessThan(StorageProfile.compact.thresholds.captureMinimum, StorageProfile.standard.thresholds.captureMinimum)
        XCTAssertLessThan(StorageProfile.standard.thresholds.captureMinimum, StorageProfile.cautious.thresholds.captureMinimum)
    }

    func testCaptureEstimate() {
        XCTAssertEqual(StorageBudget.estimatedCaptureBytes(maximumImages: 0), 0)
        XCTAssertEqual(StorageBudget.estimatedCaptureBytes(maximumImages: -3), 0)
        XCTAssertEqual(StorageBudget.estimatedCaptureBytes(maximumImages: 10), 10 * ScanPreset.estimatedBytesPerImage)
    }
}

final class PreferencesAndMetadataTests: XCTestCase {
    func testPreferencesDefaultToNotRetainingImages() {
        XCTAssertFalse(AppPreferences().retainSourceImages)
    }

    func testPreferencesRoundTripThroughUserDefaults() throws {
        let suite = "IRLExportTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var preferences = AppPreferences()
        preferences.retainSourceImages = true
        preferences.storageProfile = .cautious
        preferences.defaultPreset = .detailedAsset
        preferences.save(to: defaults)
        XCTAssertEqual(AppPreferences.load(from: defaults), preferences)
    }

    func testPreferencesToleratePartialData() throws {
        let suite = "IRLExportTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(Data(#"{"retainSourceImages":true,"storageProfile":"unknownFutureValue"}"#.utf8), forKey: AppPreferences.defaultsKey)
        let loaded = AppPreferences.load(from: defaults)
        XCTAssertTrue(loaded.retainSourceImages)
        XCTAssertEqual(loaded.storageProfile, .standard)
    }

    func testMetadataCodableRoundTrip() throws {
        var metadata = ProjectMetadata(name: "Crate", preset: .gameProp, retainsSourceImages: false, now: Date(timeIntervalSince1970: 1_700_000_000))
        metadata.status = .completed
        metadata.modelFileName = "model.usdz"
        metadata.statistics = ModelStatistics(meshCount: 1, vertexCount: 1_234, triangleCount: 2_000, textureCount: 3,
                                              dimensions: ModelDimensions(width: 0.3, height: 0.2, depth: 0.25))
        let data = try ProjectMetadata.makeEncoder().encode(metadata)
        let decoded = try ProjectMetadata.makeDecoder().decode(ProjectMetadata.self, from: data)
        XCTAssertEqual(decoded, metadata)
        XCTAssertTrue(decoded.isCompleted)
    }

    func testRecoverableStatuses() {
        XCTAssertTrue(ProjectStatus.captured.isRecoverable)
        XCTAssertTrue(ProjectStatus.reconstructionFailed.isRecoverable)
        XCTAssertFalse(ProjectStatus.completed.isRecoverable)
        XCTAssertFalse(ProjectStatus.capturing.isRecoverable)
    }

    func testPresetsDifferInCoverageNotDetailLevel() {
        XCTAssertLessThan(ScanPreset.gameProp.recommendedPasses, ScanPreset.detailedAsset.recommendedPasses)
        XCTAssertTrue(ScanPreset.detailedAsset.offersFlipPass)
        XCTAssertFalse(ScanPreset.gameProp.offersFlipPass)
    }
}
