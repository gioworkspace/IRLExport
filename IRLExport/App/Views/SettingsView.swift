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

    var body: some View {
        IRLChassis {
            ScrollView {
                VStack(spacing: 12) {
                    IRLHeader(
                        tagLines: ["SETTINGS", "v\(DeviceCapabilities.appVersion)"],
                        leading: IRLHeaderAction(systemImage: "chevron.left", label: "Back") { dismiss() }
                    )
                    storageScreen
                    captureScreen
                    diagnosticsScreen
                    privacyScreen
                    aboutScreen
                    IRLBottomNav(current: .settings, newScanEnabled: DeviceCapabilities.objectCaptureSupported) { key in
                        IRLNavigation.handle(key, navigator: navigator)
                    }
                    .padding(.bottom, 8)
                }
                .padding(.vertical, 8)
            }
            .scrollIndicators(.hidden)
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

    // MARK: Storage

    private var storageScreen: some View {
        IRLLCD(padding: 14) {
            VStack(alignment: .leading, spacing: 0) {
                IRLLCDTitle(text: "Storage", systemImage: "internaldrive")
                    .padding(.bottom, 6)
                IRLLCDRow(label: "Free on iPhone", value: Format.bytes(app.storage.availableBytes))
                IRLLCDRow(label: "Library models", value: Format.bytes(app.usage.map { $0.libraryBytes - $0.retainedImageBytes }))
                IRLLCDRow(label: "Kept source images", value: Format.bytes(app.usage?.retainedImageBytes))
                IRLLCDRow(label: "Unfinished captures", value: Format.bytes(app.usage?.workspaceBytes))
                IRLLCDRow(label: "Exports folder", value: Format.bytes(app.exportsBytes))
                IRLLCDDivider().padding(.vertical, 8)

                VStack(alignment: .leading, spacing: 8) {
                    Text("LOW-STORAGE PROFILE")
                        .font(IRLTheme.mono(.caption, weight: .semibold))
                    Picker("Low-storage profile", selection: Binding(
                        get: { app.preferences.storageProfile },
                        set: { value in app.updatePreferences { $0.storageProfile = value } }
                    )) {
                        ForEach(StorageProfile.allCases) { profile in
                            Text(profile.displayName).tag(profile)
                        }
                    }
                    .pickerStyle(.segmented)
                    let thresholds = app.preferences.storageProfile.thresholds
                    Text("Scanning needs \(Format.bytes(thresholds.captureMinimum)) free, reconstruction \(Format.bytes(thresholds.reconstructionMinimum)). Below \(Format.bytes(thresholds.critical)) during a scan, the capture is finished early to protect the images already taken.")
                        .font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                }
                IRLLCDDivider().padding(.vertical, 8)

                ToggleRow(
                    title: "Keep original capture images",
                    detail: "Off by default. When on, images are moved (not copied) into the project after a successful reconstruction so it can be rebuilt later. Uses roughly 300 MB–1 GB per scan.",
                    isOn: Binding(
                        get: { app.preferences.retainSourceImages },
                        set: { value in app.updatePreferences { $0.retainSourceImages = value } }
                    )
                )
                IRLLCDDivider().padding(.vertical, 8)

                HStack(spacing: 8) {
                    Button(role: .destructive) {
                        confirmDiscardCaptures = true
                    } label: {
                        Label("Discard Captures", systemImage: "trash")
                    }
                    .buttonStyle(IRLHardwareButtonStyle(compact: true))
                    .disabled(app.hasBusyFlow)
                    Button(role: .destructive) {
                        confirmClearExports = true
                    } label: {
                        Label("Empty Exports", systemImage: "folder.badge.minus")
                    }
                    .buttonStyle(IRLHardwareButtonStyle(compact: true))
                }
            }
        }
    }

    // MARK: Capture

    private var captureScreen: some View {
        IRLLCD(padding: 14) {
            VStack(alignment: .leading, spacing: 0) {
                IRLLCDTitle(text: "Capture", systemImage: "viewfinder")
                    .padding(.bottom, 8)
                Text("DEFAULT PRESET")
                    .font(IRLTheme.mono(.caption, weight: .semibold))
                    .padding(.bottom, 8)
                HStack(spacing: 8) {
                    ForEach(ScanPreset.allCases) { preset in
                        Button(preset.displayName) {
                            app.updatePreferences { $0.defaultPreset = preset }
                        }
                        .buttonStyle(IRLHardwareButtonStyle(selected: app.preferences.defaultPreset == preset, compact: true))
                        .accessibilityAddTraits(app.preferences.defaultPreset == preset ? .isSelected : [])
                    }
                }
                IRLLCDDivider().padding(.vertical, 8)
                ToggleRow(
                    title: "Capture haptics",
                    detail: "Vibrate when the scanner takes a photo.",
                    isOn: Binding(
                        get: { app.preferences.playCaptureHaptics },
                        set: { value in app.updatePreferences { $0.playCaptureHaptics = value } }
                    )
                )
                IRLLCDDivider().padding(.vertical, 8)
                ToggleRow(
                    title: "Keep screen awake",
                    detail: "Prevent auto-lock during scanning and reconstruction. Normal auto-lock returns when the work ends.",
                    isOn: Binding(
                        get: { app.preferences.keepScreenAwake },
                        set: { value in app.updatePreferences { $0.keepScreenAwake = value } }
                    )
                )
            }
        }
    }

    // MARK: Diagnostics

    private var diagnosticsScreen: some View {
        IRLLCD(padding: 14) {
            VStack(alignment: .leading, spacing: 0) {
                IRLLCDTitle(text: "Hardware diagnostics", systemImage: "cpu")
                    .padding(.bottom, 6)
                IRLLCDRow(label: "Model identifier", value: DeviceCapabilities.hardwareModelIdentifier)
                IRLLCDRow(label: "System", value: UIDevice.current.systemName + " " + UIDevice.current.systemVersion)
                diagnostic("Object Capture", DeviceCapabilities.objectCaptureSupported)
                diagnostic("Photogrammetry", DeviceCapabilities.photogrammetrySupported)
                diagnostic("LiDAR depth", DeviceCapabilities.hasLiDAR)
                IRLLCDRow(label: "Max images", value: Format.count(DeviceCapabilities.maximumReconstructionImages))
                IRLLCDRow(label: "Camera permission", value: DeviceCapabilities.cameraAuthorizationDescription)
                IRLLCDRow(label: "Thermal state", value: app.conditions.thermalDescription, warning: app.conditions.isThermallyConstrained)
                IRLLCDRow(label: "Memory warnings", value: "\(app.conditions.memoryWarningCount)")
                if DeviceCapabilities.cameraAuthorization == .denied {
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    } label: {
                        Label("Open Camera Permission", systemImage: "camera")
                    }
                    .buttonStyle(IRLHardwareButtonStyle(selected: true, compact: true))
                    .padding(.top, 8)
                }
            }
        }
    }

    private func diagnostic(_ label: String, _ supported: Bool) -> some View {
        HStack {
            IRLLCDRow(label: label, value: supported ? "Supported" : "Not supported", warning: !supported)
        }
    }

    // MARK: Privacy and about

    private var privacyScreen: some View {
        IRLLCD(padding: 14) {
            VStack(alignment: .leading, spacing: 8) {
                IRLLCDTitle(text: "Privacy", systemImage: "lock")
                Text("""
                IRL Export works entirely offline. The camera is used only while you scan. Photos, depth data, reconstruction and models never leave this iPhone unless you export them yourself through the Share Sheet or the Exports folder.

                IRL Export has no accounts, analytics, advertising or network code, and does not use iCloud. Its library is excluded from device backups, and deleting the app deletes its library, so export models you want to keep elsewhere.
                """)
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var aboutScreen: some View {
        IRLLCD(padding: 14) {
            VStack(alignment: .leading, spacing: 0) {
                IRLLCDTitle(text: "About", systemImage: "info.circle")
                    .padding(.bottom, 6)
                IRLLCDRow(label: "Version", value: DeviceCapabilities.appVersion)
                IRLLCDRow(label: "Reconstruction", value: "PhotogrammetrySession")
                IRLLCDRow(label: "Capture", value: "ObjectCaptureSession")
            }
        }
    }
}

private struct ToggleRow: View {
    let title: String
    let detail: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title.uppercased())
                    .font(IRLTheme.mono(.caption, weight: .semibold))
                Text(detail)
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(IRLTheme.pcb)
    }
}
