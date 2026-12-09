# Known limitations

## Platform limits (Apple)

1. **Detail level is fixed at `.reduced` on iOS.** Apple's documentation for `PhotogrammetrySession.Request.Detail` states that on iOS only `.reduced` is supported. `.medium`, `.full`, `.raw` and `.custom` are macOS features and are not referenced by IRL Export. The two presets therefore differ in capture coverage (passes, flip pass) and landmark sensitivity, not in output resolution. Polygon count depends on the object; Apple's documentation describes reduced models as mobile-quality with 2048 × 2048 texture maps.
2. **Maximum images per reconstruction** is set by the device (`PhotogrammetrySession.limits.maximumNumberOfInputImages`, shown in Settings). Over-capture is disabled because extra images would not be used on iPhone.
3. **No guaranteed background reconstruction.** iOS may suspend the app in the background. IRL Export asks for a short background grace period, warns you, and keeps the capture so reconstruction can be retried, but it cannot promise completion while backgrounded.
4. **Object Capture requires LiDAR** (iPhone 12 Pro and later Pro models, recent iPad Pro). IRL Export checks `ObjectCaptureSession.isSupported` and `PhotogrammetrySession.isSupported`.
5. **Unsuitable materials:** transparent, reflective, very dark or featureless objects, and thin structures reconstruct poorly. This is inherent to photogrammetry.
6. **Interrupted captures cannot be resumed in place.** `ObjectCaptureSession` refuses to start in a non-empty folder. IRL Export instead offers to reconstruct the images already saved (if at least 10), or start a new scan.

## Free signing limits

7. **7-day expiry** with a free Apple ID; reinstall with Sideloadly (or its auto-refresh) to renew. Data is kept when you reinstall over the existing app with the same Apple ID and bundle ID; deleting the app deletes its data.
8. **3 active sideloaded apps and 10 App IDs per 7 days** for a free Apple ID.
9. No entitlement requiring a paid account is used, so nothing is lost to free signing. Consequently IRL Export does not use the `increased-memory-limit` entitlement; RealityKit downsamples automatically under memory pressure and the app reports it.

## Implementation choices

10. **OBJ export is experimental.** ModelIO writes positions, normals and UVs. IRL Export extracts the baked textures byte-for-byte from the USDZ and writes its own MTL (diffuse → `map_Kd`, normal → `map_Bump`). Texture roles are detected from Object Capture's file names (`…tex…`, `…norm…`, `…ao…`). The app labels each export as *textured*, *UVs without texture* or *geometry-only* based on what was actually written. Whether ModelIO keeps the USD scene's transforms in the OBJ has not been verified on device; check scale/orientation in Blender. USDZ remains the reference format.
11. **Statistics:** vertex/triangle counts come from ModelIO; if ModelIO cannot import USDZ on a given iOS build, counts show "—" and dimensions come from RealityKit's visual bounds instead. Dimensions are the axis-aligned bounding box in metres, so they are approximate.
12. **Interactive preview** uses a non-AR `RealityView` with a fixed perspective camera and simple directional lighting; textures are accurate, lighting is not a final-render match. **View 3D** (Quick Look) is available for Apple's own viewer and AR placement.
13. **Storage estimate** before scanning uses a pessimistic 5 MB per image. Actual image size varies.
14. **Library is excluded from backups** (privacy, local-only). Losing or resetting the phone loses models you have not exported.
15. **UI design compatibility:** built with the iOS 26 SDK, the app sets `UIDesignRequiresCompatibility` so iOS 26 devices show the classic (non-"Liquid Glass") control style, matching the requested flat industrial design. Apple ignores this key for apps built with the iOS 27 SDK; the workflow pins the macOS 26 runner image (Xcode 26) for that reason.
16. **Portrait only**, iPhone only.

## Not verified here

17. The code was written without access to macOS or Xcode. **It has not been compiled.** API names and signatures were checked against Apple's documentation (see the implementation report), but the first GitHub Actions build is the first real compilation, and minor fixes may be needed.
18. No part of the capture, reconstruction, preview or export pipeline has been run on hardware yet. Use the acceptance checklist.
