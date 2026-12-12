import XCTest
import Darwin
import Security
@testable import NetworkCore
final class AppIdentityTests:XCTestCase {
    func testKernelIdentityOfRunningSignedProcess()throws{
        var token=audit_token_t(),count=mach_msg_type_number_t(MemoryLayout<audit_token_t>.size/MemoryLayout<natural_t>.size)
        let result=withUnsafeMutablePointer(to:&token){pointer in pointer.withMemoryRebound(to:integer_t.self,capacity:Int(count)){task_info(mach_task_self_,task_flavor_t(TASK_AUDIT_TOKEN),$0,&count)}}
        XCTAssertEqual(result,KERN_SUCCESS)
        let data=withUnsafeBytes(of:token){Data($0)}
        var current:SecCode?
        guard SecCodeCopySelf([],&current)==errSecSuccess,let current,SecCodeCheckValidity(current,.noNetworkAccess,nil)==errSecSuccess else{throw XCTSkip("Test runner must have a valid running code signature")}
        let app=AppIdentity.resolve(audit:data)
        XCTAssertNotNil(app,"A valid kernel audit token must not be rejected by invalid dynamic-code validation flags")
        XCTAssertEqual(app?.uid,geteuid())
    }
    func testMalformedAuditCannotBecomeAControllableApp(){XCTAssertNil(AppIdentity.resolve(audit:Data()));XCTAssertNil(AppIdentity.resolve(audit:Data(repeating:1,count:31)))}
}
