import Foundation
import ModelIO

/// Result of the experimental OBJ export, labelled honestly from what was actually written.
struct OBJExportResult: Sendable {
    let folder: URL
    let files: [URL]
    let summary: OBJMaterialWriter.OBJSummary
    let diffuseTextureName: String?

    var isTextured: Bool { summary.hasUVs && diffuseTextureName != nil }

    var label: String {
        if isTextured { return "OBJ + MTL + textures" }
        if summary.hasUVs { return "OBJ with UVs, no texture found (geometry-only material)" }
        return "Geometry-only OBJ (no UVs)"
    }
}

enum ExportError: LocalizedError {
    case objUnsupported
    case objEmpty
    case sourceMissing
    case writeFailed(String)

    var errorDescription: String? {
        switch self {
        case .objUnsupported: return "ModelIO on this iOS version cannot write OBJ files."
        case .objEmpty: return "The OBJ export produced no geometry. Use the USDZ file instead."
        case .sourceMissing: return "The model file is missing."
        case .writeFailed(let detail): return "Export failed: \(detail)"
        }
    }
}

/// File-level export operations. USDZ is the primary format and is exported byte-for-byte,
/// so geometry, UVs, textures, materials and real-world scale are preserved exactly.
enum ExportService {
    /// `Documents/Exports` is exposed in the Files app ("On My iPhone › IRL Export") and in the
    /// Apple Devices / iTunes file-sharing pane on Windows (UIFileSharingEnabled).
    static var exportsDirectory: URL {
        URL.documentsDirectory.appendingPathComponent("Exports", isDirectory: true)
    }

    static var shareStagingRoot: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("Share", isDirectory: true)
    }

    /// Places the model under a friendly file name in a temporary folder for the share sheet.
    /// On APFS `copyItem` creates a copy-on-write clone, so no extra storage is consumed.
    static func stageForSharing(modelURL: URL, displayName: String) throws -> URL {
        let manager = FileManager.default
        guard manager.fileExists(atPath: modelURL.path) else { throw ExportError.sourceMissing }
        let folder = shareStagingRoot.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let destination = folder.appendingPathComponent(FileNameSanitizer.fileBaseName(for: displayName) + ".usdz")
        try manager.copyItem(at: modelURL, to: destination)
        return destination
    }

    static func cleanupStaging(_ url: URL?) {
        guard let url else { return }
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }

    static func cleanupAllStaging() {
        try? FileManager.default.removeItem(at: shareStagingRoot)
    }

    /// Copies (APFS clone) the USDZ into the user-visible Exports folder.
    static func saveUSDZToExports(modelURL: URL, displayName: String) throws -> URL {
        let manager = FileManager.default
        guard manager.fileExists(atPath: modelURL.path) else { throw ExportError.sourceMissing }
        try manager.createDirectory(at: exportsDirectory, withIntermediateDirectories: true)
        let destination = uniqueURL(in: exportsDirectory, base: FileNameSanitizer.fileBaseName(for: displayName), ext: "usdz")
        try manager.copyItem(at: modelURL, to: destination)
        return destination
    }

    /// Experimental OBJ export:
    /// 1. ModelIO converts the USDZ mesh (positions, normals, UVs) to OBJ.
    /// 2. The baked textures are extracted byte-for-byte from the USDZ package.
    /// 3. A IRL Export MTL is written and the OBJ is pointed at it.
    /// The result is inspected and labelled; a missing UV set or texture is reported, not hidden.
    nonisolated static func exportOBJ(modelURL: URL, displayName: String) throws -> OBJExportResult {
        let manager = FileManager.default
        guard manager.fileExists(atPath: modelURL.path) else { throw ExportError.sourceMissing }
        guard MDLAsset.canImportFileExtension("usdz"), MDLAsset.canExportFileExtension("obj") else {
            throw ExportError.objUnsupported
        }

        let base = FileNameSanitizer.fileBaseName(for: displayName)
        try manager.createDirectory(at: exportsDirectory, withIntermediateDirectories: true)
        let folder = uniqueURL(in: exportsDirectory, base: base + "_OBJ", ext: nil)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)

        do {
            let objURL = folder.appendingPathComponent(base + ".obj")
            let asset = MDLAsset(url: modelURL)
            try asset.export(to: objURL)

            // Remove any MTL ModelIO may have produced; IRL Export writes its own.
            if let produced = try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
                for file in produced where file.pathExtension.lowercased() == "mtl" {
                    try? manager.removeItem(at: file)
                }
            }

            // Extract textures without decoding them.
            let archive = try USDZArchive(url: modelURL)
            var byRole: [TextureRole: String] = [:]
            var written: [URL] = []
            var usedNames: Set<String> = []
            for entry in archive.textureEntries {
                let role = TextureRole.classify(fileName: entry.name)
                let suffix: String
                switch role {
                case .diffuse: suffix = "diffuse"
                case .normal: suffix = "normal"
                case .ambientOcclusion: suffix = "ao"
                case .roughness: suffix = "roughness"
                case .displacement: suffix = "displacement"
                case .unknown: suffix = "map"
                }
                var name = "\(base)_\(suffix).\(entry.pathExtension)"
                var counter = 2
                while usedNames.contains(name) {
                    name = "\(base)_\(suffix)\(counter).\(entry.pathExtension)"
                    counter += 1
                }
                usedNames.insert(name)
                let destination = folder.appendingPathComponent(name)
                try archive.extract(entry, to: destination)
                written.append(destination)
                if byRole[role] == nil { byRole[role] = name }
            }

            // If no texture is clearly named as colour but exactly one texture exists, it is the colour map.
            if byRole[.diffuse] == nil, archive.textureEntries.count == 1, let only = usedNames.first {
                byRole[.diffuse] = only
            }

            let mtlName = base + ".mtl"
            let mtl = OBJMaterialWriter.makeMTL(
                diffuse: byRole[.diffuse],
                normal: byRole[.normal],
                roughness: byRole[.roughness],
                ambientOcclusion: byRole[.ambientOcclusion]
            )
            let mtlURL = folder.appendingPathComponent(mtlName)
            try Data(mtl.utf8).write(to: mtlURL, options: .atomic)

            let originalOBJ = try String(contentsOf: objURL, encoding: .utf8)
            let summary = OBJMaterialWriter.summarize(originalOBJ)
            guard summary.hasGeometry else { throw ExportError.objEmpty }
            let rewritten = OBJMaterialWriter.rewriteOBJ(originalOBJ, mtlFileName: mtlName)
            try Data(rewritten.utf8).write(to: objURL, options: .atomic)

            return OBJExportResult(
                folder: folder,
                files: [objURL, mtlURL] + written,
                summary: summary,
                diffuseTextureName: byRole[.diffuse]
            )
        } catch {
            try? manager.removeItem(at: folder)
            if let exportError = error as? ExportError { throw exportError }
            throw ExportError.writeFailed(error.localizedDescription)
        }
    }

    static func exportsFolderSize() -> Int64 {
        guard let enumerator = FileManager.default.enumerator(at: exportsDirectory, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in enumerator {
            total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return total
    }

    static func clearExportsFolder() throws {
        let manager = FileManager.default
        guard manager.fileExists(atPath: exportsDirectory.path) else { return }
        for item in try manager.contentsOfDirectory(at: exportsDirectory, includingPropertiesForKeys: nil) {
            try manager.removeItem(at: item)
        }
    }

    private static func uniqueURL(in directory: URL, base: String, ext: String?) -> URL {
        func make(_ name: String) -> URL {
            if let ext { return directory.appendingPathComponent(name).appendingPathExtension(ext) }
            return directory.appendingPathComponent(name, isDirectory: true)
        }
        var candidate = make(base)
        var index = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = make("\(base)-\(index)")
            index += 1
        }
        return candidate
    }
}
