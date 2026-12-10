import RealityKit
import SwiftUI

/// The live scanner: Apple's native ObjectCaptureView (camera feed, object box, capture dial and
/// coverage feedback) fills the device's big screen. Status is printed around it on the LCD.
struct ScannerView: View {
    @Environment(AppModel.self) private var app
    let flow: ScanFlowController
    @State private var confirmCancel = false
    @State private var reviewSelection: String?

    private var capture: CaptureController { flow.capture }
    private var preset: ScanPreset { flow.project.preset }
    private let kind = IRLChassisKind.scan

    var body: some View {
        IRLDevice(kind: kind) { map in
            topStrip(map)
            cameraArea(map)
            bottomStrip(map)
            keys(map)
        }
        .confirmationDialog("Discard this scan?", isPresented: $confirmCancel, titleVisibility: .visible) {
            Button("Discard Scan", role: .destructive) { flow.cancel() }
            Button("Keep Scanning", role: .cancel) {}
        } message: {
            Text("All images captured so far will be deleted.")
        }
    }

    private var isBlocked: Bool { flow.phase == .finishingCapture || flow.phase == .cancelling }
    private var isReviewing: Bool { flow.showPassReview && capture.session != nil && !isBlocked }

    // MARK: Top strip

    @ViewBuilder
    private func topStrip(_ map: IRLMap) -> some View {
        Button { confirmCancel = true } label: {
            Text("✕ EXIT")
                .font(map.font(22, bold: true))
                .foregroundStyle(LCD.ink)
                .padding(.horizontal, map.len(6))
                .overlay(Rectangle().stroke(LCD.ink, lineWidth: max(1, map.len(1.5))))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isBlocked)
        .accessibilityLabel("Cancel scan")
        .place(map.rect(124, 426, 260, 462))

        Text(trackingLabel)
            .font(map.font(20, bold: true))
            .foregroundStyle(LCD.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .place(map.rect(270, 426, 560, 462))

        Text("\(capture.shotCount) PHOTOS")
            .font(map.font(22))
            .foregroundStyle(LCD.ink)
            .monospacedDigit()
            .frame(maxWidth: .infinity, alignment: .trailing)
            .accessibilityLabel("\(capture.shotCount) photos taken")
            .place(map.rect(560, 426, 764, 462))
    }

    private var trackingLabel: String {
        switch capture.stage {
        case .notStarted, .initializing: return "○ STARTING"
        case .failed: return "✕ SENSOR ERROR"
        default: break
        }
        if capture.feedback.contains(where: { $0.severity == .blocking }) { return "! CHECK SCENE" }
        if capture.tracking.guidance != nil { return "! TRACKING LIMITED" }
        if capture.isPaused { return "‖ PAUSED" }
        return DeviceCapabilities.hasLiDAR ? "● LIDAR READY" : "● TRACKING OK"
    }

    // MARK: Camera

    @ViewBuilder
    private func cameraArea(_ map: IRLMap) -> some View {
        let camera = map.rect(118, 468, 770, 1352)
        let corner = map.len(10)
        if isBlocked {
            VStack(spacing: map.len(16)) {
                ProgressView().tint(LCD.ink)
                Text(flow.phase == .cancelling ? "DISCARDING SCAN…" : "SAVING IMAGES…").font(map.font(26, bold: true))
                Text("\(capture.shotCount) PHOTOS").font(map.font(21))
            }
            .foregroundStyle(LCD.ink)
            .place(camera)
        } else if isReviewing, let session = capture.session {
            let cloud = map.rect(118, 468, 770, 1000)
            ObjectCapturePointCloudView(session: session)
                .showShotLocations(true)
                .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
                .accessibilityLabel("Point cloud of the captured object with camera positions")
                .place(cloud)
            VStack(alignment: .leading, spacing: map.len(6)) {
                LCDTitleLine(map: map, title: "Pass \(flow.completedPasses) complete", trailing: "\(capture.shotCount) photos", size: 24)
                LCDMenuList(map: map, items: reviewItems, selection: $reviewSelection, textSize: 22)
            }
            .foregroundStyle(LCD.ink)
            .place(map.rect(124, 1012, 764, 1350))
        } else if let session = capture.session, canShowCameraView(session) {
            // The native view keeps its own bounding box, dial, gestures and colours.
            ObjectCaptureView(session: session)
                .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
                .accessibilityLabel("Camera view with object capture guidance")
                .place(camera)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: corner, style: .continuous).fill(Color.black.opacity(0.85))
                ProgressView().tint(.white)
            }
            .place(camera)
        }
    }

    /// ObjectCaptureView traps if it is created for a session that has already failed (for example
    /// when iOS refuses to start for lack of storage), so it is only built while the session is live.
    private func canShowCameraView(_ session: ObjectCaptureSession) -> Bool {
        // The session's own state is read directly: it can fail inside start() before our
        // mirrored stage catches up.
        switch session.state {
        case .failed, .completed: return false
        default: break
        }
        switch capture.stage {
        case .initializing, .ready, .detecting, .capturing, .finishing: return true
        case .notStarted, .completed, .failed: return false
        }
    }

    // MARK: Bottom strip

    @ViewBuilder
    private func bottomStrip(_ map: IRLMap) -> some View {
        HStack(spacing: map.len(10)) {
            Text(stageTitle)
                .font(map.font(22, bold: true))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer(minLength: map.len(6))
            Text("PASS \(flow.currentPass)/\(preset.recommendedPasses)").font(map.font(20))
            PassMeter(map: map, completed: flow.completedPasses, recommended: preset.recommendedPasses)
        }
        .foregroundStyle(LCD.ink)
        .place(map.rect(124, 1360, 764, 1392))

        Text(message)
            .font(map.font(17))
            .foregroundStyle(LCD.ink)
            .lineLimit(2)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .animation(.easeOut(duration: 0.2), value: message)
            .place(map.rect(124, 1396, 764, 1440))
    }

    private var stageTitle: String {
        if isReviewing { return "PASS REVIEW" }
        return capture.stage.title.uppercased() + (capture.stage == .capturing ? "…" : "")
    }

    /// Problems come first, then the instruction for the current stage.
    private var message: String {
        if isReviewing {
            return reachedRecommendation
                ? "THE \(preset.recommendedPasses) PASSES ARE DONE. FINISH NOW, OR ADD A PASS TO FILL GAPS."
                : "NEXT: " + preset.instruction(forPass: flow.currentPass + 1).uppercased()
        }
        if let blocking = capture.feedback.first(where: { $0.severity == .blocking }) {
            return blocking.message.uppercased()
        }
        if let guidance = capture.tracking.guidance, capture.stage != .initializing, capture.stage != .notStarted {
            return guidance.uppercased()
        }
        if let advice = app.conditions.thermalAdvice { return advice.uppercased() }
        if let item = capture.feedback.first(where: { $0.severity != .blocking }) { return item.message.uppercased() }
        if let notice = flow.notice { return notice.uppercased() }
        if let control = capture.lastControlMessage { return control.uppercased() }
        return instruction.uppercased()
    }

    private var instruction: String {
        switch capture.stage {
        case .notStarted, .initializing:
            return "Starting the camera and LiDAR tracking…"
        case .ready:
            return "Centre the object in view, then press Detect."
        case .detecting:
            return "Make sure the box holds the whole object. Drag its edges to adjust, then press Start."
        case .capturing:
            return capture.isPaused ? "Automatic capture is paused." : preset.instruction(forPass: flow.currentPass)
        case .finishing:
            return "Saving the remaining images. Keep the app open."
        case .completed:
            return "Capture complete."
        case .failed(let message):
            return message
        }
    }

    // MARK: Keys

    private struct DeckKey {
        let title: String
        let symbol: String
        let accessibility: String
        let enabled: Bool
        let action: () -> Void
    }

    @ViewBuilder
    private func keys(_ map: IRLMap) -> some View {
        if isReviewing {
            let primary = reviewPrimary
            IRLRoundKey(map: map, kind: kind, side: .left, symbol: nil, accessibility: "Unused", enabled: false) {}
            IRLPillKey(map: map, kind: kind, title: primary.title, action: primary.action)
            IRLRoundKey(map: map, kind: kind, side: .right, symbol: nil, accessibility: "Unused", enabled: false) {}
        } else {
            sideKey(map, .left, leftKey)
            if let key = mainKey {
                IRLPillKey(map: map, kind: kind, title: key.title, enabled: key.enabled && !isBlocked, action: key.action)
            } else {
                IRLPillKey(map: map, kind: kind, title: "WAIT…", enabled: false) {}
            }
            sideKey(map, .right, rightKey)
        }
    }

    private func sideKey(_ map: IRLMap, _ side: IRLRoundKey.Side, _ key: DeckKey?) -> IRLRoundKey {
        IRLRoundKey(map: map, kind: kind, side: side, symbol: key?.symbol, accessibility: key?.accessibility ?? "Unused",
                    enabled: (key?.enabled ?? false) && !isBlocked, action: key?.action ?? {})
    }

    private var finishKey: DeckKey {
        DeckKey(title: "FINISH  ✓", symbol: "checkmark", accessibility: "Finish with \(capture.shotCount) images",
                enabled: capture.shotCount > 0 && flow.phase == .capturing) { flow.finishCapture() }
    }

    private var leftKey: DeckKey? {
        switch capture.stage {
        case .detecting:
            return DeckKey(title: "RESET", symbol: "arrow.counterclockwise", accessibility: "Reset bounding box", enabled: true) {
                capture.resetDetection()
            }
        case .capturing:
            return DeckKey(title: "SHOT", symbol: "camera.fill", accessibility: "Take a photo manually",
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
                           symbol: capture.isPaused ? "play.fill" : "pause.fill",
                           accessibility: capture.isPaused ? "Resume automatic capture" : "Pause automatic capture",
                           enabled: true) { capture.isPaused ? capture.resume() : capture.pause() }
        default:
            return nil
        }
    }

    private var mainKey: DeckKey? {
        switch capture.stage {
        case .ready:
            return DeckKey(title: "DETECT  ▶", symbol: "viewfinder", accessibility: "Detect object", enabled: true) {
                capture.startDetecting()
            }
        case .detecting:
            return DeckKey(title: "START  ●", symbol: "record.circle", accessibility: "Start capture", enabled: true) {
                capture.startCapturing()
            }
        case .capturing:
            return finishKey
        default:
            return nil
        }
    }

    // MARK: Pass review

    private var reachedRecommendation: Bool { flow.completedPasses >= preset.recommendedPasses }
    private var flipDiscouraged: Bool { capture.feedback.contains { $0.id == "notFlippable" } }

    private var reviewPrimary: (title: String, action: () -> Void) {
        if reachedRecommendation {
            return ("FINISH  ✓", { flow.finishCapture() })
        }
        return ("PASS \(flow.currentPass + 1)  ▶", { flow.continueWithNewPass() })
    }

    private var reviewItems: [LCDMenuItem] {
        var items: [LCDMenuItem] = []
        if reachedRecommendation {
            items.append(LCDMenuItem(id: "finish", title: "Finish & build", action: { flow.finishCapture() }))
            items.append(LCDMenuItem(id: "pass", title: "Add another pass", action: { flow.continueWithNewPass() }))
        } else {
            items.append(LCDMenuItem(id: "pass", title: "Start pass \(flow.currentPass + 1)", action: { flow.continueWithNewPass() }))
            items.append(LCDMenuItem(id: "finish", title: "Finish early", action: { flow.finishCapture() }))
        }
        if preset.offersFlipPass && !flipDiscouraged {
            items.append(LCDMenuItem(id: "flip", title: "Flip & scan underside", action: { flow.continueAfterFlip() }))
        }
        items.append(LCDMenuItem(id: "keep", title: "Keep scanning this pass", action: { flow.keepScanningCurrentPass() }))
        return items
    }
}

/// Real pass progress: one segment per recommended pass, filled for each completed pass.
private struct PassMeter: View {
    let map: IRLMap
    let completed: Int
    let recommended: Int

    var body: some View {
        HStack(spacing: map.len(4)) {
            ForEach(0..<max(recommended, completed, 1), id: \.self) { index in
                Rectangle()
                    .fill(index < completed ? LCD.ink : Color.clear)
                    .overlay(Rectangle().stroke(LCD.ink, lineWidth: max(1, map.len(1.5))))
                    .frame(width: map.len(26), height: map.len(18))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(completed) of \(recommended) passes complete")
    }
}
