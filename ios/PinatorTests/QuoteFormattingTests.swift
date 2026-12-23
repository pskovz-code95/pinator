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

    func testSchedulerRandomlyDistributesAndStaysStable() {
        let quotes = (1 ... 5).map { Quote(id: $0, text: "Цитата \($0)", author: nil) }
        var schedule = DeviceSchedule()
        let dates = ["2026-12-20", "2026-12-21", "2026-12-22"]
        let days1 = QuoteScheduler.resolveDays(
            serverDates: dates,
            quotes: quotes,
            schedule: &schedule,
            today: "2026-12-22",
            shuffle: { $0.reversed() }
        )
        XCTAssertEqual(days1.map(\.date), dates)
        XCTAssertEqual(days1.map(\.quote.id), [5, 4, 3])

        // Повторное обновление не меняет уже назначенные даты.
        let days2 = QuoteScheduler.resolveDays(
            serverDates: dates,
            quotes: quotes,
            schedule: &schedule,
            today: "2026-12-22",
            shuffle: { $0 }
        )
        XCTAssertEqual(days2.map(\.quote.id), [5, 4, 3])
    }

    func testLocalQuoteOverridesServerQuote() {
        let quotes = [
            Quote(id: 1, text: "Серверная 1", author: nil),
            Quote(id: 2, text: "Серверная 2", author: nil),
        ]
        var schedule = DeviceSchedule()
        schedule.localQuotes["2026-12-22"] = Quote(id: -1, text: "Моя локальная", author: "Я")
        schedule.localQuotes["2026-12-25"] = Quote(id: -2, text: "Будущая локальная", author: nil)

        let days = QuoteScheduler.resolveDays(
            serverDates: ["2026-12-21", "2026-12-22"],
            quotes: quotes,
            schedule: &schedule,
            today: "2026-12-22",
            shuffle: { $0 }
        )
        XCTAssertEqual(days.map(\.date), ["2026-12-21", "2026-12-22"])
        XCTAssertEqual(days.last?.quote.id, -1)
        XCTAssertEqual(days.last?.quote.text, "Моя локальная")
        XCTAssertNil(schedule.assignments["2026-12-22"])

        // Для будущей даты с локальной цитатой уведомление тоже берёт локальную.
        let future = QuoteScheduler.quoteForDay("2026-12-25", quotes: quotes, schedule: &schedule, shuffle: { $0 })
        XCTAssertEqual(future?.id, -2)
        XCTAssertEqual(future?.text, "Будущая локальная")
    }

    @MainActor
    func testEdgeSettleDelayIncreasedByQuarter() {
        XCTAssertEqual(AppModel.edgeSettleDelayNanoseconds, 562_500_000)
        XCTAssertEqual(AppModel.edgeSettleAnimationDuration, 0.375, accuracy: 0.0001)
    }

    func testFavoritesSearchNormalizesCaseDiacriticsAndYo() {
        XCTAssertEqual(FavoritesSearch.normalize("  Ёжик и Ёлка  "), "ежик и елка")
        XCTAssertEqual(FavoritesSearch.normalize("Café"), "cafe")

        let quotes = [
            Quote(id: 1, text: "Всё проходит, пройдёт и это.", author: "Соломон"),
            Quote(id: 2, text: "Краткость — сестра таланта.", author: "Антон Чехов"),
            Quote(id: 3, text: "Елка зимой зелёная.", author: nil),
        ]

        // Поиск по тексту с ё/е и разным регистром
        XCTAssertEqual(FavoritesSearch.filter(quotes, query: "пройдет").map(\.id), [1])
        XCTAssertEqual(FavoritesSearch.filter(quotes, query: "ВСЕ").map(\.id), [1])
        XCTAssertEqual(FavoritesSearch.filter(quotes, query: "ёлка").map(\.id), [3])

        // Поиск по автору
        XCTAssertEqual(FavoritesSearch.filter(quotes, query: "чехов").map(\.id), [2])
        XCTAssertEqual(FavoritesSearch.filter(quotes, query: "СОЛОМОН").map(\.id), [1])

        // Пустой запрос возвращает всё, несуществующий — пусто
        XCTAssertEqual(FavoritesSearch.filter(quotes, query: "   ").count, 3)
        XCTAssertTrue(FavoritesSearch.filter(quotes, query: "несуществующее").isEmpty)
    }

    func testFirstLaunchDayForNewAndUpgradedUser() {
        // Новый пользователь без истории -> сегодняшний день
        let empty = DeviceSchedule()
        XCTAssertEqual(
            QuoteScheduler.resolveFirstLaunchDay(stored: nil, schedule: empty, today: "2026-12-23"),
            "2026-12-23"
        )

        // Обновление с 0.1.12 -> самый ранний день из DeviceSchedule (не позже today)
        var upgraded = DeviceSchedule()
        upgraded.assignments = ["2026-12-05": 1, "2026-12-10": 2]
        upgraded.localQuotes["2026-12-30"] = Quote(id: -1, text: "Будущая", author: nil)
        XCTAssertEqual(
            QuoteScheduler.resolveFirstLaunchDay(stored: nil, schedule: upgraded, today: "2026-12-23"),
            "2026-12-05"
        )

        // Уже сохранённый firstLaunchDay не перезаписывается
        XCTAssertEqual(
            QuoteScheduler.resolveFirstLaunchDay(stored: "2026-12-15", schedule: upgraded, today: "2026-12-23"),
            "2026-12-15"
        )
    }

    func testResolveDaysStartsAtFirstLaunchDayAndExpandsForEarlierLocalQuote() {
        let quotes = (1 ... 10).map { Quote(id: $0, text: "Цитата \($0)", author: nil) }
        let serverDates = QuoteFormatting.dayRange(from: "2026-11-29", through: "2026-12-23")

        // Новый пользователь зашёл 2026-12-22, сегодня 2026-12-23 -> лента только с 2026-12-22
        var schedule = DeviceSchedule()
        let days = QuoteScheduler.resolveDays(
            serverDates: serverDates,
            quotes: quotes,
            schedule: &schedule,
            today: "2026-12-23",
            firstLaunchDay: "2026-12-22",
            shuffle: { $0 }
        )
        XCTAssertEqual(days.map(\.date), ["2026-12-22", "2026-12-23"])

        // Добавлена локальная цитата на дату ДО первого запуска -> лента расширяется назад до неё
        schedule.localQuotes["2026-12-20"] = Quote(id: -1, text: "Ранняя локальная", author: nil)
        let expanded = QuoteScheduler.resolveDays(
            serverDates: serverDates,
            quotes: quotes,
            schedule: &schedule,
            today: "2026-12-23",
            firstLaunchDay: "2026-12-22",
            shuffle: { $0 }
        )
        XCTAssertEqual(expanded.map(\.date), ["2026-12-20", "2026-12-21", "2026-12-22", "2026-12-23"])
        XCTAssertEqual(expanded.first?.quote.id, -1)
        // Уже назначенные дни 22 и 23 не изменились
        XCTAssertEqual(expanded[2].quote.id, days[0].quote.id)
        XCTAssertEqual(expanded[3].quote.id, days[1].quote.id)
    }
}
