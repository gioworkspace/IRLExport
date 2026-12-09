import ARKit
import AVFoundation
import Foundation
import RealityKit
// ObjectCaptureSession ships in RealityKit's SwiftUI cross-import overlay, so SwiftUI must be imported too.
import SwiftUI

/// Read-only hardware and permission checks. Nothing here starts a camera or AR session.
@MainActor
enum DeviceCapabilities {
    static var objectCaptureSupported: Bool { ObjectCaptureSession.isSupported }

    static var photogrammetrySupported: Bool { PhotogrammetrySession.isSupported }

    /// LiDAR presence, inferred from ARKit's scene-reconstruction support (LiDAR-only feature).
    static var hasLiDAR: Bool { ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) }

    static var maximumReconstructionImages: Int {
        PhotogrammetrySession.limits.maximumNumberOfInputImages
    }

    static var cameraAuthorization: AVAuthorizationStatus {
        AVCaptureDevice.authorizationStatus(for: .video)
    }

    static var cameraAuthorizationDescription: String {
        switch cameraAuthorization {
        case .authorized: return "Allowed"
        case .denied: return "Denied"
        case .restricted: return "Restricted"
        case .notDetermined: return "Not asked yet"
        @unknown default: return "Unknown"
        }
    }

    /// Requests camera access if it has not been decided yet. Returns whether access is granted.
    static func ensureCameraAccess() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            return true
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: .video)
        default:
            return false
        }
    }

    static var hardwareModelIdentifier: String {
        var systemInfo = utsname()
        uname(&systemInfo)
        return withUnsafeBytes(of: &systemInfo.machine) { buffer in
            let bytes = buffer.prefix { $0 != 0 }
            return String(decoding: bytes, as: UTF8.self)
        }
    }

    static var systemVersion: String {
        "iOS " + ProcessInfo.processInfo.operatingSystemVersionString
    }

    static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }
}
