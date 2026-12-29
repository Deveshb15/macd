import AppKit
import Foundation
import Observation

/// Owns the app's long-lived objects and wires them together.
@Observable
final class AppModel {
    enum WindowRequest: Equatable {
        case cleanup
    }

    let settings: AppSettings
    let metrics: MetricsMonitor
    let appUsage: AppUsageMonitor
    let cleanFlow: CleanFlow
    let diskMap: DiskMapModel
    let moleVersion: String?
    let updater = Updater()

    /// Set when something outside a view (a notification tap) needs a window opened.
    var windowRequest: WindowRequest?

    @ObservationIgnored let notifications = NotificationCenterBridge()
    @ObservationIgnored private let welcome = WelcomeBubble()
    @ObservationIgnored private var lowSpace: LowSpaceNotifier!

    init(settings: AppSettings = AppSettings()) {
        self.settings = settings
        let disk = DiskReader()
        metrics = MetricsMonitor(temperature: TemperatureReader(), memory: MemoryReader(), disk: disk)
        appUsage = AppUsageMonitor(snapshot: { [metrics] in metrics.snapshot })
        let runner = MoleRunner.bundled()
        cleanFlow = CleanFlow(runner: runner, freeSpace: { disk.diskUsage()?.freeBytes })
        diskMap = DiskMapModel(cache: DiskScanCache(), changes: FSEventsChangeTracker())
        moleVersion = runner.flatMap { runner in
            try? String(contentsOf: runner.scriptURL.deletingLastPathComponent().appendingPathComponent("VERSION"), encoding: .utf8)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        lowSpace = LowSpaceNotifier(
            threshold: { [settings] in settings.lowSpaceThresholdBytes },
            post: { [notifications] free in notifications.postLowSpace(freeBytes: free) }
        )
        metrics.onRefresh = { [weak self] snapshot in
            self?.lowSpace.evaluate(freeBytes: snapshot.disk?.freeBytes)
        }
        notifications.onFreeUpSpace = { [weak self] in
            self?.freeUpSpaceFromNotification()
        }

        guard !Self.isRunningTests else { return }
        notifications.configure()
        metrics.start()
        appUsage.start()
        updater.start()

        NotificationCenter.default.addObserver(forName: AppDelegate.reopened, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.showWelcome() }
        }
        if !settings.hasSeenWelcome {
            // Give MenuBarExtra a moment to put its item in the menu bar, so the bubble can point at it.
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(700))
                self?.showWelcome()
            }
        }
    }

    /// Shows the welcome bubble: on first launch, and whenever mac'd is opened again while running.
    func showWelcome() {
        let firstTime = !settings.hasSeenWelcome
        let readings = MenuBarText.compose(
            metrics.snapshot,
            showTemperature: settings.showTemperature,
            showMemory: settings.showMemory,
            showDisk: settings.showDisk
        ) ?? "mac'd"
        welcome.show(
            readings: readings,
            openAtLogin: firstTime || LaunchAtLogin.isEnabled,
            lowSpaceAlerts: firstTime || settings.lowSpaceAlertsEnabled
        ) { [weak self] openAtLogin, lowSpaceAlerts in
            guard let self else { return }
            settings.hasSeenWelcome = true
            if openAtLogin != LaunchAtLogin.isEnabled { try? LaunchAtLogin.setEnabled(openAtLogin) }
            setLowSpaceAlerts(lowSpaceAlerts)
        }
    }

    func freeUpSpaceFromNotification() {
        if !cleanFlow.isBusy, case .idle = cleanFlow.state {
            cleanFlow.startPreview()
        }
        windowRequest = .cleanup
    }

    func setLowSpaceAlerts(_ enabled: Bool) {
        settings.lowSpaceAlertsEnabled = enabled
        guard enabled else { return }
        Task { await notifications.requestAuthorization() }
    }

    private static var isRunningTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }
}
