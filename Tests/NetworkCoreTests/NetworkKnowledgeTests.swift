import XCTest
@testable import NetworkCore

final class NetworkKnowledgeTests:XCTestCase {
    func testKnownVendorsAndSubdomains() {
        XCTAssertEqual(NetworkKnowledge.category(for:"icloud.com"),.apple)
        XCTAssertEqual(NetworkKnowledge.category(for:"p42-caldav.icloud.com."),.apple)
        XCTAssertEqual(NetworkKnowledge.category(for:"ssl.gstatic.com"),.google)
        XCTAssertEqual(NetworkKnowledge.category(for:"www.google-analytics.com"),.analytics)
        XCTAssertEqual(NetworkKnowledge.category(for:"stats.g.doubleclick.net"),.advertising)
        XCTAssertEqual(NetworkKnowledge.category(for:"vscode-cdn.net"),.microsoft)
        XCTAssertEqual(NetworkKnowledge.category(for:"d1.akamaized.net"),.cdn)
        XCTAssertEqual(NetworkKnowledge.category(for:"api.mixpanel.com"),.analytics)
        XCTAssertEqual(NetworkKnowledge.category(for:"ads.adnxs.com"),.advertising)
        XCTAssertEqual(NetworkKnowledge.category(for:"sparkle-project.org"),.update)
        XCTAssertEqual(NetworkKnowledge.category(for:"raw.githubusercontent.com"),.developer)
        XCTAssertEqual(NetworkKnowledge.category(for:"scontent.xx.fbcdn.net"),.social)
        XCTAssertEqual(NetworkKnowledge.category(for:"edge.slack.com"),.messaging)
    }
    func testFullSuffixWinsAndUnknownFallsBack() {
        XCTAssertEqual(NetworkKnowledge.category(for:"bucket.s3.amazonaws.com"),.cdn)
        XCTAssertEqual(NetworkKnowledge.category(for:"someone.github.io"),.developer)
        XCTAssertEqual(NetworkKnowledge.category(for:"example.org"),.unknown)
        XCTAssertEqual(NetworkKnowledge.category(for:"notgoogle.com"),.unknown)
        XCTAssertEqual(NetworkKnowledge.category(for:"192.168.1.10"),.unknown)
        XCTAssertEqual(NetworkKnowledge.category(for:""),.unknown)
    }
}
