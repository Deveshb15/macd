import AppKit
import Darwin
import Observation

nonisolated struct AppUsage: Identifiable, Sendable {
    struct Identity: Sendable {
        let pid: Int32
        let name: String
        let path: String
    }

    struct ProcessReading: Sendable {
        let pid: Int32
        let parent: Int32
        let start: UInt64
        let cpuNanoseconds: UInt64
        let memoryBytes: UInt64
        let path: String
    }

    let app: Identity
    var cpuFraction: Double?
    var memoryBytes: UInt64 = 0
    var id: Int32 { app.pid }

    static func summarize(
        _ current: [ProcessReading], previous: [ProcessReading], elapsed: TimeInterval,
        apps: [Identity]
    ) -> [AppUsage] {
        let processes = Dictionary(uniqueKeysWithValues: current.map { ($0.pid, $0) })
        let prior = Dictionary(uniqueKeysWithValues: previous.map { ($0.pid, $0) })
        let byPID = Dictionary(uniqueKeysWithValues: apps.map { ($0.pid, $0) })
        let byPath = apps.sorted { $0.path.count > $1.path.count }
        var totals: [Int32: AppUsage] = [:]

        // shortcut: helpers outside the bundle with no app ancestor are omitted; use coalition accounting if needed.
        for process in current {
            var owner = byPID[process.pid] ?? byPath.first { process.path.hasPrefix($0.path + "/") }
            var parent = process.parent
            var visited: Set<Int32> = [process.pid]
            while owner == nil, parent > 1, visited.insert(parent).inserted {
                owner = byPID[parent]
                guard let ancestor = processes[parent] else { break }
                owner = owner ?? byPath.first { ancestor.path.hasPrefix($0.path + "/") }
                parent = ancestor.parent
            }
            guard let owner else { continue }
            var usage = totals[owner.pid] ?? AppUsage(app: owner)
            usage.memoryBytes += process.memoryBytes
            if elapsed > 0, let old = prior[process.pid], old.start == process.start,
               process.cpuNanoseconds >= old.cpuNanoseconds {
                let delta = Double(process.cpuNanoseconds - old.cpuNanoseconds)
                usage.cpuFraction = (usage.cpuFraction ?? 0) + delta / (elapsed * 1_000_000_000)
            }
            totals[owner.pid] = usage
        }
        return Array(totals.values)
    }

    static func readProcesses() -> [ProcessReading]? {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return nil }
        var pids = [Int32](repeating: 0, count: Int(count) + 128)
        let capacity = Int32(pids.count * MemoryLayout<Int32>.stride)
        let filled = pids.withUnsafeMutableBytes { proc_listallpids($0.baseAddress, capacity) }
        guard filled > 0 else { return nil }
        return pids.prefix(min(Int(filled), pids.count)).compactMap { pid in
            guard pid > 0 else { return nil }
            var info = proc_bsdinfo()
            let infoSize = Int32(MemoryLayout<proc_bsdinfo>.size)
            guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, infoSize) == infoSize else { return nil }
            var usage = rusage_info_v2()
            let result = withUnsafeMutablePointer(to: &usage) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, RUSAGE_INFO_V2, $0)
                }
            }
            guard result == 0 else { return nil }
            var path = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
            let pathSize = UInt32(path.count)
            let pathLength = path.withUnsafeMutableBytes { proc_pidpath(pid, $0.baseAddress, pathSize) }
            let executable = pathLength > 0
                ? String(decoding: path.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
                : ""
            return ProcessReading(
                pid: pid, parent: Int32(info.pbi_ppid), start: usage.ri_proc_start_abstime,
                cpuNanoseconds: usage.ri_user_time + usage.ri_system_time,
                memoryBytes: usage.ri_phys_footprint, path: executable
            )
        }
    }
}

/// Process accounting runs off the main thread, only while the menu is visible.
@Observable
final class AppUsageMonitor {
    private(set) var apps: [AppUsage]? = []
    @ObservationIgnored private var loop: Task<Void, Never>?

    func start() {
        guard loop == nil else { return }
        apps = []
        loop = Task { [weak self] in
            var previous: [AppUsage.ProcessReading] = []
            var previousTime = ProcessInfo.processInfo.systemUptime
            while !Task.isCancelled {
                let identities = NSWorkspace.shared.runningApplications.compactMap { app -> AppUsage.Identity? in
                    guard app.activationPolicy == .regular, let url = app.bundleURL else { return nil }
                    return .init(pid: app.processIdentifier, name: app.localizedName ?? url.deletingPathExtension().lastPathComponent, path: url.path)
                }
                let readings = await Task.detached(priority: .utility) { AppUsage.readProcesses() }.value
                guard !Task.isCancelled else { return }
                let now = ProcessInfo.processInfo.systemUptime
                guard let self else { return }
                self.apps = readings.map {
                    AppUsage.summarize($0, previous: previous, elapsed: now - previousTime, apps: identities)
                }
                previous = readings ?? []
                previousTime = now
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
        apps = []
    }
}
