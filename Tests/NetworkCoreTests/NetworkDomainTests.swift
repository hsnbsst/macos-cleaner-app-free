import XCTest
@testable import NetworkCore
final class NetworkDomainTests:XCTestCase {
    func testRegistrableDomains(){
        XCTAssertEqual(NetworkDomain.registrable("a.b.example.co.uk"),"example.co.uk")
        XCTAssertEqual(NetworkDomain.registrable("API.Spotify.com."),"spotify.com")
        XCTAssertEqual(NetworkDomain.registrable("www.kustasoft.com.tr"),"kustasoft.com.tr")
        XCTAssertEqual(NetworkDomain.registrable("192.168.1.10"),"192.168.1.10")
        XCTAssertEqual(NetworkDomain.registrable("2001:db8::1"),"2001:db8::1")
        XCTAssertEqual(NetworkDomain.registrable("localhost"),"localhost")
        XCTAssertEqual(NetworkDomain.registrable("?"),"?")
        XCTAssertEqual(NetworkDomain.registrable(""),"")
    }
    func testAggregateGroupsSubdomainsAndSumsBytes(){
        let a=NetworkApp(id:"a",name:"First",path:"/A",uid:501,controllable:true),b=NetworkApp(id:"b",name:"Second",path:"/B",uid:501,controllable:true)
        var one=NetworkEvent(app:a,host:"api.spotify.com",port:443,transport:"TCP",action:.allow,date:Date(timeIntervalSince1970:1));one.inbound=UInt64.max
        var two=NetworkEvent(app:b,host:"ads.spotify.com",port:443,transport:"TCP",action:.block,date:Date(timeIntervalSince1970:3));two.inbound=10;two.outbound=100
        let other=NetworkEvent(app:a,host:"example.org",port:80,transport:"TCP",action:.allow,date:Date(timeIntervalSince1970:2))
        let groups=NetworkDomainSummary.aggregate([one,other,two])
        XCTAssertEqual(groups.map(\.domain),["spotify.com","example.org"])
        XCTAssertEqual(groups[0].hosts,["api.spotify.com","ads.spotify.com"])
        XCTAssertEqual(groups[0].connections,2)
        XCTAssertEqual(groups[0].blocked,1)
        XCTAssertEqual(groups[0].appIDs,["a","b"])
        XCTAssertEqual(groups[0].inbound,UInt64.max)
        XCTAssertEqual(groups[0].outbound,100)
    }
}
