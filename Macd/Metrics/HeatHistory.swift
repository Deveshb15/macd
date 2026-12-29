import Foundation

/// A temperature a minute for the last day, kept on this Mac only.
nonisolated struct HeatHistory: Sendable {
    struct Point: Codable, Equatable, Sendable {
        let date: Date
        let celsius: Double
        /// What was using the most power then.
        let top: String?
    }

    static let length: TimeInterval = 24 * 3600
    static let file = URL.cachesDirectory.appending(path: "com.devesh.macd/heat-history.json")

    private(set) var points: [Point] = []

    /// Returns whether the point was kept: one a minute is enough for the graph.
    mutating func add(_ point: Point) -> Bool {
        if let last = points.last {
            // The clock can move back; later points would break the graph's order.
            if last.date > point.date { points.removeAll { $0.date > point.date } }
            if let last = points.last, point.date.timeIntervalSince(last.date) < 60 { return false }
        }
        points.append(point)
        points.removeAll { point.date.timeIntervalSince($0.date) > Self.length }
        return true
    }

    /// Since midnight, or the last six hours when the day has just begun.
    func today(now: Date, calendar: Calendar = .current) -> [Point] {
        let start = min(calendar.startOfDay(for: now), now.addingTimeInterval(-6 * 3600))
        return points.filter { $0.date >= start && $0.date <= now }
    }

    static func load(from url: URL = file) -> HeatHistory {
        guard
            let data = try? Data(contentsOf: url),
            let points = try? JSONDecoder().decode([Point].self, from: data)
        else { return HeatHistory() }
        var history = HeatHistory()
        history.points = points.sorted { $0.date < $1.date }
        return history
    }

    func save(to url: URL = file) {
        // A graph that can't be saved starts over next launch; nothing else depends on it.
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(points).write(to: url, options: .atomic)
    }
}
