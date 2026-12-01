import SwiftUI
import UIKit

struct MainScreen: View {
    @Environment(AppModel.self) private var model
    @State private var showSubmit = false
    @State private var showFavorites = false
    @State private var showSettings = false
    @State private var heartTick = 0

    var body: some View {
        @Bindable var model = model
        ZStack {
            MosaicBackground()
            VStack(spacing: 0) {
                topBar
                if let banner = model.banner {
                    Text(banner)
                        .font(.footnote)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(Color.primary.opacity(0.06))
                } else if model.showsPlaceholderWarning {
                    Button {
                        showSettings = true
                    } label: {
                        Text("Укажите адрес своего сервера в настройках")
                            .font(.footnote)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.plain)
                    .background(Color.primary.opacity(0.06))
                } else if model.isOffline {
                    Text("Нет сети — показаны сохранённые цитаты")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                }

                ZStack(alignment: .topTrailing) {
                    quotePager(selection: $model.selectedDate)
                    if let quote = model.selectedQuote {
                        Button {
                            model.toggleFavorite(quote)
                            heartTick += 1
                        } label: {
                            HeartMark(filled: model.isFavorite(quote))
                        }
                        .buttonStyle(PressableControlStyle())
                        .padding(.top, 10)
                        .padding(.trailing, 14)
                        .accessibilityLabel(model.isFavorite(quote) ? "Убрать из избранного" : "В избранное")
                        .sensoryFeedback(.impact(weight: .light), trigger: heartTick)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                bottomBar
            }
        }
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
    }

    private var topBar: some View {
        HStack(alignment: .center, spacing: 12) {
            Text("Пинатор")
                .font(.system(size: 20, weight: .bold))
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
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color(uiColor: .systemBackground).ignoresSafeArea(edges: .top))
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.primary.opacity(0.12)).frame(height: 0.5)
        }
    }

    @ViewBuilder
    private func quotePager(selection: Binding<String>) -> some View {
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
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            TabView(selection: selection) {
                ForEach(Array(model.days.enumerated()), id: \.element.id) { index, day in
                    QuotePage(day: day, index: index, total: model.days.count)
                        .tag(day.date)
                        .background(MosaicBackground())
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 0) {
            Button { showFavorites = true } label: {
                BarIcon(systemName: model.favorites.isEmpty ? "heart" : "heart.fill")
            }
            .buttonStyle(PressableControlStyle())
            .frame(width: 64)
            .frame(maxHeight: .infinity)
            .accessibilityLabel("Избранное")

            barDivider

            Group {
                if let text = model.shareText {
                    ShareLink(item: text) {
                        shareLabel
                    }
                    .buttonStyle(PressableControlStyle(pressedScale: 0.97, pressedOpacity: 0.55))
                    .accessibilityLabel("Поделиться с другом")
                } else {
                    shareLabel
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Поделиться с другом")
                        .accessibilityHint("Сейчас нет цитаты, которой можно поделиться")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            barDivider

            Button { showSettings = true } label: {
                BarIcon(systemName: "gearshape.fill")
            }
            .buttonStyle(PressableControlStyle())
            .frame(width: 64)
            .frame(maxHeight: .infinity)
            .accessibilityLabel("Настройки")
        }
        .frame(height: 56)
        .foregroundStyle(.primary)
        .background(BottomChrome().ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) {
            Rectangle().fill(Color.primary.opacity(0.16)).frame(height: 0.5)
        }
    }

    private var shareLabel: some View {
        Text("Поделиться с другом")
            .font(.system(size: 17, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
    }

    private var barDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.15))
            .frame(width: 0.5, height: 28)
    }
}

private struct QuotePage: View {
    @Environment(AppModel.self) private var model
    var day: DayAssignment
    var index: Int
    var total: Int
    @State private var showReport = false

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottomLeading) {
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
                    .frame(maxWidth: .infinity, minHeight: geo.size.height, alignment: .center)
                    .accessibilityElement(children: .combine)
                }
                .scrollIndicators(.hidden)

                Button {
                    showReport = true
                } label: {
                    ReportMark()
                }
                .buttonStyle(PressableControlStyle())
                .padding(.leading, 14)
                .padding(.bottom, 10)
                .accessibilityLabel("Пожаловаться")
            }
        }
        .confirmationDialog("Пожаловаться на цитату", isPresented: $showReport, titleVisibility: .visible) {
            Button("Оскорбительное содержание") { Task { await model.report(quote: day.quote, reason: "offensive") } }
            Button("Спам") { Task { await model.report(quote: day.quote, reason: "spam") } }
            Button("Другое") { Task { await model.report(quote: day.quote, reason: "other") } }
            Button("Отмена", role: .cancel) {}
        }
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

private struct ReportMark: View {
    var body: some View {
        ZStack {
            Circle()
                .fill(Color(uiColor: .systemBackground).opacity(0.72))
            Circle()
                .stroke(Color.primary.opacity(0.12), lineWidth: 1)
            Image(systemName: "flag")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.primary.opacity(0.32))
        }
        .frame(width: 36, height: 36)
        .frame(width: 44, height: 44)
        .contentShape(Circle())
    }
}

private struct CircleGlyph: View {
    var systemName: String

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.primary.opacity(0.06))
            Circle()
                .stroke(Color.primary.opacity(0.16), lineWidth: 1)
            Image(systemName: systemName)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(.primary)
        }
        .frame(width: 44, height: 44)
        .contentShape(Circle())
    }
}

private struct BarIcon: View {
    var systemName: String

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 20, weight: .medium))
            .symbolRenderingMode(.monochrome)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }
}

private struct HeartMark: View {
    var filled: Bool

    var body: some View {
        ZStack {
            Circle()
                .fill(Color(uiColor: .systemBackground).opacity(0.86))
            Circle()
                .stroke(Color.primary.opacity(filled ? 0.10 : 0.22), lineWidth: 1)
            Image(systemName: filled ? "heart.fill" : "heart")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(filled ? Color.red : Color.primary.opacity(0.62))
                .symbolEffect(.bounce, value: filled)
                .scaleEffect(filled ? 1.06 : 1)
                .animation(.spring(response: 0.32, dampingFraction: 0.58), value: filled)
        }
        .frame(width: 44, height: 44)
        .contentShape(Circle())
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

private struct BottomChrome: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        LinearGradient(
            colors: colorScheme == .dark
                ? [Color(white: 0.18), Color(white: 0.11)]
                : [Color(white: 0.94), Color(white: 0.78)],
            startPoint: .top,
            endPoint: .bottom
        )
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
