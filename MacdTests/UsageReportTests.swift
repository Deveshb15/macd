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

    /// A build's compilers each live a second or two, so most start and exit between samples.
    func testExitedChildrenCountTowardsTheirParentsProject() {
        let build = "/Applications/Xcode.app/Contents/SharedFrameworks/SwiftBuild.framework/Versions/A/PlugIns/SWBBuildService.bundle/Contents/MacOS/SWBBuildService"
        let shell = process(10, path: "/bin/zsh", project: "house")
        let report = report(
            // Compiler 12 was sampled with 1 s of work and has exited since, after 1 more.
            from: [shell, process(11, parent: 10, path: build, cpu: 1, childCPU: 5),
                   // Its own children's 3 s were counted already, through its child total.
                   process(12, parent: 11, path: "/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift-frontend", cpu: 1, childCPU: 3),
                   process(20, path: node)],
            // 6 s more of exited children: 2 from compiler 12, 4 from ones never sampled.
            to: [shell, process(11, parent: 10, path: build, cpu: 1, childCPU: 14), process(20, path: node, cpu: 2, joules: 4)],
            chip: (ChipEnergy(total: 0, gpu: 0), ChipEnergy(total: 40, gpu: 0))
        )
        let row = report.row(.project("house"))
        XCTAssertEqual(row?.cpu ?? 0, 0.625, accuracy: 0.001) // 5 s in 2 s on 4 cores
        // Node.js used 2 J per CPU second, so the compilers weigh 10 J against its 4.
        XCTAssertEqual(row?.heat ?? 0, 10.0 / 14, accuracy: 0.001)
        XCTAssertEqual(row?.tools, ["Xcode"])
        XCTAssertEqual(report.row(.unaccounted)?.watts ?? 1, 0, accuracy: 0.001)
        XCTAssertEqual(self.report(from: [shell], to: [process(10, start: 50, path: "/bin/zsh", project: "house", childCPU: 9)])
            .row(.project("house"))?.cpu, 0, "a reused PID's children are not new work")
    }

    /// Found live: a build's service starts, runs compilers and exits, all between two samples.
    func testExitedChildrenOfNewAndExitedParentsAreCountedOnce() {
        let build = "/Applications/Xcode.app/Contents/Developer/usr/bin/xcodebuild"
        let service = "/Applications/Xcode.app/Contents/SharedFrameworks/SwiftBuild.framework/SWBBuildService"
        let shell = process(10, path: "/bin/zsh", project: "house")
        // Started since the last sample: all of its children's time is new.
        let started = report(from: [shell], to: [shell, process(11, parent: 10, start: 101, path: build, cpu: 1, childCPU: 4)])
        XCTAssertEqual(started.row(.project("house"))?.cpu ?? 0, 0.625, accuracy: 0.001)

        // The service's 20 s of compilers were counted while it ran. It did 3 s more, then it and
        // the build exited, and the shell received all of it.
        let ended = report(
            from: [shell, process(11, parent: 10, path: build, cpu: 1, childCPU: 2),
                   process(12, parent: 11, path: service, cpu: 1, childCPU: 20)],
            to: [process(10, path: "/bin/zsh", project: "house", childCPU: 27)]
        )
        XCTAssertEqual(ended.row(.project("house"))?.cpu ?? 0, 0.375, accuracy: 0.001)
    }

    func testExitedChildrenNeverClaimMoreThanTheMacUsed() {
        let shell = process(10, path: "/bin/zsh", project: "house")
        let report = report(
            from: [shell, process(11, parent: 10, path: node)],
            to: [shell, process(11, parent: 10, path: node, cpu: 1, childCPU: 4)],
            ticks: ((0, 0), (50, 100))
        )
        // Half the Mac was busy; Node.js running explains a quarter of that, children the rest.
        XCTAssertEqual(report.row(.project("house"))?.cpu ?? 0, 0.5, accuracy: 0.001)
        XCTAssertEqual(report.row(.unaccounted)?.cpu ?? 1, 0, accuracy: 0.001)
    }

    /// Root's processes come from ps: CPU but no energy, and no start time.
    func testProcessesReadThroughPSGetEstimatedPowerAndMatchOnPath() {
        let spotlight = "/System/Library/Frameworks/CoreServices.framework/Frameworks/Metadata.framework/Support/mds_stores"
        func root(_ path: String, cpu: Double) -> ProcessReading {
            ProcessReading(pid: 30, parent: 1, responsible: 30, start: 0, path: path, project: nil,
                           cpuNanoseconds: UInt64(cpu * 1e9), energyNanojoules: 0, memoryBytes: 0, metered: false)
        }
        let report = report(
            from: [process(11, path: node), root(spotlight, cpu: 10)],
            to: [process(11, path: node, cpu: 2, joules: 4), root(spotlight, cpu: 12)],
            chip: (ChipEnergy(total: 0, gpu: 0), ChipEnergy(total: 20, gpu: 0))
        )
        let macOS = report.row(.system)
        XCTAssertEqual(macOS?.cpu ?? 0, 0.25, accuracy: 0.001)
        XCTAssertEqual(macOS?.heat ?? 0, 0.5, accuracy: 0.001) // as much CPU as Node.js, at its rate
        XCTAssertEqual(macOS?.tools, ["Spotlight"])
        XCTAssertEqual(report.row(.unaccounted)?.watts ?? 1, 0, accuracy: 0.001)
        // A new process on the same PID isn't the old one.
        XCTAssertEqual(self.report(from: [root(spotlight, cpu: 10)], to: [root("/usr/sbin/cron", cpu: 12)]).row(.system)?.cpu, 0)
        XCTAssertEqual(UsageCollector.cpuSeconds("61:02.49") ?? 0, 3662.49, accuracy: 0.001)
        XCTAssertEqual(UsageCollector.cpuSeconds("1:01:02.49") ?? 0, 3662.49, accuracy: 0.001)
        XCTAssertNil(UsageCollector.cpuSeconds("-"))
    }

    func testHeatSplitsGPUPowerByGPUTimeAndTheRestByCPUEnergy() {
        let blender = "/Applications/Blender.app/Contents/MacOS/Blender"
        let report = report(
            from: [process(10, path: blender), process(11, path: node)],
            to: [process(10, path: blender, joules: 4), process(11, path: node, joules: 4)],
            // Blender's second connection opened since the last sample.
            gpu: ([1: .init(pid: 10, nanoseconds: 0), 2: .init(pid: 99, nanoseconds: 5_000_000_000)],
                  [1: .init(pid: 10, nanoseconds: 1_000_000_000), 3: .init(pid: 10, nanoseconds: 500_000_000),
                   2: .init(pid: 99, nanoseconds: 5_500_000_000)]),
            chip: (ChipEnergy(total: 0, gpu: 0), ChipEnergy(total: 40, gpu: 20))
        )
        // Per second over 2 s: 20 W in all, 10 W of it GPU. Blender did 3/4 of the GPU's work, and the
        // other 10 W go with the CPU work, which Blender and Node.js split evenly.
        XCTAssertEqual(report.row(.app("/Applications/Blender.app"))?.watts ?? 0, 12.5, accuracy: 0.001)
        XCTAssertEqual(report.row(.tool("Node.js"))?.heat ?? 0, 0.25, accuracy: 0.001)
        XCTAssertEqual(report.row(.unaccounted)?.watts ?? 0, 2.5, accuracy: 0.001)
        XCTAssertEqual(report.row(.unaccounted)?.gpu ?? 0, 0.25, accuracy: 0.001)
        XCTAssertEqual(report.gpu ?? 0, 1, accuracy: 0.001)
    }

    func testAClosedGPUConnectionDoesNotHideTheProcessesOtherWork() {
        let blender = "/Applications/Blender.app/Contents/MacOS/Blender"
        let report = report(
            from: [process(10, path: blender)], to: [process(10, path: blender)],
            gpu: ([1: .init(pid: 10, nanoseconds: 9_000_000_000), 2: .init(pid: 10, nanoseconds: 0)],
                  [2: .init(pid: 10, nanoseconds: 1_000_000_000)])
        )
        XCTAssertEqual(report.row(.app("/Applications/Blender.app"))?.gpu ?? 0, 0.5, accuracy: 0.001)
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

    /// Children that exit between samples are only visible in their parent's child total.
    func testCollectorReadsExitedChildrenCPUTime() async throws {
        let collector = UsageCollector()
        let first = await collector.sample()
        for _ in 0..<3 {
            let child = Process()
            child.executableURL = URL(filePath: "/bin/sh")
            child.arguments = ["-c", "i=0; while [ $i -lt 300000 ]; do i=$((i+1)); done"]
            try child.run()
            child.waitUntilExit()
        }
        let second = await collector.sample()
        let children = { (sample: UsageSample?) in sample?.processes.first { $0.pid == getpid() }?.childCpuNanoseconds }
        let seconds = Double(try XCTUnwrap(children(second)) - XCTUnwrap(children(first))) / 1e9
        XCTAssertGreaterThan(seconds, 0.2)
        XCTAssertLessThan(seconds, 60)
    }

    // MARK: Helpers

    private func owners(_ all: [ProcessReading]) -> [UsageOwner] {
        let byPID = Dictionary(uniqueKeysWithValues: all.map { ($0.pid, $0) })
        return all.map { UsageReport.owner(of: $0, in: byPID) }
    }

    private func report(
        from old: [ProcessReading], to new: [ProcessReading],
        gpu: ([UInt64: GPUClient], [UInt64: GPUClient])? = nil, chip: (ChipEnergy, ChipEnergy)? = nil,
        ticks: ((busy: UInt64, total: UInt64), (busy: UInt64, total: UInt64))? = nil
    ) -> UsageReport {
        UsageReport(
            from: UsageSample(time: 100, processes: old, gpu: gpu?.0, cpuTicks: ticks?.0, chip: chip?.0),
            to: UsageSample(time: 102, processes: new, gpu: gpu?.1, cpuTicks: ticks?.1, chip: chip?.1),
            memoryUsed: nil, cores: 4
        )!
    }

    private func process(
        _ pid: Int32, parent: Int32 = 1, responsible: Int32? = nil, start: TimeInterval = 1, path: String,
        project: String? = nil, cpu: Double = 0, childCPU: Double = 0, joules: Double = 0, memory: UInt64 = 0
    ) -> ProcessReading {
        ProcessReading(
            pid: pid, parent: parent, responsible: responsible ?? pid, start: start, path: path, project: project,
            cpuNanoseconds: UInt64(cpu * 1e9), childCpuNanoseconds: UInt64(childCPU * 1e9),
            energyNanojoules: UInt64(joules * 1e9), memoryBytes: memory
        )
    }
}

private extension UsageReport {
    func row(_ owner: UsageOwner) -> UsageRow? { rows.first { $0.id == owner } }
}
