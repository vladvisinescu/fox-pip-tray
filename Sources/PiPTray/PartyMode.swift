import AppKit
import ScreenCaptureKit

struct PartySource: Equatable {
    let id: CGWindowID
    let pid: pid_t
}

private final class PartyWindow: NSWindow {
    var onExit: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func cancelOperation(_ sender: Any?) { onExit?() }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.keyCode == 53 {
            onExit?()
            return
        }
        super.sendEvent(event)
    }
}

@MainActor
final class PartyMode {
    enum Failure {
        case permission
        case noVideo
    }

    private let window: PartyWindow
    private let canvas: PartyCanvas
    private let displayID: NSNumber?
    private let previousApp = NSWorkspace.shared.frontmostApplication
    private let onFinish: (Failure?) -> Void
    private var sources: [PartySource] = []
    private var requestedIDs: [CGWindowID] { sources.map(\.id) }
    private var failedIDs: Set<CGWindowID> = []
    private var captures: [CGWindowID: PartyCapture] = [:]
    private var readyIDs: Set<CGWindowID> = []
    private var refresh: Task<Void, Never>?
    private var timer: Timer?
    private var frameDeadline: TimeInterval?
    private var finished = false

    init(screen: NSScreen, onFinish: @escaping (Failure?) -> Void) {
        self.onFinish = onFinish
        displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        window = PartyWindow(contentRect: screen.frame, styleMask: [.borderless],
                             backing: .buffered, defer: false)
        window.title = "PiP Party Mode"
        window.isReleasedWhenClosed = false
        window.backgroundColor = .black
        // Firefox stops drawing fully occluded windows. Keep the overlay just below
        // full opacity so macOS continues to report the source PiP windows as visible.
        window.isOpaque = false
        window.alphaValue = 0.995
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        window.setFrame(screen.frame, display: false)
        canvas = PartyCanvas(frame: CGRect(origin: .zero, size: screen.frame.size))
        window.contentView = canvas
        window.onExit = { [weak self] in self?.finish() }

        let exit = NSButton(title: "Exit Party Mode  ·  Esc", target: self, action: #selector(exitParty))
        exit.keyEquivalent = "\u{1b}"
        exit.bezelStyle = .rounded
        exit.setAccessibilityLabel("Exit Party Mode")
        exit.appearance = NSAppearance(named: .darkAqua)
        exit.translatesAutoresizingMaskIntoConstraints = false
        canvas.addSubview(exit)
        NSLayoutConstraint.activate([
            exit.trailingAnchor.constraint(equalTo: canvas.safeAreaLayoutGuide.trailingAnchor, constant: -12),
            exit.bottomAnchor.constraint(equalTo: canvas.safeAreaLayoutGuide.bottomAnchor, constant: -12)
        ])
    }

    static func requestAccess() -> Bool {
        CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess()
    }

    func updateSources(_ next: [PartySource]) {
        guard !finished, next != sources else { return }
        for old in sources where !next.contains(old) {
            removeCapture(old.id)
            failedIDs.remove(old.id)
        }
        sources = next
        let ids = requestedIDs
        refresh?.cancel()
        failedIDs.formIntersection(ids)
        guard !ids.isEmpty else { finish(); return }
        syncCanvas()

        let missing = ids.filter { captures[$0] == nil && !failedIDs.contains($0) }
        guard !missing.isEmpty else { return }
        frameDeadline = nil
        refresh = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            await self.addCaptures(missing)
        }
    }

    private func addCaptures(_ ids: [CGWindowID]) async {
        let windows: [SCWindow]
        do {
            windows = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false).windows
        } catch {
            if !Task.isCancelled, captures.isEmpty {
                finish(CGPreflightScreenCaptureAccess() ? .noVideo : .permission)
            }
            return
        }
        guard !Task.isCancelled else { return }

        let candidates = windows.filter { window in
            guard ids.contains(window.windowID), let owner = window.owningApplication,
                  Browser(rawValue: owner.bundleIdentifier) != nil else { return false }
            return sources.contains(PartySource(id: window.windowID, pid: owner.processID))
        }
        for window in candidates {
            let capture = PartyCapture()
            do {
                try await capture.start(window: window)
                guard !Task.isCancelled else { await capture.stop(); return }
                captures[window.windowID] = capture
                startTimer()
            } catch {
                guard !Task.isCancelled else { return }
                failedIDs.insert(window.windowID)
            }
        }
        failedIDs.formUnion(ids.filter { captures[$0] == nil })
        if captures.isEmpty { finish(.noVideo) }
        else { frameDeadline = ProcessInfo.processInfo.systemUptime + 4 }
    }

    private func startTimer() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.drawFrames() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func drawFrames() {
        let stopped = captures.filter { $0.value.hasStopped }.map(\.key)
        for id in stopped {
            failedIDs.insert(id)
            removeCapture(id)
        }

        let frames = captures.compactMap { id, capture in capture.takeFrame().map { (id, $0) } }
        let previous = readyIDs
        readyIDs.formUnion(frames.map(\.0))
        for (id, frame) in frames { canvas.updateFrame(frame, for: id) }
        if !stopped.isEmpty || readyIDs != previous { syncCanvas() }

        if let frameDeadline, ProcessInfo.processInfo.systemUptime >= frameDeadline {
            self.frameDeadline = nil
            for id in Array(captures.keys) where !readyIDs.contains(id) {
                failedIDs.insert(id)
                removeCapture(id)
            }
            if captures.isEmpty {
                finish(window.isVisible ? nil : .noVideo)
                return
            }
        }
        if window.isVisible, captures.isEmpty, Set(requestedIDs).isSubset(of: failedIDs) {
            finish()
        } else if !window.isVisible, !readyIDs.isEmpty {
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
        }
    }

    private func syncCanvas() {
        canvas.setSources(requestedIDs.filter { readyIDs.contains($0) })
    }

    private func removeCapture(_ id: CGWindowID) {
        readyIDs.remove(id)
        if let capture = captures.removeValue(forKey: id) { Task { await capture.stop() } }
    }

    func screensChanged() {
        guard let screen = NSScreen.screens.first(where: {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber) == displayID
        }) else { finish(); return }
        window.setFrame(screen.frame, display: window.isVisible)
    }

    @objc private func exitParty() { finish() }

    func finish(_ failure: Failure? = nil) {
        guard !finished else { return }
        finished = true
        refresh?.cancel()
        refresh = nil
        timer?.invalidate()
        timer = nil
        for id in Array(captures.keys) { removeCapture(id) }
        let restoreFocus = window.isVisible && NSApp.isActive && failure == nil
        window.orderOut(nil)
        if restoreFocus, let previousApp, previousApp != NSRunningApplication.current {
            previousApp.activate()
        }
        onFinish(failure)
    }
}
