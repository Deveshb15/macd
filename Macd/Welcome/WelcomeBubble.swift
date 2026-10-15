import AppKit
import SwiftUI

/// Presents the welcome bubble in a borderless panel that floats over the menu bar, so the
/// halo, the bubble and the fold-back into the menu bar item are one view.
final class WelcomeBubble {
    static let width: CGFloat = 316

    private var panel: WelcomePanel?

    /// - Parameters:
    ///   - readings: the menu bar text, shown in the live scene.
    ///   - openAtLogin, lowSpaceAlerts: the switches' starting values.
    ///   - apply: called once dismissed, with the switches' final values.
    func show(readings: String, openAtLogin: Bool, lowSpaceAlerts: Bool, retry: Bool = true, apply: @escaping (Bool, Bool) -> Void) {
        guard panel == nil else { return }

        // SwiftUI's MenuBarExtra puts its item in an NSStatusBarWindow; there's no public way
        // to ask for it. If it isn't found or isn't on screen, the bubble centres instead.
        let itemWindow = NSApp.windows.first {
            $0.className.contains("NSStatusBarWindow") && $0.isVisible && $0.occlusionState.contains(.visible)
        }
        // On a slow launch the item may not exist yet; look once more before saying it's hidden.
        if itemWindow == nil, retry {
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(800))
                self?.show(readings: readings, openAtLogin: openAtLogin, lowSpaceAlerts: lowSpaceAlerts, retry: false, apply: apply)
            }
            return
        }
        guard let screen = itemWindow?.screen ?? NSScreen.main else { return }
        let menuBarHeight = max(screen.frame.maxY - screen.visibleFrame.maxY, itemWindow?.frame.height ?? 0, 24)

        let card = WelcomeCard(
            tipX: nil, readings: readings, isFallback: itemWindow == nil, shown: true, reduceMotion: true,
            openAtLogin: .constant(openAtLogin), lowSpaceAlerts: .constant(lowSpaceAlerts), onGotIt: {}
        )
        let height = NSHostingView(rootView: card.frame(width: Self.width)).fittingSize.height
        let placement = WelcomePlacement(
            item: itemWindow?.frame, screen: screen.frame, menuBarHeight: menuBarHeight,
            bubble: CGSize(width: Self.width, height: height)
        )

        let state = WelcomeState()
        let view = WelcomeView(
            placement: placement, bubbleWidth: Self.width, readings: readings, state: state,
            openAtLogin: openAtLogin, lowSpaceAlerts: lowSpaceAlerts
        ) { [weak self] login, alerts in
            self?.close()
            apply(login, alerts)
        }

        let panel = WelcomePanel(
            contentRect: placement.panelFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false
        )
        panel.level = .popUpMenu // above the menu bar, so the halo and glow can sit on the item
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = NSHostingView(rootView: view)
        panel.onCancel = { state.dismissing = true }
        self.panel = panel

        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
    }

    private func close() {
        panel?.orderOut(nil)
        panel = nil
    }
}

/// A borderless panel that can take key focus, so Return and Esc reach the bubble.
final class WelcomePanel: NSPanel {
    var onCancel: (() -> Void)?

    override var canBecomeKey: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }
}
