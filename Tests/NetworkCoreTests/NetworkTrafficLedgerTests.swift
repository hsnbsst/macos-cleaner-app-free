import XCTest
@testable import NetworkCore

final class NetworkTrafficLedgerTests:XCTestCase {
    let calendar:Calendar={var c=Calendar(identifier:.gregorian);c.timeZone=TimeZone(identifier:"UTC")!;return c}()
    let base=Date(timeIntervalSince1970:1_800_000_000)
    let app=NetworkApp(id:String(repeating:"a",count:64),name:"Fixture",path:"/Applications/Fixture.app",uid:501,controllable:true)
    let other=NetworkApp(id:String(repeating:"b",count:64),name:"Other",path:"/Applications/Other.app",uid:501,controllable:true)
    func day(_ offset:Int)->Date {base.addingTimeInterval(TimeInterval(offset*86400))}
    func event(_ app:NetworkApp,id:UUID=UUID(),inbound:UInt64,outbound:UInt64=0)->NetworkEvent {
        var event=NetworkEvent(id:id,app:app,host:"one.test",port:443,transport:"TCP",action:.allow,date:base)
        event.inbound=inbound;event.outbound=outbound
        return event
    }
    func testDayKeyIsZeroPaddedInCalendarZone(){
        XCTAssertEqual(NetworkTrafficLedger.dayKey(base,calendar:calendar),"2027-01-15")
        let march=calendar.date(from:DateComponents(year:2026,month:2,day:3,hour:12))!
        XCTAssertEqual(NetworkTrafficLedger.dayKey(march,calendar:calendar),"2026-02-03")
    }
    func testRecordingSameEventsTwiceDoesNotDoubleCount(){
        var ledger=NetworkTrafficLedger()
        let e=event(app,inbound:100,outbound:50)
        XCTAssertTrue(ledger.record([e],now:base,calendar:calendar))
        XCTAssertFalse(ledger.record([e],now:base,calendar:calendar))
        XCTAssertEqual(ledger.total(appID:app.id),NetworkDailyTraffic(inbound:100,outbound:50))
    }
    func testGrowthAddsOnlyTheDeltaAndNeverNegative(){
        var ledger=NetworkTrafficLedger()
        var e=event(app,inbound:100,outbound:10)
        ledger.record([e],now:base,calendar:calendar)
        e.inbound=250;e.outbound=60
        ledger.record([e],now:base,calendar:calendar)
        XCTAssertEqual(ledger.total(appID:app.id),NetworkDailyTraffic(inbound:250,outbound:60))
        e.inbound=200
        ledger.record([e],now:base,calendar:calendar)
        XCTAssertEqual(ledger.total(appID:app.id),NetworkDailyTraffic(inbound:250,outbound:60))
    }
    func testNewDayGetsItsOwnBucket(){
        var ledger=NetworkTrafficLedger()
        var e=event(app,inbound:100)
        ledger.record([e],now:day(0),calendar:calendar)
        e.inbound=150
        ledger.record([e],now:day(1),calendar:calendar)
        XCTAssertEqual(ledger.days[app.id]?[NetworkTrafficLedger.dayKey(day(0),calendar:calendar)],NetworkDailyTraffic(inbound:100))
        XCTAssertEqual(ledger.days[app.id]?[NetworkTrafficLedger.dayKey(day(1),calendar:calendar)],NetworkDailyTraffic(inbound:50))
        XCTAssertEqual(ledger.days[app.id]?.count,2)
        XCTAssertEqual(ledger.names[app.id],"Fixture")
    }
    func testCountedEntriesDropWhenEventDisappears(){
        var ledger=NetworkTrafficLedger()
        let e1=event(app,inbound:10),e2=event(other,inbound:20)
        ledger.record([e1,e2],now:base,calendar:calendar)
        XCTAssertTrue(ledger.record([e1],now:base,calendar:calendar))
        XCTAssertEqual(Set(ledger.counted.keys),[e1.id])
        XCTAssertEqual(ledger.total(appID:other.id),NetworkDailyTraffic(inbound:20))
    }
    func testPruneRemovesDaysOlderThan400Days(){
        var ledger=NetworkTrafficLedger()
        ledger.record([event(app,inbound:10)],now:day(-401),calendar:calendar)
        ledger.record([event(app,inbound:20)],now:day(-399),calendar:calendar)
        XCTAssertEqual(ledger.days[app.id]?.keys.sorted(),[NetworkTrafficLedger.dayKey(day(-401),calendar:calendar),NetworkTrafficLedger.dayKey(day(-399),calendar:calendar)])
        ledger.record([event(other,inbound:5)],now:day(-401),calendar:calendar)
        ledger.prune(now:base,calendar:calendar)
        XCTAssertEqual(ledger.days[app.id]?.keys.sorted(),[NetworkTrafficLedger.dayKey(day(-399),calendar:calendar)])
        XCTAssertNil(ledger.days[other.id])
        XCTAssertNil(ledger.names[other.id])
        XCTAssertEqual(ledger.names[app.id],"Fixture")
    }
    func testWeeklyBucketsAreOldestFirstAndSumCorrectly(){
        var ledger=NetworkTrafficLedger()
        for (offset,bytes) in [(0,10),(-1,5),(-7,20),(-13,7),(-20,3)] as [(Int,UInt64)] {
            ledger.record([event(app,inbound:bytes)],now:day(offset),calendar:calendar)
        }
        ledger.record([event(other,inbound:1)],now:day(0),calendar:calendar)
        let weekly=ledger.weekly(appID:app.id,weeks:3,now:base,calendar:calendar)
        XCTAssertEqual(weekly.count,3)
        XCTAssertEqual(weekly.map{$0.traffic.inbound},[3,27,15])
        XCTAssertEqual(weekly[2].start,calendar.startOfDay(for:day(-6)))
        XCTAssertLessThan(weekly[0].start,weekly[1].start)
        XCTAssertEqual(ledger.weekly(appID:nil,weeks:3,now:base,calendar:calendar).map{$0.traffic.inbound},[3,27,16])
        XCTAssertEqual(ledger.weekly(appID:app.id,weeks:0,now:base,calendar:calendar).count,0)
        XCTAssertEqual(ledger.weekly(appID:app.id,now:base,calendar:calendar).count,12)
        XCTAssertEqual(ledger.total(appID:app.id),NetworkDailyTraffic(inbound:45))
        XCTAssertEqual(ledger.total(appID:nil),NetworkDailyTraffic(inbound:46))
    }
    func testCodableRoundTrip() throws {
        var ledger=NetworkTrafficLedger()
        ledger.record([event(app,inbound:100,outbound:7),event(other,inbound:3)],now:base,calendar:calendar)
        let decoded=try JSONDecoder().decode(NetworkTrafficLedger.self,from:try JSONEncoder().encode(ledger))
        XCTAssertEqual(decoded,ledger)
    }
}
