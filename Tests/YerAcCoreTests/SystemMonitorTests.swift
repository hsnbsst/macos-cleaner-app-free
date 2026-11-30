import XCTest
@testable import YerAcCore

final class SystemMonitorTests: XCTestCase {
    func testCPUUsesDeltasAndHandlesWrappingTicks() throws {
        let load = try XCTUnwrap(CPULoad.between([100, 100, 100, 100], [120, 110, 160, 110]))
        XCTAssertEqual(load.used, 0.4, accuracy: 0.0001)
        XCTAssertEqual(load.user + load.system + load.idle, 1, accuracy: 0.0001)
        XCTAssertNil(CPULoad.between([0, 0, 0, 0], [0, 0, 0, 0]))
        let wrap = try XCTUnwrap(CPULoad.between([UInt32.max - 2, 0, 0, 0], [2, 0, 5, 0]))
        XCTAssertEqual(wrap.used, 0.5, accuracy: 0.0001)
    }
    func testNetworkIgnoresNewInterfacesAndResetCounters() throws {
        let first = ["en0": [UInt64(1000), UInt64(400)]]
        let second = ["en0": [UInt64(1600), UInt64(500)], "en1": [UInt64(999_999), UInt64(99_999)]]
        let rate = try XCTUnwrap(NetworkReading.rates(previous: first, current: second, elapsed: 2))
        XCTAssertEqual(rate.download, 300); XCTAssertEqual(rate.upload, 50)
        let reset = try XCTUnwrap(NetworkReading.rates(previous: second, current: first, elapsed: 2))
        XCTAssertEqual(reset.download, 0); XCTAssertEqual(reset.upload, 0)
        XCTAssertNil(NetworkReading.rates(previous: first, current: second, elapsed: 0))
        XCTAssertNil(NetworkReading.rates(previous: first, current: second, elapsed: 31))
    }
    func testProcessParserPreservesSpacesAndRejectsMalformedRows() {
        let parsed = ProcessReading.parse(" 23 100 /Applications/My App.app/Contents/MacOS/My App\n 34 200 /bin/test\nnot-a-pid 300 bad\n45 -5 bad\n56 999999999999999999999 bad")
        XCTAssertEqual(parsed.map(\.id), [34, 23]); XCTAssertEqual(parsed.last?.name, "My App")
        XCTAssertEqual(parsed.first?.memory, 204800)
    }
    func testLiveReadingsStayWithinPhysicalLimits() throws {
        let monitor = SystemMonitor(), reading = monitor.sample(includeProcesses: false)
        let memory = try XCTUnwrap(reading.memory)
        XCTAssertGreaterThan(memory.total, 0); XCTAssertGreaterThanOrEqual(memory.used, 0); XCTAssertLessThanOrEqual(memory.used, memory.total)
        XCTAssertGreaterThan(reading.uptime, 0)
        if let battery = reading.battery { XCTAssertTrue((0...100).contains(battery.percent)) }
    }
}
