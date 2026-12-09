import SwiftUI
import UIKit

/// Full-screen container for one scan flow. Shows the screen that matches the flow's phase.
struct ScanFlowView: View {
    @Environment(AppModel.self) private var app
    let flow: ScanFlowController

    var body: some View {
        ZStack {
            IRLTheme.navy.ignoresSafeArea()
            content
        }
        .task {
            guard flow.phase == .idle else { return }
            if flow.project.status == .capturing {
                await flow.startCapture()
            } else {
                await flow.runReconstruction()
            }
        }
        .onChange(of: flow.phase) { _, newPhase in
            if newPhase == .cancelled {
                app.closeFlow()
            }
        }
        .interactiveDismissDisabled(true)
    }

    @ViewBuilder
    private var content: some View {
        switch flow.phase {
        case .idle, .preparing:
            PreparingView(
                title: flow.project.status == .capturing ? "Preparing camera" : "Preparing reconstruction",
                activeStep: flow.project.status == .capturing ? 1 : 2
            ) {
                flow.cancel()
            }
        case .capturing, .finishingCapture:
            ScannerView(flow: flow)
        case .cancelling:
            if flow.capture.isActive {
                ScannerView(flow: flow)
            } else {
                ReconstructionView(flow: flow)
            }
        case .reconstructing, .validating:
            ReconstructionView(flow: flow)
        case .completed(let id):
            ModelDetailView(projectID: id, context: .scanResult, onDeleted: { app.closeFlow() })
        case .failed(let failure):
            FailureView(flow: flow, failure: failure)
        case .cancelled:
            PreparingView(title: "Closing", activeStep: 1, onCancel: nil)
        }
    }
}

private struct PreparingView: View {
    let title: String
    let activeStep: Int
    let onCancel: (() -> Void)?

    var body: some View {
        IRLChassis {
            VStack(spacing: 12) {
                IRLHeader(status: IRLStatus(state: .warning, label: "STARTING"))
                IRLStepPills(steps: ["SETUP", "SCAN", "PROCESS"], active: activeStep)
                Spacer(minLength: 0)
                IRLLCD(padding: 20) {
                    VStack(spacing: 14) {
                        ZStack {
                            IRLWireCubeIllustration().padding(12)
                            IRLCornerBrackets()
                        }
                        .frame(height: 150)
                        HStack(spacing: 10) {
                            ProgressView().tint(IRLTheme.ink)
                            Text(title.uppercased() + "…")
                                .font(IRLTheme.mono(.headline, weight: .semibold))
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                Spacer(minLength: 0)
                if let onCancel {
                    Button("Cancel", action: onCancel)
                        .buttonStyle(IRLHardwareButtonStyle())
                        .padding(.bottom, 8)
                }
            }
            .padding(.vertical, 8)
        }
    }
}

/// Shown when a flow fails. Offers only the retries that can genuinely work.
struct FailureView: View {
    @Environment(AppModel.self) private var app
    let flow: ScanFlowController
    let failure: ScanFailure
    @State private var errorMessage: String?

    var body: some View {
        IRLChassis {
            ScrollView {
                VStack(spacing: 12) {
                    IRLHeader(status: IRLStatus(state: .error, label: "ERROR"))
                    IRLLCD(padding: 18) {
                        VStack(alignment: .leading, spacing: 12) {
                            IRLLCDTitle(text: title, systemImage: icon)
                            IRLLCDDivider()
                            Text(failure.message)
                                .font(.body)
                                .fixedSize(horizontal: false, vertical: true)
                            if failure.recovery == .retryReconstruction {
                                Text("The capture images are kept in the Library, so you can also retry later.")
                                    .font(.footnote)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            if let errorMessage {
                                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                                    .font(.footnote.weight(.medium))
                            }
                            HStack(spacing: 18) {
                                IRLIndicator(state: captureLED, label: "CAPTURE", labelColor: IRLTheme.ink)
                                IRLIndicator(state: processLED, label: "PROCESS", labelColor: IRLTheme.ink)
                                IRLIndicator(state: .off, label: "EXPORT", labelColor: IRLTheme.ink)
                            }
                            .padding(.top, 4)
                        }
                    }
                    VStack(spacing: 10) {
                        switch failure.recovery {
                        case .retryReconstruction:
                            Button {
                                Task { await flow.runReconstruction() }
                            } label: {
                                Label("Retry Reconstruction", systemImage: "arrow.clockwise")
                            }
                            .buttonStyle(IRLHardwareButtonStyle(selected: true))
                        case .restartCapture:
                            Button {
                                Task { await restartScan() }
                            } label: {
                                Label("Start New Scan", systemImage: "viewfinder")
                            }
                            .buttonStyle(IRLHardwareButtonStyle(selected: true))
                        case .openSettings:
                            Button {
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    UIApplication.shared.open(url)
                                }
                            } label: {
                                Label("Open Settings", systemImage: "gearshape")
                            }
                            .buttonStyle(IRLHardwareButtonStyle(selected: true))
                        case .none:
                            EmptyView()
                        }
                        Button("Close") { app.closeFlow() }
                            .buttonStyle(IRLHardwareButtonStyle())
                    }
                }
                .padding(.vertical, 8)
            }
            .scrollIndicators(.hidden)
        }
    }

    private var isReconstructionFailure: Bool {
        switch failure.kind {
        case .reconstructionFailed, .invalidOutput: return true
        default: return failure.recovery == .retryReconstruction
        }
    }

    private var captureLED: IRLIndicatorState { isReconstructionFailure ? .ready : .error }
    private var processLED: IRLIndicatorState { isReconstructionFailure ? .error : .off }

    private func restartScan() async {
        let name = flow.project.name
        let preset = flow.project.preset
        app.closeFlow()
        do {
            _ = try await app.beginNewScan(name: name, preset: preset)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private var title: String {
        switch failure.kind {
        case .permissionDenied: return "Camera access needed"
        case .unsupportedDevice: return "Device not supported"
        case .insufficientStorage: return "Not enough storage"
        case .captureFailed: return "Capture stopped"
        case .reconstructionFailed: return "Reconstruction failed"
        case .invalidOutput: return "Model failed validation"
        case .interrupted: return "Interrupted"
        case .fileSystem: return "File error"
        }
    }

    private var icon: String {
        switch failure.kind {
        case .permissionDenied: return "camera"
        case .unsupportedDevice: return "iphone.slash"
        case .insufficientStorage: return "externaldrive.badge.exclamationmark"
        case .captureFailed, .interrupted: return "exclamationmark.triangle"
        case .reconstructionFailed, .invalidOutput: return "cube.transparent"
        case .fileSystem: return "folder.badge.questionmark"
        }
    }
}
