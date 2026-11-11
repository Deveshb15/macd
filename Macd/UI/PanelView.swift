import SwiftUI

/// The dropdown panel: system readings, top apps, and native menu actions.
struct PanelView: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.cleanFlow.state == .idle {
                readings
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                Divider().padding(.horizontal, 10)
                TopAppsView(monitor: model.appUsage)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                Divider().padding(.horizontal, 10)
                VStack(spacing: 0) {
                    MenuRow(title: "Free Up Space…", trailing: estimate) { model.cleanFlow.startPreview() }
                    MenuRow(title: "Disk Map…") { open(WindowID.analyze) }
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
        .frame(width: 280)
        .onAppear {
            model.metrics.setPanelOpen(true)
            model.appUsage.start()
        }
        .onDisappear {
            model.metrics.setPanelOpen(false)
            model.appUsage.stop()
        }
    }

    private var readings: some View {
        let snapshot = model.metrics.snapshot
        let diskSignal = Signal.disk(free: snapshot.disk?.freeBytes, threshold: model.settings.lowSpaceThresholdBytes)
        return VStack(alignment: .leading, spacing: 12) {
            Reading(
                label: "CPU",
                value: snapshot.cpuTemperature.map { "\(Int($0.rounded())) °C" } ?? "Unavailable",
                signal: .temperature(snapshot.cpuTemperature)
            )
            Reading(
                label: "Memory",
                value: snapshot.memory.map { Formatters.memory($0.usedBytes) } ?? "Unavailable",
                detail: snapshot.memory.map { "of \(Formatters.memory($0.totalBytes))" },
                fraction: snapshot.memory?.fraction,
                signal: .memory(snapshot.memory?.fraction)
            )
            Reading(
                label: "Disk",
                value: snapshot.disk.map { "\(Formatters.bytes($0.freeBytes)) free" } ?? "Unavailable",
                detail: snapshot.disk.map { "of \(Formatters.bytes($0.totalBytes))" },
                fraction: snapshot.disk?.usedFraction,
                signal: diskSignal
            )
        }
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

private struct TopAppsView: View {
    let monitor: AppUsageMonitor
    @State private var sortByCPU = true

    private var ranked: [AppUsage] {
        (monitor.apps ?? []).sorted {
            let left = sortByCPU ? ($0.cpuFraction ?? 0) : Double($0.memoryBytes)
            let right = sortByCPU ? ($1.cpuFraction ?? 0) : Double($1.memoryBytes)
            return left == right ? $0.id < $1.id : left > right
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Top apps").fontWeight(.medium)
                Spacer()
                Picker("Sort apps by", selection: $sortByCPU) {
                    Text("CPU").tag(true)
                    Text("RAM").tag(false)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 100)
            }
            if monitor.apps == nil {
                Text("App usage unavailable").foregroundStyle(.secondary)
            } else if ranked.isEmpty {
                Text("No readable apps").foregroundStyle(.secondary)
            } else {
                ForEach(ranked.prefix(3)) { usage in
                    HStack(spacing: 6) {
                        if let icon = NSRunningApplication(processIdentifier: usage.id)?.icon {
                            Image(nsImage: icon).resizable().frame(width: 18, height: 18)
                                .accessibilityHidden(true)
                        }
                        Text(usage.app.name).lineLimit(1).truncationMode(.tail)
                        Spacer(minLength: 4)
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(sortByCPU ? Formatters.percent(usage.cpuFraction) : memory(usage.memoryBytes))
                                .fontWeight(.medium)
                            Text(sortByCPU ? memory(usage.memoryBytes) : Formatters.percent(usage.cpuFraction))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .monospacedDigit()
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("CPU \(Formatters.percent(usage.cpuFraction)), RAM \(memory(usage.memoryBytes))")
                    }
                }
                Text(sortByCPU ? "CPU: 100% = one core · updates every second" : "App memory · updates every second")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private func memory(_ bytes: UInt64) -> String {
        if bytes >= 1_073_741_824 { return Formatters.memory(bytes) }
        return "\(bytes / 1_048_576) MB"
    }
}

private struct Reading: View {
    let label: String
    let value: String
    var detail: String?
    var fraction: Double?
    var signal: Signal = .normal

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(label).foregroundStyle(.secondary)
                Spacer()
                Text(value)
                    .fontWeight(.medium)
                    .foregroundStyle(signal.color)
                    .contentTransition(.numericText())
                if let detail {
                    Text(detail).foregroundStyle(.secondary)
                }
            }
            .monospacedDigit()
            if let fraction {
                Meter(fraction: fraction, signal: signal)
            }
        }
    }
}
