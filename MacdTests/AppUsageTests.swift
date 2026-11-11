import XCTest
@testable import Macd

final class AppUsageTests: XCTestCase {
    private let browser = AppUsage.Identity(pid: 10, name: "Browser", path: "/Applications/Browser.app")

    func testGroupsHelpersAndChildProcessesWithoutDoubleCounting() {
        let previous = [process(10), process(11), process(12)]
        let current = [
            process(10, cpu: 1_000_000_000, memory: 100),
            process(11, cpu: 2_000_000_000, memory: 200, path: "/Applications/Browser.app/Contents/Helper"),
            process(12, parent: 11, cpu: 1_000_000_000, memory: 300)
        ]
        let rows = AppUsage.summarize(current, previous: previous, elapsed: 2, apps: [browser])
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows.first?.memoryBytes, 600)
        XCTAssertEqual(rows.first?.cpuFraction, 2)
    }

    func testFirstSampleAndReusedPIDHaveNoCPUReading() {
        let current = [process(10, start: 2, cpu: 100, memory: 200)]
        let first = AppUsage.summarize(current, previous: [], elapsed: 0, apps: [browser])
        let reused = AppUsage.summarize(current, previous: [process(10)], elapsed: 1, apps: [browser])
        XCTAssertNil(first.first?.cpuFraction)
        XCTAssertNil(reused.first?.cpuFraction)
        XCTAssertEqual(reused.first?.memoryBytes, 200)
    }

    func testExcludesUnrelatedProcessesAndHandlesParentCycles() {
        let rows = AppUsage.summarize(
            [process(20, parent: 21), process(21, parent: 20),
             process(22, path: "/Applications/Browser.app.other/Helper")],
            previous: [], elapsed: 0, apps: [browser]
        )
        XCTAssertTrue(rows.isEmpty)
    }

    func testNestedRunningAppOwnsItsProcesses() {
        let helper = AppUsage.Identity(pid: 11, name: "Helper", path: "/Applications/Browser.app/Contents/Helper.app")
        let rows = AppUsage.summarize(
            [process(11, memory: 50, path: helper.path + "/Contents/MacOS/Helper")],
            previous: [], elapsed: 0, apps: [browser, helper]
        )
        XCTAssertEqual(rows.map(\.id), [11])
        XCTAssertEqual(rows.first?.memoryBytes, 50)
    }

    private func process(
        _ pid: Int32, parent: Int32 = 1, start: UInt64 = 1,
        cpu: UInt64 = 0, memory: UInt64 = 0, path: String = "/usr/bin/tool"
    ) -> AppUsage.ProcessReading {
        .init(pid: pid, parent: parent, start: start, cpuNanoseconds: cpu, memoryBytes: memory, path: path)
    }
}
