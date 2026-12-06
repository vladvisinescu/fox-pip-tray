import AppKit
import SwiftUI

final class TraySettings: ObservableObject {
    @Published var rules: TrayRules {
        didSet {
            defaults.set(rules.narrow, forKey: "columnsNarrow")
            defaults.set(rules.medium, forKey: "columnsMedium")
            defaults.set(rules.wide, forKey: "columnsWide")
            defaults.set(rules.gap, forKey: "gap")
            changed?()
        }
    }

    var changed: (() -> Void)?
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: ["columnsNarrow": 2, "columnsMedium": 3, "columnsWide": 4, "gap": 8])
        rules = TrayRules(narrow: min(6, max(1, defaults.integer(forKey: "columnsNarrow"))),
                          medium: min(6, max(1, defaults.integer(forKey: "columnsMedium"))),
                          wide: min(6, max(1, defaults.integer(forKey: "columnsWide"))),
                          gap: min(36, max(0, defaults.integer(forKey: "gap"))))
    }
}

struct TraySettingsView: View {
    @ObservedObject var settings: TraySettings

    var body: some View {
        Form {
            Section {
                Stepper(value: $settings.rules.narrow, in: 1...6) {
                    LabeledContent("Under 1,400 pt", value: "\(settings.rules.narrow)")
                }
                Stepper(value: $settings.rules.medium, in: 1...6) {
                    LabeledContent("1,400–1,919 pt", value: "\(settings.rules.medium)")
                }
                Stepper(value: $settings.rules.wide, in: 1...6) {
                    LabeledContent("1,920 pt and above", value: "\(settings.rules.wide)")
                }
            } header: {
                Text("Videos per row")
            } footer: {
                Text("Uses the tray’s display width after accounting for the Dock.")
            }
            Section("Spacing") {
                Stepper(value: $settings.rules.gap, in: 0...36) {
                    LabeledContent("Gap between videos", value: "\(settings.rules.gap) pt")
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
        .onExitCommand { NSApp.keyWindow?.performClose(nil) }
    }
}
