import XCTest
@testable import NetworkCore

final class NetworkPolicyTests:XCTestCase {
    let app=NetworkApp(id:String(repeating:"a",count:64),name:"Fixture",path:"/Applications/Fixture.app",uid:501,controllable:true)
    func testDefaultMonitorAllowsAndPausedRulesNeverBlock()throws{
        var p=NetworkPolicy();XCTAssertEqual(p.action(app:app,host:"1.2.3.4",port:443),.allow)
        try p.replace(uid:501,rules:[NetworkRule(app:app,action:.block)],paused:true)
        XCTAssertEqual(p.action(app:app,host:nil,port:nil),.allow)
        try p.replace(uid:501,rules:p.rules,paused:false)
        XCTAssertEqual(p.action(app:app,host:nil,port:nil),.block)
    }
    func testSpecificityTemporaryExpiryAndUserIsolation()throws{
        let now=Date();var p=NetworkPolicy()
        let block=NetworkRule(app:app,action:.block,created:now.addingTimeInterval(-5))
        let allow=NetworkRule(app:app,action:.allow,host:"example.com",port:443,created:now)
        try p.replace(uid:501,rules:[block,allow],paused:false)
        XCTAssertEqual(p.action(app:app,host:"example.com",port:443),.allow)
        XCTAssertEqual(p.action(app:app,host:"example.com",port:80),.block)
        let temporary=NetworkRule(app:app,action:.allow,expires:now.addingTimeInterval(600),created:now)
        try p.replace(uid:501,rules:[block,allow,temporary],paused:false)
        XCTAssertEqual(p.action(app:app,host:"other.com",port:443,now:now),.allow)
        XCTAssertEqual(p.action(app:app,host:"other.com",port:443,now:now.addingTimeInterval(601)),.block)
        let other=NetworkApp(id:app.id,name:app.name,path:app.path,uid:502,controllable:true)
        XCTAssertEqual(p.action(app:other,host:nil,port:nil),.allow)
        XCTAssertThrowsError(try p.replace(uid:502,rules:[block],paused:false))
    }
    func testValidationRejectsUnsafeRulesAndPreservesPolicy()throws{
        var p=NetworkPolicy();try p.replace(uid:501,rules:[NetworkRule(app:app,action:.block)],paused:false)
        let before=p
        XCTAssertThrowsError(try p.replace(uid:501,rules:[NetworkRule(app:app,action:.block,port:0)],paused:false))
        XCTAssertEqual(p,before)
        XCTAssertThrowsError(try p.replace(uid:501,rules:[NetworkRule(app:app,action:.block,host:"bad\npath")],paused:false))
        XCTAssertThrowsError(try p.replace(uid:501,rules:Array(repeating:p.rules[0],count:501),paused:false))
        let protected=NetworkApp(id:app.id,name:"System",path:"/System/Fixture",uid:501,controllable:false)
        XCTAssertThrowsError(try p.replace(uid:501,rules:[NetworkRule(app:protected,action:.block)],paused:false))
        XCTAssertEqual(p.action(app:protected,host:nil,port:nil),.allow)
        let data=try JSONEncoder().encode(p);XCTAssertEqual(try JSONDecoder().decode(NetworkPolicy.self,from:data),p)
    }
}
