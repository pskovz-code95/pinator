import Foundation

struct Quote: Codable, Identifiable, Equatable, Hashable {
    var id: Int
    var text: String
    var author: String?
}

struct DayAssignment: Codable, Identifiable, Equatable {
    var date: String
    var quote: Quote

    var id: String { date }
}

/// Локальное расписание цитат на устройстве: случайное распределение
/// серверных цитат по дням + локальные цитаты пользователя (с отрицательными id).
struct DeviceSchedule: Codable, Equatable {
    var assignments: [String: Int] = [:]
    var deck: [Int] = []
    var localQuotes: [String: Quote] = [:]
    var nextLocalID: Int = -1
}

struct SyncPayload: Codable, Equatable {
    var date: String
    var quotes: [Quote]
    var assignments: [DayAssignment]
}

struct SupportMethod: Codable, Identifiable, Equatable {
    var id: Int
    var title: String
    var description: String?
    var url: String?
    var copyValue: String?

    enum CodingKeys: String, CodingKey {
        case id, title, description, url
        case copyValue = "copy_value"
    }

    var detail: String? { SupportText.nonEmpty(description) }
    var link: String? { SupportText.nonEmpty(url) }
    var copyText: String? { SupportText.nonEmpty(copyValue) }
}

struct SupportInfo: Codable, Equatable {
    var intro: String
    var methods: [SupportMethod]

    static let bundled = SupportInfo(
        intro: """
        Пинатор без рекламы и платной подписки. Сервер с цитатами и время на проверку \
        чужих текстов держатся на поддержке читателей. Если дневная мысль была кстати, \
        её можно отблагодарить удобным способом.
        """,
        methods: [
            SupportMethod(
                id: 0,
                title: "Пример: номер карты (замените в админке)",
                description: "Образец. Удалите эту карточку и добавьте свой способ: карту, кошелёк или телефон.",
                url: nil,
                copyValue: "0000 0000 0000 0000"
            )
        ]
    )
}

enum SupportText {
    static func nonEmpty(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }
}

enum BuildFlags {
    /// В сборке для App Store и TestFlight внешние способы оплаты скрыты.
    /// Неподписанный IPA для iloader собирается с SUPPORT_EXTERNAL_LINKS = YES.
    static var allowsExternalSupport: Bool {
        let raw = (Bundle.main.object(forInfoDictionaryKey: "SupportExternalLinks") as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
        return raw == "YES" || raw == "TRUE" || raw == "1"
    }
}

enum SupportPresentation {
    static func visibleMethods(_ methods: [SupportMethod], allowExternal: Bool) -> [SupportMethod] {
        allowExternal ? methods : []
    }
}
