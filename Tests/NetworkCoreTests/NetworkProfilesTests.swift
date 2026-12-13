import XCTest
@testable import NetworkCore

final class NetworkProfilesTests:XCTestCase {
    let app=NetworkApp(id:String(repeating:"a",count:64),name:"Fixture",path:"/Applications/Fixture.app",uid:501,controllable:true)
    func rule(_ host:String?=nil,expires:Date?=nil)->NetworkRule {NetworkRule(app:app,action:.block,host:host,expires:expires)}
    func testInitHoldsCurrentRulesAsActive(){
        let set=NetworkProfileSet(defaultName:" Home ",rules:[rule("a.test")])
        XCTAssertEqual(set.profiles.count,1);XCTAssertEqual(set.activeProfile.name,"Home")
        XCTAssertEqual(set.activeProfile.rules.count,1);XCTAssertEqual(set.active,set.profiles[0].id);XCTAssertFalse(set.automatic)
    }
    func testAddValidatesNameDuplicatesAndLimit()throws{
        var set=NetworkProfileSet(defaultName:"Home",rules:[])
        XCTAssertEqual(try set.add(name:"  Work  ",copying:nil).name,"Work")
        XCTAssertThrowsError(try set.add(name:"work",copying:nil))
        XCTAssertThrowsError(try set.add(name:"   ",copying:nil))
        XCTAssertThrowsError(try set.add(name:String(repeating:"x",count:41),copying:nil))
        _=try set.add(name:String(repeating:"x",count:40),copying:nil)
        for index in 0..<7 {_=try set.add(name:"P\(index)",copying:nil)}
        XCTAssertEqual(set.profiles.count,NetworkProfileSet.maxProfiles)
        XCTAssertThrowsError(try set.add(name:"Extra",copying:nil))
    }
    func testAddCopyingKeepsOnlyPermanentRulesWithFreshIDs()throws{
        var set=NetworkProfileSet(defaultName:"Home",rules:[rule("keep.test"),rule("temp.test",expires:Date().addingTimeInterval(600))])
        let copy=try set.add(name:"Copy",copying:set.active)
        XCTAssertEqual(copy.rules.compactMap(\.host),["keep.test"])
        XCTAssertNotEqual(copy.rules[0].id,set.profiles[0].rules[0].id)
        XCTAssertThrowsError(try set.add(name:"Ghost",copying:UUID()))
    }
    func testRenameValidatesAndKeepsUniqueness()throws{
        var set=NetworkProfileSet(defaultName:"Home",rules:[])
        let work=try set.add(name:"Work",copying:nil)
        try set.rename(work.id,to:"Office")
        XCTAssertEqual(set.profiles[1].name,"Office")
        try set.rename(work.id,to:"office")
        XCTAssertThrowsError(try set.rename(work.id,to:"HOME"))
        XCTAssertThrowsError(try set.rename(UUID(),to:"New"))
        XCTAssertThrowsError(try set.rename(work.id,to:""))
    }
    func testRemoveRejectsLastAndActive()throws{
        var set=NetworkProfileSet(defaultName:"Home",rules:[])
        let home=set.active
        XCTAssertThrowsError(try set.remove(home))
        let work=try set.add(name:"Work",copying:nil)
        XCTAssertThrowsError(try set.remove(home))
        try set.remove(work.id)
        XCTAssertEqual(set.profiles.count,1)
        XCTAssertThrowsError(try set.remove(UUID()))
    }
    func testSetNetworksMovesWiFiNameBetweenProfiles()throws{
        var set=NetworkProfileSet(defaultName:"Home",rules:[])
        let home=set.active
        let work=try set.add(name:"Work",copying:nil).id
        try set.setNetworks(home,["  Evde  ","Evde","Cafe"])
        XCTAssertEqual(set.profiles[0].networks,["Evde","Cafe"])
        try set.setNetworks(work,["Evde"])
        XCTAssertEqual(set.profiles[0].networks,["Cafe"])
        XCTAssertEqual(set.profile(forNetwork:"Evde"),work)
        XCTAssertNil(set.profile(forNetwork:"evde"))
        XCTAssertNil(set.profile(forNetwork:nil))
        XCTAssertThrowsError(try set.setNetworks(work,[""]))
        XCTAssertThrowsError(try set.setNetworks(work,[String(repeating:"w",count:33)]))
        XCTAssertThrowsError(try set.setNetworks(work,(0..<21).map{"n\($0)"}))
        XCTAssertThrowsError(try set.setNetworks(UUID(),["x"]))
        XCTAssertEqual(set.profiles[1].networks,["Evde"])
    }
    func testStoreActiveRulesKeepsPermanentOnly(){
        var set=NetworkProfileSet(defaultName:"Home",rules:[])
        set.storeActiveRules([rule("p.test"),rule("t.test",expires:Date().addingTimeInterval(600))])
        XCTAssertEqual(set.activeProfile.rules.compactMap(\.host),["p.test"])
    }
    func testActivateSwitchesAndReturnsRules()throws{
        var set=NetworkProfileSet(defaultName:"Home",rules:[rule("home.test")])
        let home=set.active
        let work=try set.add(name:"Work",copying:nil)
        XCTAssertEqual(try set.activate(work.id),[])
        XCTAssertEqual(set.active,work.id);XCTAssertEqual(set.activeProfile.name,"Work")
        XCTAssertEqual(try set.activate(home).compactMap(\.host),["home.test"])
        XCTAssertThrowsError(try set.activate(UUID()))
        XCTAssertEqual(set.active,home)
    }
    func testCodableRoundTrip()throws{
        var set=NetworkProfileSet(defaultName:"Home",rules:[rule("a.test")])
        _=try set.add(name:"Work",copying:nil);set.automatic=true
        XCTAssertEqual(try JSONDecoder().decode(NetworkProfileSet.self,from:JSONEncoder().encode(set)),set)
    }
}
