import AppKit
import ApplicationServices
import SwiftUI

final class TrayPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class Grip: NSView {
    let movesTray: Bool
    var started: ((NSPoint) -> Void)?
    var moved: ((NSPoint) -> Void)?
    var finished: (() -> Void)?

    init(movesTray: Bool) {
        self.movesTray = movesTray
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(movesTray ? "Drag tray" : "Resize tray")
        toolTip = movesTray ? "Drag tray" : "Drag left or right to resize"
    }

    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() {
        addCursorRect(bounds, cursor: movesTray ? .openHand : .resizeLeftRight)
    }

    override var mouseDownCanMoveWindow: Bool { false }

    private func screenPoint(for event: NSEvent) -> NSPoint {
        if let location = event.cgEvent?.location, let primary = NSScreen.screens.first {
            return NSPoint(x: location.x, y: primary.frame.maxY - location.y)
        }
        return window?.convertPoint(toScreen: event.locationInWindow) ?? NSEvent.mouseLocation
    }

    override func mouseDown(with event: NSEvent) { started?(screenPoint(for: event)) }
    override func mouseDragged(with event: NSEvent) { moved?(screenPoint(for: event)) }
    override func mouseUp(with event: NSEvent) { finished?() }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let symbol = movesTray ? "line.3.horizontal" : "arrow.left.and.right"
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        guard let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else { return }
        let target = NSRect(x: (bounds.width - image.size.width) / 2,
                            y: (bounds.height - image.size.height) / 2,
                            width: image.size.width, height: image.size.height)
        NSColor.secondaryLabelColor.set()
        image.draw(in: target)
    }
}

final class FirstClickButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class TrayController: NSObject, NSApplicationDelegate {
    private struct HiddenPreview {
        let element: AXUIElement
        let originalOrigin: CGPoint?
    }

    private struct Gesture {
        let kind: String
        let point: NSPoint
        let anchor: NSPoint
        let height: CGFloat
        let rowRatio: CGFloat
        let before: String
    }

    private let panel = TrayPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                  backing: .buffered, defer: false)
    private let log = ValidationLog()
    private lazy var tray = SharedPlayers(log: log)
    private let settings = TraySettings()
    private let drag = Grip(movesTray: true)
    private let resize = Grip(movesTray: false)
    private let compactButton = FirstClickButton(title: "Compact", target: nil, action: nil)
    private let muteButton = FirstClickButton(title: "Mute All", target: nil, action: nil)
    private let pauseButton = FirstClickButton(title: "Pause All", target: nil, action: nil)
    private let minimizeButton = FirstClickButton(title: "Minimize", target: nil, action: nil)
    private let partyButton = FirstClickButton(title: "Party Mode", target: nil, action: nil)
    private var partyMode: PartyMode?
    private var verified: [Int: AXUIElement] = [:]
    private var refreshGeneration = 0
    private let settingsButton = FirstClickButton()
    private var welcomeWindow: NSWindow?
    private var settingsWindow: NSWindow?
    private var statusItem: NSStatusItem!
    private var timer: Timer?
    private var workspaceObserver: NSObjectProtocol?
    private var anchor: NSPoint?
    private var dragScreen: NSScreen?
    private var normalHeight: CGFloat = 216
    private var compact = false
    private var minimumBarWidth = TrayLayout.minimumBarWidth
    private var videosMinimized = false
    private var hiddenByTray: [Int: HiddenPreview] = [:]
    private var visibilityRevision = 0
    private var gesture: Gesture?
    private var layout: TrayLayout?
    private var targets: [CGRect] = []
    private var usableAX = CGRect.zero
    private var liveWork: DispatchWorkItem?
    private var settleRevision = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupPanel()
        setupMenu()
        settings.changed = { [weak self] in self?.relayout() }
        tray.changed = { [weak self] in self?.playersChanged() }
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        log.write("launch trusted=\(AXIsProcessTrusted()) screens=\(screenDescription())")
        if log.enabled {
            workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
            ) { [weak self] notification in
                guard let running = notification.userInfo?[NSWorkspace.applicationUserInfoKey]
                        as? NSRunningApplication else { return }
                MainActor.assumeIsolated { self?.log.write("frontmost=\(running.bundleIdentifier ?? "-")") }
            }
        }
        if !UserDefaults.standard.bool(forKey: "completedWelcome") || !AXIsProcessTrusted() {
            showWelcome()
        }
        tray.scan()
        let timer = Timer(timeInterval: 0.30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tray.scan() }
        }
        RunLoop.main.add(timer, forMode: .default)
        self.timer = timer
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.panel.isVisible, self.gesture == nil else { return }
                self.refreshPlaybackButtons()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        partyMode?.finish()
        restoreMinimizedPlayers()
    }

    private func setupPanel() {
        panel.title = "Fox PiP Tray"
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        let material = NSVisualEffectView()
        material.material = .hudWindow
        material.blendingMode = .behindWindow
        material.state = .active
        material.wantsLayer = true
        material.layer?.cornerRadius = 11
        material.layer?.masksToBounds = true
        panel.contentView = material
        let label = NSTextField(labelWithString: "Fox PiP Tray")
        label.font = .systemFont(ofSize: 12, weight: .semibold)
        let actions: [(FirstClickButton, Selector, String?)] = [
            (compactButton, #selector(toggleCompact), "Restore"),
            (muteButton, #selector(toggleMute), "Unmute All"),
            (pauseButton, #selector(togglePause), "Play All"),
            (minimizeButton, #selector(toggleMinimize), "Show Videos"),
            (partyButton, #selector(togglePartyMode), "Exit Party"),
            (settingsButton, #selector(showSettings), nil)
        ]
        settingsButton.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: "Settings")
        settingsButton.setAccessibilityLabel("Settings")
        settingsButton.toolTip = "Settings"
        partyButton.toolTip = "Fill this display with the live Picture-in-Picture videos"
        partyButton.isEnabled = false
        minimizeButton.toolTip = "Hide the video previews and keep the toolbar"
        let buttons = NSStackView()
        buttons.orientation = .horizontal
        buttons.alignment = .centerY
        buttons.spacing = 5
        var buttonsWidth: CGFloat = 0
        for (button, action, alternate) in actions {
            button.target = self
            button.action = action
            button.bezelStyle = .rounded
            button.controlSize = .small
            let title = button.title
            var width = button.fittingSize.width
            if let alternate {
                button.title = alternate
                width = max(width, button.fittingSize.width)
                button.title = title
            }
            width = max(24, width.rounded(.up))
            buttons.addArrangedSubview(button)
            button.widthAnchor.constraint(equalToConstant: width).isActive = true
            buttonsWidth += width
        }
        buttonsWidth += buttons.spacing * CGFloat(actions.count - 1)
        minimumBarWidth = (68 + label.intrinsicContentSize.width + 8 + buttonsWidth + 8).rounded(.up)
        for control in [drag, resize, label, buttons] as [NSView] {
            control.translatesAutoresizingMaskIntoConstraints = false
            material.addSubview(control)
        }
        NSLayoutConstraint.activate([
            resize.leadingAnchor.constraint(equalTo: material.leadingAnchor, constant: 3),
            resize.centerYAnchor.constraint(equalTo: material.centerYAnchor),
            resize.widthAnchor.constraint(equalToConstant: 31),
            resize.heightAnchor.constraint(equalTo: material.heightAnchor),
            drag.leadingAnchor.constraint(equalTo: resize.trailingAnchor),
            drag.centerYAnchor.constraint(equalTo: material.centerYAnchor),
            drag.widthAnchor.constraint(equalToConstant: 30),
            drag.heightAnchor.constraint(equalTo: material.heightAnchor),
            label.leadingAnchor.constraint(equalTo: drag.trailingAnchor, constant: 4),
            label.centerYAnchor.constraint(equalTo: material.centerYAnchor),
            buttons.leadingAnchor.constraint(greaterThanOrEqualTo: label.trailingAnchor, constant: 8),
            buttons.trailingAnchor.constraint(equalTo: material.trailingAnchor, constant: -8),
            buttons.centerYAnchor.constraint(equalTo: material.centerYAnchor)
        ])

        drag.started = { [weak self] in self?.beginGesture("drag", point: $0) }
        resize.started = { [weak self] in self?.beginGesture("resize", point: $0) }
        for grip in [drag, resize] {
            grip.moved = { [weak self] in self?.updateGesture($0) }
            grip.finished = { [weak self] in self?.endGesture() }
        }
    }

    private func setupMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "pip", accessibilityDescription: "Fox PiP Tray")
        let menu = NSMenu()
        menu.addItem(withTitle: "Setup Guide…", action: #selector(showWelcome), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",").target = self
        menu.addItem(withTitle: "Enable Accessibility…", action: #selector(requestAccess), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Fox PiP Tray", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu
    }

    @objc private func requestAccess() {
        if !AXIsProcessTrusted() {
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func showWelcome() {
        if welcomeWindow == nil {
            let view = WelcomeView(requestAccess: { [weak self] in self?.requestAccess() }) { [weak self] in
                UserDefaults.standard.set(true, forKey: "completedWelcome")
                self?.welcomeWindow?.close()
            }
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.styleMask = [.titled, .closable]
            window.title = "Fox PiP Tray Setup"
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isReleasedWhenClosed = false
            window.center()
            welcomeWindow = window
        }
        NSApp.activate()
        welcomeWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func showSettings() {
        if settingsWindow == nil {
            let hosting = NSHostingController(rootView: TraySettingsView(settings: settings))
            let window = NSWindow(contentViewController: hosting)
            window.title = "Fox PiP Tray Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func screensChanged() {
        dragScreen = nil
        partyMode?.screensChanged()
        log.write("displays \(screenDescription())")
        if videosMinimized { minimizePlayers() }
        relayout()
    }

    private func screenDescription() -> String {
        String(describing: NSScreen.screens.map { ($0.localizedName, $0.visibleFrame) })
    }

    private func screen(at point: NSPoint) -> NSScreen? {
        NSScreen.screens.first { $0.frame.contains(point) }
    }

    private func nearestScreen(to point: NSPoint) -> NSScreen? {
        func distance(to rect: CGRect) -> CGFloat {
            let dx = max(rect.minX - point.x, 0, point.x - rect.maxX)
            let dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
            return dx * dx + dy * dy
        }
        return NSScreen.screens.min { distance(to: $0.frame) < distance(to: $1.frame) }
    }

    private func relayout() {
        guard updateLayout() else { return }
        if gesture == nil { settle() } else { scheduleLiveWrite() }
    }

    @discardableResult private func updateLayout() -> Bool {
        guard !tray.players.isEmpty || videosMinimized, let primary = NSScreen.screens.first else {
            panel.orderOut(nil)
            layout = nil
            targets = []
            settleRevision += 1
            return false
        }
        let display = dragScreen ?? anchor.flatMap(nearestScreen) ?? NSScreen.main ?? primary
        let visible = display.visibleFrame
        let proposed = anchor ?? NSPoint(x: visible.maxX - TrayLayout.margin,
                                         y: visible.minY + TrayLayout.margin)
        let next = TrayLayout(ratios: tray.players.map(\.aspect), rules: settings.rules,
                              area: visible, proposedAnchor: proposed,
                              normalHeight: normalHeight, compact: compact, minimumBarWidth: minimumBarWidth)
        layout = next
        targets = next.frames.map { TrayLayout.accessibilityFrame($0, primaryTop: primary.frame.maxY) }
        usableAX = TrayLayout.accessibilityFrame(visible, primaryTop: primary.frame.maxY)
        if gesture == nil { anchor = next.anchor }
        panel.setFrame(next.bar, display: true)
        if !panel.isVisible { panel.orderFrontRegardless() }
        return true
    }

    private func scheduleLiveWrite() {
        guard liveWork == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.liveWork = nil
            self.writeFrames()
        }
        liveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0 / 30, execute: work)
    }

    private func settle(action: String? = nil, before: String = "") {
        liveWork?.cancel()
        liveWork = nil
        settleRevision += 1
        let revision = settleRevision
        let started = ProcessInfo.processInfo.systemUptime
        let targetDescription = String(describing: targets)
        if let action { log.write("\(action) before \(before) targets=\(targetDescription)") }
        writeFrames()
        // Firefox and AppKit can acknowledge a write while old geometry is still visible.
        // Re-read and repair the current intent after the final input, with bounded retries.
        for delay in [0.04, 0.12, 0.30, 0.60, 1.00, 1.45] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.settleRevision == revision, self.gesture == nil else { return }
                let match = self.writeFrames()
                if (match || delay == 1.45), let action {
                    let elapsed = Int((ProcessInfo.processInfo.systemUptime - started) * 1000)
                    self.log.write("\(action) settled match=\(match) ms=\(elapsed) \(self.snapshot())")
                }
                // A match on the first read can precede a late native resize still in flight.
                if match && delay >= 0.60 { self.settleRevision += 1 }
            }
        }
    }

    @discardableResult private func writeFrames() -> Bool {
        guard !videosMinimized else { return true }
        guard !targets.isEmpty else { return false }
        let passStart = ProcessInfo.processInfo.systemUptime
        var matched = true
        for (player, target) in zip(tray.players, targets) {
            let element = player.element
            if PiPAccessibility.minimized(element) == true { continue }
            guard let current = PiPAccessibility.frame(of: element) else {
                matched = false
                continue
            }
            if PiPAccessibility.isFullscreen(element) { continue }
            let sizeMatches = abs(current.width - target.width) <= 2 && abs(current.height - target.height) <= 2
            let origin = sizeMatches ? target.origin
                : TrayLayout.stagingOrigin(actual: current, target: target, usable: usableAX)
            let positionMatches = abs(current.minX - origin.x) <= 1 && abs(current.minY - origin.y) <= 1
            if !positionMatches || !sizeMatches { matched = false }
            if !positionMatches {
                let moved = PiPAccessibility.move(element, to: origin)
                if moved != .success { log.write("AX move result=\(moved.rawValue) window=\(player.number)") }
            }
            if !sizeMatches {
                let resized = PiPAccessibility.resize(element, to: target.size)
                if resized != .success { log.write("AX resize result=\(resized.rawValue) window=\(player.number)") }
            }
        }
        let elapsed = Int((ProcessInfo.processInfo.systemUptime - passStart) * 1000)
        if !matched, log.enabled { log.write("AX pass ms=\(elapsed) count=\(targets.count)") }
        return matched
    }

    private func snapshot() -> String {
        guard log.enabled else { return "" }
        return "\(tray.snapshot()) panel=\(panel.frame)"
    }

    private func beginGesture(_ kind: String, point: NSPoint) {
        guard let layout else { return }
        settleRevision += 1
        gesture = Gesture(kind: kind, point: point, anchor: layout.anchor, height: normalHeight,
                          rowRatio: layout.widestRowRatio, before: snapshot())
    }

    private func updateGesture(_ point: NSPoint) {
        guard let gesture else { return }
        let dx = point.x - gesture.point.x
        let dy = point.y - gesture.point.y
        if gesture.kind == "drag" {
            dragScreen = screen(at: point) ?? dragScreen
            anchor = NSPoint(x: gesture.anchor.x + dx, y: gesture.anchor.y + dy)
        } else {
            let factor = compact ? 0.72 : 1
            normalHeight = min(540, max(120, gesture.height - dx / gesture.rowRatio / factor))
        }
        if updateLayout() { scheduleLiveWrite() }
    }

    private func endGesture() {
        guard let gesture else { return }
        self.gesture = nil
        anchor = layout?.anchor ?? anchor
        dragScreen = nil
        if updateLayout() { settle(action: gesture.kind, before: gesture.before) }
    }

    @objc private func toggleCompact() {
        let before = snapshot()
        compact.toggle()
        compactButton.title = compact ? "Restore" : "Compact"
        if updateLayout() { settle(action: compact ? "compact" : "restore", before: before) }
    }

    private func playersChanged() {
        let current = Set(tray.players.map(\.number))
        hiddenByTray = hiddenByTray.filter { current.contains($0.key) }
        verified = verified.filter { id, element in
            tray.players.contains { $0.number == id && CFEqual($0.element, element) }
        }
        partyButton.isEnabled = !partySources.isEmpty
        partyMode?.updateSources(partySources)
        if videosMinimized && current.isEmpty { toggleMinimize() }
        if videosMinimized { minimizePlayers() }
        relayout()
        if log.enabled { log.write("first layout written players=\(current.count)") }
        // Let the first geometry write reach the screen before walking any
        // browser control trees, which may still be under construction.
        refreshGeneration += 1
        let generation = refreshGeneration
        muteButton.isEnabled = false
        pauseButton.isEnabled = false
        guard !current.isEmpty else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            guard let self, self.refreshGeneration == generation else { return }
            self.refreshPlaybackButtons()
        }
    }

    private func refreshPlaybackButtons() {
        let controls = tray.players.compactMap { player -> [PlaybackAction: PlaybackButton]? in
            let result = PiPAccessibility.controls(in: player.element)
            guard result.isPlayer else { return nil }
            verified[player.number] = player.element
            return result.buttons
        }
        partyButton.isEnabled = !partySources.isEmpty
        partyMode?.updateSources(partySources)
        for (action, button) in [(PlaybackAction.mute, muteButton), (.pause, pauseButton)] {
            let available = controls.compactMap { $0[action] }
            button.isEnabled = !available.isEmpty
            let reverse = !available.isEmpty && available.allSatisfy(\.reverse)
            let title = action.title(reverse: reverse)
            if title != button.title { button.title = title }
        }
    }

    @objc private func toggleMute() { applyPlayback(.mute, from: muteButton) }
    @objc private func togglePause() { applyPlayback(.pause, from: pauseButton) }

    private func applyPlayback(_ action: PlaybackAction, from button: NSButton) {
        let reverse = button.title == action.title(reverse: true)
        let results = tray.players.compactMap { player -> String? in
            let controls = PiPAccessibility.controls(in: player.element)
            guard controls.isPlayer, let control = controls.buttons[action], control.reverse == reverse else { return nil }
            let result = PiPAccessibility.press(control.element)
            return "\(player.number):\(result.rawValue)"
        }
        log.write("\(button.title) AX results=\(results)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
            guard let self else { return }
            self.refreshPlaybackButtons()
            self.log.write("playback titles mute=\(self.muteButton.title) pause=\(self.pauseButton.title)")
        }
    }

    private var partySources: [PartySource] {
        tray.players.compactMap { player in
            guard let element = verified[player.number], CFEqual(element, player.element) else { return nil }
            return PartySource(id: CGWindowID(player.number), pid: player.pid)
        }
    }

    @objc private func togglePartyMode() {
        if let partyMode {
            partyMode.finish()
            return
        }
        let sources = partySources
        guard !sources.isEmpty, let screen = panel.screen ?? NSScreen.main else { return }
        guard PartyMode.requestAccess() else {
            showPartyFailure(.permission)
            return
        }
        if videosMinimized { toggleMinimize() }
        let party = PartyMode(screen: screen) { [weak self] failure in
            self?.partyModeDidFinish(failure)
        }
        partyMode = party
        partyButton.title = "Exit Party"
        party.updateSources(sources)
    }

    private func partyModeDidFinish(_ failure: PartyMode.Failure?) {
        partyMode = nil
        partyButton.title = "Party Mode"
        if videosMinimized {
            toggleMinimize()
        } else {
            relayout()
        }
        if let failure { showPartyFailure(failure) }
    }

    private func showPartyFailure(_ failure: PartyMode.Failure) {
        let alert = NSAlert()
        switch failure {
        case .permission:
            alert.messageText = "Allow screen recording for Party Mode"
            alert.informativeText = "Enable Fox PiP Tray under Screen & System Audio Recording in Privacy & Security, then reopen the tray and click Party Mode."
            alert.addButton(withTitle: "Open System Settings")
            alert.addButton(withTitle: "Cancel")
        case .noVideo:
            alert.messageText = "Party Mode couldn't capture a video"
            alert.informativeText = "Show the PiP previews, make sure a video is visible in Firefox or Waterfox, and try again."
            alert.addButton(withTitle: "OK")
        }
        NSApp.activate()
        let response = alert.runModal()
        if failure == .permission, response == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func toggleMinimize() {
        videosMinimized.toggle()
        minimizeButton.title = videosMinimized ? "Show Videos" : "Minimize"
        minimizeButton.toolTip = videosMinimized ? "Show the video previews" : "Hide the video previews and keep the toolbar"
        if videosMinimized {
            settleRevision += 1
            minimizePlayers()
        } else {
            visibilityRevision += 1
            restoreMinimizedPlayers()
            relayout()
        }
    }

    private func minimizePlayers() {
        let screens = NSScreen.screens
        guard let primary = screens.first, let rightmost = screens.max(by: { $0.frame.maxX < $1.frame.maxX }) else { return }
        let bounds = screens.map { TrayLayout.accessibilityFrame($0.frame, primaryTop: primary.frame.maxY) }
        let edge = TrayLayout.accessibilityFrame(rightmost.visibleFrame, primaryTop: primary.frame.maxY)
        func park(_ player: BrowserPlayers.Player, index: Int, from origin: CGPoint) {
            // macOS clamps windows whose origin is completely outside a display.
            // Keep the last column on screen and use distinct heights to keep window IDs matchable.
            let point = CGPoint(x: rightmost.frame.maxX - 1,
                                y: max(edge.minY + 24, edge.maxY - 48 - CGFloat(index) * 5))
            let result = PiPAccessibility.move(player.element, to: point)
            if result == .success { hiddenByTray[player.number] = HiddenPreview(element: player.element, originalOrigin: origin) }
            log.write("park preview window=\(player.number) result=\(result.rawValue) target=\(point)")
        }
        for (index, player) in tray.players.enumerated() {
            let element = player.element
            if PiPAccessibility.minimized(element) == true { continue }
            if let original = hiddenByTray[player.number]?.originalOrigin {
                park(player, index: index, from: original)
            } else if PiPAccessibility.isSettable(element, kAXMinimizedAttribute),
                      PiPAccessibility.setMinimized(element, true) == .success {
                hiddenByTray[player.number] = HiddenPreview(element: element, originalOrigin: nil)
            } else if let frame = PiPAccessibility.frame(of: element) {
                park(player, index: index, from: frame.origin)
            }
        }
        visibilityRevision += 1
        let revision = visibilityRevision
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { [weak self] in
            guard let self, self.visibilityRevision == revision, self.videosMinimized else { return }
            let visible = self.tray.players.filter { player in
                if PiPAccessibility.minimized(player.element) == true { return false }
                guard let frame = PiPAccessibility.frame(of: player.element)
                        ?? PiPAccessibility.serverFrame(number: player.number) else {
                    return !PiPAccessibility.appearsClosed(player.element)
                }
                return bounds.contains { display in
                    let overlap = display.intersection(frame)
                    return !overlap.isNull && overlap.width > 1 && overlap.height > 1
                }
            }
            self.log.write("minimize settled visible=\(visible.map(\.number)) \(self.tray.snapshot())")
            if !visible.isEmpty {
                self.toggleMinimize()
                self.minimizeButton.toolTip = "Could not minimize every Picture-in-Picture window"
            }
        }
    }

    private func restoreMinimizedPlayers() {
        for (number, preview) in hiddenByTray {
            let element = tray.players.first { $0.number == number }?.element ?? preview.element
            let result: AXError
            if let origin = preview.originalOrigin {
                result = PiPAccessibility.move(element, to: origin)
            } else {
                result = PiPAccessibility.setMinimized(element, false)
            }
            log.write("show videos AX window=\(number) result=\(result.rawValue)")
        }
        hiddenByTray.removeAll()
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let controller = TrayController()
    app.delegate = controller
    app.run()
}
