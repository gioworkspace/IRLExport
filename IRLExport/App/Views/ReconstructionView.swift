import SwiftUI

/// Reconstruction (reference 03). Every number shown comes from PhotogrammetrySession's output
/// stream or from the project itself. The cube is a neutral illustration, not the model.
struct ReconstructionView: View {
    @Environment(AppModel.self) private var app
    let flow: ScanFlowController
    @State private var confirmCancel = false
    @State private var confirmStop = false

    private var reconstruction: ReconstructionController { flow.reconstruction }
    private var canCancel: Bool { flow.phase == .reconstructing }

    var body: some View {
        IRLChassis {
            ScrollView {
                VStack(spacing: 12) {
                    IRLHeader(tagLines: ["3D SCAN", "RECONSTRUCT", "EXPORT"])
                    IRLStepPills(steps: ["SCAN", "RECONSTRUCT", "LIBRARY"], active: 1)
                    mainScreen
                    lights
                    notices
                    deck
                    sessionScreen
                    IRLCaption(text: "Keep IRL Export open. Reconstruction runs entirely on this iPhone and may pause or stop if the app goes to the background. Plugging in power is recommended.")
                        .padding(.bottom, 8)
                }
                .padding(.vertical, 8)
            }
            .scrollIndicators(.hidden)
        }
        .confirmationDialog("Stop reconstruction?", isPresented: $confirmCancel, titleVisibility: .visible) {
            Button("Stop and Keep Capture") { flow.cancel(discardCapture: false) }
            Button("Stop and Delete Capture", role: .destructive) { flow.cancel(discardCapture: true) }
            Button("Continue Reconstructing", role: .cancel) {}
        } message: {
            Text("Keeping the capture lets you reconstruct it later from the Library without rescanning.")
        }
        .confirmationDialog("Stop and keep the capture?", isPresented: $confirmStop, titleVisibility: .visible) {
            Button("Stop and Keep Capture") { flow.cancel(discardCapture: false) }
            Button("Continue Reconstructing", role: .cancel) {}
        } message: {
            Text("The photos stay in the Library so you can reconstruct later without rescanning.")
        }
    }

    // MARK: Main LCD

    private var headline: String {
        switch flow.phase {
        case .validating: return "VALIDATING..."
        case .cancelling: return "STOPPING..."
        default: return "RECONSTRUCTING..."
        }
    }

    /// Workflow step: capture (1), reconstruct (2), export (3).
    private var workflowStep: String {
        flow.phase == .validating ? "3/3" : "2/3"
    }

    /// Only a fraction the session actually reported is shown; before that the bar is indeterminate.
    private var measuredProgress: Double? {
        reconstruction.fractionComplete > 0 ? reconstruction.fractionComplete : nil
    }

    private var stageText: String {
        switch flow.phase {
        case .validating: return "Checking the saved model"
        case .cancelling: return "Waiting for the session to stop"
        default: return reconstruction.stageDescription ?? (reconstruction.inputComplete ? "Processing" : "Reading images")
        }
    }

    private var mainScreen: some View {
        IRLLCD(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(headline)
                        .font(IRLTheme.mono(.title3, weight: .semibold))
                    Spacer()
                    Text(workflowStep)
                        .font(IRLTheme.mono(.title3, weight: .semibold))
                        .accessibilityLabel("Step \(workflowStep.prefix(1)) of 3")
                }
                ZStack {
                    IRLWireCubeIllustration()
                        .padding(.horizontal, 40)
                        .padding(.vertical, 14)
                    IRLCornerBrackets(length: 22)
                        .padding(.horizontal, 36)
                }
                .frame(height: 190)
                IRLSegmentProgress(progress: measuredProgress, segments: 20)
                HStack(spacing: 8) {
                    Image(systemName: "play.fill").font(.system(size: 11)).accessibilityHidden(true)
                    Text(stageText.uppercased() + "…")
                        .font(IRLTheme.mono(.callout, weight: .semibold))
                        .lineLimit(2)
                }
                IRLLCDDivider()
                VStack(spacing: 0) {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        IRLLCDRow(label: "Elapsed", value: elapsed(at: context.date))
                    }
                    IRLLCDRow(label: "Remaining (estimate)", value: reconstruction.estimatedRemainingTime.map(Format.duration) ?? "Unavailable")
                    IRLLCDRow(label: "Thermal", value: app.conditions.thermalDescription, warning: app.conditions.isThermallyConstrained)
                }
            }
        }
    }

    private func elapsed(at date: Date) -> String {
        guard let start = reconstruction.startedAt else { return "Unavailable" }
        return Format.duration(date.timeIntervalSince(start))
    }

    // MARK: Workflow lights

    private var lights: some View {
        HStack(spacing: 22) {
            IRLIndicator(state: .ready, label: "CAPTURE")
            IRLIndicator(state: flow.phase == .cancelling ? .warning : .ready, label: "PROCESS")
            IRLIndicator(state: flow.phase == .validating ? .warning : .off, label: "EXPORT")
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 14)
        .background(Capsule().fill(IRLTheme.navy.opacity(0.45)))
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    @ViewBuilder
    private var notices: some View {
        if let advice = app.conditions.thermalAdvice {
            IRLNotice(text: advice, state: .error)
        }
        if let notice = flow.notice {
            IRLNotice(text: notice, state: .warning) { flow.clearNotice() }
        }
        if reconstruction.downsampled {
            IRLNotice(text: "Images were downsampled automatically because of memory limits.")
        }
        if reconstruction.stitchingIncomplete {
            IRLNotice(text: "Not all images could be stitched together. The model may have gaps; consider rescanning with more overlap.")
        }
        if reconstruction.skippedSampleCount + reconstruction.invalidSampleCount > 0 {
            IRLNotice(text: "\(reconstruction.skippedSampleCount + reconstruction.invalidSampleCount) images could not be used.")
        }
    }

    // MARK: Control deck

    private var deck: some View {
        IRLPlate(padding: 12) {
            HStack(spacing: 14) {
                Button {
                    confirmStop = true
                } label: {
                    Image(systemName: "stop.fill")
                }
                .buttonStyle(IRLRoundButtonStyle(diameter: 60))
                .disabled(!canCancel)
                .accessibilityLabel("Stop and keep capture")

                Button("Cancel") { confirmCancel = true }
                    .buttonStyle(IRLHardwareButtonStyle())
                    .disabled(!canCancel)

                IRLVent()
            }
        }
        .overlay(alignment: .topTrailing) { IRLScrew().offset(x: -6, y: 6) }
    }

    // MARK: Session LCD

    private var sessionScreen: some View {
        HStack {
            IRLLCD(padding: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Image(systemName: "square.stack.3d.up").accessibilityHidden(true)
                        Text(flow.project.name.uppercased())
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .font(IRLTheme.mono(.callout, weight: .semibold))
                    Text("\(flow.project.capturedImageCount) PHOTOS")
                    Text("DETAIL: \(flow.project.preset.displayName.uppercased())")
                    Text("REDUCED · ON-DEVICE")
                }
                .font(IRLTheme.mono(.caption, weight: .medium))
            }
            .frame(maxWidth: 270)
            Spacer(minLength: 0)
        }
    }
}
