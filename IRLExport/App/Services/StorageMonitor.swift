import Foundation
import Observation

/// Reports free space on the app's volume using the "important usage" capacity, which is what
/// iOS is prepared to free up for the foreground app and is the right figure for capture decisions.
@MainActor
@Observable
final class StorageMonitor {
    private(set) var availableBytes: Int64?
    private(set) var totalBytes: Int64?
    private(set) var lastUpdated: Date?

    @ObservationIgnored private var pollingTask: Task<Void, Never>?
    private let probeURL: URL

    init(probeURL: URL = URL.applicationSupportDirectory) {
        self.probeURL = probeURL
        refresh()
    }

    func refresh() {
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]
        // Probe the home directory if Application Support does not exist yet.
        let url = FileManager.default.fileExists(atPath: probeURL.path) ? probeURL : URL.homeDirectory
        if let values = try? url.resourceValues(forKeys: keys) {
            availableBytes = values.volumeAvailableCapacityForImportantUsage
            totalBytes = values.volumeTotalCapacity.map { Int64($0) }
        } else {
            availableBytes = nil
            totalBytes = nil
        }
        lastUpdated = Date()
    }

    /// Polls while a capture or reconstruction is running. Only one poller runs at a time.
    func startPolling(every interval: Duration = .seconds(5)) {
        pollingTask?.cancel()
        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.refresh()
                try? await Task.sleep(for: interval)
            }
        }
    }

    func stopPolling() {
        pollingTask?.cancel()
        pollingTask = nil
        refresh()
    }

    var usedFraction: Double? {
        guard let availableBytes, let totalBytes, totalBytes > 0 else { return nil }
        return min(1, max(0, 1 - Double(availableBytes) / Double(totalBytes)))
    }
}
