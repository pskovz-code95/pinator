import XCTest
@testable import Pinator

final class QuoteFormattingTests: XCTestCase {
    func testRotationMatchesServer() {
        XCTAssertEqual(QuoteFormatting.rotationIndex(for: "2026-11-28", count: 10), 3)
        XCTAssertEqual(QuoteFormatting.rotationIndex(for: "2020-01-01", count: 10), 0)
        XCTAssertEqual(QuoteFormatting.rotationIndex(for: "2024-02-29", count: 7), 1520 % 7)
        XCTAssertEqual(QuoteFormatting.rotationIndex(for: "2026-11-28", count: 0), 0)
    }

    func testAddDays() {
        XCTAssertEqual(QuoteFormatting.addDays("2026-11-28", 1), "2026-11-29")
        XCTAssertEqual(QuoteFormatting.addDays("2026-12-31", 1), "2027-01-01")
        XCTAssertEqual(QuoteFormatting.addDays("2026-11-28", -1), "2026-11-27")
    }

    func testDayTitles() {
        XCTAssertEqual(QuoteFormatting.dayTitle(for: "2026-11-28", today: "2026-11-28"), "сегодня")
        XCTAssertEqual(QuoteFormatting.dayTitle(for: "2026-11-27", today: "2026-11-28"), "вчера")
        let older = QuoteFormatting.dayTitle(for: "2026-11-01", today: "2026-11-28")
        XCTAssertFalse(older.isEmpty)
        XCTAssertNotEqual(older, "2026-11-01")
    }

    func testShareText() {
        let withAuthor = QuoteFormatting.shareText(text: "Текст", author: "Автор")
        XCTAssertTrue(withAuthor.contains("Текст"))
        XCTAssertTrue(withAuthor.contains("— Автор"))
        XCTAssertTrue(withAuthor.contains("Пинатор"))

        let without = QuoteFormatting.shareText(text: "Текст", author: "  ")
        XCTAssertFalse(without.contains("—"))
        XCTAssertTrue(without.hasSuffix("Пинатор"))
    }

    func testNotificationBodyTruncates() {
        let short = QuoteFormatting.notificationBody("Коротко", limit: 180)
        XCTAssertEqual(short, "Коротко")
        let long = String(repeating: "а", count: 200)
        let body = QuoteFormatting.notificationBody(long, limit: 180)
        XCTAssertTrue(body.hasSuffix("…"))
        XCTAssertLessThanOrEqual(body.count, 181)
    }

    func testStoreBuildHidesSupportMethods() {
        let method = SupportMethod(
            id: 1,
            title: "Карта",
            description: "Перевод",
            url: "https://example.org",
            copyValue: "0000"
        )
        XCTAssertEqual(SupportPresentation.visibleMethods([method], allowExternal: true).count, 1)
        XCTAssertTrue(SupportPresentation.visibleMethods([method], allowExternal: false).isEmpty)
        XCTAssertNil(SupportText.nonEmpty("  "))
        XCTAssertEqual(SupportText.nonEmpty(" 123 "), "123")
    }

    func testNormalizeServerURL() {
        XCTAssertEqual(QuoteFormatting.normalizeServerURL(" https://pin.example "), "https://pin.example")
        XCTAssertEqual(QuoteFormatting.normalizeServerURL("pin.example/"), "https://pin.example")
        XCTAssertNil(QuoteFormatting.normalizeServerURL(""))
        XCTAssertNil(QuoteFormatting.normalizeServerURL("$(API_BASE_URL)"))
        XCTAssertTrue(QuoteFormatting.isPlaceholderServer("https://pinator.example.com"))
        XCTAssertFalse(QuoteFormatting.isPlaceholderServer("https://quotes.example.org"))
    }
}
