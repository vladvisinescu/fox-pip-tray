import AppKit
import ApplicationServices

struct FirefoxWindow {
    let element: AXUIElement
    let frame: CGRect
    let numbers: [Int]
    let playerTitle: Bool
    var number: Int? { numbers.count == 1 ? numbers.first : nil }
}

enum FirefoxPlaybackAction: CaseIterable {
    case mute
    case pause

    var labels: (forward: String, reverse: String) {
        switch self {
        case .mute: return ("Mute", "Unmute")
        case .pause: return ("Pause", "Play")
        }
    }

    func title(reverse: Bool) -> String {
        (reverse ? labels.reverse : labels.forward) + " All"
    }
}

struct FirefoxPlaybackButton {
    let element: AXUIElement
    let reverse: Bool
}

enum FirefoxAccessibility {
    static let bundleID = "org.mozilla.firefox"
    static let position = kAXPositionAttribute as String
    static let size = kAXSizeAttribute as String

    static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &result) == .success else {
            return nil
        }
        return result
    }

    static func elementAttribute(_ element: AXUIElement, _ name: String) -> AXUIElement? {
        guard let value = attribute(element, name), CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return nil
        }
        return (value as! AXUIElement)
    }

    static func isSettable(_ element: AXUIElement, _ name: String) -> Bool {
        var settable = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(element, name as CFString, &settable) == .success
            && settable.boolValue
    }

    static func frame(of element: AXUIElement) -> CGRect? {
        guard let point = attribute(element, position), CFGetTypeID(point) == AXValueGetTypeID(),
              let extent = attribute(element, size), CFGetTypeID(extent) == AXValueGetTypeID() else {
            return nil
        }
        var origin = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(point as! AXValue, .cgPoint, &origin),
              AXValueGetValue(extent as! AXValue, .cgSize, &size),
              size.width > 0, size.height > 0 else { return nil }
        return CGRect(origin: origin, size: size)
    }

    static func windows(for app: AXUIElement) -> [FirefoxWindow]? {
        guard let windows = attribute(app, kAXWindowsAttribute) as? [AXUIElement] else { return nil }
        var pid: pid_t = 0
        guard AXUIElementGetPid(app, &pid) == .success else { return nil }
        let serverWindows = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID)
            as? [[String: Any]] ?? []
        let floatingFrames = serverWindows.compactMap { info -> (Int, CGRect)? in
            guard info[kCGWindowOwnerPID as String] as? Int == Int(pid),
                  let layer = info[kCGWindowLayer as String] as? Int,
                  layer > Int(CGWindowLevelForKey(.normalWindow)),
                  let number = info[kCGWindowNumber as String] as? Int,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { return nil }
            return (number, frame)
        }
        return windows.compactMap { window in
            guard let frame = frame(of: window) else { return nil }
            let role = attribute(window, kAXRoleAttribute) as? String
            let title = attribute(window, kAXTitleAttribute) as? String
            // Firefox exposes PiP as a standard AXWindow. Confirm its always-on-top
            // level as well as the chrome title before sending any writes.
            let playerTitle = role == kAXWindowRole && title == "Picture-in-Picture"
            let candidates = playerTitle ? floatingFrames.filter {
                    abs($0.1.minX - frame.minX) <= 2 && abs($0.1.minY - frame.minY) <= 2
                    && abs($0.1.width - frame.width) <= 2 && abs($0.1.height - frame.height) <= 2
                } : []
            return FirefoxWindow(element: window, frame: frame,
                                 numbers: candidates.map(\.0), playerTitle: playerTitle)
        }
    }

    static func appearsClosed(_ element: AXUIElement) -> Bool {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &value)
            == .invalidUIElement
    }

    static func isFullscreen(_ element: AXUIElement) -> Bool {
        (attribute(element, "AXFullScreen") as? Bool) == true
    }

    static func minimized(_ element: AXUIElement) -> Bool? {
        attribute(element, kAXMinimizedAttribute) as? Bool
    }

    static func setMinimized(_ element: AXUIElement, _ minimized: Bool) -> AXError {
        AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString,
                                     minimized ? kCFBooleanTrue : kCFBooleanFalse)
    }

    static func press(_ element: AXUIElement) -> AXError {
        AXUIElementPerformAction(element, kAXPressAction as CFString)
    }

    static func playbackButtons(in window: AXUIElement) -> [FirefoxPlaybackAction: FirefoxPlaybackButton] {
        var buttons: [FirefoxPlaybackAction: FirefoxPlaybackButton] = [:]
        var queue: [(AXUIElement, Int)] = [(window, 0)]
        var index = 0
        while index < queue.count && index < 64 && buttons.count < FirefoxPlaybackAction.allCases.count {
            let (element, depth) = queue[index]
            index += 1
            let role = attribute(element, kAXRoleAttribute) as? String
            if role == kAXButtonRole {
                for name in [kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute] {
                    guard let label = attribute(element, name) as? String else { continue }
                    for action in FirefoxPlaybackAction.allCases where buttons[action] == nil {
                        let labels = action.labels
                        if label == labels.forward || label == labels.reverse {
                            buttons[action] = FirefoxPlaybackButton(element: element, reverse: label == labels.reverse)
                        }
                    }
                }
            } else if depth < 5 && role != kAXScrollAreaRole && role != "AXWebArea",
                      let children = attribute(element, kAXChildrenAttribute) as? [AXUIElement] {
                // Firefox's playback controls are siblings of the video scroll area.
                queue.append(contentsOf: children.prefix(32).map { ($0, depth + 1) })
            }
        }
        return buttons
    }

    static func serverContains(number: Int, pid: pid_t) -> Bool? {
        guard let windows = CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(number))
                as? [[String: Any]] else { return nil }
        return windows.contains {
            $0[kCGWindowNumber as String] as? Int == number
                && $0[kCGWindowOwnerPID as String] as? Int == Int(pid)
        }
    }

    static func serverFrame(number: Int) -> CGRect? {
        let windows = CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(number))
            as? [[String: Any]] ?? []
        guard let window = windows.first(where: { $0[kCGWindowNumber as String] as? Int == number }),
              let bounds = window[kCGWindowBounds as String] as? NSDictionary else { return nil }
        return CGRect(dictionaryRepresentation: bounds as CFDictionary)
    }

    static func move(_ element: AXUIElement, to origin: CGPoint) -> AXError {
        var point = origin
        guard let value = AXValueCreate(.cgPoint, &point) else { return .illegalArgument }
        return AXUIElementSetAttributeValue(element, position as CFString, value)
    }

    static func resize(_ element: AXUIElement, to size: CGSize) -> AXError {
        var size = size
        guard let value = AXValueCreate(.cgSize, &size) else { return .illegalArgument }
        return AXUIElementSetAttributeValue(element, self.size as CFString, value)
    }

    static func description(of window: FirefoxWindow) -> String {
        let element = window.element
        let title = attribute(element, kAXTitleAttribute) as? String ?? "-"
        let role = attribute(element, kAXRoleAttribute) as? String ?? "-"
        let subrole = attribute(element, kAXSubroleAttribute) as? String ?? "-"
        var attributes: CFArray?
        _ = AXUIElementCopyAttributeNames(element, &attributes)
        let names = (attributes as? [String] ?? []).joined(separator: ",")
        let doc = attribute(element, kAXDocumentAttribute) != nil
        return "player \(role)/\(subrole) "
            + "title=\(window.playerTitle ? title : "<redacted>") "
            + "frame=\(window.frame) "
            + "position=\(isSettable(element, position)) size=\(isSettable(element, size)) document=\(doc) attributes=\(names)"
    }
}

final class ValidationLog {
    private let file: URL?

    init() {
        file = (Bundle.main.object(forInfoDictionaryKey: "TrayValidationLog") as? String)
            .map { URL(fileURLWithPath: $0) }
    }

    var enabled: Bool { file != nil }

    func write(_ message: String) {
        guard let file else { return }
        let line = "\(Date().timeIntervalSince1970) \(message)\n"
        guard let data = line.data(using: .utf8) else { return }
        if !FileManager.default.fileExists(atPath: file.path) {
            _ = FileManager.default.createFile(atPath: file.path, contents: nil)
        }
        guard let handle = try? FileHandle(forWritingTo: file) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: data)
    }
}
