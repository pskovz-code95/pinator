import Foundation
import SwiftUI
import Observation
import UserNotifications

private enum Prefs {
    static let serverURL = "serverURL"
    static let notifications = "notificationsOn"
    static let hour = "notificationHour"
    static let minute = "notificationMinute"
    static let firstLaunchDay = "firstLaunchDay"
}

@MainActor
@Observable
final class AppModel {
    /// Служебные страницы по краям листалки: за последней цитатой («завтра») и
    /// перед первой. Показывают ту же подложку, чтобы за краем не было пустого поля.
    static let beforeTag = "__before"
    static let afterTag = "__after"
    static func isEdgeTag(_ tag: String) -> Bool { tag == beforeTag || tag == afterTag }

    /// Время показа крайних экранов «раньше цитат нет» / «завтра» до автопролистывания
    /// обратно к ближайшей цитате (увеличено в 1.25 раза: 0.45 → 0.5625 с, анимация 0.3 → 0.375 с).
    static let edgeSettleDelayNanoseconds: UInt64 = 562_500_000
    static let edgeSettleAnimationDuration: TimeInterval = 0.375

    /// Сервер по умолчанию, пункт «По умолчанию» в скрытом меню.
    static let defaultServerURL = "https://pinator.zhogal.ru"
    static let defaultServerHost = "pinator.zhogal.ru"

    var quotes: [Quote] = []
    var days: [DayAssignment] = []
    var favorites: [Quote] = []
    var selectedDate = ""
    var today = ""
    var firstLaunchDay = ""
    var serverURL = ""
    var isRefreshing = false
    var isOffline = false
    var loadError: String?
    var banner: String?
    var notificationsOn = false
    var notificationHour = 9
    var notificationMinute = 0
    var notificationAccess = "unknown"
    var support: SupportInfo = .bundled

    private var pendingDate: String?
    private var schedule = DeviceSchedule()
    private var serverDates: [String] = []
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        today = QuoteFormatting.localDayString()
        notificationsOn = defaults.bool(forKey: Prefs.notifications)
        notificationHour = defaults.object(forKey: Prefs.hour) as? Int ?? 9
        notificationMinute = defaults.object(forKey: Prefs.minute) as? Int ?? 0
        if let stored = defaults.string(forKey: Prefs.serverURL),
           let normalized = QuoteFormatting.normalizeServerURL(stored) {
            serverURL = normalized
        } else {
            serverURL = QuoteFormatting.bundledServerURL()
        }
        favorites = QuoteCache.loadFavorites()
        support = QuoteCache.loadSupport() ?? .bundled
        schedule = QuoteCache.loadSchedule() ?? DeviceSchedule()
        let storedFirst = defaults.string(forKey: Prefs.firstLaunchDay)
        firstLaunchDay = QuoteScheduler.resolveFirstLaunchDay(
            stored: storedFirst,
            schedule: schedule,
            today: today
        )
        if storedFirst == nil || storedFirst?.isEmpty == true {
            defaults.set(firstLaunchDay, forKey: Prefs.firstLaunchDay)
        }
        if let cache = QuoteCache.load() {
            quotes = cache.quotes
            serverDates = cache.assignments.map(\.date)
            days = QuoteScheduler.resolveDays(
                serverDates: serverDates,
                quotes: quotes,
                schedule: &schedule,
                today: today,
                firstLaunchDay: firstLaunchDay
            )
            QuoteCache.saveSchedule(schedule)
        } else if !schedule.localQuotes.isEmpty {
            days = QuoteScheduler.resolveDays(
                serverDates: [],
                quotes: [],
                schedule: &schedule,
                today: today,
                firstLaunchDay: firstLaunchDay
            )
        }
        alignSelection()
    }

    var selectedQuote: Quote? {
        days.first { $0.date == selectedDate }?.quote
    }

    var shareText: String? {
        guard let quote = selectedQuote else { return nil }
        return QuoteFormatting.shareText(text: quote.text, author: quote.author)
    }

    var showsPlaceholderWarning: Bool {
        QuoteFormatting.isPlaceholderServer(serverURL)
    }

    func isFavorite(_ quote: Quote) -> Bool {
        favorites.contains { $0.id == quote.id }
    }

    func toggleFavorite(_ quote: Quote) {
        if let index = favorites.firstIndex(where: { $0.id == quote.id }) {
            favorites.remove(at: index)
        } else {
            favorites.insert(quote, at: 0)
        }
        QuoteCache.saveFavorites(favorites)
    }

    func removeFavorite(id: Int) {
        favorites.removeAll { $0.id == id }
        QuoteCache.saveFavorites(favorites)
    }

    /// Если листалка остановилась на служебной странице за краем, через
    /// мгновение возвращает её к ближайшей настоящей цитате.
    func settleFromEdge() async {
        let tag = selectedDate
        guard Self.isEdgeTag(tag) else { return }
        try? await Task.sleep(nanoseconds: Self.edgeSettleDelayNanoseconds)
        guard selectedDate == tag else { return }
        let target = tag == Self.afterTag ? days.last?.date : days.first?.date
        if let target {
            withAnimation(.easeInOut(duration: Self.edgeSettleAnimationDuration)) { selectedDate = target }
        }
    }

    func open(date: String) {
        pendingDate = date
        if days.contains(where: { $0.date == date }) {
            selectedDate = date
        }
    }

    func refresh() async {
        // Только для снимков экрана в тестах: показать вид «сеть есть».
        if ProcessInfo.processInfo.environment["PINATOR_SNAPSHOT_ONLINE"] == "1" { return }
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        today = QuoteFormatting.localDayString()
        await refreshNotificationAccess()
        await refreshSupport()
        guard !serverURL.isEmpty else {
            loadError = "Укажите адрес сервера в настройках."
            return
        }
        do {
            let payload = try await QuoteAPI(baseURL: serverURL).sync(date: today)
            quotes = payload.quotes
            serverDates = payload.assignments.map(\.date)
            days = QuoteScheduler.resolveDays(
                serverDates: serverDates,
                quotes: quotes,
                schedule: &schedule,
                today: today,
                firstLaunchDay: firstLaunchDay
            )
            QuoteCache.saveSchedule(schedule)
            QuoteCache.save(CacheFile(quotes: quotes, assignments: days))
            loadError = nil
            isOffline = false
            alignSelection()
            await rescheduleNotifications()
        } catch {
            isOffline = !days.isEmpty
            loadError = days.isEmpty ? error.localizedDescription : nil
            alignSelection()
        }
    }

    var visibleSupport: SupportInfo {
        SupportInfo(
            intro: support.intro,
            methods: SupportPresentation.visibleMethods(
                support.methods,
                allowExternal: BuildFlags.allowsExternalSupport
            )
        )
    }

    func refreshSupport() async {
        guard !serverURL.isEmpty, !showsPlaceholderWarning else { return }
        do {
            let info = try await QuoteAPI(baseURL: serverURL).supportInfo()
            support = info
            QuoteCache.saveSupport(info)
        } catch {
            if QuoteCache.loadSupport() == nil {
                support = .bundled
            }
        }
    }

    var isDefaultServer: Bool {
        serverURL == Self.defaultServerURL
    }

    /// Возвращает сервер к pinator.zhogal.ru. Сохранённый адрес стирается,
    /// дальше приложение снова берёт адрес, зашитый в сборку.
    @discardableResult
    func useDefaultServer() -> Bool {
        serverURL = Self.defaultServerURL
        defaults.removeObject(forKey: Prefs.serverURL)
        return true
    }

    func updateServerURL(_ raw: String) -> String? {
        guard let normalized = QuoteFormatting.normalizeServerURL(raw) else {
            return "Адрес должен быть вида https://ваш-сервер"
        }
        serverURL = normalized
        defaults.set(normalized, forKey: Prefs.serverURL)
        return nil
    }

    func setNotifications(enabled: Bool) async {
        if enabled {
            let center = UNUserNotificationCenter.current()
            var settings = await center.notificationSettings()
            if settings.authorizationStatus == .notDetermined {
                _ = try? await center.requestAuthorization(options: [.alert, .sound])
                settings = await center.notificationSettings()
            }
            let allowed = settings.authorizationStatus == .authorized
                || settings.authorizationStatus == .provisional
                || settings.authorizationStatus == .ephemeral
            guard allowed else {
                notificationsOn = false
                defaults.set(false, forKey: Prefs.notifications)
                notificationAccess = "denied"
                return
            }
            notificationAccess = "allowed"
        }
        notificationsOn = enabled
        defaults.set(enabled, forKey: Prefs.notifications)
        await rescheduleNotifications()
    }

    func setNotificationTime(_ date: Date) async {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        notificationHour = parts.hour ?? 9
        notificationMinute = parts.minute ?? 0
        defaults.set(notificationHour, forKey: Prefs.hour)
        defaults.set(notificationMinute, forKey: Prefs.minute)
        await rescheduleNotifications()
    }

    var notificationTime: Date {
        var parts = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        parts.hour = notificationHour
        parts.minute = notificationMinute
        return Calendar.current.date(from: parts) ?? Date()
    }

    func submit(text: String, author: String) async throws {
        guard !showsPlaceholderWarning else {
            throw PinatorError.server("Сначала укажите адрес своего сервера в настройках.")
        }
        let trimmedAuthor = author.trimmingCharacters(in: .whitespacesAndNewlines)
        try await QuoteAPI(baseURL: serverURL).submit(
            text: text,
            author: trimmedAuthor.isEmpty ? nil : trimmedAuthor
        )
    }

    /// Сохраняет цитату только на этом устройстве на выбранную дату (YYYY-MM-DD).
    /// На сервер не отправляется; на эту дату цитата с сервера не подставляется.
    func saveLocalQuote(text: String, author: String, date: String) {
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedText.isEmpty else { return }
        let trimmedAuthor = author.trimmingCharacters(in: .whitespacesAndNewlines)
        let id: Int
        if let existing = schedule.localQuotes[date] {
            id = existing.id
        } else {
            id = schedule.nextLocalID
            schedule.nextLocalID -= 1
        }
        let quote = Quote(
            id: id,
            text: trimmedText,
            author: trimmedAuthor.isEmpty ? nil : trimmedAuthor
        )
        schedule.localQuotes[date] = quote
        schedule.assignments.removeValue(forKey: date)
        today = QuoteFormatting.localDayString()
        days = QuoteScheduler.resolveDays(
            serverDates: serverDates,
            quotes: quotes,
            schedule: &schedule,
            today: today,
            firstLaunchDay: firstLaunchDay
        )
        QuoteCache.saveSchedule(schedule)
        QuoteCache.save(CacheFile(quotes: quotes, assignments: days))
        if date <= today {
            selectedDate = date
        } else {
            alignSelection()
        }
        Task { await rescheduleNotifications() }
    }

    func report(quote: Quote, reason: String) async {
        guard !showsPlaceholderWarning else {
            showBanner("Сначала укажите адрес сервера в настройках.")
            return
        }
        do {
            try await QuoteAPI(baseURL: serverURL).report(quoteID: quote.id, reason: reason)
            showBanner("Жалоба отправлена владельцу.")
        } catch {
            showBanner(error.localizedDescription)
        }
    }

    func refreshNotificationAccess() async {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        switch status {
        case .authorized, .provisional, .ephemeral:
            notificationAccess = "allowed"
        case .denied:
            notificationAccess = "denied"
        default:
            notificationAccess = "unknown"
        }
    }

    private func alignSelection() {
        if Self.isEdgeTag(selectedDate) { return }
        if let pendingDate, days.contains(where: { $0.date == pendingDate }) {
            selectedDate = pendingDate
            return
        }
        if days.contains(where: { $0.date == selectedDate }) {
            return
        }
        selectedDate = days.last { $0.date <= today }?.date ?? days.last?.date ?? ""
    }

    private func showBanner(_ text: String) {
        banner = text
        Task {
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            if banner == text {
                banner = nil
            }
        }
    }

    private func rescheduleNotifications() async {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        guard notificationsOn else { return }
        let settings = await center.notificationSettings()
        let allowed = settings.authorizationStatus == .authorized
            || settings.authorizationStatus == .provisional
            || settings.authorizationStatus == .ephemeral
        guard allowed else { return }

        let calendar = Calendar.current
        let start = QuoteFormatting.localDayString()
        for offset in 0 ..< 14 {
            guard let day = QuoteFormatting.addDays(start, offset),
                  let quote = quoteForNotification(on: day) else {
                continue
            }
            let pieces = day.split(separator: "-")
            guard pieces.count == 3 else { continue }
            var components = DateComponents()
            components.year = Int(pieces[0])
            components.month = Int(pieces[1])
            components.day = Int(pieces[2])
            components.hour = notificationHour
            components.minute = notificationMinute
            guard let fire = calendar.date(from: components), fire.timeIntervalSinceNow > 30 else {
                continue
            }
            let content = UNMutableNotificationContent()
            content.title = "Пинатор"
            if let author = quote.author?.trimmingCharacters(in: .whitespacesAndNewlines), !author.isEmpty {
                content.subtitle = author
            }
            content.body = QuoteFormatting.notificationBody(quote.text)
            content.sound = .default
            content.userInfo = ["date": day]
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            let request = UNNotificationRequest(identifier: "pinator-\(day)", content: content, trigger: trigger)
            try? await center.add(request)
        }
    }

    private func quoteForNotification(on day: String) -> Quote? {
        let before = schedule
        let quote = QuoteScheduler.quoteForDay(day, quotes: quotes, schedule: &schedule)
        if schedule != before {
            QuoteCache.saveSchedule(schedule)
        }
        return quote
    }
}
