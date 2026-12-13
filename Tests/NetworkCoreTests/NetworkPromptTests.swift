import XCTest
@testable import NetworkCore

final class NetworkPromptTests:XCTestCase {
    let app=NetworkApp(id:String(repeating:"a",count:64),name:"Fixture",path:"/Applications/Fixture.app",uid:501,controllable:true)
    let t0=Date(timeIntervalSince1970:1_800_000_000)
    func testSameHostAttachesToOnePrompt() throws {
        var q=NetworkPromptQueue()
        let first=UUID(),second=UUID()
        guard case .prompt(let prompt)=q.admit(flow:first,app:app,host:"Example.com",port:443,now:t0) else{return XCTFail("expected prompt")}
        XCTAssertEqual(prompt.host,"example.com")
        XCTAssertEqual(prompt.deadline,t0.addingTimeInterval(NetworkPromptQueue.timeout))
        XCTAssertEqual(q.admit(flow:second,app:app,host:"example.com",port:80,now:t0),.attached(prompt.id))
        XCTAssertEqual(q.pending,[prompt])
        let resolved=q.resolve(NetworkPromptDecision(promptID:prompt.id,action:.allow,duration:.forever,scope:.host),now:t0)
        XCTAssertEqual(resolved?.flows,[first,second])
        XCTAssertEqual(resolved?.prompt,prompt)
        XCTAssertTrue(q.pending.isEmpty)
    }
    func testOverflowAtMaxFlows() {
        var q=NetworkPromptQueue()
        for index in 0..<NetworkPromptQueue.maxFlows {
            guard case .prompt=q.admit(flow:UUID(),app:app,host:"host\(index).test",port:nil,now:t0) else{return XCTFail("expected prompt \(index)")}
        }
        XCTAssertEqual(q.admit(flow:UUID(),app:app,host:"extra.test",port:nil,now:t0),.overflow)
        XCTAssertEqual(q.pending.count,NetworkPromptQueue.maxFlows)
    }
    func testResolveUnknownIDReturnsNil() {
        var q=NetworkPromptQueue()
        XCTAssertNil(q.resolve(NetworkPromptDecision(promptID:UUID(),action:.block,duration:.once,scope:.host),now:t0))
    }
    func testOnceMemoryReturnsDecidedWithinSixtySeconds() throws {
        var q=NetworkPromptQueue()
        guard case .prompt(let prompt)=q.admit(flow:UUID(),app:app,host:"once.test",port:443,now:t0) else{return XCTFail("expected prompt")}
        _=q.resolve(NetworkPromptDecision(promptID:prompt.id,action:.block,duration:.once,scope:.host),now:t0)
        XCTAssertEqual(q.admit(flow:UUID(),app:app,host:"once.test",port:443,now:t0.addingTimeInterval(59)),.decided(.block))
        guard case .prompt=q.admit(flow:UUID(),app:app,host:"once.test",port:443,now:t0.addingTimeInterval(61)) else{return XCTFail("memory should have expired")}
    }
    func testNonOnceDecisionIsNotRemembered() {
        var q=NetworkPromptQueue()
        guard case .prompt(let prompt)=q.admit(flow:UUID(),app:app,host:"forever.test",port:nil,now:t0) else{return XCTFail("expected prompt")}
        _=q.resolve(NetworkPromptDecision(promptID:prompt.id,action:.allow,duration:.tenMinutes,scope:.app),now:t0)
        guard case .prompt=q.admit(flow:UUID(),app:app,host:"forever.test",port:nil,now:t0.addingTimeInterval(1)) else{return XCTFail("tenMinutes must not be remembered as once")}
    }
    func testExpireAfterTimeout() {
        var q=NetworkPromptQueue()
        let flow=UUID()
        guard case .prompt=q.admit(flow:flow,app:app,host:"slow.test",port:nil,now:t0) else{return XCTFail("expected prompt")}
        XCTAssertEqual(q.expire(now:t0.addingTimeInterval(NetworkPromptQueue.timeout-0.1)),[])
        XCTAssertEqual(q.pending.count,1)
        XCTAssertEqual(q.expire(now:t0.addingTimeInterval(NetworkPromptQueue.timeout)),[flow])
        XCTAssertTrue(q.pending.isEmpty)
    }
    func testCancelAllReturnsEveryFlow() {
        var q=NetworkPromptQueue()
        let a=UUID(),b=UUID(),c=UUID()
        _=q.admit(flow:a,app:app,host:"one.test",port:nil,now:t0)
        _=q.admit(flow:b,app:app,host:"one.test",port:nil,now:t0)
        _=q.admit(flow:c,app:app,host:"two.test",port:nil,now:t0)
        XCTAssertEqual(Set(q.cancelAll()),[a,b,c])
        XCTAssertTrue(q.pending.isEmpty)
        XCTAssertEqual(q.cancelAll(),[])
    }
}
