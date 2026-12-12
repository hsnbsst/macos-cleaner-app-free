import XCTest
@testable import YerAcCore

final class AnalysisTests:XCTestCase {
    var home:URL!
    var downloads:URL{home.appendingPathComponent("Downloads")}
    override func setUpWithError()throws{home=FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("YerAc-analysis-"+UUID().uuidString);try FileManager.default.createDirectory(at:downloads,withIntermediateDirectories:true)}
    override func tearDownWithError()throws{try FileManager.default.removeItem(at:home)}
    @discardableResult func file(_ name:String,_ byte:UInt8=42)throws->URL{let u=downloads.appendingPathComponent(name);try FileManager.default.createDirectory(at:u.deletingLastPathComponent(),withIntermediateDirectories:true);try Data(repeating:byte,count:8192).write(to:u);return u}
    func testMapExclusionsSymlinksGrowthAndCancellation()throws{
        try file("first/a.pdf");try file("keep/hidden.pdf");try FileManager.default.createSymbolicLink(at:downloads.appendingPathComponent("link"),withDestinationURL:home)
        let excluded=[downloads.appendingPathComponent("keep")],analyzer=DiskAnalyzer(home:home,excluded:excluded)
        let a=try analyzer.scan(downloads);XCTAssertEqual(a.items.map(\.name),["first"])
        try file("second/b.pdf");let b=try analyzer.scan(downloads)
        XCTAssertEqual(b.growth(since:a).first?.0.name,"second")
        try FileManager.default.removeItem(at:downloads.appendingPathComponent("first"));let c=try analyzer.scan(downloads)
        XCTAssertTrue(c.growth(since:b).contains{$0.0.name=="first" && $0.1<0})
        let token=Cancellation();token.cancel();XCTAssertThrowsError(try analyzer.scan(downloads,cancellation:token))
        let partial=try analyzer.scan(downloads,maxEntries:1);XCTAssertFalse(partial.complete);XCTAssertTrue(partial.growth(since:c).isEmpty)
    }
    func testDuplicateKeeperMutationExclusionsAndProtectedFiles()throws{
        let a=try file("a.pdf"),b=try file("b.pdf");try file("source.swift");try file("private.key");try file("project/pubspec.yaml");try file("project/c.pdf")
        var moved:[URL]=[]
        let finder=DuplicateFinder(home:home,mover:{moved.append($0)},busy:{_ in false})
        let scan=try finder.scan(downloads);XCTAssertEqual(scan.groups.count,1);XCTAssertEqual(scan.groups[0].files.count,2)
        XCTAssertFalse(finder.moveSelected(scan,selected:[a.path,b.path]).errors.isEmpty);XCTAssertTrue(moved.isEmpty)
        try Data(repeating:11,count:8192).write(to:b)
        XCTAssertFalse(finder.moveSelected(scan,selected:[a.path]).errors.isEmpty);XCTAssertTrue(moved.isEmpty)
        try Data(repeating:42,count:8192).write(to:b)
        let fresh=try finder.scan(downloads);let guarded=DuplicateFinder(home:home,excluded:[a],mover:{moved.append($0)},busy:{_ in false})
        XCTAssertFalse(guarded.moveSelected(fresh,selected:[a.path]).errors.isEmpty);XCTAssertTrue(moved.isEmpty)
        let result=finder.moveSelected(fresh,selected:[a.path]);XCTAssertEqual(result.moved,["a.pdf"]);XCTAssertEqual(moved,[a])
    }
    func testExclusionsBlockAncestorCleanupCandidates()throws{
        let keep=try file("build/keep/a.pdf"),ex=Exclusions([keep.deletingLastPathComponent()])
        XCTAssertTrue(ex.contains(keep));XCTAssertTrue(ex.blocksTree(downloads.appendingPathComponent("build")));XCTAssertFalse(ex.contains(downloads.appendingPathComponent("build-other")))
    }
}
