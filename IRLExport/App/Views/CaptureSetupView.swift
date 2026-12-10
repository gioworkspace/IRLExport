import SwiftUI

/// Scan setup on the device: settings on the main screen, tips on the lower screen.
struct CaptureSetupView: View {
    @Environment(AppModel.self) private var app
    @Environment(Navigator.self) private var navigator
    @Environment(\.dismiss) private var dismiss
    var onStarted: () -> Void

    @State private var name = ""
    @State private var preset: ScanPreset = .gameProp
    @State private var errorMessage: String?
    @State private var isStarting = false
    @State private var isRenaming = false
    @State private var renameText = ""
    @State private var selection: String? = "name"

    var body: some View {
        IRLDevice(kind: .standard) { map in
            LCDScreen(map: map, glass: map.mainGlass(.standard)) {
                LCDTitleLine(map: map, title: "New scan", trailing: "Step 1/3")
                LCDMenuList(map: map, items: settingsItems, selection: $selection, textSize: 22)
                Text("SETUP ▸ SCAN ▸ BUILD").font(map.font(18)).padding(.top, map.len(4))
            }
            LCDScreen(map: map, glass: map.lowerGlass, inset: 22) {
                LCDTitleLine(map: map, title: "Before you start", size: 24)
                ScrollView {
                    VStack(alignment: .leading, spacing: map.len(10)) {
                        ForEach(warnings, id: \.self) { line in
                            Text("! " + line).font(map.font(19, bold: true)).fixedSize(horizontal: false, vertical: true)
                        }
                        ForEach(Self.instructions, id: \.self) { line in
                            Text("• " + line).font(map.font(19)).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.top, map.len(10))
                }
                .scrollIndicators(.hidden)
            }

            IRLRoundKey(map: map, kind: .standard, side: .left, symbol: "chevron.left", accessibility: "Back") { dismiss() }
            IRLPillKey(map: map, kind: .standard, title: isStarting ? "STARTING…" : "START  ▶", enabled: canBegin) {
                Task { await begin() }
            }
            IRLRoundKey(map: map, kind: .standard, side: .right, symbol: "gearshape.fill", accessibility: "Settings") {
                navigator.push(.settings)
            }
            IRLDPadKeys(
                map: map,
                onUp: { selection = LCDMenuList.move(settingsItems, from: selection, by: -1) },
                onDown: { selection = LCDMenuList.move(settingsItems, from: selection, by: 1) },
                onLeft: { LCDMenuList.adjust(settingsItems, selection, by: -1) },
                onRight: { LCDMenuList.adjust(settingsItems, selection, by: 1) },
                onCenter: { LCDMenuList.activate(settingsItems, selection) }
            )
        }
        .onAppear {
            preset = app.preferences.defaultPreset
            if name.isEmpty {
                name = "Scan " + Date().formatted(.dateTime.year().month(.twoDigits).day(.twoDigits).hour().minute())
            }
        }
        .alert("Object name", isPresented: $isRenaming) {
            TextField("Name", text: $renameText)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
            Button("Save") { name = renameText }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Used for the model's file name.")
        }
        .alert("Cannot start scan", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: Main screen

    private var settingsItems: [LCDMenuItem] {
        let thresholds = app.preferences.storageProfile.thresholds
        let tight = StorageBudget.isTight(available: app.storage.availableBytes)
        return [
            LCDMenuItem(id: "name", title: "Name", value: nameValidation == nil ? FileNameSanitizer.fileBaseName(for: name) : "INVALID",
                        action: { renameText = name; isRenaming = true }),
            LCDMenuItem(id: "preset", title: "Preset", value: preset.displayName, adjust: { cyclePreset(by: $0) }),
            .info("Passes", "\(preset.recommendedPasses)\(preset.offersFlipPass ? " + FLIP" : "")"),
            .info("LiDAR", DeviceCapabilities.hasLiDAR ? "READY" : "NOT FOUND"),
            .info("Free space", Format.bytes(app.storage.availableBytes) + (storageVerdict.isSufficient ? (tight ? "  !" : "") : "  ✕")),
            .info("Needed", Format.bytes(thresholds.captureMinimum)),
            .info("Detail", "REDUCED · USDZ"),
        ]
    }

    private func cyclePreset(by offset: Int) {
        let all = ScanPreset.allCases
        guard let index = all.firstIndex(of: preset) else { return }
        preset = all[(index + offset + all.count) % all.count]
    }

    private var warnings: [String] {
        var lines: [String] = []
        if !DeviceCapabilities.objectCaptureSupported {
            lines.append("THIS DEVICE CANNOT SCAN. A LIDAR IPHONE PRO OR IPAD PRO IS REQUIRED.")
        }
        if app.hasBusyFlow {
            lines.append("ANOTHER SCAN OR RECONSTRUCTION IS STILL RUNNING.")
        }
        if case let .insufficient(available, required) = storageVerdict {
            lines.append("FREE AT LEAST \(Format.bytes(required - available)) MORE, OR PICK A SMALLER STORAGE PROFILE IN SETTINGS.")
        } else if StorageBudget.isTight(available: app.storage.availableBytes) {
            lines.append("LOW SPACE: KEEP THIS SCAN SHORT. THE SCAN STOPS SAFELY IF SPACE RUNS OUT.")
        }
        if let nameValidation {
            lines.append(nameValidation.uppercased())
        }
        return lines
    }

    private static let instructions = [
        "BRIGHT, EVEN LIGHT. NO HARSH SHADOWS OR SPOTLIGHTS.",
        "MATTE SURFACE WITH ROOM TO WALK ALL THE WAY ROUND.",
        "BEST: 10 CM TO 2 M OBJECTS WITH VISIBLE TEXTURE. SHINY, CLEAR OR THIN THINGS SCAN POORLY.",
        "DON'T MOVE THE OBJECT DURING A PASS. FLIP IT ONLY WHEN ASKED.",
        "MOVE SLOWLY AND KEEP THE OBJECT IN THE BOX. PHOTOS ARE TAKEN AUTOMATICALLY.",
        "KEEP THE APP OPEN WHILE IT BUILDS. PLUG IN IF THE BATTERY IS LOW.",
    ]

    // MARK: Logic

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
