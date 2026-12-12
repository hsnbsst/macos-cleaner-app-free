import XCTest
@testable import YerAcCore

final class TrashTests: XCTestCase {
    private var home: URL!
    private var trash: URL { home.appendingPathComponent(".Trash") }
    private var manager: TrashManager { TrashManager(home: home) }
    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("YerAc-TrashTests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try FileManager.default.removeItem(at: home) }
    private func write(_ path: String, _ text: String = "fixture") throws {
        let file = home.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }
    private func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: home.appendingPathComponent(path).path) }
    func testNewExclusionPreventsUsingAnOlderTrashSnapshot()throws{
        try write(".Trash/keep/sub/important.txt")
        let snapshot=try manager.scan()
        let excluded=TrashManager(home:home,excluded:[trash.appendingPathComponent("keep/sub")])
        XCTAssertTrue(try excluded.scan().items.isEmpty)
        let result=excluded.clean(snapshot,selected:["keep"])
        XCTAssertTrue(result.removed.isEmpty);XCTAssertTrue(exists(".Trash/keep/sub/important.txt"))
    }
    func testSelectedTrashOnlyAndNestedFiles() throws {
        try write(".Trash/remove/sub/source.swift")
        try write(".Trash/remove/.env")
        try write(".Trash/keep/photo.jpg")
        try write("Documents/keep.txt")
        let snapshot = try manager.scan()
        let result = manager.clean(snapshot, selected: ["remove"])
        XCTAssertEqual(result.removed.count, 1); XCTAssertTrue(result.errors.isEmpty)
        XCTAssertFalse(exists(".Trash/remove")); XCTAssertTrue(exists(".Trash/keep/photo.jpg")); XCTAssertTrue(exists("Documents/keep.txt"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: trash.path))
    }
    func testSymlinkInTrashNeverDeletesItsDestination() throws {
        try write("Documents/precious.txt")
        try FileManager.default.createSymbolicLink(at: trash.appendingPathComponent("link"), withDestinationURL: home.appendingPathComponent("Documents"))
        let snapshot = try manager.scan()
        let result = manager.clean(snapshot, selected: ["link"])
        XCTAssertTrue(result.errors.isEmpty); XCTAssertEqual(result.removed.count, 1)
        XCTAssertTrue(exists("Documents/precious.txt"))
        XCTAssertNil(try? FileManager.default.destinationOfSymbolicLink(atPath: trash.appendingPathComponent("link").path))
    }
    func testSymlinkTrashRootIsRejected() throws {
        try FileManager.default.removeItem(at: trash)
        try write("Documents/precious.txt")
        try FileManager.default.createSymbolicLink(at: trash, withDestinationURL: home.appendingPathComponent("Documents"))
        XCTAssertThrowsError(try manager.scan()); XCTAssertTrue(exists("Documents/precious.txt"))
    }
    func testReplacedRootRejectsOldSnapshot() throws {
        try write(".Trash/old")
        let snapshot = try manager.scan()
        try FileManager.default.moveItem(at: trash, to: home.appendingPathComponent("old-trash"))
        try write(".Trash/old", "new content")
        let result = manager.clean(snapshot, selected: ["old"])
        XCTAssertFalse(result.errors.isEmpty); XCTAssertTrue(result.removed.isEmpty)
        XCTAssertTrue(exists(".Trash/old")); XCTAssertTrue(exists("old-trash/old"))
    }
    func testChangedAndNewNestedFilesRequireNewScan() throws {
        try write(".Trash/folder/old")
        let snapshot = try manager.scan()
        try write(".Trash/folder/new")
        let result = manager.clean(snapshot, selected: ["folder"])
        XCTAssertFalse(result.errors.isEmpty); XCTAssertTrue(exists(".Trash/folder/old")); XCTAssertTrue(exists(".Trash/folder/new"))
    }
    func testModifiedFileIsNotDeleted() throws {
        try write(".Trash/a")
        let snapshot = try manager.scan()
        try write(".Trash/a", "edited after scan")
        let result = manager.clean(snapshot, selected: ["a"])
        XCTAssertFalse(result.errors.isEmpty); XCTAssertTrue(exists(".Trash/a"))
    }
    func testNewTopLevelEntriesArePreserved() throws {
        try write(".Trash/a")
        let snapshot = try manager.scan()
        try write(".Trash/new")
        let result = manager.clean(snapshot, selected: ["a", "new", "../Documents"])
        XCTAssertTrue(result.errors.isEmpty); XCTAssertFalse(exists(".Trash/a")); XCTAssertTrue(exists(".Trash/new"))
    }
    func testCancelledTrashCleanupDeletesNothing() throws {
        try write(".Trash/a")
        let snapshot = try manager.scan(), cancellation = Cancellation(); cancellation.cancel()
        let result = manager.clean(snapshot, selected: ["a"], cancellation: cancellation)
        XCTAssertTrue(result.removed.isEmpty); XCTAssertTrue(exists(".Trash/a"))
    }
    func testChangedNestedDirectoryToSymlinkIsRejected() throws {
        try write(".Trash/folder/sub/a")
        try write("Documents/precious.txt")
        let snapshot = try manager.scan()
        try FileManager.default.removeItem(at: trash.appendingPathComponent("folder/sub"))
        try FileManager.default.createSymbolicLink(at: trash.appendingPathComponent("folder/sub"), withDestinationURL: home.appendingPathComponent("Documents"))
        let result = manager.clean(snapshot, selected: ["folder"])
        XCTAssertFalse(result.errors.isEmpty); XCTAssertTrue(exists("Documents/precious.txt"))
    }
    func testEmptyDirectoryCanBeExplicitlyRemoved() throws {
        try FileManager.default.createDirectory(at: trash.appendingPathComponent("empty"), withIntermediateDirectories: true)
        let snapshot = try manager.scan()
        XCTAssertEqual(snapshot.items.count, 1)
        XCTAssertTrue(manager.clean(snapshot, selected: ["empty"]).errors.isEmpty)
        XCTAssertFalse(exists(".Trash/empty"))
    }
}
