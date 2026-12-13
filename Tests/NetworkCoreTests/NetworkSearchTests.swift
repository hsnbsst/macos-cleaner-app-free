import XCTest
@testable import NetworkCore
final class NetworkSearchTests:XCTestCase {
    let safari=NetworkApp(id:String(repeating:"b",count:64),name:"Safari",path:"/Applications/Safari.app",uid:501,controllable:true)
    let mail=NetworkApp(id:String(repeating:"c",count:64),name:"Mail",path:"/Applications/Mail.app",uid:501,controllable:true)
    func testEmptyQueryMatchesEverything(){
        let search=NetworkSearch("   \n ")
        XCTAssertTrue(search.isEmpty)
        XCTAssertTrue(search.matches(NetworkEvent(app:safari,host:"apple.com",port:443,transport:"TCP",action:.block)))
        XCTAssertTrue(search.matches(NetworkRule(app:mail,action:.allow)))
    }
    func testPrefixesParseInBothLanguages(){
        XCTAssertEqual(NetworkSearch("uyg:safari").apps,["safari"])
        XCTAssertEqual(NetworkSearch("APP:safari").apps,["safari"])
        XCTAssertEqual(NetworkSearch("alan:apple").hosts,["apple"])
        XCTAssertEqual(NetworkSearch("host:apple").hosts,["apple"])
        XCTAssertEqual(NetworkSearch("port:443").ports,[443])
        XCTAssertEqual(NetworkSearch("durum:engellendi").status,.block)
        XCTAssertEqual(NetworkSearch("durum:Engelli").status,.block)
        XCTAssertEqual(NetworkSearch("status:blocked").status,.block)
        XCTAssertEqual(NetworkSearch("durum:izinli").status,.allow)
        XCTAssertEqual(NetworkSearch("durum:izin").status,.allow)
        XCTAssertEqual(NetworkSearch("status:allowed").status,.allow)
        XCTAssertEqual(NetworkSearch("durum:allow").status,.allow)
        XCTAssertEqual(NetworkSearch("durum:block").status,.block)
    }
    func testInvalidValuesBecomeTermsOrAreIgnored(){
        XCTAssertEqual(NetworkSearch("port:0").terms,["port:0"])
        XCTAssertEqual(NetworkSearch("port:65536").terms,["port:65536"])
        XCTAssertEqual(NetworkSearch("port:abc").terms,["port:abc"])
        XCTAssertEqual(NetworkSearch("durum:bilinmiyor").terms,["durum:bilinmiyor"])
        XCTAssertEqual(NetworkSearch("durum:bilinmiyor").status,nil)
        XCTAssertEqual(NetworkSearch("uyg:").apps,[])
        XCTAssertTrue(NetworkSearch("uyg:").isEmpty)
        XCTAssertEqual(NetworkSearch("foo:bar").terms,["foo:bar"])
    }
    func testCombinedEventFilters(){
        let search=NetworkSearch("uyg:safari durum:engellendi apple")
        XCTAssertEqual(search.apps,["safari"]);XCTAssertEqual(search.status,.block);XCTAssertEqual(search.terms,["apple"])
        XCTAssertTrue(search.matches(NetworkEvent(app:safari,host:"www.apple.com",port:443,transport:"TCP",action:.block)))
        XCTAssertFalse(search.matches(NetworkEvent(app:safari,host:"www.apple.com",port:443,transport:"TCP",action:.allow)))
        XCTAssertFalse(search.matches(NetworkEvent(app:mail,host:"www.apple.com",port:443,transport:"TCP",action:.block)))
        XCTAssertFalse(search.matches(NetworkEvent(app:safari,host:"example.com",port:443,transport:"TCP",action:.block)))
    }
    func testEventHostPortAndTermFields(){
        XCTAssertTrue(NetworkSearch("alan:EXAMPLE").matches(NetworkEvent(app:mail,host:"api.example.com",port:443,transport:"TCP",action:.allow)))
        XCTAssertTrue(NetworkSearch("port:443").matches(NetworkEvent(app:mail,host:"x.test",port:443,transport:"TCP",action:.allow)))
        XCTAssertFalse(NetworkSearch("port:443").matches(NetworkEvent(app:mail,host:"x.test",port:80,transport:"TCP",action:.allow)))
        XCTAssertFalse(NetworkSearch("port:443").matches(NetworkEvent(app:mail,host:"x.test",port:nil,transport:"TCP",action:.allow)))
        XCTAssertTrue(NetworkSearch("applications").matches(NetworkEvent(app:mail,host:"x.test",port:nil,transport:"TCP",action:.allow)))
        XCTAssertTrue(NetworkSearch("tcp").matches(NetworkEvent(app:mail,host:"x.test",port:nil,transport:"TCP",action:.allow)))
    }
    func testRuleMatching(){
        let rule=NetworkRule(app:safari,action:.block,host:"tracker.example",port:443)
        XCTAssertTrue(NetworkSearch("uyg:safari").matches(rule))
        XCTAssertFalse(NetworkSearch("uyg:mail").matches(rule))
        XCTAssertTrue(NetworkSearch("alan:tracker").matches(rule))
        XCTAssertFalse(NetworkSearch("alan:tracker").matches(NetworkRule(app:safari,action:.block)))
        XCTAssertTrue(NetworkSearch("port:443").matches(rule))
        XCTAssertFalse(NetworkSearch("port:80").matches(rule))
        XCTAssertTrue(NetworkSearch("durum:engellendi").matches(rule))
        XCTAssertFalse(NetworkSearch("durum:izinli").matches(rule))
        XCTAssertTrue(NetworkSearch("Safari tracker").matches(rule))
        XCTAssertTrue(NetworkSearch("applications").matches(rule))
        XCTAssertFalse(NetworkSearch("zzz").matches(rule))
    }
}
