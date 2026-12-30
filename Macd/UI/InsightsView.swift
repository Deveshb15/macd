import SwiftUI
import UniformTypeIdentifiers

/// How hot the Mac is, since when, and what is responsible.
struct InsightsView: View {
    let model: AppModel
    @State private var sort = Sort.heat

    enum Sort {
        case heat, cpu, gpu, memory
    }

    private var usage: AppUsageMonitor { model.appUsage }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            TemperatureView(
                celsius: model.metrics.snapshot.cpuTemperature, level: usage.level,
                points: usage.history.today(now: .now)
            )
            .padding(.horizontal, 6)
            .padding(.top, 4)
            .padding(.bottom, 5)

            if let cause = usage.cause {
                CauseCard(cause: cause, toolApp: usage.report?.rows.first { $0.id == cause.owner }?.toolApp)
            }
            readings
            breakdown
        }
        // The menu keeps its state while closed; opening it should answer "why is it hot" first.
        .onAppear { sort = .heat }
    }

    private var readings: some View {
        HStack(spacing: 0) {
            reading("CPU", Formatters.percent(usage.report?.cpu), .cpu)
            reading("GPU", Formatters.percent(usage.report?.gpu), .gpu)
            reading("Memory", model.metrics.snapshot.memory.map { Formatters.memory($0.usedBytes) } ?? Formatters.unavailable, .memory)
        }
        .padding(3)
        .modifier(Card())
    }

    private func reading(_ title: String, _ value: String, _ kind: Sort) -> some View {
        let selected = sort == kind
        return Button {
            sort = selected ? .heat : kind
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text(value).fontWeight(.medium).monospacedDigit()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .labelColor).opacity(selected ? 0.13 : 0), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(selected ? "Sort the list by heat" : "Sort the list by \(title)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: List

    @ViewBuilder private var breakdown: some View {
        Group {
            if let report = usage.report {
                list(report)
            } else {
                Text(usage.failed ? "App usage unavailable" : "Measuring…")
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 5)
        .modifier(Card())
    }

    private func list(_ report: UsageReport) -> some View {
        // Without the chip's power there is no heat to share out, so CPU stands in.
        let kind = sort == .heat && report.rows.allSatisfy({ $0.heat == nil }) ? .cpu : sort
        let memoryUsed = Double(model.metrics.snapshot.memory?.usedBytes ?? 0)
        func share(_ row: UsageRow) -> Double {
            switch kind {
            case .heat: row.heat ?? 0
            case .cpu: row.cpu
            case .gpu: row.gpu
            case .memory: memoryUsed > 0 ? Double(row.memoryBytes) / memoryUsed : 0
            }
        }
        let ranked = report.rows.sorted { (share($0), $1.id.name) > (share($1), $0.id.name) }
        let shown = ranked.prefix(6).filter { share($0) >= 0.01 }
        let hidden = ranked.dropFirst(shown.count)
        let label = switch kind {
        case .heat: "Share of heat"
        case .cpu: "CPU"
        case .gpu: "GPU"
        case .memory: "Memory"
        }

        return VStack(alignment: .leading, spacing: 0) {
            Text(label).font(.caption).foregroundStyle(.secondary).padding(.top, 3).padding(.bottom, 2)
            ForEach(shown) { row in
                HStack(spacing: 9) {
                    OwnerIcon(owner: row.id, size: 24)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(row.id.name).fontWeight(.medium)
                        if !row.tools.isEmpty {
                            Text(row.tools.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .lineLimit(1)
                    .truncationMode(.tail)
                    Spacer(minLength: 4)
                    Text(kind == .memory ? Formatters.memory(row.memoryBytes) : Formatters.percent(share(row)))
                        .monospacedDigit()
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
            }
            if !hidden.isEmpty {
                Text("\(hidden.count) \(hidden.contains { share($0) >= 0.01 } ? "more" : "quiet")")
                    .foregroundStyle(.secondary)
                    .padding(.leading, 33)
                    .padding(.vertical, 4)
            }
        }
    }
}

private struct CauseCard: View {
    let cause: HeatCause
    let toolApp: String?

    var body: some View {
        HStack(spacing: 11) {
            OwnerIcon(owner: toolApp.map { .app($0) } ?? cause.owner, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(cause.title).font(.system(size: 14, weight: .semibold))
                if !cause.detail.isEmpty {
                    Text(cause.detail).font(.caption).foregroundStyle(.secondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(11)
        .modifier(Card(prominent: true))
        .accessibilityElement(children: .combine)
    }
}

private struct OwnerIcon: View {
    let owner: UsageOwner
    let size: CGFloat

    var body: some View {
        Image(nsImage: image).resizable().frame(width: size, height: size).accessibilityHidden(true)
    }

    private var image: NSImage {
        switch owner {
        case .project: NSWorkspace.shared.icon(for: .folder)
        case .app(let path): NSWorkspace.shared.icon(forFile: path)
        case .tool: NSWorkspace.shared.icon(for: .unixExecutable)
        case .liveVideo: NSWorkspace.shared.icon(forFile: "/System/Applications/FaceTime.app")
        case .system: NSWorkspace.shared.icon(forFile: "/System/Library/CoreServices/Finder.app")
        case .unaccounted: NSImage(systemSymbolName: "questionmark.circle.fill", accessibilityDescription: nil) ?? NSImage()
        }
    }
}

/// The temperature now, its graph for today, and what was busiest at the moment pointed at.
private struct TemperatureView: View {
    let celsius: Double?
    let level: HeatLevel?
    let points: [HeatHistory.Point]
    @State private var pointer: CGFloat?

    /// Longer gaps mean the Mac was asleep or mac'd was closed, so the line breaks.
    private static let gap: TimeInterval = 5 * 60

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(celsius.map { "\(Int($0.rounded()))°" } ?? Formatters.unavailable)
                    .font(.system(size: 52, weight: .light))
                    .tracking(-2)
                    .monospacedDigit()
                Spacer()
                Text(celsius == nil ? "Unavailable" : level?.rawValue ?? "").font(.system(size: 15, weight: .semibold))
            }
            .accessibilityElement(children: .combine)
            if let first = points.first, let last = points.last, last.date > first.date {
                graph(from: first.date, to: last.date)
            } else if celsius != nil {
                Text("Today's graph starts now.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func graph(from start: Date, to end: Date) -> some View {
        let span = end.timeIntervalSince(start)
        let low = min(35, points.map(\.celsius).min() ?? 35)
        let high = max(90, points.map(\.celsius).max() ?? 90)
        return VStack(alignment: .leading, spacing: 3) {
            GeometryReader { geometry in
                let size = geometry.size
                let place = { (point: HeatHistory.Point) in
                    CGPoint(
                        x: point.date.timeIntervalSince(start) / span * size.width,
                        y: (1 - (point.celsius - low) / (high - low)) * size.height
                    )
                }
                let runs = Self.runs(points)
                let color = Color(nsColor: .labelColor)
                Path { path in
                    for run in runs {
                        let places = run.map(place)
                        path.move(to: CGPoint(x: places[0].x, y: size.height))
                        places.forEach { path.addLine(to: $0) }
                        path.addLine(to: CGPoint(x: places[places.count - 1].x, y: size.height))
                        path.closeSubpath()
                    }
                }
                .fill(LinearGradient(colors: [color.opacity(0.3), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                Path { path in
                    for run in runs { path.addLines(run.map(place)) }
                }
                .stroke(color, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                if let marked = marked(start: start, span: span) ?? points.last {
                    Circle().fill(color).frame(width: 7, height: 7).position(place(marked))
                }
                Color.clear.contentShape(Rectangle()).onContinuousHover { phase in
                    switch phase {
                    case .active(let location): pointer = location.x / max(size.width, 1)
                    case .ended: pointer = nil
                    }
                }
            }
            .frame(height: 52)
            .accessibilityElement()
            .accessibilityLabel("Temperature today")
            .accessibilityValue("Peak \(Int((points.map(\.celsius).max() ?? 0).rounded())) degrees")

            Group {
                if let point = marked(start: start, span: span) {
                    Text(([Self.time(point.date), "\(Int(point.celsius.rounded()))°"] + [point.top].compactMap { $0 }).joined(separator: " · "))
                        .lineLimit(1)
                } else {
                    HStack {
                        Text(Self.time(start))
                        Spacer()
                        if span >= 3600 {
                            Text(Self.time(start.addingTimeInterval(span / 2)))
                            Spacer()
                        }
                        Text("Now")
                    }
                }
            }
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }
    }

    private func marked(start: Date, span: TimeInterval) -> HeatHistory.Point? {
        guard let pointer else { return nil }
        let date = start.addingTimeInterval(pointer * span)
        return points.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
    }

    private static func runs(_ points: [HeatHistory.Point]) -> [[HeatHistory.Point]] {
        points.reduce(into: []) { runs, point in
            if let last = runs.last?.last, point.date.timeIntervalSince(last.date) <= gap {
                runs[runs.count - 1].append(point)
            } else {
                runs.append([point])
            }
        }
    }

    private static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }
}
