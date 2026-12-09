import RealityKit
import SwiftUI

/// The live scanner (reference 01): Apple's native ObjectCaptureView (camera feed, object box,
/// capture dial and coverage feedback) inside the IRL viewport, with real status around it.
struct ScannerView: View {
    @Environment(AppModel.self) private var app
    let flow: ScanFlowController
    @State private var confirmCancel = false

    private var capture: CaptureController { flow.capture }
    private var preset: ScanPreset { flow.project.preset }

    var body: some View {
        ZStack {
            IRLChassis {
                VStack(spacing: 8) {
                    IRLHeader(
                        tagLines: ["LIVE SCAN", preset.displayName.uppercased()],
                        leading: IRLHeaderAction(systemImage: "xmark", label: "Cancel scan") { confirmCancel = true }
                    )
                    IRLStepPills(steps: ["SETUP", "SCAN", "PROCESS"], active: 1)
                    statusStrip
                    viewport
                    instructionScreen
                    chips
                    deck
                }
                .padding(.vertical, 4)
            }

            if flow.showPassReview, let session = capture.session {
                PassReviewView(flow: flow, session: session)
                    .transition(.opacity)
            }

            if flow.phase == .finishingCapture || flow.phase == .cancelling {
                blockingOverlay
            }
        }
        .confirmationDialog("Discard this scan?", isPresented: $confirmCancel, titleVisibility: .visible) {
            Button("Discard Scan", role: .destructive) { flow.cancel() }
            Button("Keep Scanning", role: .cancel) {}
        } message: {
            Text("All images captured so far will be deleted.")
        }
    }

    // MARK: Status strip

    private var trackingStatus: IRLStatus {
        switch capture.stage {
        case .notStarted, .initializing:
            return IRLStatus(state: .off, label: "STARTING")
        case .failed:
            return IRLStatus(state: .error, label: "SENSOR ERROR")
        default:
            break
        }
        if capture.feedback.contains(where: { $0.severity == .blocking }) {
            return IRLStatus(state: .error, label: "CHECK SCENE")
        }
        if capture.tracking.guidance != nil {
            return IRLStatus(state: .warning, label: "TRACKING LIMITED")
        }
        if capture.isPaused {
            return IRLStatus(state: .warning, label: "PAUSED")
        }
        return IRLStatus(state: .ready, label: DeviceCapabilities.hasLiDAR ? "LIDAR READY" : "TRACKING OK")
    }

    private var statusStrip: some View {
        IRLLCD(padding: 10) {
            HStack(spacing: 10) {
                IRLIndicator(state: trackingStatus.state, label: trackingStatus.label, labelColor: IRLTheme.ink)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(IRLTheme.ink.opacity(0.6), lineWidth: 1))
                    .layoutPriority(1)
                divider
                HStack(spacing: 6) {
                    Text("PASS").font(IRLTheme.mono(.caption))
                    Text("\(flow.currentPass)/\(preset.recommendedPasses)")
                        .font(IRLTheme.mono(.headline, weight: .semibold))
                        .monospacedDigit()
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Pass \(flow.currentPass) of \(preset.recommendedPasses)")
                divider
                HStack(spacing: 6) {
                    Text("PHOTOS").font(IRLTheme.mono(.caption))
                    Text("\(capture.shotCount)")
                        .font(IRLTheme.mono(.headline, weight: .semibold))
                        .monospacedDigit()
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(capture.shotCount) photos taken")
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
    }

    private var divider: some View {
        Rectangle().fill(IRLTheme.ink.opacity(0.4)).frame(width: 1, height: 22).accessibilityHidden(true)
    }

    // MARK: Viewport

    private var viewport: some View {
        IRLViewport {
            ZStack {
                if let session = capture.session {
                    // The native view keeps its own bounding box, dial, gestures and colours.
                    ObjectCaptureView(session: session)
                        .accessibilityLabel("Camera view with object capture guidance")
                } else {
                    IRLTheme.navy
                    ProgressView().tint(IRLTheme.pale)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .layoutPriority(1)
    }

    // MARK: Instruction LCD

    private var instructionScreen: some View {
        IRLLCD(padding: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(capture.stage.title.uppercased() + (capture.stage == .capturing ? "…" : ""))
                        .font(IRLTheme.mono(.headline, weight: .semibold))
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    PassMeter(completed: flow.completedPasses, recommended: preset.recommendedPasses)
                }
                Text(primaryMessage)
                    .font(.footnote.weight(.medium))
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let secondary = secondaryMessage {
                    Label(secondary.text, systemImage: secondary.systemImage)
                        .font(.caption.weight(.medium))
                        .lineLimit(2)
                }
            }
            .animation(.easeOut(duration: 0.2), value: capture.feedback)
        }
    }

    /// Native feedback takes priority over the stage instruction, so problems are read first.
    private var primaryMessage: String {
        if let blocking = capture.feedback.first(where: { $0.severity == .blocking }) {
            return blocking.message
        }
        if let guidance = capture.tracking.guidance, capture.stage != .initializing, capture.stage != .notStarted {
            return guidance
        }
        return instruction
    }

    private var secondaryMessage: (text: String, systemImage: String)? {
        if let advice = app.conditions.thermalAdvice {
            return (advice, "thermometer.high")
        }
        if let item = capture.feedback.first(where: { $0.severity != .blocking }) {
            return (item.message, item.systemImage)
        }
        if let notice = flow.notice {
            return (notice, "info.circle")
        }
        if let message = capture.lastControlMessage {
            return (message, "info.circle")
        }
        if capture.isPaused {
            return ("Automatic capture is paused.", "pause.circle")
        }
        return nil
    }

    private var instruction: String {
        switch capture.stage {
        case .notStarted, .initializing:
            return "Starting the camera and LiDAR tracking…"
        case .ready:
            return "Point the camera at the object, centred in view, then press Detect."
        case .detecting:
            return "Check that the box encloses the whole object. Drag its edges or corners to adjust, then press Start."
        case .capturing:
            return preset.instruction(forPass: flow.currentPass)
        case .finishing:
            return "Saving the remaining images. Keep the app open."
        case .completed:
            return "Capture complete."
        case .failed(let message):
            return message
        }
    }

    // MARK: Chips

    private var chips: some View {
        HStack(spacing: 8) {
            chip(systemImage: "internaldrive", title: "STORAGE", value: "\(Format.bytes(app.storage.availableBytes)) FREE")
            chip(systemImage: "cube", title: "TARGET", value: preset.displayName.uppercased())
        }
    }

    private func chip(systemImage: String, title: String, value: String) -> some View {
        IRLPlate(padding: 9) {
            HStack(spacing: 8) {
                Image(systemName: systemImage)
                    .font(.system(size: 18))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(IRLTheme.mono(.caption2))
                    Text(value).font(IRLTheme.mono(.caption, weight: .semibold))
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                Spacer(minLength: 0)
            }
            .foregroundStyle(IRLTheme.pale)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Control deck

    private struct DeckKey {
        let title: String
        let systemImage: String
        let accessibility: String
        let enabled: Bool
        let action: () -> Void
    }

    private var deck: some View {
        IRLPlate(padding: 10) {
            HStack(alignment: .center) {
                sideKey(leftKey)
                Spacer(minLength: 8)
                centerKey
                Spacer(minLength: 8)
                sideKey(rightKey)
            }
            .padding(.horizontal, 8)
        }
        .overlay(alignment: .topLeading) { IRLScrew().offset(x: 6, y: 6) }
        .overlay(alignment: .topTrailing) { IRLScrew().offset(x: -6, y: 6) }
    }

    private var finishKey: DeckKey {
        DeckKey(title: "FINISH", systemImage: "checkmark", accessibility: "Finish with \(capture.shotCount) images",
                enabled: capture.shotCount > 0 && flow.phase == .capturing) { flow.finishCapture() }
    }

    private var leftKey: DeckKey? {
        switch capture.stage {
        case .detecting:
            return DeckKey(title: "RESET", systemImage: "arrow.counterclockwise", accessibility: "Reset bounding box",
                           enabled: true) { capture.resetDetection() }
        case .capturing:
            return DeckKey(title: "SHOT", systemImage: "camera.shutter.button", accessibility: "Take a photo manually",
                           enabled: capture.canRequestImageCapture) { capture.requestManualShot() }
        default:
            return nil
        }
    }

    private var rightKey: DeckKey? {
        switch capture.stage {
        case .ready, .detecting:
            // After a flip pass the session returns to detection; images already taken can still be finished.
            return capture.shotCount > 0 ? finishKey : nil
        case .capturing:
            return DeckKey(title: capture.isPaused ? "RESUME" : "PAUSE",
                           systemImage: capture.isPaused ? "play.fill" : "pause.fill",
                           accessibility: capture.isPaused ? "Resume automatic capture" : "Pause automatic capture",
                           enabled: true) { capture.isPaused ? capture.resume() : capture.pause() }
        default:
            return nil
        }
    }

    private var mainKey: DeckKey? {
        switch capture.stage {
        case .ready:
            return DeckKey(title: "DETECT", systemImage: "viewfinder", accessibility: "Detect object", enabled: true) {
                capture.startDetecting()
            }
        case .detecting:
            return DeckKey(title: "START", systemImage: "record.circle", accessibility: "Start capture", enabled: true) {
                capture.startCapturing()
            }
        case .capturing:
            return finishKey
        default:
            return nil
        }
    }

    @ViewBuilder
    private func sideKey(_ key: DeckKey?) -> some View {
        VStack(spacing: 4) {
            if let key {
                Button(action: key.action) {
                    Image(systemName: key.systemImage)
                }
                .buttonStyle(IRLRoundButtonStyle(diameter: 58))
                .disabled(!key.enabled)
                .accessibilityLabel(key.accessibility)
                keyLabel(key.title)
            } else {
                Color.clear.frame(width: 58, height: 58)
                keyLabel(" ")
            }
        }
        .frame(width: 76)
    }

    private var centerKey: some View {
        VStack(spacing: 4) {
            if let key = mainKey {
                Button(action: key.action) {
                    Image(systemName: key.systemImage)
                }
                .buttonStyle(IRLRoundButtonStyle(diameter: 88, selected: key.enabled))
                .disabled(!key.enabled)
                .accessibilityLabel(key.accessibility)
                .background(Circle().fill(IRLTheme.cyan.opacity(key.enabled ? 0.35 : 0)).blur(radius: 10).allowsHitTesting(false))
                keyLabel(key.title)
            } else {
                ZStack {
                    Circle().fill(IRLTheme.navy.opacity(0.4)).frame(width: 88, height: 88)
                    ProgressView().tint(IRLTheme.pale)
                }
                .accessibilityLabel(capture.stage.title)
                keyLabel(capture.stage.title.uppercased())
            }
        }
    }

    private func keyLabel(_ text: String) -> some View {
        Text(text)
            .font(IRLTheme.mono(.caption2, weight: .semibold))
            .foregroundStyle(IRLTheme.pale)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .accessibilityHidden(true)
    }

    private var blockingOverlay: some View {
        ZStack {
            IRLTheme.navy.opacity(0.85).ignoresSafeArea()
            IRLLCD(padding: 20) {
                VStack(spacing: 12) {
                    ProgressView().tint(IRLTheme.ink)
                    Text(flow.phase == .cancelling ? "DISCARDING SCAN…" : "SAVING IMAGES…")
                        .font(IRLTheme.mono(.headline, weight: .semibold))
                    Text("\(capture.shotCount) PHOTOS")
                        .font(IRLTheme.mono(.footnote))
                }
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 30)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Real pass progress: one segment per recommended pass, filled for each completed pass.
private struct PassMeter: View {
    let completed: Int
    let recommended: Int

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<max(recommended, completed, 1), id: \.self) { index in
                RoundedRectangle(cornerRadius: 1)
                    .fill(index < completed ? IRLTheme.ink : IRLTheme.ink.opacity(0.14))
                    .overlay(RoundedRectangle(cornerRadius: 1).stroke(IRLTheme.ink, lineWidth: 1))
                    .frame(width: 22, height: 12)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(completed) of \(recommended) passes complete")
    }
}

/// Shown when the native capture dial reports a completed orbit. The session is paused while
/// this is visible; the point cloud shows what has been captured so far.
struct PassReviewView: View {
    let flow: ScanFlowController
    let session: ObjectCaptureSession

    private var preset: ScanPreset { flow.project.preset }
    private var reachedRecommendation: Bool { flow.completedPasses >= preset.recommendedPasses }
    private var flipDiscouraged: Bool { flow.capture.feedback.contains { $0.id == "notFlippable" } }

    var body: some View {
        IRLChassis {
            ScrollView {
                VStack(spacing: 10) {
                    IRLLCD(padding: 12) {
                        IRLLCDTitle(text: "Pass \(flow.completedPasses) complete", trailing: "\(flow.capture.shotCount) PHOTOS",
                                    systemImage: "checkmark.square.fill")
                    }
                    IRLViewport {
                        ObjectCapturePointCloudView(session: session)
                            .showShotLocations(true)
                            .accessibilityLabel("Point cloud of the captured object with camera positions")
                    }
                    .frame(height: 300)
                    IRLLCD(padding: 14) {
                        VStack(alignment: .leading, spacing: 8) {
                            PassMeter(completed: flow.completedPasses, recommended: preset.recommendedPasses)
                            Text(reachedRecommendation
                                 ? "The \(preset.displayName) preset's \(preset.recommendedPasses) passes are done. Finish now, or add a pass to fill gaps."
                                 : "Next: " + preset.instruction(forPass: flow.currentPass + 1))
                                .font(.footnote.weight(.medium))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if reachedRecommendation {
                        Button { flow.finishCapture() } label: { Label("Finish & Reconstruct", systemImage: "checkmark") }
                            .buttonStyle(IRLHardwareButtonStyle(selected: true))
                        Button { flow.continueWithNewPass() } label: { Label("Add Another Pass", systemImage: "arrow.triangle.2.circlepath") }
                            .buttonStyle(IRLHardwareButtonStyle())
                    } else {
                        Button { flow.continueWithNewPass() } label: { Label("Start Pass \(flow.currentPass + 1)", systemImage: "arrow.triangle.2.circlepath") }
                            .buttonStyle(IRLHardwareButtonStyle(selected: true))
                        Button { flow.finishCapture() } label: { Label("Finish Early", systemImage: "checkmark") }
                            .buttonStyle(IRLHardwareButtonStyle())
                    }
                    if preset.offersFlipPass && !flipDiscouraged {
                        Button { flow.continueAfterFlip() } label: { Label("Flip Object & Scan Underside", systemImage: "arrow.uturn.down") }
                            .buttonStyle(IRLHardwareButtonStyle())
                    }
                    Button("Keep scanning this pass") { flow.keepScanningCurrentPass() }
                        .buttonStyle(IRLHardwareButtonStyle(compact: true))
                }
                .padding(.vertical, 8)
            }
            .scrollIndicators(.hidden)
        }
    }
}
