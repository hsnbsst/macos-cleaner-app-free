import XCTest
@testable import NetworkCore
final class FlowLookupTests:XCTestCase {
    func testHungIdentityIsAllowedByDeadlineAndLateResultIsIgnored(){
        let lookup=FlowLookup(limit:1,timeout:0.05),release=DispatchSemaphore(value:0),done=expectation(description:"deadline releases flow")
        let lock=NSLock();var calls=0
        let app=NetworkApp(id:String(repeating:"a",count:64),name:"Test",path:"/Test",uid:501,controllable:true)
        let start=Date()
        XCTAssertTrue(lookup.submit(work:{_ = release.wait(timeout:.now()+2);return app}){result in
            lock.lock();calls+=1;lock.unlock();XCTAssertNil(result);XCTAssertLessThan(Date().timeIntervalSince(start),0.5);done.fulfill()
        })
        XCTAssertFalse(lookup.submit(work:{app},completion:{_ in XCTFail("Saturated resolver must not queue another flow")}))
        wait(for:[done],timeout:1);release.signal()
        let settled=expectation(description:"late identity")
        DispatchQueue.global().asyncAfter(deadline:.now()+0.15){lock.lock();XCTAssertEqual(calls,1);lock.unlock();settled.fulfill()}
        wait(for:[settled],timeout:1)
    }
    func testStoppingFilterReleasesPendingFlowOnce(){
        let lookup=FlowLookup(limit:1,timeout:0.5),release=DispatchSemaphore(value:0),done=expectation(description:"cancel resumes allowed")
        XCTAssertTrue(lookup.submit(work:{_ = release.wait(timeout:.now()+2);return nil}){value in XCTAssertNil(value);done.fulfill()})
        lookup.cancelAll();lookup.cancelAll();release.signal();wait(for:[done],timeout:1)
    }
}
