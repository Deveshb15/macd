import Darwin
import XCTest
@testable import Macd

final class UsageReportTests: XCTestCase {
    private let t3 = "/Applications/T3 Code.app/Contents/MacOS/T3 Code"
    private let node = "/opt/homebrew/bin/node"

    func testHelpersCountTowardsTheAppMacOSHoldsResponsible() {
        let web = "/System/Library/Frameworks/WebKit.framework/XPCServices/com.apple.WebKit.WebContent.xpc/Contents/MacOS/com.apple.WebKit.WebContent"
        let bar = "/Applications/Bar.app/Contents/MacOS/Bar"
        let report = report(
            from: [process(10, path: bar), process(11, responsible: 10, path: web)],
            to: [process(10, path: bar, cpu: 1, memory: 100), process(11, responsible: 10, path: web, cpu: 3, memory: 200)]
        )
        let row = report.row(.app("/Applications/Bar.app"))
        XCTAssertEqual(row?.memoryBytes, 300)
        XCTAssertEqual(row?.cpu ?? 0, 0.5, accuracy: 0.001) // 4 s of work in 2 s on 4 cores
        XCTAssertEqual(row?.tools, ["Web page"])
        XCTAssertEqual(report.busy.map(\.pid), [11])
    }

    func testChatWorkCountsTowardsItsProject() {
        let all = [
            process(10, path: t3),
            process(11, parent: 10, responsible: 10, path: node, project: "house"),
            // Apple's own tools hide the chat they came from.
            process(12, parent: 11, responsible: 10, path: "/bin/zsh"),
            process(13, parent: 10, responsible: 10, path: "/Applications/T3 Code.app/Contents/Frameworks/Helper"),
            // A development build runs as its own app, but is still the project's.
            process(14, path: "/Users/me/desk/node_modules/electron/dist/Electron.app/Contents/MacOS/Electron", project: "desk"),
            process(15, parent: 12, responsible: 10, path: "/Applications/Xcode.app/Contents/Developer/usr/bin/xcodebuild"),
        ]
        XCTAssertEqual(owners(all), [.app("/Applications/T3 Code.app"), .project("house"), .project("house"),
                                     .app("/Applications/T3 Code.app"), .project("desk"), .project("house")])
    }

    func testInstalledAppsAndCodexHelperOpenedFromAChatAreNotItsWork() {
        let codex = "/Users/me/.codex/packages/app-server-daemon/releases/1/bin/codex"
        let all = [
            process(10, path: "/Applications/Notes.app/Contents/MacOS/Notes", project: "notes"),
            process(11, path: codex, project: "house"),
            process(12, parent: 11, responsible: 11, path: node, project: "garden"),
        ]
        XCTAssertEqual(owners(all), [.app("/Applications/Notes.app"), .tool("Codex"), .project("garden")])
    }

    func testParentCyclesEndAndSystemProcessesAreMacOS() {
        XCTAssertEqual(owners([process(20, parent: 21, path: "/bin/sh"), process(21, parent: 20, path: "/bin/sh")]), [.system, .system])
        XCTAssertEqual(owners([process(22, path: "/System/Applications/Music.app/Contents/MacOS/Music")]), [.app("/System/Applications/Music.app")])
    }

    func testLiveVideoIsSeparateFromMacOS() {
        XCTAssertEqual(owners([process(30, path: "/usr/libexec/avconferenced")]), [.liveVideo])
    }

    func testReusedPIDCountsOnlyWorkSinceTheLastSample() {
        let old = [process(10, start: 1, path: node, cpu: 50)]
        XCTAssertEqual(report(from: old, to: [process(10, start: 101, path: node, cpu: 2)]).row(.tool("Node.js"))?.cpu ?? 0, 0.25, accuracy: 0.001)
        // Seen for the first time but older than the last sample: how much is recent is unknown.
        XCTAssertEqual(report(from: [], to: old).row(.tool("Node.js"))?.cpu, 0)
    }

    func testHeatSplitsGPUPowerByGPUTimeAndLeavesTheRestToMacOS() {
        let blender = "/Applications/Blender.app/Contents/MacOS/Blender"
        let report = report(
            from: [process(10, path: blender), process(11, path: node)],
            to: [process(10, path: blender, joules: 4), process(11, path: node, joules: 4)],
            gpu: ([10: 0, 99: 5_000_000_000], [10: 1_500_000_000, 99: 5_500_000_000]),
            chip: (ChipEnergy(total: 0, gpu: 0), ChipEnergy(total: 40, gpu: 20))
        )
        // Per second over 2 s: 20 W in all, 10 W of it GPU. Blender did 3/4 of the GPU's work.
        XCTAssertEqual(report.row(.app("/Applications/Blender.app"))?.watts ?? 0, 9.5, accuracy: 0.001)
        XCTAssertEqual(report.row(.tool("Node.js"))?.heat ?? 0, 0.1, accuracy: 0.001)
        XCTAssertEqual(report.row(.system)?.watts ?? 0, 8.5, accuracy: 0.001)
        XCTAssertEqual(report.row(.system)?.gpu ?? 0, 0.25, accuracy: 0.001)
        XCTAssertEqual(report.gpu ?? 0, 1, accuracy: 0.001)
    }

    func testMissingChipPowerGivesNoHeatRatherThanAWrongOne() {
        let report = report(from: [process(10, path: node)], to: [process(10, path: node, joules: 4)])
        XCTAssertTrue(report.rows.allSatisfy { $0.heat == nil })
        XCTAssertNil(report.gpu)
    }

    func testToolNames() {
        XCTAssertEqual(Tool(path: "/opt/homebrew/Frameworks/Python.framework/Versions/3.12/Resources/Python.app/Contents/MacOS/Python")?.name, "Python")
        XCTAssertEqual(Tool(path: "/Users/me/.local/share/claude/versions/2.1.0")?.name, "Claude")
        XCTAssertEqual(Tool(path: "/Users/me/.local/share/claude/versions/bundles/2.1.358/claude.app/Contents/MacOS/claude")?.name, "Claude")
        XCTAssertEqual(Tool(path: "/opt/homebrew/bin/ffmpeg")?.name, "FFmpeg")
        XCTAssertNil(Tool(path: "/bin/zsh"))
    }

    /// CPU time comes in clock ticks. Read as nanoseconds it is about 42 times too low on Apple Silicon.
    func testCollectorReportsRealCPUTime() async throws {
        let collector = UsageCollector()
        let first = await collector.sample()
        let before = clock()
        while clock() - before < CLOCKS_PER_SEC / 2 {}
        let second = await collector.sample()
        let used = { (sample: UsageSample?) in sample?.processes.first { $0.pid == getpid() }?.cpuNanoseconds }
        let seconds = Double(try XCTUnwrap(used(second)) - XCTUnwrap(used(first))) / 1e9
        XCTAssertGreaterThan(seconds, 0.45)
        XCTAssertLessThan(seconds, 5)
    }

    // MARK: Helpers

    private func owners(_ all: [ProcessReading]) -> [UsageOwner] {
        let byPID = Dictionary(uniqueKeysWithValues: all.map { ($0.pid, $0) })
        return all.map { UsageReport.owner(of: $0, in: byPID) }
    }

    private func report(
        from old: [ProcessReading], to new: [ProcessReading],
        gpu: ([Int32: UInt64], [Int32: UInt64])? = nil, chip: (ChipEnergy, ChipEnergy)? = nil
    ) -> UsageReport {
        UsageReport(
            from: UsageSample(time: 100, processes: old, gpu: gpu?.0, cpuTicks: nil, chip: chip?.0),
            to: UsageSample(time: 102, processes: new, gpu: gpu?.1, cpuTicks: nil, chip: chip?.1),
            memoryUsed: nil, cores: 4
        )!
    }

    private func process(
        _ pid: Int32, parent: Int32 = 1, responsible: Int32? = nil, start: TimeInterval = 1, path: String,
        project: String? = nil, cpu: Double = 0, joules: Double = 0, memory: UInt64 = 0
    ) -> ProcessReading {
        ProcessReading(
            pid: pid, parent: parent, responsible: responsible ?? pid, start: start, path: path, project: project,
            cpuNanoseconds: UInt64(cpu * 1e9), energyNanojoules: UInt64(joules * 1e9), memoryBytes: memory
        )
    }
}

private extension UsageReport {
    func row(_ owner: UsageOwner) -> UsageRow? { rows.first { $0.id == owner } }
}
