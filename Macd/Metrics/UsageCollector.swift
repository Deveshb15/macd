import Darwin
import Foundation
import IOKit
import SQLite3

/// One process at one moment. CPU, energy and GPU are totals since the process started.
nonisolated struct ProcessReading: Sendable {
    let pid: Int32
    let parent: Int32
    /// The process macOS holds accountable for this one: a web page's browser, a command's terminal.
    let responsible: Int32
    /// Seconds since boot, on the same clock as `UsageSample.time`.
    let start: TimeInterval
    let path: String
    /// The project of the T3 Code chat that started it, if one did.
    let project: String?
    let cpuNanoseconds: UInt64
    let energyNanojoules: UInt64
    let memoryBytes: UInt64
}

nonisolated struct UsageSample: Sendable {
    let time: TimeInterval
    let processes: [ProcessReading]
    /// GPU nanoseconds by process. Includes system processes whose other readings are private.
    let gpu: [Int32: UInt64]?
    let cpuTicks: (busy: UInt64, total: UInt64)?
    let chip: ChipEnergy?
}

/// Reads every process as a normal user. An actor, so passes stay off the main thread.
actor UsageCollector {
    private struct Key: Hashable {
        let pid: Int32
        let start: UInt64
        let path: String
    }

    private let chip = ChipEnergyReader()
    private let responsiblePID: (@convention(c) (Int32) -> Int32)?
    private let nanosecondsPerTick: Double
    private var threads: [Key: String?] = [:]
    private var projects: [String: String] = [:]

    init() {
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        nanosecondsPerTick = Double(timebase.numer) / Double(timebase.denom)
        // Private: macOS has no public way to ask which app a helper belongs to. Without it, each process counts as itself.
        // The handle is RTLD_DEFAULT.
        responsiblePID = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid")
            .map { unsafeBitCast($0, to: (@convention(c) (Int32) -> Int32).self) }
    }

    func sample() -> UsageSample? {
        guard var processes = readProcesses() else { return nil }
        let gpu = Self.gpuTime()
        // Only GPU time is public for system processes such as the one that draws the screen.
        let readable = Set(processes.map(\.pid))
        for pid in (gpu ?? [:]).keys where !readable.contains(pid) {
            processes.append(ProcessReading(
                pid: pid, parent: 1, responsible: pid, start: 0, path: Self.path(of: pid), project: nil,
                cpuNanoseconds: 0, energyNanojoules: 0, memoryBytes: 0
            ))
        }
        return UsageSample(
            time: ProcessInfo.processInfo.systemUptime, processes: processes,
            gpu: gpu, cpuTicks: Self.cpuTicks(), chip: chip?.read()
        )
    }

    private func readProcesses() -> [ProcessReading]? {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return nil }
        var pids = [Int32](repeating: 0, count: Int(count) + 128)
        let capacity = Int32(pids.count * MemoryLayout<Int32>.stride)
        let filled = pids.withUnsafeMutableBytes { proc_listallpids($0.baseAddress, capacity) }
        guard filled > 0 else { return nil }

        var seen: [Key: String?] = [:]
        let readings = pids.prefix(min(Int(filled), pids.count)).compactMap { pid -> ProcessReading? in
            guard pid > 0 else { return nil }
            var info = proc_bsdinfo()
            let infoSize = Int32(MemoryLayout<proc_bsdinfo>.size)
            guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, infoSize) == infoSize else { return nil }
            var usage = rusage_info_v6()
            let result = withUnsafeMutablePointer(to: &usage) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, RUSAGE_INFO_V6, $0)
                }
            }
            guard result == 0 else { return nil }
            let path = Self.path(of: pid)
            let key = Key(pid: pid, start: usage.ri_proc_start_abstime, path: path)
            let thread = threads[key] ?? Self.chatThread(of: pid)
            seen[key] = .some(thread)
            return ProcessReading(
                pid: pid, parent: Int32(info.pbi_ppid), responsible: responsiblePID?(pid) ?? pid,
                start: Double(usage.ri_proc_start_abstime) * nanosecondsPerTick / 1e9,
                path: path, project: thread.map { project(of: $0, pid: pid) },
                // Reported in clock ticks, which are not nanoseconds on Apple Silicon.
                cpuNanoseconds: UInt64(Double(usage.ri_user_time + usage.ri_system_time) * nanosecondsPerTick),
                energyNanojoules: usage.ri_energy_nj, memoryBytes: usage.ri_phys_footprint
            )
        }
        threads = seen
        return readings
    }

    private static func path(of pid: Int32) -> String {
        var buffer = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        return length > 0 ? String(decoding: buffer.prefix(Int(length)), as: UTF8.self) : ""
    }

    // MARK: Projects

    /// T3 Code marks everything a chat starts with the chat's ID. Only that one variable is kept.
    private static func chatThread(of pid: Int32) -> String? {
        var mib = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0 else { return nil }
        guard let match = Data(buffer.prefix(size)).range(of: Data("\0T3CODE_THREAD_ID=".utf8)) else { return nil }
        let value = buffer[match.upperBound..<size].prefix { $0 != 0 }
        return value.isEmpty ? nil : String(decoding: value, as: UTF8.self)
    }

    private func project(of thread: String, pid: Int32) -> String {
        if let known = projects[thread] { return known }
        if let title = Self.projectTitle(thread: thread) {
            projects[thread] = title
            return title
        }
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return "No project" }
        let folder = withUnsafeBytes(of: &info.pvi_cdir.vip_path) {
            String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
        }
        return folder.count > 1 ? (folder as NSString).lastPathComponent : "No project"
    }

    /// T3 Code has no public way to look this up, so this reads its own database. If that changes, the folder name is used.
    private static func projectTitle(thread: String) -> String? {
        let file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".t3/userdata/statev2.sqlite")
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        guard sqlite3_open_v2(file.path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return nil }
        sqlite3_busy_timeout(database, 50)
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        let sql = """
        SELECT p.title FROM orchestration_v2_projection_threads t
        JOIN projection_projects p ON p.project_id = t.project_id WHERE t.thread_id = ?
        """
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else { return nil }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        sqlite3_bind_text(statement, 1, thread, -1, transient)
        guard sqlite3_step(statement) == SQLITE_ROW, let title = sqlite3_column_text(statement, 0) else { return nil }
        return String(cString: title)
    }

    // MARK: Whole-Mac readings

    private static func gpuTime() -> [Int32: UInt64]? {
        var services: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &services) == KERN_SUCCESS
        else { return nil }
        defer { IOObjectRelease(services) }
        var totals: [Int32: UInt64] = [:]
        while case let service = IOIteratorNext(services), service != 0 {
            defer { IOObjectRelease(service) }
            var clients: io_iterator_t = 0
            guard IORegistryEntryGetChildIterator(service, kIOServicePlane, &clients) == KERN_SUCCESS else { continue }
            defer { IOObjectRelease(clients) }
            while case let client = IOIteratorNext(clients), client != 0 {
                defer { IOObjectRelease(client) }
                // The creator reads "pid 123, name".
                guard
                    let creator = property("IOUserClientCreator", of: client) as? String,
                    let pid = Int32(creator.dropFirst(4).prefix { $0 != "," }),
                    let usage = property("AppUsage", of: client) as? [[String: Any]]
                else { continue }
                for entry in usage {
                    totals[pid, default: 0] += (entry["accumulatedGPUTime"] as? NSNumber)?.uint64Value ?? 0
                }
            }
        }
        return totals.isEmpty ? nil : totals
    }

    private static func property(_ name: String, of entry: io_registry_entry_t) -> CFTypeRef? {
        IORegistryEntryCreateCFProperty(entry, name as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    private static func cpuTicks() -> (busy: UInt64, total: UInt64)? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let (user, system, idle, nice) = info.cpu_ticks
        let busy = UInt64(user) + UInt64(system) + UInt64(nice)
        return (busy, busy + UInt64(idle))
    }
}
