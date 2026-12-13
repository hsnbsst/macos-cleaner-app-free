import XCTest
@testable import NetworkCore

final class NetworkReviewTests:XCTestCase {
    let app=NetworkApp(id:String(repeating:"a",count:64),name:"Fixture",path:"/Applications/Fixture.app",uid:501,controllable:true)
    let other=NetworkApp(id:String(repeating:"b",count:64),name:"Other",path:"/Applications/Other.app",uid:501,controllable:true)
    let now=Date(timeIntervalSince1970:1_800_000_000)
    func event(_ app:NetworkApp,_ host:String,at seconds:TimeInterval,action:NetworkAction = .allow)->NetworkEvent {
        NetworkEvent(app:app,host:host,port:443,transport:"TCP",action:action,date:now.addingTimeInterval(seconds))
    }
    func pending(_ events:[NetworkEvent],rules:[NetworkRule]=[],log:NetworkReviewLog=NetworkReviewLog(),uid:UInt32=501)->[NetworkReviewItem] {
        NetworkReview.pending(events:events,rules:rules,log:log,uid:uid,now:now)
    }
    func testUncoveredAllowedEventAppearsWithGroupedHostsAndCounts(){
        let items=pending([event(app,"one.test",at:-10),event(app,"two.test",at:-5),event(app,"one.test",at:-1),event(other,"late.test",at:0)])
        XCTAssertEqual(items.map(\.id),[other.id,app.id])
        XCTAssertEqual(items[1].hosts,["one.test","two.test"])
        XCTAssertEqual(items[1].connections,3)
        XCTAssertEqual(items[1].latest,now.addingTimeInterval(-1))
        XCTAssertEqual(items[0].connections,1)
    }
    func testHostsAreLowercasedAndCappedAtFifty(){
        let events=(0..<60).map{event(app,"Host\($0).test",at:TimeInterval($0))}
        let items=pending(events)
        XCTAssertEqual(items.count,1)
        XCTAssertEqual(items[0].hosts.count,50)
        XCTAssertEqual(items[0].hosts.first,"host0.test")
        XCTAssertEqual(items[0].connections,60)
    }
    func testSortsByLatestDescending(){
        let items=pending([event(app,"a.test",at:-100),event(other,"b.test",at:-1)])
        XCTAssertEqual(items.map(\.id),[other.id,app.id])
    }
    func testAppWideRuleCoversEveryHost(){
        let rule=NetworkRule(app:app,action:.allow,created:now)
        XCTAssertTrue(NetworkReview.covered(app:app,host:"any.test",rules:[rule],now:now))
        XCTAssertTrue(pending([event(app,"any.test",at:-1)],rules:[rule]).isEmpty)
    }
    func testHostRuleCoversOnlyThatHost(){
        let rule=NetworkRule(app:app,action:.block,host:"Example.com",created:now)
        XCTAssertTrue(NetworkReview.covered(app:app,host:"example.com",rules:[rule],now:now))
        XCTAssertFalse(NetworkReview.covered(app:app,host:"other.com",rules:[rule],now:now))
        let items=pending([event(app,"example.com",at:-2),event(app,"other.com",at:-1)],rules:[rule])
        XCTAssertEqual(items.first?.hosts,["other.com"])
    }
    func testExpiredTemporaryRuleDoesNotCover(){
        let expired=NetworkRule(app:app,action:.allow,expires:now.addingTimeInterval(-1),created:now.addingTimeInterval(-600))
        XCTAssertFalse(NetworkReview.covered(app:app,host:"any.test",rules:[expired],now:now))
        XCTAssertEqual(pending([event(app,"any.test",at:-1)],rules:[expired]).first?.hosts,["any.test"])
        let live=NetworkRule(app:app,action:.allow,expires:now.addingTimeInterval(60),created:now)
        XCTAssertTrue(NetworkReview.covered(app:app,host:"any.test",rules:[live],now:now))
    }
    func testSeenKeyHidesItem(){
        var log=NetworkReviewLog()
        log.markSeen([NetworkReviewKey(appID:app.id,host:"SEEN.test")],at:now)
        XCTAssertTrue(log.isSeen(NetworkReviewKey(appID:app.id,host:"seen.test")))
        let items=pending([event(app,"seen.test",at:-1),event(app,"fresh.test",at:-1)],log:log)
        XCTAssertEqual(items.first?.hosts,["fresh.test"])
        XCTAssertEqual(items.first?.connections,1)
    }
    func testExcludedEventsAreIgnored(){
        let foreignUser=NetworkApp(id:String(repeating:"c",count:64),name:"Foreign",path:"/F",uid:502,controllable:true)
        let locked=NetworkApp(id:String(repeating:"d",count:64),name:"Locked",path:"/L",uid:501,controllable:false)
        let items=pending([event(foreignUser,"x.test",at:-1),event(locked,"y.test",at:-1),event(app,"z.test",at:-1,action:.block),event(app,"?",at:-1)])
        XCTAssertTrue(items.isEmpty)
    }
    func testPruneRemovesOldEntriesAndCapsToNewest(){
        var log=NetworkReviewLog()
        log.markSeen([NetworkReviewKey(appID:app.id,host:"old.test")],at:now.addingTimeInterval(-401*86400))
        log.markSeen([NetworkReviewKey(appID:app.id,host:"recent.test")],at:now.addingTimeInterval(-399*86400))
        log.prune(now:now)
        XCTAssertFalse(log.isSeen(NetworkReviewKey(appID:app.id,host:"old.test")))
        XCTAssertTrue(log.isSeen(NetworkReviewKey(appID:app.id,host:"recent.test")))
        for index in 0..<5010 {log.markSeen([NetworkReviewKey(appID:app.id,host:"h\(index).test")],at:now.addingTimeInterval(TimeInterval(index)))}
        XCTAssertEqual(log.seen.count,5000)
        XCTAssertFalse(log.isSeen(NetworkReviewKey(appID:app.id,host:"h0.test")))
        XCTAssertFalse(log.isSeen(NetworkReviewKey(appID:app.id,host:"h9.test")))
        XCTAssertTrue(log.isSeen(NetworkReviewKey(appID:app.id,host:"h10.test")))
        XCTAssertTrue(log.isSeen(NetworkReviewKey(appID:app.id,host:"h5009.test")))
    }
    func testLogCodableRoundTrip()throws{
        var log=NetworkReviewLog()
        log.markSeen([NetworkReviewKey(appID:app.id,host:"round.test")],at:now)
        let data=try JSONEncoder().encode(log)
        let decoded=try JSONDecoder().decode(NetworkReviewLog.self,from:data)
        XCTAssertEqual(decoded,log)
        XCTAssertTrue(decoded.isSeen(NetworkReviewKey(appID:app.id,host:"round.test")))
    }
}
