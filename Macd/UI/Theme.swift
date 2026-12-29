import SwiftUI

/// mac'd stays close to native macOS: system materials, monospaced numbers, and no accent
/// colour of its own. Colour comes from the icons of the apps it shows.
struct Card: ViewModifier {
    var prominent = false

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            // A concrete label colour: hierarchical styles disappear on the menu's vibrant material.
            .background(Color(nsColor: .labelColor).opacity(prominent ? 0.13 : 0.06), in: RoundedRectangle(cornerRadius: 11))
    }
}

/// A full-width row that highlights on hover, like a native menu item.
struct MenuRow: View {
    let title: String
    var trailing: String?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                Spacer()
                if let trailing {
                    Text(trailing).foregroundStyle(hovering ? .white.opacity(0.8) : .secondary).monospacedDigit()
                }
            }
            .padding(.horizontal, 9)
            .frame(height: 24)
            .contentShape(Rectangle())
            .foregroundStyle(hovering ? .white : .primary)
            .background(hovering ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
