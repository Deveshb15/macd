import AppKit
import Observation

/// Works out what is using the Mac and why it is hot: every 15 s in the background for the
/// graph and long-running work, every 2 s while the menu is open.
@Observable
final class AppUsageMonitor {
    static let idleInterval: Duration = .seconds(15)
    static let panelInterval: Duration = .seconds(2)
    /// Readings compare samples at least this far apart, so the list doesn't jump around.
    static let window: TimeInterval = 5

    private(set) var report: UsageReport?
    private(set) var failed = false
    private(set) var level: HeatLevel?
    private(set) var cause: HeatCause?
    private(set) var history = HeatHistory()

    @ObservationIgnored private let snapshot: () -> MetricsSnapshot
    @ObservationIgnored private let collector = UsageCollector()
    @ObservationIgnored private var samples: [UsageSample] = []
    /// When each started, in seconds since boot, so time asleep doesn't count.
    @ObservationIgnored private var busySince: [UsageReport.BusyProcess: TimeInterval] = [:]
    @ObservationIgnored private var activeSince: [UsageOwner: TimeInterval] = [:]
    @ObservationIgnored private var unsavedPoints = 0
    @ObservationIgnored private var isPanelOpen = false
    @ObservationIgnored private var loop: Task<Void, Never>?

    init(snapshot: @escaping () -> MetricsSnapshot) {
        self.snapshot = snapshot
    }

    func start() {
        guard loop == nil else { return }
        history = .load()
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.history.save() }
        }
        startLoop()
    }

    func setPanelOpen(_ open: Bool) {
        guard open != isPanelOpen else { return }
        isPanelOpen = open
        guard loop != nil else { return }
        // Restart so the new cadence applies immediately.
        loop?.cancel()
        startLoop()
    }

    private func startLoop() {
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let sample = await self.collector.sample()
                guard !Task.isCancelled else { return }
                self.update(with: sample)
                // A reading needs two samples, so the second one comes quickly after launch.
                let soon = self.isPanelOpen || self.samples.count < 2
                try? await Task.sleep(for: soon ? Self.panelInterval : Self.idleInterval)
            }
        }
    }

    private func update(with sample: UsageSample?) {
        let metrics = snapshot()
        level = HeatLevel(
            celsius: metrics.cpuTemperature, was: level,
            thermalPressure: ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
        )
        failed = sample == nil
        guard let sample else {
            samples = []
            // Nothing is known about the gap, so nothing counts as continuous across it.
            busySince = [:]
            activeSince = [:]
            report = nil
            cause = nil
            return
        }
        let baseline = samples.lastIndex { sample.time - $0.time >= Self.window } ?? 0
        samples.removeFirst(min(baseline, samples.count))
        samples.append(sample)
        guard let report = UsageReport(from: samples[0], to: sample, memoryUsed: metrics.memory?.usedBytes) else { return }
        self.report = report

        let apps = NSWorkspace.shared.runningApplications
        let front = apps.first(where: \.isActive)?.bundleURL?.path
        let began = samples[0].time
        // Work in the app being used is expected, so its time starts once it is in the background.
        busySince = Dictionary(uniqueKeysWithValues: report.busy.compactMap { process in
            if case .app(let path) = process.owner, path == front { return nil }
            return (process, busySince[process] ?? began)
        })
        activeSince = Dictionary(uniqueKeysWithValues: report.rows.compactMap { row in
            row.watts >= HeatCause.activeWatts ? (row.id, activeSince[row.id] ?? began) : nil
        })
        cause = HeatCause.find(
            in: report, level: level, memoryPressure: Self.memoryPressure(), memory: metrics.memory,
            busyFor: busySince.mapValues { sample.time - $0 }, activeFor: activeSince.mapValues { sample.time - $0 },
            windowedApps: Set(apps.filter { $0.activationPolicy == .regular }.compactMap { $0.bundleURL?.path })
        )

        if let celsius = metrics.cpuTemperature {
            let top = report.rows.max { $0.watts < $1.watts }?.id.name
            if history.add(.init(date: .now, celsius: celsius, top: top)) {
                unsavedPoints += 1
                if unsavedPoints >= 10 {
                    unsavedPoints = 0
                    history.save()
                }
            }
        }
    }

    /// Whether macOS itself says memory is tight: 1 is normal, 2 a warning, 4 critical.
    private static func memoryPressure() -> Bool {
        var level: Int32 = 1
        var size = MemoryLayout<Int32>.size
        return sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 && level > 1
    }
}
