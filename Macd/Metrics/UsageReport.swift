import Foundation

/// Who a process counts towards: one row in the menu.
nonisolated enum UsageOwner: Hashable, Sendable {
    case project(String)
    /// An app, by bundle path.
    case app(String)
    /// A program that belongs to no app or project, such as a database server.
    case tool(String)
    /// The macOS service behind FaceTime calls and screen sharing. It doesn't say which of them it is for.
    case liveVideo
    /// macOS itself.
    case system
    /// What the whole-Mac readings show that no process accounts for.
    case unaccounted

    var isProject: Bool {
        if case .project = self { true } else { false }
    }

    var name: String {
        switch self {
        case .project(let name), .tool(let name): name
        case .app(let path): Tool.displayName(((path as NSString).lastPathComponent as NSString).deletingPathExtension)
        case .liveVideo: "Live video"
        case .system: "macOS"
        case .unaccounted: "Unidentified"
        }
    }
}

nonisolated struct UsageRow: Identifiable, Sendable {
    let id: UsageOwner
    var watts = 0.0
    /// Share of the chip's power. `nil` when the chip's power can't be read.
    var heat: Double?
    /// Share of all cores.
    var cpu = 0.0
    var gpu = 0.0
    var memoryBytes: UInt64 = 0
    /// Plain names of what it is running, busiest first.
    var tools: [String] = []
    /// The app behind the busiest tool, for its icon.
    var toolApp: String?
}

/// What used the Mac between two samples.
nonisolated struct UsageReport: Sendable {
    struct BusyProcess: Hashable, Sendable {
        let pid: Int32
        let start: TimeInterval
        let owner: UsageOwner
    }

    var rows: [UsageRow] = []
    var cpu: Double?
    var gpu: Double?
    /// Processes using most of a core.
    var busy: [BusyProcess] = []

    static let busyCores = 0.8

    init(rows: [UsageRow]) {
        self.rows = rows
    }

    init?(from old: UsageSample, to new: UsageSample, memoryUsed: UInt64?, cores: Int = ProcessInfo.processInfo.processorCount) {
        let elapsed = new.time - old.time
        guard elapsed > 0.5 else { return nil }
        let before = Dictionary(uniqueKeysWithValues: old.processes.map { ($0.pid, $0) })
        let current = Dictionary(uniqueKeysWithValues: new.processes.map { ($0.pid, $0) })

        // A connection opened since the last sample did all its work in between. One that closed
        // takes its last slice with it.
        var gpuTime: [Int32: Double] = [:]
        if let was = old.gpu, let now = new.gpu {
            for (id, client) in now {
                let start = was[id]?.nanoseconds ?? 0
                if client.nanoseconds > start { gpuTime[client.pid, default: 0] += Double(client.nanoseconds - start) / 1e9 }
            }
        }
        let gpuTotal = gpuTime.values.reduce(0, +)
        var chipWatts: Double?
        var gpuWatts = 0.0
        if let was = old.chip, let now = new.chip, now.total >= was.total, now.gpu >= was.gpu {
            chipWatts = (now.total - was.total) / elapsed
            gpuWatts = (now.gpu - was.gpu) / elapsed
        }

        // A child that was sampled and then exited joins its parent's child total with its whole life,
        // its children's, and those of its children that exited with it. Only the part since the last
        // sample is new.
        let vanished = old.processes.filter { current[$0.pid].map(Self.same($0)) != true }
        let vanishedChildren = Dictionary(grouping: vanished, by: \.parent)
        func known(_ process: ProcessReading, _ visited: Set<Int32> = []) -> UInt64 {
            guard !visited.contains(process.pid) else { return 0 }
            return (vanishedChildren[process.pid] ?? []).reduce(process.cpuNanoseconds + process.childCpuNanoseconds) {
                $0 + known($1, visited.union([process.pid]))
            }
        }
        var counted: [Int32: UInt64] = [:]
        for process in vanished { counted[process.parent, default: 0] += known(process) }

        var byOwner: [UsageOwner: UsageRow] = [.system: UsageRow(id: .system), .unaccounted: UsageRow(id: .unaccounted)]
        var tools: [UsageOwner: [Tool: (watts: Double, memory: UInt64)]] = [:]
        // CPU joules by owner and tool. The chip's CPU power is shared out in proportion to them.
        var energy: [UsageOwner: Double] = [:]
        var toolEnergy: [UsageOwner: [Tool: Double]] = [:]
        func addEnergy(_ joules: Double, to owner: UsageOwner, tool: Tool?) {
            energy[owner, default: 0] += joules
            if let tool, tool.name != owner.name { toolEnergy[owner, default: [:]][tool, default: 0] += joules }
        }
        var exited: [(owner: UsageOwner, tool: Tool?, seconds: Double)] = []
        var unmetered: [(owner: UsageOwner, tool: Tool?, seconds: Double)] = []
        var measured = (seconds: 0.0, joules: 0.0)
        var gpuGiven = 0.0
        for process in new.processes {
            var cpuSeconds = 0.0
            var joules = 0.0
            let earlier = before[process.pid].flatMap { Self.same($0)(process) ? $0 : nil }
            // Something that started since the last sample did all its work in between.
            if earlier != nil || process.start >= old.time {
                let cpuBefore = earlier?.cpuNanoseconds ?? 0
                let energyBefore = earlier?.energyNanojoules ?? 0
                if process.cpuNanoseconds > cpuBefore { cpuSeconds = Double(process.cpuNanoseconds - cpuBefore) / 1e9 }
                if process.energyNanojoules > energyBefore { joules = Double(process.energyNanojoules - energyBefore) / 1e9 }
                if process.metered {
                    measured.seconds += cpuSeconds
                    measured.joules += joules
                }
            }
            var childSeconds = 0.0
            if earlier != nil || process.start >= old.time {
                let known = (earlier?.childCpuNanoseconds ?? 0) + (counted[process.pid] ?? 0)
                if process.childCpuNanoseconds > known { childSeconds = Double(process.childCpuNanoseconds - known) / 1e9 }
            }
            let gpuSeconds = gpuTime.removeValue(forKey: process.pid) ?? 0
            let watts = gpuTotal > 0 ? gpuWatts * gpuSeconds / gpuTotal : 0
            gpuGiven += watts

            let owner = Self.owner(of: process, in: current)
            let tool = Tool(path: process.path)
            if childSeconds > 0 { exited.append((owner, tool, childSeconds)) }
            if process.metered { addEnergy(joules, to: owner, tool: tool) } else if cpuSeconds > 0 { unmetered.append((owner, tool, cpuSeconds)) }
            var row = byOwner[owner] ?? UsageRow(id: owner)
            row.watts += watts
            row.cpu += cpuSeconds / elapsed / Double(cores)
            row.gpu += gpuSeconds / elapsed
            row.memoryBytes += process.memoryBytes
            byOwner[owner] = row
            if cpuSeconds / elapsed >= Self.busyCores {
                busy.append(BusyProcess(pid: process.pid, start: process.start, owner: owner))
            }
            if let tool, tool.name != owner.name {
                let sum = tools[owner]?[tool] ?? (0, 0)
                tools[owner, default: [:]][tool] = (sum.watts + watts, sum.memory + process.memoryBytes)
            }
        }

        // ponytail: macOS keeps no energy for exited processes, ones read through ps, or work no process
        // accounts for, so they weigh the average joules per CPU second of the processes it measured.
        // Off when the mix of fast and efficiency cores differs.
        let joulesPerSecond = measured.seconds > 0 && measured.joules > 0 ? measured.joules / measured.seconds : 1
        var wholeCPU: Double?
        if let was = old.cpuTicks, let now = new.cpuTicks, now.total > was.total, now.busy >= was.busy {
            wholeCPU = Double(now.busy - was.busy) / Double(now.total - was.total)
        }
        // Exited children can only explain CPU no running process accounts for. A child reaped by a
        // process other than its parent can make them claim more.
        let claimed = exited.reduce(0) { $0 + $1.seconds } / elapsed / Double(cores)
        let unexplained = wholeCPU.map { max(0, $0 - byOwner.values.reduce(0) { $0 + $1.cpu }) }
        let scale = unexplained.map { claimed > $0 ? $0 / claimed : 1 } ?? 1
        for (owner, tool, all) in exited {
            let seconds = all * scale
            byOwner[owner]!.cpu += seconds / elapsed / Double(cores)
            addEnergy(joulesPerSecond * seconds, to: owner, tool: tool)
        }
        for (owner, tool, seconds) in unmetered { addEnergy(joulesPerSecond * seconds, to: owner, tool: tool) }

        // Whatever the whole-Mac readings show that no process accounts for stays unidentified.
        if let total = wholeCPU {
            cpu = total
            let left = max(0, total - byOwner.values.reduce(0) { $0 + $1.cpu })
            byOwner[.unaccounted]!.cpu += left
            addEnergy(joulesPerSecond * left * elapsed * Double(cores), to: .unaccounted, tool: nil)
        }
        if old.gpu != nil, new.gpu != nil {
            gpu = min(1, gpuTotal / elapsed)
            let unnamed = gpuTime.values.reduce(0, +)
            byOwner[.unaccounted]!.gpu += unnamed / elapsed
            if gpuTotal > 0 {
                byOwner[.unaccounted]!.watts += gpuWatts * unnamed / gpuTotal
                gpuGiven += gpuWatts * unnamed / gpuTotal
            }
            // Work on several GPU queues at once can add up to more than the time that passed.
            for owner in byOwner.keys { byOwner[owner]!.gpu = min(1, byOwner[owner]!.gpu) }
        }
        if let memoryUsed {
            let read = byOwner.values.reduce(0) { $0 + $1.memoryBytes }
            // Mostly the kernel's own and wired memory.
            byOwner[.system]!.memoryBytes += memoryUsed > read ? memoryUsed - read : 0
        }
        // The rest of the chip's power, idle and memory power included, goes with the CPU work.
        // Without the chip's reading, each process's own energy is all there is.
        let pool = chipWatts.map { max(0, $0 - gpuGiven) }
        let totalEnergy = energy.values.reduce(0, +)
        let perJoule = pool.map { totalEnergy > 0 ? $0 / totalEnergy : 0 } ?? 1 / elapsed
        for (owner, joules) in energy { byOwner[owner, default: UsageRow(id: owner)].watts += joules * perJoule }
        for (owner, all) in toolEnergy {
            for (tool, joules) in all { tools[owner]?[tool]?.watts += joules * perJoule }
        }
        if let pool, totalEnergy == 0 { byOwner[.unaccounted]!.watts += pool }
        if chipWatts != nil {
            let total = byOwner.values.reduce(0) { $0 + $1.watts }
            if total > 0 {
                for owner in byOwner.keys { byOwner[owner]!.heat = byOwner[owner]!.watts / total }
            }
        }

        for (owner, all) in tools {
            // The screen is always being drawn; it is only worth a mention when it takes real power.
            let used = owner == .system ? all.filter { $0.value.watts >= 0.5 } : all
            // Below half a watt the order is noise, so the larger tool comes first instead.
            func rank(_ use: (watts: Double, memory: UInt64)) -> (Double, UInt64) { (use.watts >= 0.5 ? use.watts : 0, use.memory) }
            let ranked = used.sorted { rank($0.value) > rank($1.value) }.map(\.key)
            byOwner[owner]!.tools = ranked.prefix(2).map(\.name)
            byOwner[owner]!.toolApp = ranked.first?.app
        }
        byOwner[.liveVideo]?.tools = ["Call or screen sharing"]
        rows = Array(byOwner.values)
    }

    // MARK: Ownership

    static func owner(of process: ProcessReading, in all: [Int32: ProcessReading]) -> UsageOwner {
        if process.path == "/usr/libexec/avconferenced" { return .liveVideo }
        let responsible = all[process.responsible]
        if let project = project(of: process, in: all) {
            // An installed app opened from a chat, or Codex's shared helper, carries that chat's ID
            // but isn't the chat's work.
            if let responsible, responsible.project == project, isShared(responsible.path) {
                return program(at: responsible.path)
            }
            return .project(project)
        }
        for path in [responsible?.path, process.path] {
            if let path, !path.isEmpty, !isSystem(path) { return program(at: path) }
        }
        return .system
    }

    /// Apple's own tools, Xcode's included, hide their environment, so they take the project of
    /// whatever started them.
    private static func project(of process: ProcessReading, in all: [Int32: ProcessReading]) -> String? {
        var next: ProcessReading? = process
        var visited: Set<Int32> = []
        while let candidate = next, visited.insert(candidate.pid).inserted {
            if let project = candidate.project { return project }
            next = all[candidate.parent]
        }
        return nil
    }

    /// The same process in two samples. `ps` gives no start time, so its readings match on path too.
    private static func same(_ a: ProcessReading) -> (ProcessReading) -> Bool {
        { $0.start == a.start && (a.metered || $0.path == a.path) }
    }

    private static func program(at path: String) -> UsageOwner {
        if let app = Tool.bundle(in: path) { return .app(app) }
        return .tool(Tool(path: path)?.name ?? (path as NSString).lastPathComponent)
    }

    private static func isShared(_ path: String) -> Bool {
        path.contains("/app-server-daemon/") || (path.contains("/Applications/") && Tool.bundle(in: path) != nil)
    }

    static func isSystem(_ path: String) -> Bool {
        if path.contains("/System/Applications/") || path.contains("/CoreSimulator") { return false }
        return ["/System/", "/usr/bin/", "/usr/sbin/", "/usr/libexec/", "/usr/lib/", "/bin/", "/sbin/", "/Library/Apple/"]
            .contains { path.hasPrefix($0) }
    }
}

/// A program by the name people know it by.
nonisolated struct Tool: Hashable, Sendable {
    let name: String
    let app: String?

    private static let names = [
        "node": "Node.js", "ffmpeg": "FFmpeg", "ffprobe": "FFmpeg", "claude": "Claude", "codex": "Codex",
        "bun": "Bun", "deno": "Deno", "postgres": "PostgreSQL", "redis-server": "Redis", "mysqld": "MySQL",
        "rustc": "Rust", "cargo": "Rust", "go": "Go", "ruby": "Ruby", "java": "Java", "git": "Git",
        "opencode": "OpenCode", "adb": "Android tools",
    ]

    /// macOS services whose work people would recognise.
    private static let services = [
        "mds": "Spotlight", "mds_stores": "Spotlight", "mdworker": "Spotlight", "mdworker_shared": "Spotlight",
        "backupd": "Time Machine", "softwareupdated": "Software Update", "XprotectService": "Malware scan",
        "XProtectPluginService": "Malware scan", "photoanalysisd": "Photos analysis", "mediaanalysisd": "Photos analysis",
        "bird": "iCloud sync", "cloudd": "iCloud sync", "duetexpertd": "Siri suggestions", "siriknowledged": "Siri suggestions",
    ]

    /// `nil` for other macOS helpers, which say nothing about what is being done.
    init?(path: String) {
        if path.contains("/CoreSimulator") {
            self.init(name: "iOS Simulator", app: nil)
        } else if path.contains("com.apple.WebKit.WebContent") {
            self.init(name: "Web page", app: nil)
        } else if path.hasSuffix("/WindowServer") {
            self.init(name: "Drawing the screen", app: nil)
        } else if UsageReport.isSystem(path), let name = Self.services[(path as NSString).lastPathComponent] {
            self.init(name: name, app: nil)
        } else if path.isEmpty || UsageReport.isSystem(path) {
            return nil
        } else if let app = Self.bundle(in: path) {
            self.init(name: UsageOwner.app(app).name, app: app)
        } else {
            let file = (path as NSString).lastPathComponent
            // Claude Code's program file is named after its version number.
            let name = path.contains("/claude/versions/") ? "Claude"
                : file.lowercased().hasPrefix("python") ? "Python"
                : Self.displayName(file)
            self.init(name: name, app: nil)
        }
    }

    static func displayName(_ file: String) -> String {
        names[file] ?? file
    }

    private init(name: String, app: String?) {
        self.name = name
        self.app = app
    }

    /// The outermost app in a path. Python ships inside an app bundle but isn't an app.
    static func bundle(in path: String) -> String? {
        guard !path.contains("/Python.framework/"), let end = path.range(of: ".app/") else { return nil }
        return String(path[..<path.index(before: end.upperBound)])
    }
}
