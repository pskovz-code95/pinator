import Foundation

/// Общие с сервером правила показа. Индекс дня считается так же, как в
/// `backend/app/db.py`: дни с 2020-01-01 по григорианскому календарю.
/// Сверка: 2026-11-28 → 2523 дня → 2523 % 10 = 3.
enum QuoteFormatting {
    private static var utcCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }

    static func rotationIndex(for day: String, count: Int) -> Int {
        guard count > 0, let date = utcDate(from: day), let anchor = utcDate(from: "2020-01-01") else {
            return 0
        }
        let days = utcCalendar.dateComponents([.day], from: anchor, to: date).day ?? 0
        let modulo = days % count
        return modulo >= 0 ? modulo : modulo + count
    }

    static func addDays(_ day: String, _ delta: Int) -> String? {
        guard let date = utcDate(from: day),
              let shifted = utcCalendar.date(byAdding: .day, value: delta, to: date) else {
            return nil
        }
        let parts = utcCalendar.dateComponents([.year, .month, .day], from: shifted)
        guard let year = parts.year, let month = parts.month, let dayNumber = parts.day else {
            return nil
        }
        return String(format: "%04d-%02d-%02d", year, month, dayNumber)
    }

    static func localDayString(now: Date = Date(), calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: now)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func dayTitle(for day: String, today: String) -> String {
        if day == today { return "сегодня" }
        if addDays(today, -1) == day { return "вчера" }
        guard let date = utcDate(from: day) else { return day }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "d MMMM"
        return formatter.string(from: date)
    }

    static func shareText(text: String, author: String?) -> String {
        let name = author?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if name.isEmpty {
            return "\(text)\n\nПинатор"
        }
        return "\(text)\n\n— \(name)\n\nПинатор"
    }

    static func notificationBody(_ text: String, limit: Int = 180) -> String {
        let flat = text.replacingOccurrences(of: "\n", with: " ")
        guard flat.count > limit else { return flat }
        let end = flat.index(flat.startIndex, offsetBy: limit)
        return String(flat[..<end]).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }

    static func normalizeServerURL(_ raw: String) -> String? {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !value.contains("$") else { return nil }
        if !value.contains("://") {
            value = "https://" + value
        }
        guard let url = URL(string: value),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              let host = url.host,
              !host.isEmpty else {
            return nil
        }
        while value.hasSuffix("/") {
            value.removeLast()
        }
        return value
    }

    static func bundledServerURL() -> String {
        let raw = Bundle.main.object(forInfoDictionaryKey: "APIBaseURL") as? String ?? ""
        return normalizeServerURL(raw) ?? ""
    }

    static func isPlaceholderServer(_ url: String) -> Bool {
        guard let host = URL(string: url)?.host?.lowercased() else { return true }
        return host == "example.com" || host.hasSuffix(".example.com")
    }

    private static func utcDate(from day: String) -> Date? {
        let parts = day.split(separator: "-")
        guard parts.count == 3,
              let year = Int(parts[0]),
              let month = Int(parts[1]),
              let dayNumber = Int(parts[2]) else {
            return nil
        }
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = dayNumber
        return utcCalendar.date(from: components)
    }
}
