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

    /// Все календарные дни (YYYY-MM-DD) от start до end включительно.
    static func dayRange(from start: String, through end: String, maxDays: Int = 400) -> [String] {
        guard start <= end else { return [] }
        var result: [String] = []
        var current = start
        while current <= end && result.count < maxDays {
            result.append(current)
            guard let next = addDays(current, 1) else { break }
            current = next
        }
        return result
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

    static func fullDateTitle(for day: String) -> String {
        guard let date = utcDate(from: day) else { return day }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "d MMMM yyyy"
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

/// Поиск по избранному: по тексту цитаты и по автору,
/// без учёта регистра, диакритики и с заменой ё → е.
enum FavoritesSearch {
    static func normalize(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "ё", with: "е")
            .replacingOccurrences(of: "Ё", with: "е")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "ru_RU"))
            .lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func filter(_ quotes: [Quote], query: String) -> [Quote] {
        let needle = normalize(query)
        guard !needle.isEmpty else { return quotes }
        return quotes.filter { quote in
            if normalize(quote.text).contains(needle) { return true }
            if let author = quote.author, normalize(author).contains(needle) { return true }
            return false
        }
    }
}

/// Случайное распределение загруженных цитат по дням на устройстве
/// с учётом даты первого запуска и локальных цитат пользователя
/// (локальная цитата всегда имеет приоритет на выбранную дату и не перезаписывается с сервера).
enum QuoteScheduler {
    /// Определяет стартовую дату ленты для устройства:
    /// 1) если уже сохранена в UserDefaults — берём её;
    /// 2) при обновлении с прошлых версий — самый ранний день ≤ today из DeviceSchedule;
    /// 3) для нового устройства — сегодняшний день.
    static func resolveFirstLaunchDay(
        stored: String?,
        schedule: DeviceSchedule,
        today: String
    ) -> String {
        if let stored, !stored.isEmpty {
            return stored
        }
        let existingDates = Array(schedule.assignments.keys) + Array(schedule.localQuotes.keys)
        if let earliest = existingDates.filter({ $0 <= today }).min() {
            return earliest
        }
        return today
    }

    static func resolveDays(
        serverDates: [String],
        quotes: [Quote],
        schedule: inout DeviceSchedule,
        today: String,
        firstLaunchDay: String? = nil,
        shuffle: ([Int]) -> [Int] = { $0.shuffled() }
    ) -> [DayAssignment] {
        let quoteByID = Dictionary(uniqueKeysWithValues: quotes.map { ($0.id, $0) })
        let validIDs = Set(quoteByID.keys)

        // Убираем из колоды удалённые с сервера цитаты и подмешиваем новые.
        schedule.deck.removeAll { !validIDs.contains($0) }
        let knownIDs = Set(schedule.deck).union(schedule.assignments.values)
        let newIDs = quotes.map(\.id).filter { !knownIDs.contains($0) }
        if !newIDs.isEmpty {
            schedule.deck = shuffle(schedule.deck + newIDs)
        }

        let startDay = firstLaunchDay ?? serverDates.filter({ $0 <= today }).min() ?? today
        let earliestLocal = schedule.localQuotes.keys.filter { $0 <= today }.min()

        var dateSet = Set<String>()
        if !quotes.isEmpty {
            // Защита от слишком далёких дат в DatePicker (например, 1990 год):
            // непрерывную ленту расширяем назад не глубже года от today,
            // но саму локальную цитату всегда включаем.
            let minContinuous = QuoteFormatting.addDays(today, -365) ?? startDay
            var effectiveStart = startDay
            if let earliestLocal, earliestLocal < effectiveStart {
                effectiveStart = max(earliestLocal, minContinuous)
            }
            for day in QuoteFormatting.dayRange(from: effectiveStart, through: today) {
                dateSet.insert(day)
            }
            for date in serverDates where date >= effectiveStart && date <= today {
                dateSet.insert(date)
            }
            dateSet.insert(today)
        }
        for localDate in schedule.localQuotes.keys where localDate <= today {
            dateSet.insert(localDate)
        }

        var result: [DayAssignment] = []
        for date in dateSet.sorted() {
            if let local = schedule.localQuotes[date] {
                // На эту дату закреплена локальная цитата — серверную не назначаем.
                schedule.assignments.removeValue(forKey: date)
                result.append(DayAssignment(date: date, quote: local))
                continue
            }
            if let existingID = schedule.assignments[date], let quote = quoteByID[existingID] {
                result.append(DayAssignment(date: date, quote: quote))
                continue
            }
            if let pickedID = drawQuoteID(quotes: quotes, schedule: &schedule, shuffle: shuffle),
               let quote = quoteByID[pickedID] {
                schedule.assignments[date] = pickedID
                result.append(DayAssignment(date: date, quote: quote))
            }
        }
        return result
    }

    static func quoteForDay(
        _ day: String,
        quotes: [Quote],
        schedule: inout DeviceSchedule,
        shuffle: ([Int]) -> [Int] = { $0.shuffled() }
    ) -> Quote? {
        if let local = schedule.localQuotes[day] {
            return local
        }
        let quoteByID = Dictionary(uniqueKeysWithValues: quotes.map { ($0.id, $0) })
        if let existingID = schedule.assignments[day], let quote = quoteByID[existingID] {
            return quote
        }
        guard let pickedID = drawQuoteID(quotes: quotes, schedule: &schedule, shuffle: shuffle),
              let quote = quoteByID[pickedID] else {
            return nil
        }
        schedule.assignments[day] = pickedID
        return quote
    }

    private static func drawQuoteID(
        quotes: [Quote],
        schedule: inout DeviceSchedule,
        shuffle: ([Int]) -> [Int]
    ) -> Int? {
        guard !quotes.isEmpty else { return nil }
        let validIDs = Set(quotes.map(\.id))
        schedule.deck.removeAll { !validIDs.contains($0) }
        if schedule.deck.isEmpty {
            let used = Set(schedule.assignments.values)
            let unused = quotes.map(\.id).filter { !used.contains($0) }
            schedule.deck = shuffle(unused.isEmpty ? quotes.map(\.id) : unused)
        }
        guard !schedule.deck.isEmpty else { return nil }
        return schedule.deck.removeFirst()
    }
}
