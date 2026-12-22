import SwiftUI
import UIKit

private let roundButtonSide: CGFloat = 44
private let chromeInset: CGFloat = 16
private let bottomBarHeight: CGFloat = 56

private struct StatusStripHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct TopBarHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 60
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

private struct SafeInsetsKey: PreferenceKey {
    static var defaultValue = EdgeInsets()
    static func reduce(value: inout EdgeInsets, nextValue: () -> EdgeInsets) {
        value = nextValue()
    }
}

struct MainScreen: View {
    @Environment(AppModel.self) private var model
    @State private var showSubmit = false
    @State private var showFavorites = false
    @State private var showSettings = false
    @State private var heartTick = 0
    @State private var reportQuote: Quote?
    @State private var topBarHeight: CGFloat = 60
    @State private var statusStripHeight: CGFloat = 0
    @State private var safeInsets = EdgeInsets()
    @State private var showServerSettings = false
    @State private var logoTaps: [Date] = []
    @AppStorage("topBarLiquidGlass") private var topBarLiquidGlass = false

    var body: some View {
        @Bindable var model = model
        ZStack {
            // Запасная подложка под листалкой: при любом выходе за край
            // вместо чёрного/белого поля виден тот же узор.
            MosaicBackground()

            // Один полноэкранный слой: каждая страница рисует свою подложку на весь
            // экран, поэтому узор листается вместе с цитатой. Узор каждой страницы
            // сдвинут на (номер страницы × ширина) по модулю плитки, так что все
            // страницы вместе — одна непрерывная лента узора без шва на стыке
            // при любой ширине экрана (v0.1.11).
            pagerLayer(
                selection: $model.selectedDate,
                topInset: safeInsets.top + topBarHeight + statusStripHeight,
                bottomInset: safeInsets.bottom + bottomBarHeight
            )

            // Верхняя панель, баннер, кнопки и нижняя панель лежат поверх страниц
            // без собственного фона: сквозь них видна листающаяся подложка.
            chromeLayer

            if let quote = reportQuote {
                ReportMenuOverlay(
                    onReason: { reason in
                        dismissReport()
                        Task { await model.report(quote: quote, reason: reason) }
                    },
                    onCancel: dismissReport
                )
                .zIndex(10)
            }
        }
        .background {
            // Безопасные зоны читаем снаружи: внутри полноэкранного слоя они обнулены.
            GeometryReader { proxy in
                Color.clear.preference(key: SafeInsetsKey.self, value: proxy.safeAreaInsets)
            }
        }
        .onChange(of: model.selectedDate) { _, tag in
            guard AppModel.isEdgeTag(tag) else { return }
            Task { await self.model.settleFromEdge() }
        }
        .onPreferenceChange(TopBarHeightKey.self) { topBarHeight = $0 }
        .onPreferenceChange(StatusStripHeightKey.self) { statusStripHeight = $0 }
        .onPreferenceChange(SafeInsetsKey.self) { safeInsets = $0 }
        .task { await model.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            Task { await model.refresh() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .pinatorOpenDate)) { note in
            if let date = note.object as? String {
                model.open(date: date)
            }
        }
        .sheet(isPresented: $showSubmit) { SubmitSheet() }
        .sheet(isPresented: $showFavorites) { FavoritesSheet() }
        .sheet(isPresented: $showSettings) { SettingsSheet() }
        .sheet(isPresented: $showServerSettings) { ServerSettingsSheet() }
    }

    /// Скрытое меню сервера: 10 нажатий на надпись «Пинатор» подряд,
    /// пауза между нажатиями не больше 0,6 с.
    private func registerLogoTap() {
        let now = Date()
        if let last = logoTaps.last, now.timeIntervalSince(last) > 0.6 {
            logoTaps = []
        }
        logoTaps.append(now)
        if logoTaps.count >= 10 {
            logoTaps = []
            showServerSettings = true
        }
    }

    private func presentReport(_ quote: Quote) {
        var transaction = Transaction()
        transaction.animation = nil
        withTransaction(transaction) {
            reportQuote = quote
        }
    }

    private func dismissReport() {
        var transaction = Transaction()
        transaction.animation = nil
        withTransaction(transaction) {
            reportQuote = nil
        }
    }

    private var topBar: some View {
        HStack(alignment: .center, spacing: 12) {
            Text("Пинатор")
                .font(.system(size: 20, weight: .bold))
                .contentShape(Rectangle())
                .onTapGesture { registerLogoTap() }
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            Button {
                showSubmit = true
            } label: {
                CircleGlyph(systemName: "square.and.pencil")
            }
            .buttonStyle(PressableControlStyle())
            .accessibilityLabel("Отправить пинатор")
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, chromeInset)
        .padding(.vertical, 8)
    }

    /// Строка состояния под верхней панелью. Фона у неё нет, чтобы подложка
    /// страницы проходила под текстом и двигалась вместе с цитатой.
    @ViewBuilder
    private var statusStrip: some View {
        if let banner = model.banner {
            Text(banner)
                .font(.footnote)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
        } else if model.showsPlaceholderWarning {
            Button {
                showServerSettings = true
            } label: {
                Text("Адрес сервера не задан")
                    .font(.footnote)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.plain)
        } else if model.isOffline {
            Text("Нет сети — показаны сохранённые цитаты")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
        }
    }

    private var chromeLayer: some View {
        VStack(spacing: 0) {
            topBar
                .background {
                    // Высота самой панели, без зоны выреза.
                    GeometryReader { proxy in
                        Color.clear.preference(key: TopBarHeightKey.self, value: proxy.size.height)
                    }
                }
                .background {
                    if topBarLiquidGlass {
                        if #available(iOS 26, *) {
                            Rectangle()
                                .fill(.clear)
                                .glassEffect(.regular, in: Rectangle())
                                .ignoresSafeArea(edges: .top)
                        } else {
                            Rectangle()
                                .fill(.ultraThinMaterial)
                                .ignoresSafeArea(edges: .top)
                        }
                    } else {
                        // Отдельная сплошная панель от самого верха экрана:
                        // чёрная в тёмной теме, белая в светлой.
                        Color(uiColor: .systemBackground)
                            .ignoresSafeArea(edges: .top)
                    }
                }
                .overlay(alignment: .bottom) {
                    Rectangle().fill(Color.primary.opacity(0.16)).frame(height: 0.5)
                }

            // Область между панелями. Строка «Нет сети» лежит в ней поверх,
            // а не в общем столбике, поэтому не сдвигает кнопки: «избранное»
            // всегда стоит на chromeInset ниже верхней панели.
            ZStack {
                Color.clear
                    .allowsHitTesting(false)

                statusStrip
                    // Справа оставляем место под кнопку «избранное».
                    .padding(.trailing, roundButtonSide + chromeInset)
                    .background {
                        GeometryReader { proxy in
                            Color.clear.preference(key: StatusStripHeightKey.self, value: proxy.size.height)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

                if let quote = model.selectedQuote, !AppModel.isEdgeTag(model.selectedDate) {
                    Button {
                        model.toggleFavorite(quote)
                        heartTick += 1
                    } label: {
                        HeartMark(filled: model.isFavorite(quote))
                    }
                    .buttonStyle(PressableControlStyle())
                    .accessibilityLabel(model.isFavorite(quote) ? "Убрать из избранного" : "В избранное")
                    .sensoryFeedback(.impact(weight: .light), trigger: heartTick)
                    .padding(.top, chromeInset)
                    .padding(.trailing, chromeInset)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)

                    if quote.id > 0 {
                        Button {
                            presentReport(quote)
                        } label: {
                            ReportMark()
                        }
                        .buttonStyle(PressableControlStyle())
                        .accessibilityLabel("Пожаловаться")
                        .padding(.leading, chromeInset)
                        .padding(.bottom, chromeInset)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            bottomBar
        }
    }

    @ViewBuilder
    private func pagerLayer(selection: Binding<String>, topInset: CGFloat, bottomInset: CGFloat) -> some View {
        if model.days.isEmpty {
            VStack(spacing: 16) {
                if model.isRefreshing {
                    ProgressView()
                }
                Text(model.loadError ?? "Сегодняшняя цитата ещё не загружена.")
                    .font(.body)
                    .multilineTextAlignment(.center)
                Button("Обновить") {
                    Task { await model.refresh() }
                }
                .buttonStyle(PrimaryActionStyle())
                .disabled(model.isRefreshing)
                .accessibilityLabel("Обновить")
            }
            .padding(28)
            .padding(.top, topInset)
            .padding(.bottom, bottomInset)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea()
        } else {
            TabView(selection: selection) {
                EdgePage(message: "Раньше цитат нет", pageIndex: 0, topInset: topInset, bottomInset: bottomInset)
                    .tag(AppModel.beforeTag)
                ForEach(Array(model.days.enumerated()), id: \.element.id) { index, day in
                    QuotePage(
                        day: day,
                        index: index,
                        total: model.days.count,
                        topInset: topInset,
                        bottomInset: bottomInset
                    )
                    .tag(day.date)
                }
                EdgePage(
                    message: "Цитата на завтра появится завтра",
                    pageIndex: model.days.count + 1,
                    topInset: topInset,
                    bottomInset: bottomInset
                )
                    .tag(AppModel.afterTag)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .ignoresSafeArea()
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 0) {
            Button { showFavorites = true } label: {
                BarIcon(systemName: model.favorites.isEmpty ? "heart" : "heart.fill")
            }
            .buttonStyle(PressableControlStyle())
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityLabel("Избранное")

            Group {
                if let text = model.shareText {
                    ShareLink(item: text) {
                        BarIcon(systemName: "square.and.arrow.up")
                    }
                    .buttonStyle(PressableControlStyle())
                    .accessibilityLabel("Поделиться с другом")
                } else {
                    BarIcon(systemName: "square.and.arrow.up")
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Поделиться с другом")
                        .accessibilityHint("Сейчас нет цитаты, которой можно поделиться")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Button { showSettings = true } label: {
                BarIcon(systemName: "gearshape.fill")
            }
            .buttonStyle(PressableControlStyle())
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityLabel("Настройки")
        }
        .frame(height: bottomBarHeight)
        .foregroundStyle(.primary)
        .background {
            // Стекло/материал без собственной заливки: сквозь панель видна
            // подложка страницы, которая листается вместе с цитатой.
            if #available(iOS 26, *) {
                Rectangle()
                    .fill(.clear)
                    .glassEffect(.regular, in: Rectangle())
                    .ignoresSafeArea(edges: .bottom)
            } else {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .ignoresSafeArea(edges: .bottom)
            }
        }
        .overlay(alignment: .top) {
            Rectangle().fill(Color.primary.opacity(0.16)).frame(height: 0.5)
        }
    }
}

/// Страница за краем листалки («завтра» справа, «раньше» слева): та же подложка,
/// что и у цитат, и короткая подпись. Через секунду листалка сама возвращается.
struct EdgePage: View {
    var message: String
    /// Номер страницы в листалке (0 — «раньше»): от него зависит сдвиг узора.
    var pageIndex: Int
    var topInset: CGFloat
    var bottomInset: CGFloat

    var body: some View {
        Text(message)
            .font(.system(size: 15))
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 28)
            .padding(.top, topInset)
            .padding(.bottom, bottomInset)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea()
            .background { MosaicBackground(pageIndex: pageIndex) }
    }
}

private struct QuotePage: View {
    @Environment(AppModel.self) private var model
    var day: DayAssignment
    var index: Int
    var total: Int
    /// Сколько сверху и снизу занимают панели вместе с безопасными зонами.
    /// Страница сама растянута на весь экран, а текст центрируется между панелями.
    var topInset: CGFloat
    var bottomInset: CGFloat

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: 18) {
                    Text(caption)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                    Text(day.quote.text)
                        .font(.system(size: 26))
                        .multilineTextAlignment(.center)
                        .lineSpacing(6)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let author = day.quote.author?.trimmingCharacters(in: .whitespacesAndNewlines),
                       !author.isEmpty {
                        HStack {
                            Spacer(minLength: 0)
                            Text(author)
                                .font(.system(size: 18))
                                .foregroundStyle(Color.primary.opacity(0.38))
                                .multilineTextAlignment(.trailing)
                        }
                    }
                }
                .padding(.horizontal, 28)
                .padding(.top, 56)
                .padding(.bottom, 56)
                .frame(
                    maxWidth: .infinity,
                    minHeight: max(0, geo.size.height - topInset - bottomInset),
                    alignment: .center
                )
                .padding(.top, topInset)
                .padding(.bottom, bottomInset)
                .accessibilityElement(children: .combine)
            }
            .scrollIndicators(.hidden)
        }
        .ignoresSafeArea()
        // Страница цитаты стоит в листалке под номером index + 1 (0 — «раньше»).
        .background { MosaicBackground(pageIndex: index + 1) }
    }

    private var caption: String {
        let title = QuoteFormatting.dayTitle(for: day.date, today: model.today)
        guard total > 1 else { return title }
        if day.date == model.today {
            return "\(title)  ·  листайте влево"
        }
        return "\(title)  ·  \(index + 1) из \(total)"
    }
}

private struct ReportMenuOverlay: View {
    var onReason: (String) -> Void
    var onCancel: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture(perform: onCancel)

            VStack(spacing: 0) {
                Text("Пожаловаться на цитату")
                    .font(.system(size: 17, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20)
                    .padding(.top, 18)
                    .padding(.bottom, 14)

                menuSeparator
                menuButton("Оскорбительное содержание") { onReason("offensive") }
                menuSeparator
                menuButton("Спам") { onReason("spam") }
                menuSeparator
                menuButton("Другое") { onReason("other") }
                menuSeparator
                menuButton("Отмена", emphasized: true, action: onCancel)
            }
            .frame(width: 300)
            .modifier(ReportMenuChrome())
        }
        .transaction { $0.animation = nil }
    }

    private func menuButton(_ title: String, emphasized: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 17, weight: emphasized ? .semibold : .regular))
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, minHeight: 50)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var menuSeparator: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.12))
            .frame(height: 0.5)
    }
}

private struct ReportMenuChrome: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        } else {
            content
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(Color.primary.opacity(0.12), lineWidth: 1)
                }
        }
    }
}

private struct RoundControlChrome: ViewModifier {
    var legacyFill: Color
    var legacyStroke: Color

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content
                .frame(width: roundButtonSide, height: roundButtonSide)
                .contentShape(Circle())
                .glassEffect(.regular.interactive(), in: Circle())
        } else {
            content
                .frame(width: roundButtonSide, height: roundButtonSide)
                .background {
                    ZStack {
                        Circle().fill(legacyFill)
                        Circle().stroke(legacyStroke, lineWidth: 1)
                    }
                }
                .contentShape(Circle())
        }
    }
}

private struct ReportMark: View {
    var body: some View {
        Image(systemName: "flag")
            .font(.system(size: 18, weight: .medium))
            .foregroundStyle(Color.primary.opacity(0.62))
            .modifier(RoundControlChrome(
                legacyFill: Color(uiColor: .systemBackground).opacity(0.86),
                legacyStroke: Color.primary.opacity(0.22)
            ))
    }
}

private struct CircleGlyph: View {
    var systemName: String

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 20, weight: .medium))
            .foregroundStyle(.primary)
            .offset(opticalOffset)
            .modifier(RoundControlChrome(
                legacyFill: Color.primary.opacity(0.06),
                legacyStroke: Color.primary.opacity(0.16)
            ))
    }

    // Раньше сдвиг (1.5, −1.5) уводил значок square.and.pencil вправо и вверх
    // от центра круга. Без сдвига сам квадрат стоит по центру.
    private var opticalOffset: CGSize { .zero }
}

private struct BarIcon: View {
    var systemName: String

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 22, weight: .medium))
            .symbolRenderingMode(.monochrome)
            // У square.and.arrow.up стрелка выходит вверх, поэтому базовый глиф
            // сидит чуть ниже геометрического центра круга; сдвиг на −1 pt выравнивает его.
            .offset(y: systemName == "square.and.arrow.up" ? -1 : 0)
            .frame(width: roundButtonSide, height: roundButtonSide)
            .contentShape(Circle())
            .modifier(BarIconChrome())
    }
}

private struct BarIconChrome: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(.regular.interactive(), in: Circle())
        } else {
            content
        }
    }
}

private struct HeartMark: View {
    var filled: Bool

    var body: some View {
        Image(systemName: filled ? "heart.fill" : "heart")
            .font(.system(size: 18, weight: .medium))
            .foregroundStyle(filled ? Color.red : Color.primary.opacity(0.62))
            .symbolEffect(.bounce, value: filled)
            .scaleEffect(filled ? 1.06 : 1)
            .animation(.spring(response: 0.32, dampingFraction: 0.58), value: filled)
            .modifier(RoundControlChrome(
                legacyFill: Color(uiColor: .systemBackground).opacity(0.86),
                legacyStroke: Color.primary.opacity(filled ? 0.10 : 0.22)
            ))
    }
}

private struct PressableControlStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.92
    var pressedOpacity: CGFloat = 0.55

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? pressedScale : 1)
            .opacity(configuration.isPressed ? pressedOpacity : 1)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

private struct PrimaryActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(Color(uiColor: .systemBackground))
            .padding(.horizontal, 24)
            .frame(minWidth: 160, minHeight: 44)
            .background(
                Capsule()
                    .fill(Color.primary.opacity(backgroundOpacity(pressed: configuration.isPressed)))
            )
            .scaleEffect(configuration.isPressed && isEnabled ? 0.97 : 1)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }

    private func backgroundOpacity(pressed: Bool) -> CGFloat {
        if !isEnabled { return 0.28 }
        return pressed ? 0.78 : 1
    }
}

#Preview {
    PreviewHost()
}

private struct PreviewHost: View {
    @State private var model = AppModel()

    var body: some View {
        MainScreen()
            .environment(model)
    }
}
