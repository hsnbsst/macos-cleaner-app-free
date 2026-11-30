import XCTest
@testable import YerAcCore

final class ReviewTests: XCTestCase {
    var home: URL!
    let now = Date()
    var downloads: URL { home.appendingPathComponent("Downloads") }
    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("YerAc-ReviewTests-" + UUID().uuidString)
        for p in ["Downloads", "Applications", "Library/Logs", "fixture-trash"] { try FileManager.default.createDirectory(at: home.appendingPathComponent(p), withIntermediateDirectories: true) }
    }
    override func tearDownWithError() throws { try FileManager.default.removeItem(at: home) }
    @discardableResult func file(_ path: String, days: Double = 0, size: UInt64 = 5) throws -> URL {
        let url = home.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("test!".utf8).write(to: url)
        let handle = try FileHandle(forWritingTo: url); try handle.truncate(atOffset: size); try handle.close()
        try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-days * 86400)], ofItemAtPath: url.path)
        return url
    }
    @discardableResult func app(_ name: String, id: String = "com.example.fixture") throws -> URL {
        let root = home.appendingPathComponent("Applications/" + name + ".app")
        let executable = try file("Applications/" + name + ".app/Contents/MacOS/Test")
        try Data([0xcf, 0xfa, 0xed, 0xfe, 0, 0, 0, 0]).write(to: executable)
        let plist: [String: Any] = ["CFBundleIdentifier": id, "CFBundleName": name, "CFBundleExecutable": "Test", "CFBundlePackageType": "APPL"]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: root.appendingPathComponent("Contents/Info.plist"))
        return root
    }
    func manager(running: @escaping () -> [String] = { [] }, busy: @escaping (URL) -> Bool = { _ in false }, moved: ((URL) throws -> Void)? = nil) -> ReviewManager {
        ReviewManager(home: home, applicationRoots: [home.appendingPathComponent("Applications")], runningPaths: running, fileBusy: busy, mover: moved ?? { [home] url in
            try FileManager.default.moveItem(at: url, to: home!.appendingPathComponent("fixture-trash").appendingPathComponent(url.lastPathComponent))
        })
    }
    func testThresholdsAreReviewSignalsNotRecentInstallerDeletion() throws {
        try file("Downloads/old.dmg", days: 15); try file("Downloads/fresh.dmg", days: 1)
        try file("Downloads/movie.mp4", size: 100_000_000); try file("Downloads/old.pdf", days: 181)
        try file("Downloads/recent.pdf", days: 2)
        let items = manager().scan(scope: .files, now: now).items
        XCTAssertEqual(Set(items.map(\.title)), ["old.dmg", "movie.mp4", "old.pdf"])
        XCTAssertEqual(items.first?.kind, .large)
    }
    func testLooseProjectFilesDoNotHideAnEntirePersonalFolder() throws {
        try file("package.json", days: 365)
        try file("Downloads/build.gradle", days: 365)
        try file("Downloads/old.pdf", days: 365)
        try file("Downloads/installer.dmg", days: 30)
        let titles = Set(manager().scan(scope: .files, now: now).items.map(\.title))
        XCTAssertEqual(titles, ["old.pdf", "installer.dmg"])
    }
    func testSecretsSourcesDatabasesProjectsAndPackagesAreExcluded() throws {
        for name in ["id_rsa", ".env", "data.sqlite", "data.db-wal", "private.pem", "config.json", "source.swift", "credentials.csv", "GeoLite.mmdb"] { try file("Downloads/" + name, days: 365) }
        try file("Downloads/project/.git/config"); try file("Downloads/project/movie.mp4", size: 100_000_000)
        try file("Downloads/flutter/pubspec.yaml"); try file("Downloads/flutter/file.pdf", days: 365)
        try file("Downloads/Backup.app/Contents/blob", days: 365)
        let output = manager().scan(scope: .files, recursiveFiles: true, now: now)
        XCTAssertTrue(output.items.isEmpty)
        XCTAssertFalse(manager().acceptsFileRoot(home)); XCTAssertFalse(manager().acceptsFileRoot(home.appendingPathComponent("Library/Logs")))
    }
    func testCloudAndNativeSDKOrProjectFoldersAreExcluded() throws {
        try file("Downloads/Dropbox/old.pdf", days: 365)
        try file("Downloads/OneDrive - Example/old.pdf", days: 365)
        try file("Downloads/sdk/platform-tools/adb"); try file("Downloads/sdk/large.dat", size: 100_000_000)
        try file("Downloads/android/build.gradle"); try file("Downloads/android/old.pdf", days: 365)
        try file("Downloads/unity/ProjectSettings/ProjectVersion.txt"); try file("Downloads/unity/old.pdf", days: 365)
        XCTAssertTrue(manager().scan(scope: .files, recursiveFiles: true, now: now).items.isEmpty)
        XCTAssertFalse(manager().acceptsFileRoot(downloads.appendingPathComponent("Dropbox")))
    }
    func testRecursionIsOptInAndTimeLimitProducesReviewNotice() throws {
        try file("Downloads/nested/old.pdf", days: 365)
        XCTAssertTrue(manager().scan(scope: .files, now: now).items.isEmpty)
        XCTAssertEqual(manager().scan(scope: .files, recursiveFiles: true, now: now).items.count, 1)
        let limited = manager().scan(scope: .files, recursiveFiles: true, now: now, timeBudget: 0)
        XCTAssertTrue(limited.items.isEmpty); XCTAssertFalse(limited.notices.isEmpty)
    }
    func testScriptLauncherApplicationIsLeftForManualReview() throws {
        let root = try app("Wrapper")
        try Data("#!/bin/sh\nexec /tmp/other-binary\n".utf8).write(to: root.appendingPathComponent("Contents/MacOS/Test"))
        XCTAssertTrue(manager().scan(scope: .applications).items.isEmpty)
    }
    func testSymlinksAreNeverListedOrFollowed() throws {
        let target = try file("Documents/outside.pdf", days: 365)
        try FileManager.default.createSymbolicLink(at: downloads.appendingPathComponent("old.pdf"), withDestinationURL: target)
        XCTAssertTrue(manager().scan(scope: .files, now: now).items.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: target.path))
    }
    func testSelectedItemMovesToOwnedFixtureTrashOnly() throws {
        let a = try file("Downloads/a.pdf", days: 365); let b = try file("Downloads/b.pdf", days: 365)
        let m = manager(), item = try XCTUnwrap(m.scan(scope: .files, now: now).items.first { $0.title == "a.pdf" })
        let result = m.moveToTrash([item], now: now)
        XCTAssertEqual(result.moved, ["a.pdf"]); XCTAssertTrue(result.errors.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: a.path)); XCTAssertTrue(FileManager.default.fileExists(atPath: b.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: home.appendingPathComponent("fixture-trash/a.pdf").path))
    }
    func testModifiedFileAndReplacedRootAreRejected() throws {
        let url = try file("Downloads/a.pdf", days: 365)
        let m = manager(), items = m.scan(scope: .files, now: now).items
        try Data("changed".utf8).write(to: url)
        XCTAssertFalse(m.moveToTrash(items, now: now).errors.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        let fresh = m.scan(scope: .files, now: now).items
        try FileManager.default.moveItem(at: downloads, to: home.appendingPathComponent("old-downloads"))
        try file("Downloads/new.pdf", days: 365)
        // Fresh is empty after editing because it is no longer old; reuse the original snapshot.
        XCTAssertTrue(fresh.isEmpty)
        XCTAssertFalse(m.moveToTrash(items, now: now).errors.isEmpty)
    }
    func testOldLogsRequireAgeExtensionAndNotBusy() throws {
        try file("Library/Logs/old.log", days: 31); try file("Library/Logs/recent.log", days: 1)
        try file("Library/Logs/database.db", days: 100); try file("Library/Logs/old.ips", days: 31)
        let m = manager(busy: { _ in true }), items = m.scan(scope: .logs, now: now).items
        XCTAssertEqual(Set(items.map(\.title)), ["old.log", "old.ips"])
        XCTAssertTrue(m.moveToTrash(items, now: now).moved.isEmpty)
        XCTAssertEqual(m.moveToTrash(items, now: now).errors.count, 2)
    }
    func testAppleOwnAndRunningApplicationProtections() throws {
        try app("Apple", id: "com.apple.test"); try app("YerAc", id: "com.kustasoft.yerac")
        let running = try app("Running"), stopped = try app("Stopped")
        let m = manager(running: { [running.appendingPathComponent("Contents/MacOS/Test").path] })
        let items = m.scan(scope: .applications).items
        XCTAssertEqual(Set(items.map(\.title)), ["Running", "Stopped"])
        let blocked = try XCTUnwrap(items.first { $0.title == "Running" })
        XCTAssertNotNil(blocked.blockedReason); XCTAssertTrue(m.moveToTrash([blocked]).moved.isEmpty)
        let allowed = try XCTUnwrap(items.first { $0.title == "Stopped" })
        XCTAssertEqual(m.moveToTrash([allowed]).moved, ["Stopped"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: stopped.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: running.path))
    }
    func testApplicationStartedAfterScanIsNotMoved() throws {
        let root = try app("Example"); var paths: [String] = []
        let m = manager(running: { paths }), items = m.scan(scope: .applications).items
        paths = [root.appendingPathComponent("Contents/MacOS/Test").path]
        XCTAssertFalse(m.moveToTrash(items).errors.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.path))
    }
    func testChangedNestedApplicationResourceIsRejected() throws {
        let root = try app("Example"); try file("Applications/Example.app/Contents/Resources/nested/data")
        let m = manager(), items = m.scan(scope: .applications).items
        try Data("changed payload".utf8).write(to: root.appendingPathComponent("Contents/Resources/nested/data"))
        XCTAssertFalse(m.moveToTrash(items).errors.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.path))
    }
    func testCancellationAndPermissionFailureNeverFallBackToDeletion() throws {
        let url = try file("Downloads/a.pdf", days: 365)
        let m = manager(moved: { _ in throw CocoaError(.fileWriteNoPermission) }), items = m.scan(scope: .files, now: now).items
        XCTAssertFalse(m.moveToTrash(items, now: now).errors.isEmpty)
        let token = Cancellation(); token.cancel()
        XCTAssertTrue(m.moveToTrash(items, cancellation: token, now: now).moved.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }
    func testLegacyHistoryStillDecodesWithoutMoveFlag() throws {
        var record = CleanupRecord(); record.movedToTrash = true
        let encoded = try JSONEncoder().encode(record)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any]); object.removeValue(forKey: "movedToTrash")
        let legacy = try JSONDecoder().decode(CleanupRecord.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertNil(legacy.movedToTrash)
    }
}
