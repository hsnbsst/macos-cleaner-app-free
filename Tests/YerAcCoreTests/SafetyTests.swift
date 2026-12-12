import XCTest
@testable import YerAcCore

final class SafetyTests: XCTestCase {
    var home: URL!
    var policy: SafetyPolicy!
    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("YerAcTests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        policy = SafetyPolicy(home: home, projectRoots: [home.appendingPathComponent("Projects")], logRoots: [home.appendingPathComponent("mysql")])
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: home) }
    @discardableResult func file(_ path: String, contents: String = "fixture") throws -> URL {
        let url = home.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: url)
        return url
    }
    func item(_ url: URL, category: CleanupCategory = .cache, project: URL? = nil) -> Candidate {
        Candidate(title: "Fixture", detail: "Test", path: url.path, category: category, bytes: 10, project: project?.path, stamp: FileStamp.read(url))
    }
    func testNewExclusionRejectsPriorCleanupCandidate()throws{
        let root=try file("Library/Caches/Blender/keep/data.bin").deletingLastPathComponent().deletingLastPathComponent(),candidate=item(root)
        XCTAssertTrue(policy.permits(candidate))
        let guarded=SafetyPolicy(home:home,excluded:[root.appendingPathComponent("keep")])
        XCTAssertFalse(guarded.permits(candidate));XCTAssertThrowsError(try Cleaner(policy:guarded).validate(candidate))
        XCTAssertTrue(FileManager.default.fileExists(atPath:root.appendingPathComponent("keep/data.bin").path))
    }
    func testWarningUsesBothThresholds() {
        let ample = DiskReading(total: 1_000_000_000_000, available: 300_000_000_000)
        XCTAssertFalse(ample.needsWarning(percent: 15, minimumGB: 20))
        XCTAssertTrue(DiskReading(total: 1_000_000_000_000, available: 140_000_000_000).needsWarning(percent: 15, minimumGB: 20))
        XCTAssertTrue(DiskReading(total: 100_000_000_000, available: 19_000_000_000).needsWarning(percent: 10, minimumGB: 20))
        XCTAssertFalse(DiskReading(total: 0, available: 0).needsWarning(percent: 15, minimumGB: 20))
    }
    func testOnlyExactCacheScopesAreAllowed() throws {
        let allowed = try file("Library/Caches/Blender/tmp.bin").deletingLastPathComponent()
        XCTAssertTrue(policy.permits(item(allowed)))
        for p in ["Documents/report.txt", ".ssh/id_rsa", "Library/Caches/unknown/file", ".npm/_npx/tool", ".gradle/caches/modules-2/data", "Library/Android/sdk/ndk/tool"] {
            XCTAssertFalse(policy.permits(item(try file(p))), p)
        }
    }
    func testSymlinkRootAndAncestorAreRejected() throws {
        let outside = try file("Documents/important.txt").deletingLastPathComponent()
        let cache = home.appendingPathComponent("Library/Caches/Blender")
        try FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: cache, withDestinationURL: outside)
        XCTAssertFalse(policy.permits(item(cache)))
        XCTAssertFalse(policy.hasNoSymlinkAncestors(cache.appendingPathComponent("important.txt")))
        XCTAssertTrue(FileManager.default.fileExists(atPath: outside.appendingPathComponent("important.txt").path))
    }
    func testReplacedDirectoryCannotReuseScanAuthorization() throws {
        let root = try file("Library/Caches/Blender/a.bin").deletingLastPathComponent(), selected = item(root)
        try FileManager.default.moveItem(at: root, to: root.appendingPathExtension("old"))
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        XCTAssertThrowsError(try Cleaner(policy: policy).validate(selected))
    }
    func testSecretsAndReleaseArtifactsSurviveCleanup() throws {
        let project = home.appendingPathComponent("Projects/TestApp")
        try file("Projects/TestApp/pubspec.yaml", contents: "name: fixture\ndependencies:\n  flutter:\n    sdk: flutter\n")
        let source = try file("Projects/TestApp/lib/main.dart")
        let disposable = try file("Projects/TestApp/build/intermediates/tmp.bin")
        let protected = [
            try file("Projects/TestApp/build/.env"),
            try file("Projects/TestApp/build/release.jks"),
            try file("Projects/TestApp/build/user.sqlite"),
            try file("Projects/TestApp/build/custom-source.dart"),
            try file("Projects/TestApp/build/ios/archive/Runner.xcarchive/dSYMs/symbol"),
            try file("Projects/TestApp/build/ios/ipa/release.ipa"),
            try file("Projects/TestApp/build/app/outputs/mapping/release/mapping.txt"),
            try file("Projects/TestApp/build/Debug.dSYM/Contents/symbol")
        ]
        let build = project.appendingPathComponent("build")
        let inspection = FileSafety.inspect(build, project: project)
        XCTAssertTrue(inspection.protected.contains { $0.samePath(as: build.appendingPathComponent("app/outputs")) }, inspection.protected.map(\.path).joined(separator: "\n"))
        let result = Cleaner(policy: policy, processState: { ProcessState(names: []) }).clean([item(build, category: .project, project: project)])
        XCTAssertTrue(result.errors.isEmpty, result.errors.joined(separator: ", "))
        XCTAssertEqual(result.removed.count, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: disposable.path))
        for url in protected + [source] { XCTAssertTrue(FileManager.default.fileExists(atPath: url.path), url.path) }
    }
    func testTrackedBuildFilesSurviveCleanup() throws {
        let project = home.appendingPathComponent("Projects/Tracked")
        try file("Projects/Tracked/pubspec.yaml", contents: "dependencies:\n  flutter:\n    sdk: flutter\n")
        let tracked = try file("Projects/Tracked/build/keep.txt")
        let trash = try file("Projects/Tracked/build/intermediates/cache.bin")
        XCTAssertEqual(Command.run("/usr/bin/git", ["init", "-q"], cwd: project).status, 0)
        XCTAssertEqual(Command.run("/usr/bin/git", ["add", "-f", "build/keep.txt"], cwd: project).status, 0)
        let result = Cleaner(policy: policy, processState: { ProcessState(names: []) }).clean([item(project.appendingPathComponent("build"), category: .project, project: project)])
        XCTAssertTrue(result.errors.isEmpty, result.errors.joined(separator: ", "))
        XCTAssertTrue(FileManager.default.fileExists(atPath: tracked.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: trash.path))
        XCTAssertEqual(Command.run("/usr/bin/git", ["diff", "--name-only"], cwd: project).text, "")
    }
    func testOrdinaryFolderNamedBuildIsNotEnough() throws {
        let project = home.appendingPathComponent("Projects/Ordinary")
        try file("Projects/Ordinary/pubspec.yaml", contents: "dependencies:\n  flutter:\n    sdk: flutter\n")
        try file("Projects/Ordinary/build/my-source.dart")
        XCTAssertFalse(policy.permits(item(project.appendingPathComponent("build"), category: .project, project: project)))
    }
    func testUppercaseOutputsAndDatabaseSidecarsAreProtected() throws {
        let project = home.appendingPathComponent("Projects/Caps")
        try file("Projects/Caps/pubspec.yaml", contents: "dependencies:\n  flutter:\n    sdk: flutter\n")
        let trash = try file("Projects/Caps/build/intermediates/tmp.bin")
        let kept = [try file("Projects/Caps/build/app/OUTPUTS/mapping/release.txt"), try file("Projects/Caps/build/main.db-wal"), try file("Projects/Caps/build/main.db-shm"), try file("Projects/Caps/build/.ENV.production")]
        let result = Cleaner(policy: policy, processState: { ProcessState(names: []) }).clean([item(project.appendingPathComponent("build"), category: .project, project: project)])
        XCTAssertTrue(result.errors.isEmpty, result.errors.joined(separator: ", "))
        XCTAssertFalse(FileManager.default.fileExists(atPath: trash.path))
        for path in kept { XCTAssertTrue(FileManager.default.fileExists(atPath: path.path), path.path) }
    }
    func testCacheScopeCannotBeReplacedWithARegularFile() throws {
        let root = try file("Library/Caches/Blender")
        XCTAssertFalse(policy.permits(item(root)))
    }
    func testRepositoriesInsideCachesArePreserved() throws {
        let repo = try file("Library/Caches/Blender/checkout/src.swift")
        try file("Library/Caches/Blender/checkout/.git/HEAD")
        let disposable = try file("Library/Caches/Blender/tmp.bin")
        let root = home.appendingPathComponent("Library/Caches/Blender")
        let result = Cleaner(policy: policy, processState: { ProcessState(names: []) }).clean([item(root)])
        XCTAssertTrue(result.errors.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: repo.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: disposable.path))
    }
    func testSymlinkWithinCacheNeverDeletesDestination() throws {
        let source = try file("Documents/source.txt")
        let root = try file("Library/Caches/Blender/tmp.bin").deletingLastPathComponent()
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("link"), withDestinationURL: source)
        let result = Cleaner(policy: policy, processState: { ProcessState(names: []) }).clean([item(root)])
        XCTAssertTrue(result.errors.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
    }
    func testOldLogsCannotIncludeDatabaseOrHardLinks() throws {
        let log = try file("mysql/old.err"), database = try file("mysql/ibdata1")
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-40 * 86_400)], ofItemAtPath: log.path)
        XCTAssertTrue(policy.permits(item(log, category: .oldLog)))
        XCTAssertFalse(policy.permits(item(database, category: .oldLog)))
        let linked = home.appendingPathComponent("mysql/linked.err")
        try FileManager.default.linkItem(at: database, to: linked)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-40 * 86_400)], ofItemAtPath: linked.path)
        XCTAssertFalse(policy.permits(item(linked, category: .oldLog)))
    }
    func testRunningApplicationSkipsDeletion() throws {
        let file = try file("Library/Caches/Blender/tmp.bin"), root = file.deletingLastPathComponent()
        let result = Cleaner(policy: policy, processState: { ProcessState(names: ["Blender"]) }).clean([item(root)])
        XCTAssertTrue(result.removed.isEmpty)
        XCTAssertEqual(result.skipped.count, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
    }
    func testCancelledCleanupDeletesNothing() throws {
        let file = try file("Library/Caches/Blender/tmp.bin"), cancellation = Cancellation(); cancellation.cancel()
        let result = Cleaner(policy: policy).clean([item(file.deletingLastPathComponent())], cancellation: cancellation)
        XCTAssertTrue(result.removed.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
    }
    func testShellQuotesCannotExecuteEmbeddedSubstitution() {
        let input = "a'$(printf unexpected)\nwith spaces"
        let quoted = Cleaner(policy: policy).shellQuote(input)
        XCTAssertEqual(Command.run("/bin/sh", ["-c", "printf %s " + quoted]).text, input)
    }
    func testAuthorizationDelayCannotRedirectDeletion() throws {
        let root = try file("Library/Caches/Blender/tmp.bin").deletingLastPathComponent()
        let source = try file("Documents/important.txt")
        let cleaner = Cleaner(policy: policy)
        let command = try cleaner.guardedRemovalCommand(part: root, root: root)
        try FileManager.default.moveItem(at: root, to: root.appendingPathExtension("original"))
        try FileManager.default.createSymbolicLink(at: root, withDestinationURL: source.deletingLastPathComponent())
        XCTAssertNotEqual(Command.run("/bin/sh", ["-c", command]).status, 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
    }
    func testScannerFindsProjectsWithoutDescendingIntoDependencies() throws {
        try file("Projects/Mobile/pubspec.yaml", contents: "dependencies:\n  flutter:\n    sdk: flutter\n")
        let buildFile = try file("Projects/Mobile/build/intermediates/tmp.bin")
        try file("Projects/Mobile/node_modules/not-a-user-project/pubspec.yaml", contents: "dependencies:\n  flutter:\n    sdk: flutter\n")
        try file("Projects/Site/package.json", contents: "{\"dependencies\":{\"next\":\"16.0.0\"}}")
        let nextFile = try file("Projects/Site/.next/cache/tmp.bin")
        let result = Scanner(policy: policy, includeDevices: false, processState: ProcessState(names: [])).scan()
        XCTAssertEqual(result.flutterProjects, 1)
        XCTAssertEqual(result.nextProjects, 1)
        XCTAssertTrue(result.notices.isEmpty, result.notices.joined(separator: ", "))
        XCTAssertEqual(result.items.count, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: buildFile.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: nextFile.path))
    }
}
