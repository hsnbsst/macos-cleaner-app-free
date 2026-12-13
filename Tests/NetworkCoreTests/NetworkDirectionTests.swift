import XCTest
@testable import NetworkCore

final class NetworkDirectionTests:XCTestCase {
    let app=NetworkApp(id:String(repeating:"a",count:64),name:"Fixture",path:"/Applications/Fixture.app",uid:501,controllable:true)
    let now=Date(timeIntervalSince1970:1_800_000_000)
    func testInboundRulesDoNotAffectOutboundAndViceVersa()throws{
        let inbound=NetworkRule(app:app,action:.block,created:now,direction:.inbound)
        let outbound=NetworkRule(app:app,action:.block,created:now)
        var p=NetworkPolicy()
        try p.replace(uid:501,rules:[inbound],paused:false,now:now)
        XCTAssertEqual(p.action(app:app,host:"a.test",port:443,direction:.outbound,now:now),.allow)
        XCTAssertEqual(p.action(app:app,host:"a.test",port:443,direction:.inbound,now:now),.block)
        try p.replace(uid:501,rules:[outbound],paused:false,now:now)
        XCTAssertEqual(p.action(app:app,host:"a.test",port:443,direction:.inbound,now:now),.allow)
        XCTAssertEqual(p.action(app:app,host:"a.test",port:443,now:now),.block)
    }
    func testBlocklistAppliesOnlyToOutbound()throws{
        let list=NetworkBlocklist.parse("bad.example\n",name:"List")
        var p=NetworkPolicy();try p.replace(uid:501,rules:[],paused:false,now:now)
        XCTAssertEqual(p.explain(app:app,host:"bad.example",port:443,blocklist:list,now:now).reason,.blocklist("List"))
        XCTAssertEqual(p.explain(app:app,host:"bad.example",port:443,direction:.inbound,blocklist:list,now:now).reason,.noRule)
    }
    func testInboundTemporaryAllowOverridesInboundBlock()throws{
        let block=NetworkRule(app:app,action:.block,created:now.addingTimeInterval(-5),direction:.inbound)
        let allow=NetworkRule(app:app,action:.allow,expires:now.addingTimeInterval(600),created:now,direction:.inbound)
        var p=NetworkPolicy()
        try p.replace(uid:501,rules:[block,allow],paused:false,now:now)
        XCTAssertEqual(p.explain(app:app,host:"a.test",port:nil,direction:.inbound,now:now).reason,.temporaryAllow(allow))
        XCTAssertEqual(p.explain(app:app,host:"a.test",port:nil,now:now).reason,.noRule)
    }
    func testOldRuleAndEventJSONDecodeAsOutbound()throws{
        let appJSON=#"{"id":"\#(String(repeating:"a",count:64))","name":"Fixture","path":"/Applications/Fixture.app","uid":501,"controllable":true}"#
        let ruleJSON=#"{"id":"6F1D2C3B-0000-4000-8000-000000000001","app":\#(appJSON),"action":"block","created":0}"#
        let rule=try JSONDecoder().decode(NetworkRule.self,from:Data(ruleJSON.utf8))
        XCTAssertEqual(rule.id.uuidString,"6F1D2C3B-0000-4000-8000-000000000001")
        XCTAssertEqual(rule.direction,.outbound);XCTAssertEqual(rule.action,.block);XCTAssertNil(rule.host)
        let eventJSON=#"{"id":"6F1D2C3B-0000-4000-8000-000000000002","app":\#(appJSON),"host":"x.test","port":443,"transport":"TCP","date":0,"action":"allow"}"#
        let event=try JSONDecoder().decode(NetworkEvent.self,from:Data(eventJSON.utf8))
        XCTAssertEqual(event.host,"x.test");XCTAssertEqual(event.port,443);XCTAssertEqual(event.direction,.outbound)
        XCTAssertNil(event.ip);XCTAssertEqual(event.inbound,0);XCTAssertEqual(event.outbound,0);XCTAssertFalse(event.closed)
    }
    func testNewFieldsRoundTrip()throws{
        let rule=NetworkRule(app:app,action:.allow,host:"in.test",created:now,direction:.inbound)
        let decodedRule=try JSONDecoder().decode(NetworkRule.self,from:JSONEncoder().encode(rule))
        XCTAssertEqual(decodedRule,rule)
        var event=NetworkEvent(app:app,host:"1.2.3.4",port:80,transport:"TCP",action:.allow,date:now,ip:"1.2.3.4",direction:.inbound)
        event.closed=true;event.inbound=7
        let decoded=try JSONDecoder().decode(NetworkEvent.self,from:JSONEncoder().encode(event))
        XCTAssertEqual(decoded.ip,"1.2.3.4");XCTAssertEqual(decoded.direction,.inbound);XCTAssertEqual(decoded.inbound,7);XCTAssertTrue(decoded.closed);XCTAssertEqual(decoded.id,event.id)
    }
    func testReviewIgnoresInboundEventsAndRules()throws{
        let inbound=NetworkEvent(app:app,host:"in.test",port:443,transport:"TCP",action:.allow,date:now,direction:.inbound)
        let outbound=NetworkEvent(app:app,host:"out.test",port:443,transport:"TCP",action:.allow,date:now)
        let items=NetworkReview.pending(events:[inbound,outbound],rules:[],log:NetworkReviewLog(),uid:501,now:now)
        XCTAssertEqual(items.first?.hosts,["out.test"]);XCTAssertEqual(items.first?.connections,1)
        XCTAssertEqual(NetworkReview.pending(events:[inbound],rules:[],log:NetworkReviewLog(),uid:501,now:now).count,0)
        let inboundRule=NetworkRule(app:app,action:.allow,created:now,direction:.inbound)
        XCTAssertEqual(NetworkReview.pending(events:[outbound],rules:[inboundRule],log:NetworkReviewLog(),uid:501,now:now).first?.hosts,["out.test"])
    }
    func testDirectionAndCountrySearchTokens(){
        XCTAssertEqual(NetworkSearch("yön:gelen").direction,.inbound)
        XCTAssertEqual(NetworkSearch("yon:inbound").direction,.inbound)
        XCTAssertEqual(NetworkSearch("DIR:in").direction,.inbound)
        XCTAssertEqual(NetworkSearch("dir:giden").direction,.outbound)
        XCTAssertEqual(NetworkSearch("dir:out").direction,.outbound)
        XCTAssertEqual(NetworkSearch("dir:sideways").terms,["dir:sideways"])
        XCTAssertNil(NetworkSearch("dir:sideways").direction)
        XCTAssertEqual(NetworkSearch("ülke:tr ulke:us country:de").countries,["TR","US","DE"])
        XCTAssertEqual(NetworkSearch("country:usa").terms,["country:usa"])
        XCTAssertFalse(NetworkSearch("dir:in").isEmpty)
    }
    func testDirectionFilterOnEventsAndRules(){
        let inbound=NetworkEvent(app:app,host:"x.test",port:443,transport:"TCP",action:.allow,date:now,direction:.inbound)
        XCTAssertTrue(NetworkSearch("dir:gelen").matches(inbound));XCTAssertFalse(NetworkSearch("dir:giden").matches(inbound))
        let inboundRule=NetworkRule(app:app,action:.block,created:now,direction:.inbound)
        XCTAssertTrue(NetworkSearch("yön:gelen").matches(inboundRule));XCTAssertFalse(NetworkSearch("yön:giden").matches(inboundRule))
    }
    func testCountryFilterUsesLookupAndRulesNeverMatch(){
        let event=NetworkEvent(app:app,host:"x.test",port:443,transport:"TCP",action:.allow,date:now,ip:"8.8.8.8")
        let lookup:(NetworkEvent)->String? = {$0.ip == "8.8.8.8" ? "US":nil}
        XCTAssertTrue(NetworkSearch("ülke:us").matches(event,country:lookup))
        XCTAssertFalse(NetworkSearch("ülke:tr").matches(event,country:lookup))
        XCTAssertFalse(NetworkSearch("ülke:us").matches(event))
        XCTAssertTrue(NetworkSearch("").matches(event))
        XCTAssertFalse(NetworkSearch("ülke:us").matches(NetworkRule(app:app,action:.block,created:now)))
    }
}
