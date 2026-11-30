import XCTest
@testable import YerAcCore

final class LocalizationTests: XCTestCase {
    func testEnglishAndTurkishUIStrings() {
        XCTAssertEqual(L10n.text("Tara", language: .en), "Scan")
        XCTAssertEqual(L10n.text("Hakkında", language: .en), "About")
        XCTAssertEqual(L10n.text("Oturum açınca başlat", language: .en), "Launch at login")
        XCTAssertEqual(L10n.text("Tara", language: .tr), "Tara")
        XCTAssertEqual(L10n.text("Hakkında", language: .tr), "Hakkında")
    }
    func testFormattedMessagesKeepFilenamesLiteral() {
        XCTAssertEqual(L10n.format("%%%ld dolu", arguments: [58], language: .en), "58% used")
        XCTAssertEqual(L10n.format("%%%ld dolu", arguments: [58], language: .tr), "%58 dolu")
        XCTAssertEqual(L10n.format("%@ seç", arguments: ["project %@ 100%"], language: .en), "Select project %@ 100%")
    }
    func testByteFormattingUsesTheSelectedLanguage() {
        XCTAssertEqual(byteText(0, language: .en), "0 bytes")
        XCTAssertEqual(byteText(0, language: .tr), "0 bayt")
        XCTAssertEqual(byteText(1_500_000, language: .en), "1.5 MB")
        XCTAssertEqual(byteText(1_500_000, language: .tr), "1,5 MB")
    }
    func testTranslationsPreserveFormatArgumentsAndCoverRules() throws {
        let expression = try NSRegularExpression(pattern: "%(@|ld|lld|d|f)")
        func tokens(_ value: String) -> [String] {
            expression.matches(in: value, range: NSRange(value.startIndex..., in: value)).map { String(value[Range($0.range, in: value)!]) }.sorted()
        }
        for (key, value) in L10n.english { XCTAssertEqual(tokens(key), tokens(value), key) }
        for rule in SafetyPolicy.rules { XCTAssertNotNil(L10n.english[rule.title], rule.title) }
    }
    func testBrandLinksUseExpectedDestinations() {
        XCTAssertEqual(Brand.website.absoluteString, "https://kustasoft.com")
        XCTAssertEqual(Brand.emailURL.absoluteString, "mailto:info@kustasoft.com")
        XCTAssertEqual(Brand.repository.host, "github.com")
    }
}
