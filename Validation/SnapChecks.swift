import AppKit
import ApplicationServices

// Exercise the real tracker against an in-memory browser. The window arrives
// on the first scan, but its controls are absent for seven 300 ms polls.
struct PiPWindow {
    let element: AXUIElement
    let frame = CGRect(x: 0, y: 0, width: 480, height: 270)
    let numbers: [Int]
    let playerTitle: Bool
    var number: Int? { numbers.count == 1 ? numbers.first : nil }
}

struct ValidationLog {
    let enabled = false
    func write(_ message: String) {}
}

enum PiPAccessibility {
    static var candidates: [PiPWindow] = []
    static var poll = 0
    static var reads = 0

    static func windows(for app: AXUIElement) -> [PiPWindow]? { candidates }
    static func controls(in window: AXUIElement) -> (isPlayer: Bool, buttons: [String]) {
        reads += 1
        return (poll >= 7, [])
    }
    static func appearsClosed(_ element: AXUIElement) -> Bool { false }
    static func minimized(_ element: AXUIElement) -> Bool? { false }
    static func serverContains(number: Int, pid: pid_t) -> Bool? { true }
    static func frame(of element: AXUIElement) -> CGRect? { nil }
    static func elementAttribute(_ element: AXUIElement, _ name: String) -> AXUIElement? { nil }
    static func description(of window: PiPWindow) -> String { "" }
}

@main
struct SnapChecks {
    static func main() {
        let app = AXUIElementCreateApplication(getpid())
        let tracker = BrowserPlayers(pid: getpid(), log: ValidationLog())
        var changes = 0
        tracker.changed = { changes += 1 }
        PiPAccessibility.candidates = [PiPWindow(element: app, numbers: [10], playerTitle: false)]
        tracker.scan()
        precondition(tracker.players.isEmpty)
        for ids in [[], [10, 11]] {
            PiPAccessibility.candidates = [PiPWindow(element: app, numbers: ids, playerTitle: true)]
            tracker.scan()
            precondition(tracker.players.isEmpty)
        }
        let window = PiPWindow(element: app, numbers: [10], playerTitle: true)
        PiPAccessibility.candidates = [window, window]
        tracker.scan()
        precondition(tracker.players.isEmpty)
        PiPAccessibility.candidates = [window]
        for tick in 0...8 {
            PiPAccessibility.poll = tick
            tracker.scan()
            if !tracker.players.isEmpty { break }
        }
        print("First layout at simulated poll \(PiPAccessibility.poll), control reads: \(PiPAccessibility.reads)")
        precondition(PiPAccessibility.poll == 0 && PiPAccessibility.reads == 0)
        precondition(tracker.players.map(\.number) == [10])
        PiPAccessibility.poll = 7
        tracker.scan()
        precondition(changes == 1)
        print("Passed first-scan placement, ambiguous-window rejection and late controls.")
    }
}
