import SwiftUI

/// Reconstruction on the device. Every number shown comes from PhotogrammetrySession's output
/// stream or from the project itself; nothing is estimated by the app.
struct ReconstructionView: View {
    @Environment(AppModel.self) private var app
    let flow: ScanFlowController
    @State private var confirmCancel = false
    @State private var confirmStop = false

    private var reconstruction: ReconstructionController { flow.reconstruction }
    private var canCancel: Bool { flow.phase == .reconstructing }

    var body: some View {
        IRLDevice(kind: .standard) { map in
            LCDScreen(map: map, glass: map.mainGlass(.standard)) {
                HStack {
                    Text(headline).font(map.font(26, bold: true))
                    Spacer()
                    Text(workflowStep).font(map.font(24))
                        .accessibilityLabel("Step \(workflowStep.prefix(1)) of 3")
                }
                LCDRule(map: map).padding(.top, map.len(8))
                Spacer(minLength: 0)
                Text(measuredProgress.map { "\(Int(($0 * 100).rounded()))%" } ?? "…")
                    .font(map.font(90, bold: true))
                    .frame(maxWidth: .infinity)
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
                LCDSegments(map: map, fraction: measuredProgress, count: 24, height: 26)
                Text("▶ " + stageText.uppercased() + "…")
                    .font(map.font(21))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.top, map.len(14))
                HStack {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text("ELAPSED " + elapsed(at: context.date).uppercased())
                    }
                    Spacer()
                    Text(reconstruction.estimatedRemainingTime.map { "ABOUT " + Format.duration($0).uppercased() + " LEFT" } ?? "TIME LEFT UNKNOWN")
                }
                .font(map.font(19))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.top, map.len(8))
            }
            LCDScreen(map: map, glass: map.lowerGlass, inset: 22) {
                LCDTitleLine(map: map, title: "Session", trailing: flow.project.name, size: 24)
                ScrollView {
                    VStack(alignment: .leading, spacing: map.len(10)) {
                        sessionRow(map, "✓ CAPTURE", "\(flow.project.capturedImageCount) PHOTOS")
                        sessionRow(map, flow.phase == .validating ? "✓ PROCESS" : "▶ PROCESS",
                                   measuredProgress.map { "\(Int(($0 * 100).rounded()))%" } ?? "WORKING")
                        sessionRow(map, flow.phase == .validating ? "▶ CHECK" : "○ CHECK", "USDZ")
                        sessionRow(map, "  THERMAL", app.conditions.thermalDescription.uppercased())
                        ForEach(noticeLines, id: \.self) { line in
                            Text("! " + line.uppercased()).font(map.font(18, bold: true)).fixedSize(horizontal: false, vertical: true)
                        }
                        Text("KEEP IRL EXPORT OPEN. THE BUILD RUNS ON THIS IPHONE AND MAY STOP IN THE BACKGROUND. PLUGGING IN IS RECOMMENDED.")
                            .font(map.font(17)).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.top, map.len(10))
                }
                .scrollIndicators(.hidden)
            }
            IRLRoundKey(map: map, kind: .standard, side: .left, symbol: "stop.fill", accessibility: "Stop and keep capture",
                        enabled: canCancel) { confirmStop = true }
            IRLPillKey(map: map, kind: .standard, title: "CANCEL", enabled: canCancel) { confirmCancel = true }
            IRLRoundKey(map: map, kind: .standard, side: .right, symbol: nil, accessibility: "Unused", enabled: false) {}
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

    private func sessionRow(_ map: IRLMap, _ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(value).lineLimit(1).minimumScaleFactor(0.7)
        }
        .font(map.font(21))
    }

    private var noticeLines: [String] {
        var lines: [String] = []
        if let advice = app.conditions.thermalAdvice { lines.append(advice) }
        if let notice = flow.notice { lines.append(notice) }
        if reconstruction.downsampled { lines.append("Images were downsampled automatically because of memory limits.") }
        if reconstruction.stitchingIncomplete {
            lines.append("Not all images could be stitched together. The model may have gaps.")
        }
        let unusable = reconstruction.skippedSampleCount + reconstruction.invalidSampleCount
        if unusable > 0 { lines.append("\(unusable) images could not be used.") }
        return lines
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

    private func elapsed(at date: Date) -> String {
        guard let start = reconstruction.startedAt else { return "Unavailable" }
        return Format.duration(date.timeIntervalSince(start))
    }

}
