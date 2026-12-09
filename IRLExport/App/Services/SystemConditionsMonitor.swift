import Foundation
import Observation
import UIKit

/// Observes thermal state and memory warnings, and arbitrates the idle timer so the screen
/// stays awake only while some active operation has asked for it.
@MainActor
@Observable
final class SystemConditionsMonitor {
    private(set) var thermalState: ProcessInfo.ThermalState = ProcessInfo.processInfo.thermalState
    private(set) var lastMemoryWarning: Date?
    private(set) var memoryWarningCount = 0

    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    @ObservationIgnored private var keepAwakeReasons: Set<String> = []
    @ObservationIgnored private var backgroundTask: UIBackgroundTaskIdentifier = .invalid

    init() {
        tasks.append(Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: ProcessInfo.thermalStateDidChangeNotification) {
                self?.thermalState = ProcessInfo.processInfo.thermalState
            }
        })
        tasks.append(Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: UIApplication.didReceiveMemoryWarningNotification) {
                self?.lastMemoryWarning = Date()
                self?.memoryWarningCount += 1
            }
        })
    }

    var isThermallyConstrained: Bool { thermalState == .serious || thermalState == .critical }

    var thermalDescription: String {
        switch thermalState {
        case .nominal: return "Nominal"
        case .fair: return "Fair"
        case .serious: return "Serious"
        case .critical: return "Critical"
        @unknown default: return "Unknown"
        }
    }

    var thermalAdvice: String? {
        switch thermalState {
        case .serious:
            return "iPhone is hot. Processing may slow down. Remove the case and keep it out of direct sunlight."
        case .critical:
            return "iPhone is very hot. iOS may stop the camera or slow processing sharply. Let it cool before continuing."
        default:
            return nil
        }
    }

    // MARK: Idle timer

    func keepAwake(_ enabled: Bool, reason: String) {
        if enabled { keepAwakeReasons.insert(reason) } else { keepAwakeReasons.remove(reason) }
        UIApplication.shared.isIdleTimerDisabled = !keepAwakeReasons.isEmpty
    }

    func releaseAllKeepAwake() {
        keepAwakeReasons.removeAll()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    // MARK: Background grace period

    /// Asks iOS for a short grace period when the app is backgrounded mid-operation.
    /// iOS decides how long this lasts; long reconstructions are not guaranteed to finish.
    func beginBackgroundGrace(named name: String) {
        guard backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            Task { @MainActor in self?.endBackgroundGrace() }
        }
    }

    func endBackgroundGrace() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }
}
