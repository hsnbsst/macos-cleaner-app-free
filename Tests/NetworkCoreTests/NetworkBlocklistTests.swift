import XCTest
@testable import NetworkCore

final class NetworkBlocklistTests:XCTestCase {
    let app=NetworkApp(id:String(repeating:"a",count:64),name:"Fixture",path:"/Applications/Fixture.app",uid:501,controllable:true)
    let hostsSample="""
    # StevenBlack style hosts
    127.0.0.1 localhost
    127.0.0.1 localhost.localdomain
    255.255.255.255 broadcasthost
    0.0.0.0 0.0.0.0
    0.0.0.0 ads.tracker.test   # inline comment
    127.0.0.1\tPromo.Example.ORG

    """
    func testHostsFormatSkipsReservedAndNormalizes() {
        let list=NetworkBlocklist.parse(hostsSample,name:"hosts")
        XCTAssertEqual(list.domains,["ads.tracker.test","promo.example.org"])
        XCTAssertTrue(list.cidrs.isEmpty)
        XCTAssertEqual(list.count,2)
    }
    func testSpamhausStyleCIDRAndCommentsAndAdblock() {
        let text="""
        ; Spamhaus style
        1.10.16.0/20 ; SBL256894
        # plain domain comment
        tracker.example.net
        ||adnet.example.io^$third-party
        1.2.3.4
        bad_domain!.test
        """
        let list=NetworkBlocklist.parse(text,name:"mixed")
        XCTAssertEqual(list.domains,["tracker.example.net","adnet.example.io"])
        XCTAssertEqual(list.count,4)
        XCTAssertTrue(list.matches(host:"1.10.20.5"))
        XCTAssertTrue(list.matches(host:"1.2.3.4"))
        XCTAssertFalse(list.matches(host:"1.2.3.5"))
        XCTAssertTrue(list.matches(host:"adnet.example.io"))
    }
    func testCIDRBoundaries() {
        let list=NetworkBlocklist.parse("1.10.16.0/20",name:"cidr")
        XCTAssertTrue(list.matches(host:"1.10.16.0"))
        XCTAssertTrue(list.matches(host:"1.10.31.255"))
        XCTAssertFalse(list.matches(host:"1.10.32.0"))
        XCTAssertFalse(list.matches(host:"1.10.15.255"))
        XCTAssertFalse(list.matches(host:"example.com"))
    }
    func testShortPrefixesAndIPv6AreIgnored() {
        let list=NetworkBlocklist.parse("10.0.0.0/4\n2001:db8::/32\n::1",name:"ignored")
        XCTAssertEqual(list.count,0)
        XCTAssertFalse(list.matches(host:"10.1.2.3"))
    }
    func testParentDomainMatching() {
        let list=NetworkBlocklist.parse("example.com\ncom\n",name:"parents")
        XCTAssertEqual(list.domains,["example.com"])
        XCTAssertTrue(list.matches(host:"example.com"))
        XCTAssertTrue(list.matches(host:"ads.example.com"))
        XCTAssertTrue(list.matches(host:"A.B.Example.COM."))
        XCTAssertFalse(list.matches(host:"notexample.com"))
        XCTAssertFalse(list.matches(host:"com"))
        XCTAssertFalse(list.matches(host:"example.co"))
        XCTAssertFalse(list.matches(host:nil))
    }
    func testMaxEntriesCap() {
        let text=(1...50).map{"host\($0).test.example"}.joined(separator:"\n")
        let list=NetworkBlocklist.parse(text,name:"cap",maxEntries:10)
        XCTAssertEqual(list.count,10)
        XCTAssertTrue(list.matches(host:"host1.test.example"))
        XCTAssertFalse(list.matches(host:"host11.test.example"))
    }
    func testCodableRoundTripAndMerge() throws {
        var list=NetworkBlocklist.parse("0.0.0.0 a.example.com\n1.10.16.0/20",name:"one")
        let data=try JSONEncoder().encode(list)
        XCTAssertEqual(try JSONDecoder().decode(NetworkBlocklist.self,from:data),list)
        list.merge(NetworkBlocklist.parse("b.example.org",name:"two"))
        XCTAssertTrue(list.matches(host:"b.example.org"))
        XCTAssertTrue(list.matches(host:"1.10.31.1"))
        XCTAssertEqual(list.name,"one")
    }
    func testExplainPrecedence()throws {
        let list=NetworkBlocklist.parse("blocked.example.com\n1.10.16.0/20",name:"Spam")
        let now=Date()
        var p=NetworkPolicy()
        try p.replace(uid:501,rules:[],paused:false)
        let plain=p.explain(app:app,host:"x.blocked.example.com",port:443,blocklist:list,now:now)
        XCTAssertEqual(plain.action,.block);XCTAssertEqual(plain.reason,.blocklist("Spam"))
        let byIP=p.explain(app:app,host:"unknown.test",port:443,ip:"1.10.20.1",blocklist:list,now:now)
        XCTAssertEqual(byIP.action,.block);XCTAssertEqual(byIP.reason,.blocklist("Spam"))
        XCTAssertEqual(p.action(app:app,host:"unknown.test",port:443,blocklist:list,now:now),.allow)
        XCTAssertEqual(p.explain(app:app,host:"unknown.test",port:443,now:now).reason,.noRule)
        let allow=NetworkRule(app:app,action:.allow,host:"blocked.example.com",created:now)
        try p.replace(uid:501,rules:[allow],paused:false)
        let userAllow=p.explain(app:app,host:"blocked.example.com",port:443,blocklist:list,now:now)
        XCTAssertEqual(userAllow.action,.allow);XCTAssertEqual(userAllow.reason,.rule(allow))
        let block=NetworkRule(app:app,action:.block,host:"1.10.20.1",created:now)
        try p.replace(uid:501,rules:[block],paused:false)
        XCTAssertEqual(p.explain(app:app,host:"other.test",port:443,ip:"1.10.20.1",blocklist:list,now:now).reason,.rule(block))
        try p.replace(uid:501,rules:[],paused:true)
        XCTAssertEqual(p.explain(app:app,host:"blocked.example.com",port:443,blocklist:list,now:now).reason,.paused)
        let protected=NetworkApp(id:app.id,name:"System",path:"/System/Fixture",uid:501,controllable:false)
        XCTAssertEqual(p.explain(app:protected,host:"blocked.example.com",port:nil,blocklist:list,now:now).reason,.protected)
    }
}
