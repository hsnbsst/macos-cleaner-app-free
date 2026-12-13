import XCTest
@testable import NetworkCore
final class NetworkExplainTests:XCTestCase {
    let app=NetworkApp(id:String(repeating:"a",count:64),name:"Fixture",path:"/Applications/Fixture.app",uid:501,controllable:true)
    func testProtectedAndPausedReasons()throws{
        var p=NetworkPolicy()
        let protected=NetworkApp(id:app.id,name:"System",path:"/System/Fixture",uid:501,controllable:false)
        XCTAssertEqual(p.explain(app:protected,host:nil,port:nil).reason,.protected)
        XCTAssertEqual(p.explain(app:app,host:nil,port:nil).reason,.paused)
        try p.replace(uid:501,rules:[],paused:false)
        XCTAssertEqual(p.explain(app:app,host:nil,port:nil).reason,.noRule)
        try p.replace(uid:501,rules:[NetworkRule(app:app,action:.block)],paused:true)
        let paused=p.explain(app:app,host:nil,port:nil)
        XCTAssertEqual(paused.action,.allow);XCTAssertEqual(paused.reason,.paused)
    }
    func testRuleAndTemporaryReasonsMatchAction()throws{
        let now=Date()
        let block=NetworkRule(app:app,action:.block,created:now.addingTimeInterval(-5))
        let allow=NetworkRule(app:app,action:.allow,host:"example.com",port:443,created:now)
        var p=NetworkPolicy()
        try p.replace(uid:501,rules:[block,allow],paused:false)
        let scoped=p.explain(app:app,host:"example.com",port:443,now:now)
        XCTAssertEqual(scoped.action,.allow);XCTAssertEqual(scoped.reason,.rule(allow))
        let blocked=p.explain(app:app,host:"other.com",port:443,now:now)
        XCTAssertEqual(blocked.action,.block);XCTAssertEqual(blocked.reason,.rule(block))
        let temporary=NetworkRule(app:app,action:.allow,expires:now.addingTimeInterval(600),created:now)
        try p.replace(uid:501,rules:[block,allow,temporary],paused:false)
        let overridden=p.explain(app:app,host:"other.com",port:443,now:now)
        XCTAssertEqual(overridden.action,.allow);XCTAssertEqual(overridden.reason,.temporaryAllow(temporary))
        let expired=p.explain(app:app,host:"other.com",port:443,now:now.addingTimeInterval(601))
        XCTAssertEqual(expired.action,.block);XCTAssertEqual(expired.reason,.rule(block))
        for host in ["other.com","example.com"] {
            for port in [443,80] as [Int?] {
                XCTAssertEqual(p.explain(app:app,host:host,port:port,now:now).action,p.action(app:app,host:host,port:port,now:now))
            }
        }
    }
    func testNewestTemporaryAllowIsReported()throws{
        let now=Date()
        let older=NetworkRule(app:app,action:.allow,expires:now.addingTimeInterval(300),created:now.addingTimeInterval(-10))
        let newer=NetworkRule(app:app,action:.allow,expires:now.addingTimeInterval(600),created:now)
        var p=NetworkPolicy()
        try p.replace(uid:501,rules:[older,newer],paused:false)
        XCTAssertEqual(p.explain(app:app,host:nil,port:nil,now:now).reason,.temporaryAllow(newer))
    }
}
