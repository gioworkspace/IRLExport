import SwiftUI
import UIKit

/// Settings on moulded LCD panels with native, readable controls.
struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(Navigator.self) private var navigator
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDiscardCaptures = false
    @State private var confirmClearExports = false
    @State private var resultMessage: String?
    @State private var selection: String? = "profile"
    @State private var helpText: String?
    private let kind = IRLChassisKind.tall

    var body: some View {
        IRLDevice(kind: kind) { map in
            LCDScreen(map: map, glass: map.mainGlass(kind)) {
                LCDTitleLine(map: map, title: "Settings", trailing: "v" + DeviceCapabilities.appVersion)
                LCDMenuList(map: map, items: items, selection: $selection, textSize: 21)
            }
            IRLRoundKey(map: map, kind: kind, side: .left, symbol: "chevron.left", accessibility: "Back") { dismiss() }
            IRLPillKey(map: map, kind: kind, title: "SELECT", enabled: selectedItem?.isSelectable ?? false) {
                LCDMenuList.activate(items, selection)
            }
            IRLRoundKey(map: map, kind: kind, side: .right, symbol: "questionmark", accessibility: "Explain selected setting",
                        enabled: selectedItem?.help != nil) { helpText = selectedItem?.help }
            IRLDPadKeys(
                map: map,
                onUp: { selection = LCDMenuList.move(items, from: selection, by: -1) },
                onDown: { selection = LCDMenuList.move(items, from: selection, by: 1) },
                onLeft: { LCDMenuList.adjust(items, selection, by: -1) },
                onRight: { LCDMenuList.adjust(items, selection, by: 1) },
                onCenter: { LCDMenuList.activate(items, selection) }
            )
        }
        .alert(selectedItem?.title ?? "Help", isPresented: Binding(get: { helpText != nil }, set: { if !$0 { helpText = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(helpText ?? "")
        }
        .task { await app.reloadProjects() }
        .confirmationDialog("Discard all unfinished captures?", isPresented: $confirmDiscardCaptures, titleVisibility: .visible) {
            Button("Discard Captures", role: .destructive) {
                Task {
                    let count = await app.discardIncompleteCaptures()
                    resultMessage = "Removed \(count) unfinished capture(s). Finished models were not touched."
                }
            }
            Button("Keep", role: .cancel) {}
        } message: {
            Text("Captures waiting for reconstruction will be deleted. Finished models are never affected.")
        }
        .confirmationDialog("Empty the Exports folder?", isPresented: $confirmClearExports, titleVisibility: .visible) {
            Button("Delete Exported Copies", role: .destructive) {
                Task {
                    do {
                        try await app.clearExports()
                        resultMessage = "The Exports folder is empty. Models in the library were not touched."
                    } catch {
                        resultMessage = error.localizedDescription
                    }
                }
            }
            Button("Keep", role: .cancel) {}
        } message: {
            Text("Only the copies in Exports are deleted. Your library models stay.")
        }
        .alert("Storage", isPresented: Binding(get: { resultMessage != nil }, set: { if !$0 { resultMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(resultMessage ?? "")
        }
    }

    private var selectedItem: LCDMenuItem? { items.first { $0.id == selection } }

    private func onOff(_ value: Bool) -> String { value ? "ON" : "OFF" }

    private func cycle<T: CaseIterable & Equatable>(_ value: T, by offset: Int) -> T where T.AllCases == [T] {
        let all = T.allCases
        let index = all.firstIndex(of: value) ?? 0
        return all[(index + offset + all.count) % all.count]
    }

    private var items: [LCDMenuItem] {
        let prefs = app.preferences
        let thresholds = prefs.storageProfile.thresholds
        var list: [LCDMenuItem] = [
            .header("Storage"),
            .info("Free on iPhone", Format.bytes(app.storage.availableBytes)),
            .info("Library models", Format.bytes(app.usage.map { $0.libraryBytes - $0.retainedImageBytes })),
            .info("Kept source photos", Format.bytes(app.usage?.retainedImageBytes)),
            .info("Unfinished captures", Format.bytes(app.usage?.workspaceBytes)),
            .info("Exports folder", Format.bytes(app.exportsBytes)),
            LCDMenuItem(id: "profile", title: "Low-storage profile", value: prefs.storageProfile.displayName,
                        help: "Scanning needs \(Format.bytes(thresholds.captureMinimum)) free, reconstruction \(Format.bytes(thresholds.reconstructionMinimum)). Below \(Format.bytes(StorageBudget.recommendedForCapture)) the app warns that space is low. Below \(Format.bytes(thresholds.critical)) during a scan, the capture is finished early to protect the photos already taken.",
                        adjust: { offset in app.updatePreferences { $0.storageProfile = cycle($0.storageProfile, by: offset) } }),
            LCDMenuItem(id: "retain", title: "Keep capture photos", value: onOff(prefs.retainSourceImages),
                        help: "Off by default. When on, photos are moved into the project after a successful reconstruction so it can be rebuilt later. Uses roughly 300 MB to 1 GB per scan.",
                        adjust: { _ in app.updatePreferences { $0.retainSourceImages.toggle() } }),
            LCDMenuItem(id: "discard", title: "Discard unfinished captures", help: "Deletes captures waiting for reconstruction. Finished models are never affected.",
                        enabled: !app.hasBusyFlow, action: { confirmDiscardCaptures = true }),
            LCDMenuItem(id: "exports", title: "Empty Exports folder", help: "Deletes only the copies in the Exports folder. Library models stay.",
                        action: { confirmClearExports = true }),
            .header("Capture"),
            LCDMenuItem(id: "preset", title: "Default preset", value: prefs.defaultPreset.displayName,
                        help: "The preset a new scan starts with. You can still change it on the setup screen.",
                        adjust: { offset in app.updatePreferences { $0.defaultPreset = cycle($0.defaultPreset, by: offset) } }),
            LCDMenuItem(id: "haptics", title: "Capture haptics", value: onOff(prefs.playCaptureHaptics),
                        help: "Vibrate when the scanner takes a photo.",
                        adjust: { _ in app.updatePreferences { $0.playCaptureHaptics.toggle() } }),
            LCDMenuItem(id: "awake", title: "Keep screen awake", value: onOff(prefs.keepScreenAwake),
                        help: "Prevents auto-lock during scanning and reconstruction. Normal auto-lock returns when the work ends.",
                        adjust: { _ in app.updatePreferences { $0.keepScreenAwake.toggle() } }),
            .header("Device"),
            .info("Model", DeviceCapabilities.hardwareModelIdentifier),
            .info("System", UIDevice.current.systemName + " " + UIDevice.current.systemVersion),
            .info("Object Capture", DeviceCapabilities.objectCaptureSupported ? "Supported" : "Not supported"),
            .info("Photogrammetry", DeviceCapabilities.photogrammetrySupported ? "Supported" : "Not supported"),
            .info("LiDAR", DeviceCapabilities.hasLiDAR ? "Supported" : "Not supported"),
            .info("Max photos", Format.count(DeviceCapabilities.maximumReconstructionImages)),
            .info("Camera", DeviceCapabilities.cameraAuthorizationDescription),
            .info("Thermal state", app.conditions.thermalDescription),
            .info("Memory warnings", "\(app.conditions.memoryWarningCount)"),
        ]
        if DeviceCapabilities.cameraAuthorization == .denied {
            list.append(LCDMenuItem(id: "camera", title: "Open camera permission", action: {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }))
        }
        list += [
            .header("Privacy"),
            .note("privacy", "IRL EXPORT WORKS OFFLINE. PHOTOS, DEPTH DATA AND MODELS NEVER LEAVE THIS IPHONE UNLESS YOU EXPORT THEM. NO ACCOUNTS, ANALYTICS, ADS OR ICLOUD. THE LIBRARY IS NOT BACKED UP AND IS DELETED WITH THE APP, SO EXPORT MODELS YOU WANT TO KEEP."),
            .header("About"),
            .info("Version", DeviceCapabilities.appVersion),
            .info("Reconstruction", "PhotogrammetrySession"),
            .info("Capture", "ObjectCaptureSession"),
        ]
        return list
    }
}
