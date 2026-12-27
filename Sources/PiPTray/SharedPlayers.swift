import AppKit

final class SharedPlayers {
    private let log: ValidationLog
    private var trackers: [pid_t: BrowserPlayers] = [:]
    private var scanning = false
    private(set) var players: [BrowserPlayers.Player] = []
    var changed: (() -> Void)?

    init(log: ValidationLog) { self.log = log }

    func scan() {
        guard !scanning else { return }
        scanning = true
        defer { scanning = false }
        let processes = AXIsProcessTrusted() ? Browser.allCases.flatMap {
            NSRunningApplication.runningApplications(withBundleIdentifier: $0.rawValue)
        }.filter { $0.isFinishedLaunching && !$0.isTerminated }.map(\.processIdentifier) : []
        trackers = trackers.filter { processes.contains($0.key) }
        for pid in processes {
            if trackers[pid] == nil {
                let tracker = BrowserPlayers(pid: pid, log: log)
                tracker.changed = { [weak self] in self?.merge() }
                trackers[pid] = tracker
            }
            trackers[pid]?.scan()
        }
        merge(force: true)
    }

    private func merge(force: Bool = false) {
        guard !scanning || force else { return }
        let previous = players.map(\.number)
        let active = trackers.values.flatMap(\.players)
        let order = PiPIdentity.mergedOrder(previous: previous, current: active.map(\.number))
        let next = order.compactMap { id in active.first { $0.number == id } }
        let ownersChanged = players.map(\.pid) != next.map(\.pid)
        players = next
        if ownersChanged || previous != order { changed?() }
    }

    func snapshot() -> String { trackers.values.map { $0.snapshot() }.joined(separator: " | ") }
}
