import Observation
import SwiftUI

/// Shared between the panel and the view: Esc and "Got it" both start the fold-back.
@Observable
final class WelcomeState {
    var dismissing = false
}

/// The first-launch bubble. It drops out of mac'd's menu bar item, shows what clicking the
/// readings does, and folds back into the item on "Got it". Motion follows coast.app: one
/// ease-out curve, staggered entrances, nothing bouncy.
struct WelcomeView: View {
    let placement: WelcomePlacement
    let bubbleWidth: CGFloat
    let readings: String
    let state: WelcomeState
    /// Called once the fold-back has finished, with the two switches' values.
    let onDone: (_ openAtLogin: Bool, _ lowSpaceAlerts: Bool) -> Void

    @State private var openAtLogin: Bool
    @State private var lowSpaceAlerts: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulsing = false
    @State private var shown = false
    @State private var folding = false
    @State private var glowing = false

    init(
        placement: WelcomePlacement, bubbleWidth: CGFloat, readings: String, state: WelcomeState,
        openAtLogin: Bool, lowSpaceAlerts: Bool, onDone: @escaping (_ openAtLogin: Bool, _ lowSpaceAlerts: Bool) -> Void
    ) {
        self.placement = placement
        self.bubbleWidth = bubbleWidth
        self.readings = readings
        self.state = state
        self.onDone = onDone
        _openAtLogin = State(initialValue: openAtLogin)
        _lowSpaceAlerts = State(initialValue: lowSpaceAlerts)
    }

    /// coast.app's curve: cubic-bezier(0.215, 0.61, 0.355, 1).
    static func ease(_ duration: Double) -> Animation {
        .timingCurve(0.215, 0.61, 0.355, 1, duration: duration)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let item = placement.itemRect {
                halo(around: item)
            }
            WelcomeCard(
                tipX: placement.tipX,
                readings: readings,
                isFallback: placement.isFallback,
                shown: shown,
                reduceMotion: reduceMotion,
                openAtLogin: $openAtLogin,
                lowSpaceAlerts: $lowSpaceAlerts,
                onGotIt: { state.dismissing = true }
            )
            .frame(width: bubbleWidth)
            .scaleEffect(folding ? 0.2 : (shown || reduceMotion ? 1 : 0.96), anchor: tipAnchor)
            .offset(y: folding ? -14 : (shown || reduceMotion ? 0 : -10))
            .opacity(folding ? 0 : (shown ? 1 : 0))
            .offset(x: placement.bubbleOrigin.x, y: placement.bubbleOrigin.y)
        }
        .frame(width: placement.panelFrame.width, height: placement.panelFrame.height, alignment: .topLeading)
        .onAppear(perform: enter)
        .onChange(of: state.dismissing) { _, dismissing in
            if dismissing { dismiss() }
        }
    }

    private var tipAnchor: UnitPoint {
        UnitPoint(x: (placement.tipX ?? bubbleWidth / 2) / bubbleWidth, y: 0)
    }

    private func halo(around item: CGRect) -> some View {
        let rect = item.insetBy(dx: -3, dy: -2)
        return ZStack {
            RoundedRectangle(cornerRadius: 7)
                .stroke(Palette.amber, lineWidth: 2)
                .scaleEffect(pulsing ? 1.25 : 1)
                .opacity(pulsing ? 0 : (shown ? 0 : 0.9))
            RoundedRectangle(cornerRadius: 7)
                .fill(Palette.amber.opacity(0.35))
                .opacity(glowing ? 1 : 0)
        }
        .frame(width: rect.width, height: rect.height)
        .offset(x: rect.minX, y: rect.minY)
        .accessibilityHidden(true)
    }

    private func enter() {
        if reduceMotion {
            withAnimation(.easeOut(duration: 0.2)) { shown = true }
            return
        }
        withAnimation(Self.ease(0.9).repeatCount(2, autoreverses: false)) { pulsing = true }
        withAnimation(Self.ease(0.52).delay(0.3)) { shown = true }
    }

    private func dismiss() {
        Task {
            if reduceMotion {
                withAnimation(.easeOut(duration: 0.2)) { shown = false }
                try? await Task.sleep(for: .milliseconds(200))
            } else {
                withAnimation(.timingCurve(0.55, 0.055, 0.675, 0.19, duration: 0.28)) { folding = true }
                try? await Task.sleep(for: .milliseconds(280))
                if placement.itemRect != nil {
                    // The bubble has gone back into the item; it glows once to say "it lives here".
                    withAnimation(Self.ease(0.2)) { glowing = true }
                    try? await Task.sleep(for: .milliseconds(200))
                    withAnimation(Self.ease(0.5)) { glowing = false }
                    try? await Task.sleep(for: .milliseconds(520))
                }
            }
            onDone(openAtLogin, lowSpaceAlerts)
        }
    }
}

/// The bubble itself: live scene, copy, switches and "Got it". Also measured on its own to
/// size the panel.
struct WelcomeCard: View {
    let tipX: CGFloat?
    let readings: String
    let isFallback: Bool
    let shown: Bool
    let reduceMotion: Bool
    @Binding var openAtLogin: Bool
    @Binding var lowSpaceAlerts: Bool
    let onGotIt: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !isFallback {
                WelcomeScene(readings: readings, animate: !reduceMotion)
                    .frame(height: 150)
                    .padding(.bottom, 12)
                    .rise(0, shown: shown, reduceMotion: reduceMotion)
            }
            Text(isFallback ? "mac'd is running" : "mac'd lives up here")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.bottom, 4)
                .rise(1, shown: shown, reduceMotion: reduceMotion)
            Text(isFallback
                ? "It lives in your menu bar, but the menu bar is full, so macOS is hiding it. Hold ⌘ and drag other icons out of the menu bar to make room."
                : "Click the readings any time to free up space, open the Disk Map, or change settings.")
                .font(.system(size: 13))
                .foregroundStyle(Color(white: 0.63))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 10)
                .rise(2, shown: shown, reduceMotion: reduceMotion)
            VStack(spacing: 0) {
                switchRow("Open mac'd at login", isOn: $openAtLogin)
                switchRow("Tell me when space runs low", isOn: $lowSpaceAlerts)
            }
            .rise(3, shown: shown, reduceMotion: reduceMotion)
            Button(action: onGotIt) {
                Text("Got it")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .foregroundStyle(Color(red: 0.10, green: 0.08, blue: 0.03))
                    .background(Palette.amber, in: RoundedRectangle(cornerRadius: 9))
            }
            .buttonStyle(PressableButtonStyle())
            .keyboardShortcut(.defaultAction)
            .padding(.top, 12)
            .rise(4, shown: shown, reduceMotion: reduceMotion)
        }
        .padding(EdgeInsets(top: 14, leading: 16, bottom: 16, trailing: 16))
        .background(alignment: .top) {
            if !isFallback {
                BreathingTreemap(animate: !reduceMotion).accessibilityHidden(true)
            }
        }
        .background(BubbleShape(tipX: tipX).fill(Palette.background))
        .overlay(BubbleShape(tipX: tipX).stroke(.white.opacity(0.14), lineWidth: 0.5))
        .compositingGroup()
        .shadow(color: .black.opacity(0.45), radius: 24, y: 14)
        .environment(\.colorScheme, .dark)
    }

    private func switchRow(_ title: String, isOn: Binding<Bool>) -> some View {
        VStack(spacing: 0) {
            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
            Toggle(title, isOn: isOn)
                .toggleStyle(BubbleSwitchStyle())
                .font(.system(size: 13))
                .foregroundStyle(Color(white: 0.82))
                .padding(.vertical, 7)
        }
    }
}

/// A switch that always reads as on or off. The system switch greys out in a panel that
/// isn't frontmost, which made "on" look like "off".
private struct BubbleSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack {
                configuration.label
                Spacer()
                Capsule()
                    .fill(configuration.isOn ? Color(red: 0.30, green: 0.55, blue: 0.94) : Color(white: 0.25))
                    .frame(width: 30, height: 18)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle().fill(.white).padding(2).shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
                    }
                    .animation(WelcomeView.ease(0.2), value: configuration.isOn)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

private struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(WelcomeView.ease(0.12), value: configuration.isPressed)
    }
}

private extension View {
    /// Coast's staggered entrance: each item rises 8 pt and fades in, 80 ms after the last.
    func rise(_ index: Int, shown: Bool, reduceMotion: Bool) -> some View {
        opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 8)
            .animation(reduceMotion ? .easeOut(duration: 0.2) : WelcomeView.ease(0.42).delay(0.46 + 0.08 * Double(index)), value: shown)
    }
}

/// A rounded rectangle with a small tip on top pointing at the menu bar item.
nonisolated struct BubbleShape: Shape {
    let tipX: CGFloat?

    func path(in rect: CGRect) -> Path {
        var path = Path(roundedRect: rect, cornerRadius: 16, style: .continuous)
        if let tipX {
            let half: CGFloat = 9
            path.move(to: CGPoint(x: tipX - half, y: rect.minY + 0.5))
            path.addQuadCurve(to: CGPoint(x: tipX, y: rect.minY - 8), control: CGPoint(x: tipX - 2, y: rect.minY - 7))
            path.addQuadCurve(to: CGPoint(x: tipX + half, y: rect.minY + 0.5), control: CGPoint(x: tipX + 2, y: rect.minY - 7))
            path.closeSubpath()
        }
        return path
    }
}

/// A faint treemap of the Disk Map's kind colours that slowly reshapes, like a disk settling.
private struct BreathingTreemap: View {
    let animate: Bool

    // (colour, phase) per tile, in three columns.
    private static let columns: [[(Color, Double)]] = [
        [(Color(red: 0.33, green: 0.45, blue: 0.72), 0), (Color(red: 0.52, green: 0.37, blue: 0.68), 2.1)],
        [(Color(red: 0.30, green: 0.58, blue: 0.42), 1.3), (Color(red: 0.25, green: 0.58, blue: 0.63), 4.0), (Color(red: 0.70, green: 0.46, blue: 0.30), 0.7)],
        [(Palette.amber, 3.1), (Color(red: 0.33, green: 0.45, blue: 0.72), 5.2)],
    ]

    var body: some View {
        TimelineView(.animation(paused: !animate)) { context in
            let t = animate ? context.date.timeIntervalSinceReferenceDate : 0
            Canvas { canvas, size in
                let gap: CGFloat = 4
                let columnWeights = [2.0, 1.6, 1.4].enumerated().map { i, base in base + 0.6 * sin(t / (14 + Double(i) * 3) + Double(i)) }
                var x: CGFloat = 6
                let width = size.width - 12 - gap * CGFloat(Self.columns.count - 1)
                for (i, column) in Self.columns.enumerated() {
                    let w = width * columnWeights[i] / columnWeights.reduce(0, +)
                    let weights = column.map { 1.5 + 0.7 * sin(t / 15 + $0.1) }
                    var y: CGFloat = 6
                    let height = size.height - 12 - gap * CGFloat(column.count - 1)
                    for (j, tile) in column.enumerated() {
                        let h = height * weights[j] / weights.reduce(0, +)
                        canvas.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: 5), with: .color(tile.0.opacity(0.13)))
                        y += h + gap
                    }
                    x += w + gap
                }
            }
        }
        .frame(height: 170)
        .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black.opacity(0.55), location: 0.45), .init(color: .clear, location: 0.9)], startPoint: .top, endPoint: .bottom))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// A 7.2 s loop: the cursor clicks the readings, the panel opens, Free Up Space is picked,
/// and a sized cleanup preview appears.
private struct WelcomeScene: View {
    let readings: String
    let animate: Bool

    static let period = 7.2

    var body: some View {
        TimelineView(.animation(paused: !animate)) { context in
            let p = animate ? context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: Self.period) / Self.period : 0.5
            scene(at: p)
        }
        .accessibilityHidden(true)
    }

    private func scene(at p: Double) -> some View {
        let panelIn = seg(p, 0.16, 0.21) - seg(p, 0.34, 0.38)
        let previewIn = seg(p, 0.36, 0.42) - seg(p, 0.88, 0.94)
        let pressed = (0.15..<0.90).contains(p)
        let freeHot = (0.29..<0.36).contains(p)

        return GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .topLeading) {
                // Slightly see-through, so the breathing treemap shows behind the scene.
                RoundedRectangle(cornerRadius: 10).fill(LinearGradient(colors: [Color(white: 0.13).opacity(0.82), Color(white: 0.10).opacity(0.9)], startPoint: .top, endPoint: .bottom))
                // Mini menu bar with mac'd's real readings.
                HStack(spacing: 10) {
                    Spacer()
                    Text("…").foregroundStyle(Color(white: 0.6))
                    Text(readings)
                        .monospacedDigit()
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Color.white.opacity(pressed ? 0.18 : 0), in: RoundedRectangle(cornerRadius: 4))
                    Text("4:12").foregroundStyle(Color(white: 0.6))
                }
                .font(.system(size: 10))
                .foregroundStyle(Color(white: 0.85))
                .padding(.horizontal, 10)
                .frame(height: 20)
                .background(Color(white: 0.17))

                miniPanel(freeHot: freeHot)
                    .opacity(panelIn)
                    .scaleEffect(0.97 + 0.03 * panelIn, anchor: .top)
                    .offset(x: w - 144, y: 24)

                cleanupPreview(at: p)
                    .opacity(previewIn)
                    .offset(x: w - 198, y: 24 + 4 * (1 - previewIn))

                cursor(at: p, width: w)
            }
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
    }

    private func miniPanel(freeHot: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach([0.4, 0.61, 0.78], id: \.self) { fill in
                Capsule().fill(Color.black.opacity(0.14)).frame(height: 4)
                    .overlay(alignment: .leading) { Capsule().fill(Color(white: 0.23)).frame(width: 116 * fill, height: 4) }
            }
            Text("Free Up Space…")
                .font(.system(size: 8))
                .foregroundStyle(freeHot ? .white : Color(white: 0.2))
                .padding(.horizontal, 3).frame(maxWidth: .infinity, alignment: .leading)
                .background(freeHot ? Color.accentColor : Color.black.opacity(0.06), in: RoundedRectangle(cornerRadius: 3))
            Capsule().fill(Color.black.opacity(0.12)).frame(width: 52, height: 4)
        }
        .padding(8)
        .frame(width: 132)
        .background(Color(white: 0.93), in: RoundedRectangle(cornerRadius: 8))
    }

    private func cleanupPreview(at p: Double) -> some View {
        let rows: [(String, CGFloat, String)] = [("Xcode DerivedData", 46, "2.1 GB"), ("Browser caches", 18, "744 MB"), ("Logs", 9, "312 MB")]
        return VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                let shown = seg(p, 0.43 + 0.02 * Double(i), 0.48 + 0.02 * Double(i))
                HStack(spacing: 6) {
                    Text(row.0).fontWeight(.medium).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    HatchBar().frame(width: row.1, height: 5)
                    Text(row.2).foregroundStyle(Color(white: 0.43)).monospacedDigit()
                }
                .opacity(shown)
                .offset(y: 4 * (1 - shown))
            }
            Text("Clean 3.2 GB")
                .fontWeight(.semibold)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 3)
                .foregroundStyle(Color(red: 0.10, green: 0.08, blue: 0.03))
                .background(Palette.amber, in: RoundedRectangle(cornerRadius: 5))
                .opacity(seg(p, 0.50, 0.55))
        }
        .font(.system(size: 8))
        .foregroundStyle(Color(white: 0.11))
        .padding(8)
        .frame(width: 188)
        .background(Color(white: 0.94), in: RoundedRectangle(cornerRadius: 8))
    }

    private func cursor(at p: Double, width: CGFloat) -> some View {
        let start = CGPoint(x: 40, y: 126)
        let readings = CGPoint(x: width - 98, y: 8)
        let free = CGPoint(x: width - 126, y: 66)
        let toReadings = seg(p, 0, 0.13)
        let toFree = seg(p, 0.17, 0.30)
        let home = seg(p, 0.86, 1)
        var point = mix(start, readings, toReadings)
        point = mix(point, free, toFree)
        point = mix(point, start, home)
        let click = (0.13..<0.17).contains(p) || (0.30..<0.34).contains(p)
        return CursorShape()
            .fill(.white)
            .overlay(CursorShape().stroke(.black.opacity(0.6), lineWidth: 0.8))
            .frame(width: 11, height: 16)
            .scaleEffect(click ? 0.85 : 1, anchor: .topLeading)
            .shadow(color: .black.opacity(0.4), radius: 1, y: 1)
            .opacity(1 - home)
            .offset(x: point.x, y: point.y)
    }

    /// Eased progress through [start, end] of the loop, 0 before and 1 after.
    private func seg(_ p: Double, _ start: Double, _ end: Double) -> Double {
        let x = min(max((p - start) / (end - start), 0), 1)
        return 1 - pow(1 - x, 3) // ease-out cubic, close to coast's curve
    }

    private func mix(_ a: CGPoint, _ b: CGPoint, _ t: Double) -> CGPoint {
        CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
    }
}

private struct HatchBar: View {
    var body: some View {
        Canvas { canvas, size in
            let rect = CGRect(origin: .zero, size: size)
            canvas.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(Palette.amber))
            canvas.clip(to: Path(roundedRect: rect, cornerRadius: 2))
            var x = -size.height
            while x < size.width {
                var stripe = Path()
                stripe.move(to: CGPoint(x: x, y: size.height))
                stripe.addLine(to: CGPoint(x: x + size.height, y: 0))
                canvas.stroke(stripe, with: .color(.black.opacity(0.28)), lineWidth: 1.5)
                x += 4
            }
        }
    }
}

nonisolated private struct CursorShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        var path = Path()
        path.move(to: CGPoint(x: 0, y: 0))
        path.addLine(to: CGPoint(x: 0, y: h))
        path.addLine(to: CGPoint(x: w * 0.28, y: h * 0.76))
        path.addLine(to: CGPoint(x: w * 0.46, y: h))
        path.addLine(to: CGPoint(x: w * 0.62, y: h * 0.92))
        path.addLine(to: CGPoint(x: w * 0.44, y: h * 0.70))
        path.addLine(to: CGPoint(x: w * 0.80, y: h * 0.70))
        path.closeSubpath()
        return path
    }
}
