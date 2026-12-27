import AppKit
import ApplicationServices

final class BrowserPlayers {
    struct Player {
        let pid: pid_t
        var element: AXUIElement
        let number: Int
        let aspect: CGFloat
        var missingSince: TimeInterval?
    }

    private(set) var players: [Player] = []
    var changed: (() -> Void)?

    private let log: ValidationLog
    private var app: AXUIElement?
    let pid: pid_t
    private var requestedTree = false
    private var observer: AXObserver?
    private var creationOrder: [AXUIElement] = []
    private var destroyed: [AXUIElement] = []
    private var lastOrder = ""
    private var scanQueued = false
    private var burstPending = false

    init(pid: pid_t, log: ValidationLog) {
        self.pid = pid
        self.log = log
        connect(pid)
    }

    deinit { disconnectObserver() }

    func scan() {
        guard let app, let windows = PiPAccessibility.windows(for: app) else { return }
        let previous = players.map(\.number)
        let now = ProcessInfo.processInfo.systemUptime
        for index in players.indices.reversed() {
            let player = players[index]
            if destroyed.contains(where: { CFEqual($0, player.element) }) {
                players.remove(at: index)
            } else if let window = windows.first(where: { CFEqual($0.element, player.element) })
                        ?? windows.first(where: { $0.number == player.number }) {
                if !CFEqual(window.element, player.element) {
                    unwatch(player.element)
                    watch(window.element)
                }
                players[index].element = window.element
                players[index].missingSince = nil
            } else if let since = player.missingSince {
                // Both accessibility and the window server can temporarily omit windows
                // during display/Space changes. Keep the same slot while the window lives.
                if now - since > 0.85,
                   PiPAccessibility.appearsClosed(player.element)
                   || (PiPAccessibility.minimized(player.element) != true
                       && PiPAccessibility.serverContains(number: player.number, pid: pid) == false) {
                    unwatch(player.element)
                    players.remove(at: index)
                }
            } else {
                players[index].missingSince = now
            }
        }
        let removed = destroyed
        destroyed = []
        let knownNumbers = Set(players.map(\.number))
        let untracked = windows.filter { window in
            !removed.contains(where: { CFEqual($0, window.element) })
                && !players.contains { CFEqual($0.element, window.element) }
        }
        let unambiguous = untracked.compactMap { window -> (PiPWindow, Int)? in
            guard window.playerTitle else { return nil }
            let available = window.numbers.filter { !knownNumbers.contains($0) }
            guard available.count == 1, let number = available.first else { return nil }
            return (window, number)
        }
        let additions = unambiguous.filter { candidate in
            unambiguous.filter { $0.1 == candidate.1 }.count == 1
        }.sorted { lhs, rhs in
            let a = creationOrder.firstIndex { CFEqual($0, lhs.0.element) } ?? Int.max
            let b = creationOrder.firstIndex { CFEqual($0, rhs.0.element) } ?? Int.max
            if a != b { return a < b }
            return lhs.1 < rhs.1
        }
        for (window, number) in additions {
            // A unique floating window with the exact native PiP title is
            // enough to lay it out. Gecko exposes the controls later.
            let aspect = window.frame.width / window.frame.height
            guard aspect.isFinite, aspect > 0 else { continue }
            players.append(Player(pid: pid, element: window.element, number: number, aspect: aspect))
            watch(window.element)
            if log.enabled { log.write("added #\(number) \(PiPAccessibility.description(of: window))") }
        }
        creationOrder.removeAll { element in
            windows.contains { CFEqual($0.element, element) }
                || removed.contains { CFEqual($0, element) }
        }
        let current = players.map(\.number)
        if current != previous {
            let order = String(describing: current)
            if lastOrder != order {
                log.write("order=\(order) previous=\(previous)")
                lastOrder = order
            }
            changed?()
        }
        if !requestedTree, !players.isEmpty {
            requestedTree = true
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.players.isEmpty else { self?.requestedTree = false; return }
                _ = AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
            }
        }
    }

    func snapshot() -> String {
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "-"
        let focused = app.flatMap { PiPAccessibility.elementAttribute($0, kAXFocusedWindowAttribute) }
        let windows = app.flatMap(PiPAccessibility.windows(for:)) ?? []
        let focusKind = focused.map { focused in
            players.contains { CFEqual($0.element, focused) } ? "player" : "browser"
        } ?? "none"
        let browserFrames = windows.filter { !$0.playerTitle }.map(\.frame)
        let frames = players.map { ($0.number, PiPAccessibility.frame(of: $0.element)) }
        return "frontmost=\(front) pid=\(pid) focus=\(focusKind) browser=\(browserFrames) players=\(frames)"
    }

    // macOS may notify us before Gecko sets the PiP title or window level.
    // Coalesce duplicate notifications and retry briefly, keeping idle polling slow.
    private func queueScan(created: Bool) {
        if !scanQueued {
            scanQueued = true
            DispatchQueue.main.async { [weak self] in
                self?.scanQueued = false
                self?.scan()
            }
        }
        guard created, !burstPending else { return }
        burstPending = true
        log.write("window created pid=\(pid)")
        for delay in [0.04, 0.11, 0.21] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                if delay == 0.21 { self?.burstPending = false }
                self?.scan()
            }
        }
    }

    private func connect(_ pid: pid_t) {
        let app = AXUIElementCreateApplication(pid)
        self.app = app
        _ = AXUIElementSetMessagingTimeout(app, 0.20)
        let callback: AXObserverCallback = { _, element, notification, context in
            guard let context else { return }
            let tracker = Unmanaged<BrowserPlayers>.fromOpaque(context).takeUnretainedValue()
            let name = notification as String
            if name == kAXUIElementDestroyedNotification {
                tracker.destroyed.append(element)
            } else if name == kAXWindowCreatedNotification || name == kAXCreatedNotification {
                tracker.creationOrder.append(element)
                if tracker.creationOrder.count > 32 { tracker.creationOrder.removeFirst() }
            }
            tracker.queueScan(created: name != kAXUIElementDestroyedNotification)
        }
        var result: AXObserver?
        guard AXObserverCreate(pid, callback, &result) == .success, let result else { return }
        observer = result
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(result), .defaultMode)
        let context = Unmanaged.passUnretained(self).toOpaque()
        let created = AXObserverAddNotification(result, app, kAXWindowCreatedNotification as CFString, context)
        if created != .success {
            let fallback = AXObserverAddNotification(result, app, kAXCreatedNotification as CFString, context)
            log.write("AX notification result windowCreated=\(created.rawValue) created=\(fallback.rawValue)")
        }
    }

    private func disconnectObserver() {
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
            self.observer = nil
        }
    }

    private func watch(_ element: AXUIElement) {
        guard let observer else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        _ = AXObserverAddNotification(observer, element, kAXUIElementDestroyedNotification as CFString, context)
    }

    private func unwatch(_ element: AXUIElement) {
        guard let observer else { return }
        _ = AXObserverRemoveNotification(observer, element, kAXUIElementDestroyedNotification as CFString)
    }
}
