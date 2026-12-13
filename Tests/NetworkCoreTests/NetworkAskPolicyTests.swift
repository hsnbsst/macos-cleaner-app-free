import XCTest
@testable import NetworkCore

final class NetworkAskPolicyTests:XCTestCase {
    let app=NetworkApp(id:String(repeating:"a",count:64),name:"Fixture",path:"/Applications/Fixture.app",uid:501,controllable:true)
    func testOldPolicyJSONWithoutAskKeyDecodes()throws {
        let json=#"{"rules":[],"pausedUsers":[501,false]}"#.data(using:.utf8)!
        let policy=try JSONDecoder().decode(NetworkPolicy.self,from:json)
        XCTAssertEqual(policy.pausedUsers[501],false)
        XCTAssertTrue(policy.askUsers.isEmpty)
        XCTAssertTrue(policy.rules.isEmpty)
    }
    func testAskRoundTripsAndOldReplaceLeavesAskUnchanged()throws {
        var policy=NetworkPolicy()
        try policy.replace(uid:501,rules:[],paused:false,ask:true)
        XCTAssertEqual(policy.askUsers[501],true)
        try policy.replace(uid:501,rules:[NetworkRule(app:app,action:.block)],paused:false)
        XCTAssertEqual(policy.askUsers[501],true)
        XCTAssertEqual(policy.pausedUsers[501],false)
        let data=try JSONEncoder().encode(policy)
        XCTAssertEqual(try JSONDecoder().decode(NetworkPolicy.self,from:data),policy)
    }
    func testInvalidAskReplaceKeepsAskUnchanged()throws {
        var policy=NetworkPolicy()
        try policy.replace(uid:501,rules:[],paused:false,ask:false)
        XCTAssertThrowsError(try policy.replace(uid:501,rules:[NetworkRule(app:app,action:.block,port:0)],paused:false,ask:true))
        XCTAssertEqual(policy.askUsers[501],false)
    }
    func testNetworkChangeDecodesOldJSONAndRoundTripsAsk()throws {
        let old=#"{"rules":[],"paused":true}"#.data(using:.utf8)!
        let decoded=try JSONDecoder().decode(NetworkChange.self,from:old)
        XCTAssertTrue(decoded.paused)
        XCTAssertNil(decoded.ask)
        let data=try JSONEncoder().encode(NetworkChange(rules:[],paused:false,ask:true))
        let back=try JSONDecoder().decode(NetworkChange.self,from:data)
        XCTAssertEqual(back.ask,true)
        XCTAssertFalse(back.paused)
    }
}
