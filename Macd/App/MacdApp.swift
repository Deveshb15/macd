import SwiftUI

@main
struct MacdApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()

    var body: some Scene {
        MenuBarExtra {
            PanelView(model: model)
        } label: {
            MenuBarLabel(model: model)
        }
        .menuBarExtraStyle(.window)

        Window("Disk Map", id: WindowID.analyze) {
            DiskMapWindow(model: model.diskMap)
        }
        .defaultSize(width: 1400, height: 900)
        .defaultLaunchBehavior(.suppressed)

        Window("Free Up Space", id: WindowID.cleanup) {
            CleanupWindow(model: model)
        }
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)

        Window("mac'd Settings", id: WindowID.settings) {
            SettingsView(model: model)
        }
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)
    }
}

/// Reports mac'd being opened again while it runs (Finder, Spotlight, Launchpad). A menu bar
/// app shows nothing on its own then, so `AppModel` answers with the welcome bubble.
final class AppDelegate: NSObject, NSApplicationDelegate {
    static let reopened = Notification.Name("com.devesh.macd.reopened")

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        NotificationCenter.default.post(name: Self.reopened, object: nil)
        return true
    }
}

/// Hosts the clean flow when it is started from a notification, since a menu bar panel
/// cannot be opened programmatically.
private struct CleanupWindow: View {
    let model: AppModel
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        Group {
            if model.cleanFlow.state == .idle {
                Text("Nothing in progress.")
                    .foregroundStyle(.secondary)
                    .padding()
            } else {
                CleanView(flow: model.cleanFlow) { dismissWindow(id: WindowID.cleanup) }
            }
        }
        .padding(16)
        .frame(width: 360)
    }
}
