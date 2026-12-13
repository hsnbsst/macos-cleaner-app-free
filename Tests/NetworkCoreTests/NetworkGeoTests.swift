import XCTest
@testable import NetworkCore

final class NetworkGeoTests:XCTestCase {
    let sample="""
    "1.0.0.0","1.0.0.255","AU"
    1.0.1.0,1.0.3.255,CN
    2001:db8::,2001:db8::ffff,JP
    bad,line
    10.0.0.0,10.0.0.255,zz
    9.9.9.0,9.9.9.255,ZZ
    8.8.8.0,8.8.8.255,US
    """
    func testParseSkipsInvalidLinesAndSorts(){
        let db=NetworkGeoDatabase.parseCSV(sample,built:Date(timeIntervalSince1970:5))
        XCTAssertEqual(db.count,4)
        XCTAssertEqual(db.starts,db.starts.sorted())
        XCTAssertEqual(db.built,Date(timeIntervalSince1970:5))
    }
    func testLookupsAtBoundariesAndGaps(){
        let db=NetworkGeoDatabase.parseCSV(sample)
        XCTAssertEqual(db.country(for:"1.0.0.0"),"AU");XCTAssertEqual(db.country(for:"1.0.0.255"),"AU")
        XCTAssertEqual(db.country(for:"1.0.1.0"),"CN");XCTAssertEqual(db.country(for:"1.0.3.255"),"CN")
        XCTAssertNil(db.country(for:"1.0.4.0"))
        XCTAssertNil(db.country(for:"0.255.255.255"))
        XCTAssertEqual(db.country(for:"8.8.8.8"),"US")
        XCTAssertNil(db.country(for:"10.0.0.5"))
        XCTAssertNil(db.country(for:"9.9.9.5"))
        XCTAssertNil(db.country(for:"2001:db8::1"))
        XCTAssertNil(db.country(for:"not-an-ip"))
        XCTAssertNil(db.country(for:nil))
    }
    func testGunzipRoundTripFromGzipTool()throws{
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("hello\n".utf8).write(to:url)
        defer{try? FileManager.default.removeItem(at:url)}
        XCTAssertEqual(String(decoding:try NetworkGeoDatabase.gunzip(try gzip(["-c",url.path])),as:UTF8.self),"hello\n")
    }
    func testGunzipSkipsExtraField()throws{
        let plain=try gzip(["-c","-n",writeTemp("extra field payload\n")])
        let deflate=[UInt8](plain)[10..<(plain.count-8)]
        let header:[UInt8]=[0x1f,0x8b,8,0x04,0,0,0,0,0,3,2,0,0x61,0x62]
        let data=Data(header+deflate+[UInt8](repeating:0,count:8))
        XCTAssertEqual(String(decoding:try NetworkGeoDatabase.gunzip(data),as:UTF8.self),"extra field payload\n")
    }
    func testGunzipRejectsBadInput(){
        XCTAssertThrowsError(try NetworkGeoDatabase.gunzip(Data([0x00,0x8b,8,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])))
        XCTAssertThrowsError(try NetworkGeoDatabase.gunzip(Data([0x1f,0x8b,8])))
    }
    func testFlags(){
        XCTAssertEqual(NetworkCountry.flag("TR"),"🇹🇷")
        XCTAssertEqual(NetworkCountry.flag("tr"),"🇹🇷")
        XCTAssertEqual(NetworkCountry.flag("ZZZ"),"🌐")
        XCTAssertEqual(NetworkCountry.flag("1A"),"🌐")
    }
    func writeTemp(_ text:String)->String {
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try! Data(text.utf8).write(to:url)
        addTeardownBlock{try? FileManager.default.removeItem(at:url)}
        return url.path
    }
    func gzip(_ arguments:[String])throws->Data {
        let process=Process(),pipe=Pipe()
        process.executableURL=URL(fileURLWithPath:"/usr/bin/gzip");process.arguments=arguments;process.standardOutput=pipe
        try process.run()
        let data=pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return data
    }
}
