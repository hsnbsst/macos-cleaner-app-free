import XCTest
@testable import NetworkCore

final class NetworkRuleTransferTests:XCTestCase {
    let app=NetworkApp(id:String(repeating:"a",count:64),name:"Fixture",path:"/Applications/Fixture.app",uid:501,controllable:true)
    let now=Date(timeIntervalSince1970:1_800_000_000)
    func rule(_ app:NetworkApp=NetworkApp(id:String(repeating:"a",count:64),name:"Fixture",path:"/Applications/Fixture.app",uid:501,controllable:true),action:NetworkAction = .allow,host:String?="a.test",port:Int?=443,expires:Date?=nil)->NetworkRule {
        NetworkRule(app:app,action:action,host:host,port:port,expires:expires,created:now.addingTimeInterval(-10))
    }
    func encode(_ export:NetworkRuleExport)throws->Data {
        let encoder=JSONEncoder();encoder.outputFormatting=[.prettyPrinted,.sortedKeys];encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(export)
    }
    func testExportExcludesTemporaryRulesAndRoundTripsIntoEmptyList() throws {
        let permanent=rule(),temporary=rule(host:"temp.test",expires:now.addingTimeInterval(3600))
        let data=try NetworkRuleTransfer.export([permanent,temporary],now:now)
        let result=try NetworkRuleTransfer.importRules(data,into:[],uid:501,now:now)
        XCTAssertEqual(result.added,1)
        XCTAssertEqual(result.skipped,0)
        XCTAssertEqual(result.rules.count,1)
        XCTAssertEqual(result.rules[0].app.id,app.id)
        XCTAssertEqual(result.rules[0].host,"a.test")
        XCTAssertEqual(result.rules[0].port,443)
        XCTAssertEqual(result.rules[0].action,.allow)
        XCTAssertNil(result.rules[0].expires)
    }
    func testImportSkipsHandCraftedTemporaryRules() throws {
        let data=try encode(NetworkRuleExport(exported:now,rules:[rule(expires:now.addingTimeInterval(60))]))
        let result=try NetworkRuleTransfer.importRules(data,into:[],uid:501,now:now)
        XCTAssertEqual(result.added,0)
        XCTAssertEqual(result.skipped,1)
        XCTAssertTrue(result.rules.isEmpty)
    }
    func testDuplicatesAreSkippedAgainstExistingAndWithinImport() throws {
        let existing=[rule()]
        let data=try NetworkRuleTransfer.export([rule(),rule(),rule(host:"b.test")],now:now)
        let result=try NetworkRuleTransfer.importRules(data,into:existing,uid:501,now:now)
        XCTAssertEqual(result.added,1)
        XCTAssertEqual(result.skipped,2)
        XCTAssertEqual(result.rules.count,2)
        XCTAssertEqual(result.rules[0],existing[0])
        XCTAssertEqual(result.rules[1].host,"b.test")
    }
    func testInvalidRulesAreSkipped() throws {
        let badApp=NetworkApp(id:"XYZ",name:"Bad",path:"/Applications/Bad.app",uid:501,controllable:true)
        let data=try NetworkRuleTransfer.export([rule(host:"bad host"),rule(port:0),rule(badApp),rule(host:"ok.test")],now:now)
        let result=try NetworkRuleTransfer.importRules(data,into:[],uid:501,now:now)
        XCTAssertEqual(result.added,1)
        XCTAssertEqual(result.skipped,3)
        XCTAssertEqual(result.rules.map(\.host),["ok.test"])
    }
    func testWrongFormatVersionAndGarbageThrow() throws {
        let wrongFormat=try encode(NetworkRuleExport(exported:now,rules:[rule()]))
        let text=String(decoding:wrongFormat,as:UTF8.self).replacingOccurrences(of:"com.kustasoft.yerac.network-rules",with:"other.app")
        let wrongVersion=try encode({var export=NetworkRuleExport(exported:now,rules:[rule()]);export.version=2;return export}())
        let oversized=Data(repeating:0x20,count:1_000_001)
        for data in [Data(text.utf8),wrongVersion,Data("not json".utf8),oversized] {
            XCTAssertThrowsError(try NetworkRuleTransfer.importRules(data,into:[],uid:501,now:now)){error in
                XCTAssertEqual(error as? NetworkFailure,.invalid)
            }
        }
    }
    func testMoreThan500RulesThrows() throws {
        let existing=(0..<500).map{rule(host:"h\($0).test")}
        let data=try NetworkRuleTransfer.export([rule(host:"new.test")],now:now)
        XCTAssertThrowsError(try NetworkRuleTransfer.importRules(data,into:existing,uid:501,now:now))
        let full=try NetworkRuleTransfer.export([rule(host:"h0.test")],now:now)
        XCTAssertEqual(try NetworkRuleTransfer.importRules(full,into:existing,uid:501,now:now).skipped,1)
    }
    func testImportedRulesGetTargetUIDAndFreshIDs() throws {
        let original=rule()
        let data=try NetworkRuleTransfer.export([original],now:now)
        let result=try NetworkRuleTransfer.importRules(data,into:[],uid:502,now:now)
        XCTAssertEqual(result.rules.count,1)
        XCTAssertEqual(result.rules[0].app.uid,502)
        XCTAssertTrue(result.rules[0].app.controllable)
        XCTAssertTrue(result.rules[0].valid(for:502,now:now))
        XCTAssertNotEqual(result.rules[0].id,original.id)
    }
}
