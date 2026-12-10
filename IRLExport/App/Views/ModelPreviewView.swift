import QuickLook
import QuickLookThumbnailing
import RealityKit
import SwiftUI
import UIKit

/// Interactive textured preview using RealityKit's non-AR (virtual camera) RealityView.
/// Drag rotates, pinch zooms, double-tap resets. The model is centred and normalised for
/// viewing only; the file on disk is never modified.
struct ModelPreviewView: View {
    let url: URL

    @State private var root = Entity()
    @State private var loadError: String?
    @State private var isLoaded = false
    @State private var yaw: Float = 0
    @State private var pitch: Float = -0.3
    @State private var dragStartYaw: Float = 0
    @State private var dragStartPitch: Float = -0.3
    @State private var zoom: Float = 1
    @State private var zoomStart: Float = 1

    var body: some View {
        ZStack {
            // Neutral dark backdrop: the model itself is always shown in its true colours.
            LinearGradient(colors: [Color(white: 0.16), Color(white: 0.07)], startPoint: .top, endPoint: .bottom)
            RealityView { content in
                content.camera = .virtual

                let camera = PerspectiveCamera()
                camera.camera.fieldOfViewInDegrees = 40
                camera.position = [0, 0, 1.25]
                content.add(camera)

                let key = DirectionalLight()
                key.light.intensity = 2_500
                key.orientation = simd_quatf(angle: -.pi / 4, axis: [1, 0, 0]) * simd_quatf(angle: .pi / 5, axis: [0, 1, 0])
                content.add(key)

                let fill = DirectionalLight()
                fill.light.intensity = 900
                fill.orientation = simd_quatf(angle: .pi * 0.85, axis: [0, 1, 0])
                content.add(fill)

                root.name = "IRLExportPreviewRoot"
                content.add(root)

                do {
                    let model = try await Entity(contentsOf: url)
                    let bounds = model.visualBounds(relativeTo: nil)
                    let largest = max(bounds.extents.x, bounds.extents.y, bounds.extents.z)
                    let scale: Float = largest > 0 ? 0.7 / largest : 1
                    let holder = Entity()
                    holder.addChild(model)
                    model.position = -bounds.center
                    holder.scale = SIMD3<Float>(repeating: scale)
                    root.addChild(holder)
                    isLoaded = true
                } catch {
                    loadError = error.localizedDescription
                }
            } update: { _ in
                let rotation = simd_quatf(angle: pitch, axis: [1, 0, 0]) * simd_quatf(angle: yaw, axis: [0, 1, 0])
                root.transform = Transform(scale: SIMD3<Float>(repeating: zoom), rotation: rotation, translation: .zero)
            }
            .gesture(rotateGesture)
            .simultaneousGesture(zoomGesture)
            .onTapGesture(count: 2) { reset() }
            .accessibilityLabel("3D model preview. Drag to rotate, pinch to zoom, double-tap to reset.")
            // Reading the view state here also makes SwiftUI re-run `update` when it changes.
            .accessibilityValue("Rotation \(Int(yaw * 180 / .pi)) degrees, zoom \(Int(zoom * 100)) percent, tilt \(Int(pitch * 180 / .pi)) degrees")

            if !isLoaded && loadError == nil {
                ProgressView().tint(IRLTheme.pale)
            }
            if let loadError {
                Text("Preview unavailable: \(loadError)")
                    .font(.footnote)
                    .foregroundStyle(IRLTheme.pale)
                    .padding()
            }
        }
    }

    private var rotateGesture: some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                yaw = dragStartYaw + Float(value.translation.width) * 0.01
                pitch = min(max(dragStartPitch + Float(value.translation.height) * 0.01, -1.4), 1.4)
            }
            .onEnded { _ in
                dragStartYaw = yaw
                dragStartPitch = pitch
            }
    }

    private var zoomGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                zoom = min(max(zoomStart * Float(value.magnification), 0.3), 4)
            }
            .onEnded { _ in
                zoomStart = zoom
            }
    }

    private func reset() {
        yaw = 0
        pitch = -0.3
        dragStartYaw = 0
        dragStartPitch = -0.3
        zoom = 1
        zoomStart = 1
    }
}

/// Small thumbnail rendered by the system's QuickLook thumbnailing service.
/// Real model thumbnails only. `lcdTreatment` applies the stylised monochrome look used in LCD
/// list rows; full-colour views never use it.
struct ModelThumbnailView: View {
    let url: URL?
    var lcdTreatment = false
    /// Light-on-dark printing, for a highlighted LCD row.
    var inverted = false
    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if !lcdTreatment {
                IRLTheme.navy
            }
            if let image {
                if lcdTreatment && inverted {
                    // Dark parts of the thumbnail light up on the highlighted row.
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .grayscale(1)
                        .contrast(1.4)
                        .colorInvert()
                        .colorMultiply(LCD.glass)
                        .blendMode(.screen)
                } else if lcdTreatment {
                    // Printed in LCD ink: white drops out, dark parts darken the glass.
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .grayscale(1)
                        .contrast(1.4)
                        .blendMode(.multiply)
                } else {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                }
            } else {
                Image(systemName: url == nil ? "cube.transparent" : "cube")
                    .foregroundStyle(lcdTreatment ? (inverted ? LCD.glass : LCD.ink) : IRLTheme.pale)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
        .accessibilityHidden(true)
        .task(id: url) {
            guard let url else { image = nil; return }
            image = await ThumbnailCache.shared.thumbnail(for: url, scale: displayScale)
        }
    }
}

@MainActor
final class ThumbnailCache {
    static let shared = ThumbnailCache()
    private var cache: [URL: UIImage] = [:]

    func thumbnail(for url: URL, scale: CGFloat) async -> UIImage? {
        if let cached = cache[url] { return cached }
        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: 104, height: 104),
            scale: scale,
            representationTypes: .thumbnail
        )
        guard let representation = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) else {
            return nil
        }
        let image = representation.uiImage
        cache[url] = image
        return image
    }

    func invalidate(_ url: URL?) {
        guard let url else { return }
        cache[url] = nil
    }
}

/// Wraps UIActivityViewController (the native Share Sheet).
struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    let onComplete: () -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, _ in onComplete() }
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct ShareItem: Identifiable {
    let id = UUID()
    let urls: [URL]
    /// Temporary staging file to delete after sharing, if any.
    let stagingURL: URL?
}
