import XCTest
import Darwin
@testable import YerAcCore

final class ScanGuardTests: XCTestCase {
    private let normal = ScanResources(available: 30_000_000_000, resident: 80 * 1024 * 1024, swap: 0)
    func testDiskHeadroomAndDecreaseStopWithoutClaimingCause() {
        var reading = normal
        let budget = ScanGuard(probe: { reading })
        XCTAssertTrue(budget.check(force: true))
        reading.available = 29_743_999_999
        XCTAssertFalse(budget.check(force: true))
        XCTAssertEqual(budget.report.stop, .diskDecrease)
        budget.cancel()
        XCTAssertEqual(budget.report.stop, .diskDecrease)
        let low = ScanGuard(probe: { ScanResources(available: 2_000_000_000, resident: 0, swap: 0) })
        XCTAssertFalse(low.check(force: true)); XCTAssertEqual(low.report.stop, .lowDisk)
    }
    func testMemoryGrowthAndAbsoluteLimitStop() {
        var reading = normal
        let growth = ScanGuard(probe: { reading })
        reading.resident = 337 * 1024 * 1024
        XCTAssertFalse(growth.check(force: true)); XCTAssertEqual(growth.report.stop, .memory)
        let absolute = ScanGuard(probe: { ScanResources(available: 30_000_000_000, resident: 513 * 1024 * 1024, swap: nil) })
        XCTAssertFalse(absolute.check(force: true)); XCTAssertEqual(absolute.report.stop, .memory)
    }
    func testTimeEntriesCancellationAndMissingMetrics() {
        var clock = 0.0
        let time = ScanGuard(probe: { self.normal }, clock: { clock })
        clock = 46
        XCTAssertFalse(time.check()); XCTAssertEqual(time.report.stop, .time)
        let entries = ScanGuard(maxEntries: 2, probe: { self.normal })
        XCTAssertTrue(entries.check(entry: true)); XCTAssertTrue(entries.check(entry: true))
        XCTAssertFalse(entries.check(entry: true)); XCTAssertEqual(entries.report.stop, .entries)
        let unknown = ScanGuard(probe: { ScanResources(available: nil, resident: nil, swap: nil) })
        XCTAssertTrue(unknown.check(force: true)); unknown.cancel()
        XCTAssertFalse(unknown.check()); XCTAssertEqual(unknown.report.stop, .cancelled)
    }
    func testReportRecordsSwapAndNoPaths() throws {
        var reading = normal
        let budget = ScanGuard(probe: { reading })
        reading.swap = 1_000_000_000
        XCTAssertTrue(budget.check(force: true))
        let report = budget.report
        XCTAssertEqual(report.before.swap, 0); XCTAssertEqual(report.latest.swap, 1_000_000_000)
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(report)) as! [String: Any]
        XCTAssertEqual(Set(json.keys), ["version", "started", "elapsed", "entries", "before", "latest", "peakResident"])
    }
    func testBoundedManifestReadRejectsOversizeSymlinksAndSpecialFiles() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("YerAcBounded-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let manifest = root.appendingPathComponent("package.json")
        try Data("{\"dependencies\":{\"next\":\"1\"}}".utf8).write(to: manifest)
        let policy = SafetyPolicy(home: root, projectRoots: [root])
        XCTAssertTrue(policy.isNextProject(root))
        let handle = try FileHandle(forWritingTo: manifest)
        try handle.truncate(atOffset: 1_000_000_000); try handle.close() // sparse fixture, no 1 GB allocation
        XCTAssertNil(LocalFiles.read(manifest, limit: 512_000)); XCTAssertFalse(policy.isNextProject(root))
        let link = root.appendingPathComponent("link.json")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: manifest)
        XCTAssertNil(LocalFiles.read(link, limit: 512_000))
        let fifo = root.appendingPathComponent("pipe.json")
        XCTAssertEqual(mkfifo(fifo.path, 0o600), 0)
        XCTAssertNil(LocalFiles.read(fifo, limit: 512_000))
        let cloud = root.appendingPathComponent("Library/CloudStorage/provider")
        try FileManager.default.createDirectory(at: cloud, withIntermediateDirectories: true)
        XCTAssertFalse(LocalFiles.local(cloud)); XCTAssertNil(LocalFiles.children(cloud))
    }
    func testDirectoryAndInspectionCapsFailClosed() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("YerAcLimits-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        for i in 0..<4 { try Data("fixture".utf8).write(to: root.appendingPathComponent("\(i).tmp")) }
        XCTAssertNil(LocalFiles.children(root, limit: 3))
        XCTAssertEqual(LocalFiles.children(root, limit: 4)?.count, 4)
        let inspection = FileSafety.inspect(root, maxEntries: 2)
        XCTAssertFalse(inspection.errors.isEmpty)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path).count, 4)
    }
    func testScannerStopsBeforeTraversingWhenDiskIsLow() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("YerAcLowDisk-" + UUID().uuidString)
        let budget = ScanGuard(probe: { ScanResources(available: 2_000_000_000, resident: 0, swap: 0) })
        let output = Scanner(policy: SafetyPolicy(home: root, projectRoots: [root]), processState: ProcessState(names: []), resourceGuard: budget).scan()
        XCTAssertTrue(output.cancelled); XCTAssertTrue(output.items.isEmpty)
        XCTAssertEqual(output.directoriesVisited, 0); XCTAssertEqual(output.report?.stop, .lowDisk)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
    }
    func testScanUsesPassiveSimulatorRecordsAndDoesNotWriteFixtureFiles() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("YerAcPassive-" + UUID().uuidString)
        let device = root.appendingPathComponent("Library/Developer/CoreSimulator/Devices/" + UUID().uuidString)
        try FileManager.default.createDirectory(at: device, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let record = device.appendingPathComponent("device.plist")
        let data = try PropertyListSerialization.data(fromPropertyList: ["name": "Fixture", "state": 1], format: .binary, options: 0)
        try data.write(to: record)
        let stamp = try FileManager.default.attributesOfItem(atPath: record.path)[.modificationDate] as! Date
        let output = Scanner(policy: SafetyPolicy(home: root, projectRoots: [], logRoots: []), processState: ProcessState(names: []), resourceGuard: ScanGuard(probe: { self.normal })).scan()
        XCTAssertFalse(output.cancelled); XCTAssertNil(output.report?.stop)
        XCTAssertEqual(try Data(contentsOf: record), data)
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: record.path)[.modificationDate] as! Date, stamp)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: device.path), ["device.plist"])
    }
    func testLargeFixtureTraversalStaysBoundedAndLeavesContentsUntouched() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("YerAcTraversal-" + UUID().uuidString)
        let cache = root.appendingPathComponent("Library/Caches/Blender")
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let contents = Data("owned fixture".utf8)
        for i in 0..<5_000 { try contents.write(to: cache.appendingPathComponent("\(i).tmp")) }
        let output = Scanner(policy: SafetyPolicy(home: root, projectRoots: [], logRoots: []), processState: ProcessState(names: [])).scan()
        XCTAssertFalse(output.cancelled, output.notices.joined(separator: " / "))
        XCTAssertEqual(output.items.first?.fileCount, 5_000)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: cache.path).count, 5_000)
        XCTAssertEqual(try Data(contentsOf: cache.appendingPathComponent("4999.tmp")), contents)
        XCTAssertGreaterThan(output.report?.entries ?? 0, 4_999)
        if let report = output.report {
            print("Owned 5000-file scan: peak RSS=\(report.peakResident), seconds=\(report.elapsed), disk before=\(report.before.available ?? -1), disk after=\(report.latest.available ?? -1)")
        }
    }
    func testCommandOutputCapNeverReturnsPartialSuccess() {
        let full = Command.run("/usr/bin/printf", ["fixture"])
        XCTAssertEqual(full.status, 0); XCTAssertEqual(full.text, "fixture")
        let limited = Command.run("/usr/bin/printf", ["fixture"], maxOutputBytes: 3)
        XCTAssertEqual(limited.status, -2); XCTAssertLessThanOrEqual(limited.data.count, 3)
    }
}
