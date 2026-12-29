import SwiftUI

/// The dropdown panel: how hot the Mac is and why, then native menu actions.
struct PanelView: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.cleanFlow.state == .idle {
                InsightsView(model: model)
                    .padding(10)
                Divider().padding(.horizontal, 10)
                VStack(spacing: 0) {
                    MenuRow(title: "Free Up Space…", trailing: estimate) { model.cleanFlow.startPreview() }
                    MenuRow(title: "Disk Map…", trailing: freeSpace) { open(WindowID.analyze) }
                }
                .padding(5)
                Divider().padding(.horizontal, 10)
                VStack(spacing: 0) {
                    MenuRow(title: "Check for Updates…", trailing: model.updater.availableVersion.map { "\($0) available" }) {
                        model.updater.checkForUpdates()
                    }
                    MenuRow(title: "Settings…") { open(WindowID.settings) }
                    MenuRow(title: "Quit mac'd", trailing: "⌘Q") { NSApplication.shared.terminate(nil) }
                        .keyboardShortcut("q")
                }
                .padding(5)
            } else {
                CleanView(flow: model.cleanFlow)
                    .padding(14)
            }
        }
        .frame(width: 300)
        .onAppear {
            model.metrics.setPanelOpen(true)
            model.appUsage.setPanelOpen(true)
        }
        .onDisappear {
            model.metrics.setPanelOpen(false)
            model.appUsage.setPanelOpen(false)
        }
    }

    private var freeSpace: String? {
        model.metrics.snapshot.disk.map { "\(Formatters.bytes($0.freeBytes)) free" }
    }

    private var estimate: String? {
        guard let total = model.cleanFlow.lastPreviewTotal, total > 0 else { return nil }
        return Formatters.bytes(total)
    }

    private func open(_ id: String) {
        NSApp.activate()
        openWindow(id: id)
    }
}
