import Foundation

nonisolated enum HeatLevel: String, Sendable {
    case cool = "Cool", warm = "Warm", hot = "Hot"

    /// Leaving Hot or Warm takes a clear drop, so the word and the card don't flicker at the edge.
    init?(celsius: Double?, was: HeatLevel?, thermalPressure: Bool) {
        if thermalPressure {
            self = .hot
            return
        }
        guard let celsius else { return nil }
        self = celsius >= (was == .hot ? 75 : 80) ? .hot : celsius >= (was == .hot || was == .warm ? 55 : 60) ? .warm : .cool
    }
}

/// The one thing worth knowing right now, if anything is.
nonisolated struct HeatCause: Equatable, Sendable {
    let owner: UsageOwner
    let title: String
    let detail: String

    static let stuckAfter: TimeInterval = 30 * 60
    static let workingWatts = 10.0
    static let nameableShare = 0.15
    /// Below this an app isn't counted as working, so its "for 4 min" starts over.
    static let activeWatts = 3.0

    /// First match wins: memory is tight, something is stuck, the Mac is
    /// hot or warm, something works hard.
    static func find(
        in report: UsageReport, level: HeatLevel?, memoryPressure: Bool, memory: MemoryUsage?,
        busyFor: [UsageReport.BusyProcess: TimeInterval], activeFor: [UsageOwner: TimeInterval],
        windowedApps: Set<String>
    ) -> HeatCause? {
        if memoryPressure, let row = report.rows.filter({ $0.id != .system && $0.id != .unaccounted }).max(by: { $0.memoryBytes < $1.memoryBytes }) {
            let total = memory.map { " of \(Formatters.memory($0.totalBytes))" } ?? ""
            return .init(
                owner: row.id, title: "Memory is running low",
                detail: "\(row.id.name) uses the most: \(Formatters.memory(row.memoryBytes))\(total)"
            )
        }

        // A long job started by a chat may be real work, so projects are never called stuck.
        let stuck = busyFor.filter { process, seconds in
            switch process.owner {
            case .app, .tool: seconds >= stuckAfter
            case .project, .liveVideo, .system, .unaccounted: false
            }
        }.max { $0.value < $1.value }
        if let stuck {
            // Something with windows could be exporting or rendering; a menu bar app shouldn't be.
            var windowed = false
            if case .app(let path) = stuck.key.owner { windowed = windowedApps.contains(path) }
            let name = stuck.key.owner.name
            return .init(
                owner: stuck.key.owner, title: windowed ? "\(name) is still busy" : "\(name) looks stuck",
                detail: "Busy for \(duration(stuck.value))"
            )
        }

        let ranked = report.rows.sorted { ($0.watts, $0.cpu) > ($1.watts, $1.cpu) }
        // macOS's own share and the unidentified one can't be broken down further, so anything with a real
        // share is named first. A share of a quiet Mac is still quiet, so it also needs real power.
        let named = ranked.first {
            $0.id != .system && $0.id != .unaccounted && $0.watts >= Self.activeWatts && $0.heat ?? 0 >= Self.nameableShare
        }
        guard let top = named ?? ranked.first else { return nil }
        // Temperature lags minutes behind the work that caused it.
        if level != nil, level != .cool, top.watts < Self.activeWatts {
            return .init(owner: .system, title: "Your Mac is cooling down", detail: "Nothing is working hard right now")
        }
        let action: String
        if level == .hot {
            action = "is heating your Mac"
        } else if level == .warm {
            action = "is warming your Mac"
        } else if top.id != .system, top.id != .unaccounted, top.watts >= workingWatts {
            action = "is working hard"
        } else {
            return nil
        }
        var subject = top.id.name
        var detail: [String] = []
        if top.id == .unaccounted {
            subject = "Background work"
            detail.append("mac'd can't tell what")
        } else if top.id == .system || top.id.isProject, let tool = top.tools.first {
            // How much each tool did isn't tracked over time, so the project is the one named.
            detail.append(tool)
        }
        if let heat = top.heat { detail.append("\(Formatters.percent(heat)) of the heat") }
        if let seconds = activeFor[top.id], seconds >= 60 { detail.append("for \(duration(seconds))") }
        return .init(owner: top.id, title: "\(subject) \(action)", detail: detail.joined(separator: ", "))
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds / 60)
        guard minutes >= 60 else { return "\(minutes) min" }
        return minutes < 120 ? "1 hour" : "\(minutes / 60) hours"
    }
}
