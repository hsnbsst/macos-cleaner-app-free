import XCTest
@testable import NetworkCore
final class NetworkSummaryTests:XCTestCase {
    func testAppsGroupWithoutLosingBlockedCountsOrOverflowingBytes(){
        let a=NetworkApp(id:"a",name:"First",path:"/A",uid:501,controllable:true),b=NetworkApp(id:"b",name:"Second",path:"/B",uid:501,controllable:true)
        var first=NetworkEvent(app:a,host:"one.test",port:443,transport:"TCP",action:.allow,date:Date(timeIntervalSince1970:1));first.inbound=UInt64.max
        var second=NetworkEvent(app:a,host:"two.test",port:53,transport:"UDP",action:.block,date:Date(timeIntervalSince1970:3));second.inbound=10;second.outbound=100
        let other=NetworkEvent(app:b,host:"other.test",port:80,transport:"TCP",action:.allow,date:Date(timeIntervalSince1970:2))
        let groups=NetworkAppSummary.aggregate([first,other,second]);XCTAssertEqual(groups.map(\.id),["a","b"]);XCTAssertEqual(groups[0].connections,2);XCTAssertEqual(groups[0].blocked,1);XCTAssertEqual(groups[0].inbound,UInt64.max);XCTAssertEqual(groups[0].outbound,100)
    }
}
