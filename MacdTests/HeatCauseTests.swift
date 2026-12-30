import XCTest
@testable import Macd

final class HeatCauseTests: XCTestCase {
    private let bar = UsageOwner.app("/Applications/Bar.app")
    private let house = UsageOwner.project("house")

    func testNothingToSayWhenCool() {
        XCTAssertNil(find(level: .cool))
    }

    func testHotNamesTheProjectThenItsTool() {
        let cause = find(level: .hot, activeFor: [house: 250])
        XCTAssertEqual(cause?.title, "house is heating your Mac")
        XCTAssertEqual(cause?.detail, "Blender, 60% of the heat, for 4 min")
    }

    func testWarmMacGetsAnAnswerToo() {
        XCTAssertEqual(find(level: .warm)?.title, "house is warming your Mac")
    }

    func testWorkingHardWithoutBeingHot() {
        XCTAssertEqual(find(level: .cool, watts: 12)?.title, "house is working hard")
    }

    func testMacOSAndTheUnidentifiedAreNamedOnlyWhenNothingElseHasARealShare() {
        XCTAssertEqual(find(level: .hot, system: 28)?.title, "house is heating your Mac")
        let macOS = find(level: .hot, share: 0.1, system: 28)
        XCTAssertEqual(macOS?.title, "macOS is heating your Mac")
        XCTAssertEqual(macOS?.detail, "Spotlight, 20% of the heat")
        let unidentified = find(level: .hot, share: 0.1, system: 28, leftover: .unaccounted)
        XCTAssertEqual(unidentified?.title, "Background work is heating your Mac")
        XCTAssertEqual(unidentified?.detail, "mac'd can't tell what, 20% of the heat")
        XCTAssertNil(find(level: .cool, share: 0.1, system: 28))
    }

    /// A build that just ended leaves the Mac hot while every app is idle.
    func testAHotButQuietMacIsCoolingDown() {
        XCTAssertEqual(find(level: .hot, watts: 0.7)?.title, "Your Mac is cooling down")
    }

    func testLongCallsAreNeverStuck() {
        XCTAssertNil(find(level: .cool, busy: (.liveVideo, 3 * 3600)))
    }

    func testStuckNeedsHalfAnHourAndWinsOverHot() {
        XCTAssertEqual(find(level: .hot, busy: (bar, 1799))?.owner, house)
        let cause = find(level: .hot, busy: (bar, 8 * 3600))
        XCTAssertEqual(cause?.title, "Bar looks stuck")
        XCTAssertEqual(cause?.detail, "Busy for 8 hours")
    }

    func testAppsWithWindowsAreBusyAndProjectsAreNeverStuck() {
        XCTAssertEqual(find(level: .cool, busy: (bar, 3600), windowed: ["/Applications/Bar.app"])?.title, "Bar is still busy")
        XCTAssertNil(find(level: .cool, busy: (house, 9 * 3600)))
    }

    func testMemoryPressureComesFirst() {
        let cause = find(level: .hot, pressure: true, busy: (bar, 3600))
        XCTAssertEqual(cause?.title, "Memory is running low")
        XCTAssertEqual(cause?.detail, "Bar uses the most: 30 GB of 64 GB")
    }

    func testLevelDoesNotFlicker() {
        XCTAssertEqual(HeatLevel(celsius: 78, was: .warm, thermalPressure: false), .warm)
        XCTAssertEqual(HeatLevel(celsius: 78, was: .hot, thermalPressure: false), .hot)
        XCTAssertEqual(HeatLevel(celsius: 58, was: .cool, thermalPressure: false), .cool)
        XCTAssertEqual(HeatLevel(celsius: 58, was: .warm, thermalPressure: false), .warm)
        XCTAssertEqual(HeatLevel(celsius: 42, was: .hot, thermalPressure: false), .cool)
        XCTAssertNil(HeatLevel(celsius: nil, was: nil, thermalPressure: false))
    }

    func testHistoryKeepsOnePointAMinuteForADayAndSurvivesSaving() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var history = HeatHistory()
        XCTAssertTrue(history.add(.init(date: start, celsius: 40, top: "house")))
        XCTAssertFalse(history.add(.init(date: start + 30, celsius: 41, top: nil)))
        XCTAssertTrue(history.add(.init(date: start + 60, celsius: 42, top: nil)))

        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString)/history.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        history.save(to: url)
        XCTAssertEqual(HeatHistory.load(from: url).points, history.points)

        XCTAssertTrue(history.add(.init(date: start + 86_430, celsius: 43, top: nil)))
        XCTAssertEqual(history.points.map(\.celsius), [42, 43])
        // The clock moved back.
        XCTAssertTrue(history.add(.init(date: start - 600, celsius: 44, top: nil)))
        XCTAssertEqual(history.points.map(\.celsius), [44])
    }

    private func find(
        level: HeatLevel, watts: Double = 5, share: Double = 0.6, system: Double = 1, leftover: UsageOwner = .system,
        pressure: Bool = false, busy: (UsageOwner, TimeInterval)? = nil,
        activeFor: [UsageOwner: TimeInterval] = [:], windowed: Set<String> = []
    ) -> HeatCause? {
        let report = UsageReport(rows: [
            UsageRow(id: house, watts: watts, heat: share, memoryBytes: 1 << 30, tools: ["Blender"]),
            UsageRow(id: bar, watts: 2, heat: 0.05, memoryBytes: 30 << 30),
            UsageRow(id: leftover, watts: system, heat: 0.2, memoryBytes: 40 << 30, tools: leftover == .system ? ["Spotlight"] : []),
        ])
        return HeatCause.find(
            in: report, level: level, memoryPressure: pressure,
            memory: MemoryUsage(usedBytes: 60 << 30, totalBytes: 64 << 30),
            busyFor: busy.map { [.init(pid: 1, start: 0, owner: $0.0): $0.1] } ?? [:],
            activeFor: activeFor, windowedApps: windowed
        )
    }
}
