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
    /// macOS itself, plus everything that can't be read per process.
    case system

    var name: String {
        switch self {
        case .project(let name), .tool(let name): name
        case .app(let path): Tool.displayName(((path as NSString).lastPathComponent as NSString).deletingPathExtension)
        case .liveVideo: "Live video"
        case .system: "macOS"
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

        // A process whose GPU handle closed can report less than before; that is not negative use.
        var gpuTime: [Int32: Double] = [:]
        if let was = old.gpu, let now = new.gpu {
            for (pid, total) in now {
                let start = was[pid] ?? 0
                if total > start { gpuTime[pid] = Double(total - start) / 1e9 }
            }
        }
        let gpuTotal = gpuTime.values.reduce(0, +)
        var chipWatts: Double?
        var gpuWatts = 0.0
        if let was = old.chip, let now = new.chip, now.total >= was.total, now.gpu >= was.gpu {
            chipWatts = (now.total - was.total) / elapsed
            gpuWatts = (now.gpu - was.gpu) / elapsed
        }

        var byOwner: [UsageOwner: UsageRow] = [.system: UsageRow(id: .system)]
        var tools: [UsageOwner: [Tool: (watts: Double, memory: UInt64)]] = [:]
        for process in new.processes {
            var cpuSeconds = 0.0
            var watts = 0.0
            let earlier = before[process.pid].flatMap { $0.start == process.start ? $0 : nil }
            // Something that started since the last sample did all its work in between.
            if earlier != nil || process.start >= old.time {
                let cpuBefore = earlier?.cpuNanoseconds ?? 0
                let energyBefore = earlier?.energyNanojoules ?? 0
                if process.cpuNanoseconds > cpuBefore { cpuSeconds = Double(process.cpuNanoseconds - cpuBefore) / 1e9 }
                if process.energyNanojoules > energyBefore {
                    watts = Double(process.energyNanojoules - energyBefore) / 1e9 / elapsed
                }
            }
            let gpuSeconds = gpuTime.removeValue(forKey: process.pid) ?? 0
            if gpuTotal > 0 { watts += gpuWatts * gpuSeconds / gpuTotal }

            let owner = Self.owner(of: process, in: current)
            var row = byOwner[owner] ?? UsageRow(id: owner)
            row.watts += watts
            row.cpu += cpuSeconds / elapsed / Double(cores)
            row.gpu += gpuSeconds / elapsed
            row.memoryBytes += process.memoryBytes
            byOwner[owner] = row
            if cpuSeconds / elapsed >= Self.busyCores {
                busy.append(BusyProcess(pid: process.pid, start: process.start, owner: owner))
            }
            if let tool = Tool(path: process.path), tool.name != owner.name {
                let sum = tools[owner]?[tool] ?? (0, 0)
                tools[owner, default: [:]][tool] = (sum.watts + watts, sum.memory + process.memoryBytes)
            }
        }

        // macOS takes whatever the whole-Mac readings show that no readable process accounts for.
        if let was = old.cpuTicks, let now = new.cpuTicks, now.total > was.total, now.busy >= was.busy {
            let total = Double(now.busy - was.busy) / Double(now.total - was.total)
            cpu = total
            byOwner[.system]!.cpu += max(0, total - byOwner.values.reduce(0) { $0 + $1.cpu })
        }
        if old.gpu != nil, new.gpu != nil {
            gpu = min(1, gpuTotal / elapsed)
            byOwner[.system]!.gpu += gpuTime.values.reduce(0, +) / elapsed
        }
        if let memoryUsed {
            let read = byOwner.values.reduce(0) { $0 + $1.memoryBytes }
            byOwner[.system]!.memoryBytes += memoryUsed > read ? memoryUsed - read : 0
        }
        if let chipWatts {
            byOwner[.system]!.watts += max(0, chipWatts - byOwner.values.reduce(0) { $0 + $1.watts })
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

    /// `nil` for macOS's own helpers, which say nothing about what is being done.
    init?(path: String) {
        if path.contains("/CoreSimulator") {
            self.init(name: "iOS Simulator", app: nil)
        } else if path.contains("com.apple.WebKit.WebContent") {
            self.init(name: "Web page", app: nil)
        } else if path.hasSuffix("/WindowServer") {
            self.init(name: "Drawing the screen", app: nil)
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
