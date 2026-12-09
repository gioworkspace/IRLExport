import SwiftUI

/// Scan setup: name, preset keys, guidance and a real storage check, on the IRL chassis.
struct CaptureSetupView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    var onStarted: () -> Void

    @State private var name = ""
    @State private var preset: ScanPreset = .gameProp
    @State private var errorMessage: String?
    @State private var isStarting = false
    @FocusState private var nameFocused: Bool

    var body: some View {
        IRLChassis {
            ScrollView {
                VStack(spacing: 12) {
                    IRLHeader(
                        tagLines: ["SCAN SETUP", "ON-DEVICE"],
                        status: readiness,
                        leading: IRLHeaderAction(systemImage: "chevron.left", label: "Back") { dismiss() }
                    )
                    IRLStepPills(steps: ["SETUP", "SCAN", "PROCESS"], active: 0)
                    nameScreen
                    presetScreen
                    guidanceScreen
                    storageScreen
                    if !DeviceCapabilities.objectCaptureSupported {
                        IRLNotice(text: "This device does not support Object Capture. A LiDAR-equipped iPhone Pro or iPad Pro is required.", state: .error)
                    }
                    if app.hasBusyFlow {
                        IRLNotice(text: "Another scan or reconstruction is still running. Finish or cancel it first.", state: .warning)
                    }
                    Button {
                        Task { await begin() }
                    } label: {
                        if isStarting {
                            ProgressView().tint(IRLTheme.ink)
                        } else {
                            HStack(spacing: 10) {
                                Image(systemName: "viewfinder")
                                Text("Start Scan")
                            }
                        }
                    }
                    .buttonStyle(IRLHardwareButtonStyle(selected: canBegin))
                    .disabled(!canBegin)
                    .padding(.bottom, 8)
                }
                .padding(.vertical, 8)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
        .onAppear {
            preset = app.preferences.defaultPreset
            if name.isEmpty {
                name = "Scan " + Date().formatted(.dateTime.year().month(.twoDigits).day(.twoDigits).hour().minute())
            }
        }
        .alert("Cannot start scan", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var readiness: IRLStatus {
        if !DeviceCapabilities.objectCaptureSupported { return IRLStatus(state: .error, label: "UNSUPPORTED") }
        if !storageVerdict.isSufficient { return IRLStatus(state: .warning, label: "LOW STORAGE") }
        return IRLStatus(state: .ready, label: DeviceCapabilities.hasLiDAR ? "LIDAR READY" : "READY")
    }

    private var nameValidation: String? {
        do {
            _ = try FileNameSanitizer.validatedDisplayName(name)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    private var storageVerdict: StorageVerdict {
        StorageBudget.checkCapture(available: app.storage.availableBytes, thresholds: app.preferences.storageProfile.thresholds)
    }

    private var canBegin: Bool {
        nameValidation == nil
            && storageVerdict.isSufficient
            && DeviceCapabilities.objectCaptureSupported
            && !isStarting
            && !app.hasBusyFlow
    }

    // MARK: Screens

    private var nameScreen: some View {
        IRLLCD {
            VStack(alignment: .leading, spacing: 10) {
                IRLLCDTitle(text: "Object name", systemImage: "character.cursor.ibeam")
                TextField("Object name", text: $name)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .focused($nameFocused)
                    .font(IRLTheme.mono(.title3, weight: .semibold))
                    .foregroundStyle(IRLTheme.ink)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 10)
                    .background(IRLTheme.ink.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(IRLTheme.ink, lineWidth: 1.5))
                if let nameValidation {
                    Label(nameValidation, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote.weight(.medium))
                } else {
                    Text("FILE: \(FileNameSanitizer.fileBaseName(for: name)).usdz")
                        .font(IRLTheme.mono(.caption))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }
    }

    private var presetScreen: some View {
        IRLLCD {
            VStack(alignment: .leading, spacing: 12) {
                IRLLCDTitle(text: "Quality preset", systemImage: "cube")
                HStack(spacing: 10) {
                    ForEach(ScanPreset.allCases) { option in
                        Button {
                            preset = option
                        } label: {
                            Text(option.displayName)
                        }
                        .buttonStyle(IRLHardwareButtonStyle(selected: preset == option, compact: true))
                        .accessibilityAddTraits(preset == option ? .isSelected : [])
                    }
                }
                HStack {
                    Text("GUIDED PASSES")
                    Spacer()
                    Text("\(preset.recommendedPasses)\(preset.offersFlipPass ? " + FLIP" : "")")
                        .fontWeight(.semibold)
                }
                .font(IRLTheme.mono(.callout))
                Text(preset.summary)
                    .font(.footnote)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Both presets reconstruct at Apple's on-device “reduced” detail level, the only level iOS supports. Polygon count depends on the object and is not fixed.")
                    .font(.caption)
                    .opacity(0.8)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var guidanceScreen: some View {
        IRLLCD {
            VStack(alignment: .leading, spacing: 10) {
                IRLLCDTitle(text: "Before you start", systemImage: "lightbulb")
                ForEach(Array(Self.instructions.enumerated()), id: \.offset) { index, text in
                    HStack(alignment: .top, spacing: 10) {
                        Text(String(format: "%02d", index + 1))
                            .font(IRLTheme.mono(.footnote, weight: .semibold))
                        Text(text)
                            .font(.footnote)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private static let instructions = [
        "Use bright, even, diffuse light. Avoid harsh shadows, direct sun and spotlights.",
        "Place the object on a matte, non-reflective surface with room to walk all the way around it.",
        "Best results: objects between roughly 10 cm and 2 m with visible texture. Shiny, transparent and very thin objects reconstruct poorly.",
        "Do not move the object during a pass. Only flip it when the scanner offers a flip pass.",
        "Move slowly and keep the object inside the box. The dial fills as coverage improves; photos are taken automatically.",
        "Plug in the iPhone if the battery is low. Reconstruction takes several minutes and runs only while IRL Export stays open.",
    ]

    private var storageScreen: some View {
        IRLLCD {
            VStack(alignment: .leading, spacing: 4) {
                IRLLCDTitle(text: "Storage check", systemImage: "internaldrive")
                    .padding(.bottom, 4)
                IRLLCDRow(label: "Free now", value: Format.bytes(app.storage.availableBytes), warning: !storageVerdict.isSufficient)
                IRLLCDRow(label: "Required to start", value: Format.bytes(app.preferences.storageProfile.thresholds.captureMinimum))
                IRLLCDRow(label: "Images, worst case",
                          value: "≤ " + Format.bytes(StorageBudget.estimatedCaptureBytes(maximumImages: DeviceCapabilities.maximumReconstructionImages)))
                if case let .insufficient(available, required) = storageVerdict {
                    Text("Free at least \(Format.bytes(required - available)) more, or choose a smaller storage profile in Settings.")
                        .font(.footnote.weight(.medium))
                        .padding(.top, 4)
                } else {
                    Text("Temporary images are deleted automatically once the model is validated.")
                        .font(.footnote)
                        .padding(.top, 4)
                }
            }
        }
    }

    private func begin() async {
        guard canBegin else { return }
        isStarting = true
        defer { isStarting = false }
        do {
            _ = try await app.beginNewScan(name: name, preset: preset)
            onStarted()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
