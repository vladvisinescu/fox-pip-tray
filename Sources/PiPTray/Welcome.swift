import SwiftUI
import AppKit

final class SetupStatus: ObservableObject {
    @Published var trusted = AXIsProcessTrusted()
    @Published var installed: [Browser] = []
    @Published var requested = false
}

struct WelcomeView: View {
    let requestAccess: () -> Void
    let finish: () -> Void
    @ObservedObject var status = SetupStatus()
    private let accent = Color(red: 0.02, green: 0.49, blue: 0.55)

    private func refresh() {
        status.trusted = AXIsProcessTrusted()
        status.installed = Browser.allCases.filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.rawValue) != nil }
    }

    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable().frame(width: 92, height: 92)
                .accessibilityHidden(true)
            Text("Welcome to Fox PiP Tray").font(.system(size: 24, weight: .bold))
            Text("One floating toolbar for your Picture-in-Picture videos.")
                .foregroundStyle(.secondary).padding(.top, 5)
            HStack(spacing: 16) {
                ForEach(Browser.allCases, id: \.self) { browser in
                    let found = status.installed.contains(browser)
                    Label(browser.name + (found ? " installed" : " not found"),
                          systemImage: found ? "checkmark.circle.fill" : "minus.circle")
                        .foregroundStyle(found ? Color.primary : Color.secondary)
                        .font(.callout)
                }
            }.padding(.vertical, 16)
            VStack(alignment: .leading, spacing: 16) {
                step("1", status.trusted ? "Accessibility enabled" : "Allow Accessibility", done: status.trusted) {
                    Text("Fox PiP Tray uses this permission to move, resize and control Firefox and Waterfox video windows.")
                    if !status.trusted {
                        if status.requested {
                            Text("Turn on Fox PiP Tray in Privacy & Security → Accessibility. Reopen the app if needed.")
                        }
                        Button("Open System Settings…") {
                            status.requested = true
                            requestAccess()
                        }.padding(.top, 3)
                    }
                }
                Divider()
                step("2", "Pop out a video") {
                    Text("Play a video in either browser and click its Picture-in-Picture button. The tray appears below the video. Add more videos the same way.")
                }
            }
            .padding(20)
            .background(.background, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(.quaternary))
            HStack {
                Image(systemName: "pip")
                Text("Reopen this guide from the menu bar.").font(.callout)
                Spacer()
                Button(status.trusted ? "Get Started" : "Set Up Later", action: finish)
                    .keyboardShortcut(.defaultAction)
            }.padding(.top, 20)
        }
        .padding(.horizontal, 26).padding(.bottom, 24).padding(.top, 4)
        .frame(width: 500)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            if NSApp.isActive { status.trusted = AXIsProcessTrusted() }
        }
        .onExitCommand(perform: finish)
    }

    private func step<Content: View>(_ n: String, _ title: String, done: Bool = false,
                                      @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Group {
                if done { Image(systemName: "checkmark") } else { Text(n) }
            }
            .font(.headline).foregroundStyle(.white).frame(width: 26, height: 26)
            .background(accent, in: Circle())
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline).foregroundStyle(.primary)
                content().foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
