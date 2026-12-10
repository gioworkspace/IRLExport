import SwiftUI
import UIKit

/// Full-screen container for one scan flow. Shows the screen that matches the flow's phase.
struct ScanFlowView: View {
    @Environment(AppModel.self) private var app
    let flow: ScanFlowController

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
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
        IRLDevice(kind: .standard) { map in
            LCDScreen(map: map, glass: map.mainGlass(.standard)) {
                LCDTitleLine(map: map, title: title, trailing: "\(activeStep)/3")
                Spacer()
                LCDSegments(map: map, fraction: nil, count: 20)
                Text("PLEASE WAIT…").font(map.font(22)).padding(.top, map.len(16))
                Spacer()
            }
            LCDScreen(map: map, glass: map.lowerGlass, inset: 22) {
                LCDTitleLine(map: map, title: "Session", size: 24)
                Text("KEEP IRL EXPORT OPEN. EVERYTHING RUNS ON THIS IPHONE.")
                    .font(map.font(19)).padding(.top, map.len(12)).fixedSize(horizontal: false, vertical: true)
            }
            IRLRoundKey(map: map, kind: .standard, side: .left, symbol: nil, accessibility: "Unused", enabled: false) {}
            IRLPillKey(map: map, kind: .standard, title: "CANCEL", enabled: onCancel != nil) { onCancel?() }
            IRLRoundKey(map: map, kind: .standard, side: .right, symbol: nil, accessibility: "Unused", enabled: false) {}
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
        IRLDevice(kind: .standard) { map in
            LCDScreen(map: map, glass: map.mainGlass(.standard)) {
                LCDTitleLine(map: map, title: title, trailing: "Error")
                ScrollView {
                    VStack(alignment: .leading, spacing: map.len(10)) {
                        Text(failure.message.uppercased()).font(map.font(20)).fixedSize(horizontal: false, vertical: true)
                        if failure.recovery == .retryReconstruction {
                            Text("THE PHOTOS ARE KEPT IN THE LIBRARY, SO YOU CAN ALSO RETRY LATER.")
                                .font(map.font(18)).fixedSize(horizontal: false, vertical: true)
                        }
                        if let errorMessage {
                            Text("! " + errorMessage.uppercased()).font(map.font(18, bold: true)).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.top, map.len(10))
                }
                .scrollIndicators(.hidden)
            }
            LCDScreen(map: map, glass: map.lowerGlass, inset: 22) {
                LCDTitleLine(map: map, title: "Session", size: 24)
                VStack(alignment: .leading, spacing: map.len(12)) {
                    light(map, isReconstructionFailure ? "✓" : "✕", "Capture")
                    light(map, isReconstructionFailure ? "✕" : "○", "Process")
                    light(map, "○", "Export")
                }
                .padding(.top, map.len(14))
            }
            IRLRoundKey(map: map, kind: .standard, side: .left, symbol: "xmark", accessibility: "Close") { app.closeFlow() }
            IRLPillKey(map: map, kind: .standard, title: recoveryTitle, action: recover)
            IRLRoundKey(map: map, kind: .standard, side: .right, symbol: nil, accessibility: "Unused", enabled: false) {}
        }
    }

    private func light(_ map: IRLMap, _ mark: String, _ label: String) -> some View {
        Text(mark + " " + label.uppercased()).font(map.font(22))
    }

    private var recoveryTitle: String {
        switch failure.recovery {
        case .retryReconstruction: return "RETRY  ▶"
        case .restartCapture: return "NEW SCAN  ▶"
        case .openSettings: return "SETTINGS  ▶"
        case .none: return "CLOSE"
        }
    }

    private func recover() {
        switch failure.recovery {
        case .retryReconstruction:
            Task { await flow.runReconstruction() }
        case .restartCapture:
            Task { await restartScan() }
        case .openSettings:
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        case .none:
            app.closeFlow()
        }
    }

    private var isReconstructionFailure: Bool {
        switch failure.kind {
        case .reconstructionFailed, .invalidOutput: return true
        default: return failure.recovery == .retryReconstruction
        }
    }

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
        case .reconstructionFailed: return "Build failed"
        case .invalidOutput: return "Model failed check"
        case .interrupted: return "Interrupted"
        case .fileSystem: return "File error"
        }
    }
}
