import Foundation
import ModelIO
import RealityKit

enum ModelValidationError: LocalizedError {
    case missing
    case empty
    case invalidPackage(String)
    case noGeometry
    case unloadable(String)

    var errorDescription: String? {
        switch self {
        case .missing: return "Reconstruction reported success, but no model file was written."
        case .empty: return "The generated model file is empty."
        case .invalidPackage(let detail): return "The generated model is not a valid USDZ package. \(detail)"
        case .noGeometry: return "The generated model contains no mesh geometry."
        case .unloadable(let detail): return "The generated model could not be loaded. \(detail)"
        }
    }
}

/// Validates a USDZ model and reads its statistics without decoding textures.
enum ModelInspector {
    /// Full validation used before a reconstruction is reported as successful:
    /// existence, non-zero size, USDZ structure, then a real load (ModelIO, falling back to RealityKit).
    @MainActor
    static func validate(_ url: URL) async throws -> ModelStatistics {
        var statistics = try await Task.detached(priority: .userInitiated) {
            try ModelInspector.inspectWithoutTextures(url)
        }.value

        if statistics.meshCount == nil {
            // ModelIO could not import USDZ on this OS build; prove loadability with RealityKit.
            do {
                let entity = try await Entity(contentsOf: url)
                let bounds = entity.visualBounds(relativeTo: nil)
                let extents = bounds.extents
                if extents.x.isFinite, extents.y.isFinite, extents.z.isFinite, max(extents.x, extents.y, extents.z) > 0 {
                    statistics.dimensions = ModelDimensions(width: Double(extents.x), height: Double(extents.y), depth: Double(extents.z))
                } else {
                    throw ModelValidationError.noGeometry
                }
            } catch let error as ModelValidationError {
                throw error
            } catch {
                throw ModelValidationError.unloadable(error.localizedDescription)
            }
        }
        return statistics
    }

    /// Structural check plus ModelIO statistics. Runs off the main actor.
    nonisolated static func inspectWithoutTextures(_ url: URL) throws -> ModelStatistics {
        let manager = FileManager.default
        guard manager.fileExists(atPath: url.path) else { throw ModelValidationError.missing }
        let size = (try? manager.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value ?? 0
        guard size > 0 else { throw ModelValidationError.empty }

        let archive: USDZArchive
        do {
            archive = try USDZArchive(url: url)
            try archive.validateStructure()
        } catch {
            throw ModelValidationError.invalidPackage(error.localizedDescription)
        }

        var statistics = ModelStatistics()
        statistics.textureCount = archive.textureEntries.count

        guard MDLAsset.canImportFileExtension("usdz") else {
            return statistics
        }

        // MDLAsset(url:) loads geometry; textures stay as file references until loadTextures().
        let asset = MDLAsset(url: url)
        let meshes = asset.childObjects(of: MDLMesh.self).compactMap { $0 as? MDLMesh }
        guard !meshes.isEmpty else { throw ModelValidationError.noGeometry }

        var vertexCount = 0
        var triangleCount = 0
        var trianglesReliable = true
        for mesh in meshes {
            vertexCount += mesh.vertexCount
            for submesh in (mesh.submeshes as? [MDLSubmesh]) ?? [] {
                switch submesh.geometryType {
                case .triangles:
                    triangleCount += submesh.indexCount / 3
                case .triangleStrips:
                    triangleCount += max(0, submesh.indexCount - 2)
                default:
                    trianglesReliable = false
                }
            }
        }
        guard vertexCount > 0 else { throw ModelValidationError.noGeometry }

        statistics.meshCount = meshes.count
        statistics.vertexCount = vertexCount
        statistics.triangleCount = trianglesReliable && triangleCount > 0 ? triangleCount : nil

        let box = asset.boundingBox
        let extent = box.maxBounds - box.minBounds
        if extent.x.isFinite, extent.y.isFinite, extent.z.isFinite, extent.x > 0 || extent.y > 0 || extent.z > 0 {
            statistics.dimensions = ModelDimensions(width: Double(extent.x), height: Double(extent.y), depth: Double(extent.z))
        }
        return statistics
    }
}
