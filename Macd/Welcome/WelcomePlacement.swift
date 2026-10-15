import CoreGraphics

/// Where the welcome bubble goes: hanging from mac'd's menu bar item, or centred under the
/// menu bar when the item is hidden (a full menu bar on a notched Mac). Takes AppKit screen
/// coordinates (origin bottom-left) and returns panel-local ones (origin top-left) for SwiftUI.
nonisolated struct WelcomePlacement: Equatable {
    /// Room around the bubble for its shadow.
    static let padding: CGFloat = 40
    /// Space between the menu bar and the bubble's top edge, which the tip bridges.
    static let gap: CGFloat = 10
    static let edgeInset: CGFloat = 8
    static let tipInset: CGFloat = 26

    /// The panel's frame in screen coordinates.
    let panelFrame: CGRect
    /// The bubble's top-left corner inside the panel.
    let bubbleOrigin: CGPoint
    /// The tip's x inside the bubble, or `nil` when there is no item to point at.
    let tipX: CGFloat?
    /// The menu bar item inside the panel, for the halo and glow.
    let itemRect: CGRect?

    var isFallback: Bool { tipX == nil }

    init(item: CGRect?, screen: CGRect, menuBarHeight: CGFloat, bubble: CGSize) {
        let item = item.flatMap { $0.width > 0 && screen.contains(CGPoint(x: $0.midX, y: $0.midY)) ? $0 : nil }
        let bubbleTop = screen.maxY - menuBarHeight - Self.gap
        let anchorX = item?.midX ?? screen.midX
        let bubbleX = min(
            max(anchorX - bubble.width / 2, screen.minX + Self.edgeInset),
            screen.maxX - Self.edgeInset - bubble.width
        )

        var minX = bubbleX - Self.padding
        var maxX = bubbleX + bubble.width + Self.padding
        if let item {
            minX = min(minX, item.minX)
            maxX = max(maxX, item.maxX)
        }
        // With an item, the panel reaches up over the menu bar so the halo and glow can sit on it.
        let maxY = item == nil ? screen.maxY - menuBarHeight : screen.maxY
        let minY = bubbleTop - bubble.height - Self.padding
        panelFrame = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)

        bubbleOrigin = CGPoint(x: bubbleX - minX, y: maxY - bubbleTop)
        tipX = item.map { _ in min(max(anchorX - bubbleX, Self.tipInset), bubble.width - Self.tipInset) }
        itemRect = item.map { CGRect(x: $0.minX - minX, y: maxY - $0.maxY, width: $0.width, height: $0.height) }
    }
}
