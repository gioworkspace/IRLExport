# IRL Export

IRL Export is a native iPhone app that scans real objects with the camera and LiDAR, reconstructs a textured 3D mesh **on the iPhone**, and exports it for game development (Blender, Godot, Unity, Unreal).

- Capture: Apple's real `ObjectCaptureSession` + `ObjectCaptureView` (automatic photos, object box, coverage dial, LiDAR-assisted tracking, point-cloud review, multi-pass scanning).
- Reconstruction: RealityKit `PhotogrammetrySession`, fully offline, at `.reduced` detail, the only detail level Apple documents as supported on iOS.
- Output: textured USDZ (primary). Experimental OBJ + MTL + textures via ModelIO.
- No servers, accounts, analytics, SDKs or package dependencies. Only Apple frameworks: SwiftUI, RealityKit, ARKit (capability query only), ModelIO, QuickLook, AVFoundation (permission only), UIKit.

> **Status, honestly:** this project was written on Linux without a Mac. It has **not been compiled yet**. The first GitHub Actions run on your account is the real compile check, and the physical-device checklist is the real functional check. If the first build fails, bring the build log back to the Claude project thread and the errors will be fixed. See [Docs/IMPLEMENTATION_REPORT.md](Docs/IMPLEMENTATION_REPORT.md).

## What you need

| You have | Used for |
|---|---|
| iPhone 16 Pro Max, iOS 18+ | Scanning and reconstruction (LiDAR, A18 Pro) |
| Windows PC | Uploading to GitHub, installing with Sideloadly, Blender/Godot |
| Free GitHub account | Cloud compilation on a macOS runner (free) |
| Free Apple ID | Signing the app for your own iPhone (7-day certificates) |

Nothing here costs money. You never need a Mac or a paid Apple Developer membership.

## Start here

1. **Build the app in the cloud:** [Docs/INSTALL_WINDOWS.md](Docs/INSTALL_WINDOWS.md), parts 1–3 (create a GitHub account, upload this folder in the browser, download the IPA).
2. **Install it on your iPhone:** same guide, parts 4–6 (Sideloadly, Developer Mode, trusting the profile, 7-day renewal).
3. **Scan something:** [Docs/SCANNING_GUIDE.md](Docs/SCANNING_GUIDE.md).
4. **Get the model into Blender / Godot:** [Docs/GAME_ENGINE_WORKFLOW.md](Docs/GAME_ENGINE_WORKFLOW.md).
5. **Test it properly:** [Docs/ACCEPTANCE_CHECKLIST.md](Docs/ACCEPTANCE_CHECKLIST.md).
6. **Limits to know about:** [Docs/KNOWN_LIMITATIONS.md](Docs/KNOWN_LIMITATIONS.md).

## Project layout

```
IRLExport.xcodeproj/                    Xcode project (+ shared scheme in xcshareddata/)
IRLExport/
  Core/                                 Platform-independent logic (also compiled into the tests)
    ProjectStore.swift                  Actor: all file I/O, atomic metadata, cleanup, recovery, busy locks
    ScanFlowStateMachine.swift          Strict phase machine + stale-callback tokens
    StorageBudget.swift                 Low-storage profiles and checks
    USDZArchive.swift                   Streaming USDZ (zip) validator / texture extractor
    OBJMaterialWriter.swift             MTL writer, OBJ material rewrite, texture-role detection
    ProjectMetadata.swift, ScanPreset.swift, AppPreferences.swift, FileNameSanitizer.swift
  App/
    IRLExportApp.swift, AppModel.swift
    Design/IRLTheme.swift               Hardware design system from the IRL Export Design Kit
    Design/IRLComponents.swift          Header, step pills, LCD rows, D-pad, bottom navigation
    Capture/CaptureController.swift     Owns the single ObjectCaptureSession, AsyncSequence observation
    Capture/ScanFlowController.swift    Capture → reconstruct → validate → save orchestration
    Reconstruction/ReconstructionController.swift   PhotogrammetrySession wrapper
    Services/                           Storage, thermal/memory/idle timer, capabilities, inspection, export
    Views/                              Home, Setup, Scanner, Reconstruction, Model, Library, Settings
  Support/Info.plist
  Assets.xcassets                       Accent and launch colours
  IRLHardware.xcassets                  Kit assets: AppIcon, LCD, buttons, LEDs, PCB, shell, vent, screws, wordmark
IRLExportTests/                         XCTest unit tests (run on the iOS Simulator in CI)
.github/workflows/build-ios.yml         Cloud build → unsigned IPA artifact
tools/generate_pbxproj.py               Regenerates project.pbxproj if Swift files are added/removed
Docs/                                   Guides, checklist, limitations, implementation report
```

## Design

Every screen is the kit's approved Home mockup itself: the photographed violet casing, circuit board, wordmark, LCD screens, keys, D-pad and speaker (`IRLExport/IRLDevice.xcassets`, cut from `04_Home_APPROVED.png` with the screens emptied and the key labels removed). Only the screen contents and key labels are drawn live, at the mockup's own positions (`App/Design/IRLDevice.swift`).

- Home is the mockup as approved; its menu, NEW SCAN key, round keys, recent models and D-pad all work. The lantern art on the Home screen is decoration from the mockup, never presented as your model.
- Other screens use the same device: Setup, Processing and Model keep both screens; Library and Settings use a taller main screen; the Scanner grows the main screen down to the keys so the camera is as large as possible.
- Every number is real: progress comes from `PhotogrammetrySession`, storage is the device's real free space, and anything that cannot be measured reads "Unavailable" or shows a moving bar instead of a percentage.
- The D-pad works: up/down move the selection, centre opens it, left/right change a value where there is one.
- The live camera and the 3D model are always shown in true colour. Only library thumbnails get the printed LCD look.
- LCD text uses JetBrains Mono (bundled; licence in `Docs/licenses/`).
- App icon: the kit's default icon. The kit's alternative Y2K icon is not used unless you ask for it.
- Bundle identifier: `local.irlexport.app`.

## Where your files live on the iPhone

| Location | Contents | Visible to you |
|---|---|---|
| `Application Support/IRLExport/Library/<id>/` | `model.usdz`, `project.json`, optional `SourceImages/` | Through the app only |
| `Application Support/IRLExport/Workspaces/<id>/` | Temporary capture images and checkpoints, deleted after a validated model is saved | No |
| `Documents/Exports/` | Copies you export (USDZ, OBJ folders) | Files app › On My iPhone › IRL Export, and the Apple Devices app on Windows |

All of IRL Export's own storage is excluded from iCloud and device backups. Export models you want to keep.

## Building locally on a Mac (optional)

If you ever have access to a Mac: open `IRLExport.xcodeproj`, choose your Personal Team under Signing & Capabilities, select your iPhone and press Run. Unit tests run with ⌘U on an iOS Simulator.
