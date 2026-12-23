import SwiftUI
import UIKit
import XCTest
@testable import Pinator

/// Снимки главного экрана на разных размерах. В CI папка задаётся через
/// TEST_RUNNER_PINATOR_SNAPSHOT_DIR и выгружается как артефакт. Без неё тест
/// всё равно проверяет раскладку, но ничего не пишет на диск.
final class LayoutSnapshotTests: XCTestCase {
    @MainActor
    private func makeModel(offline: Bool) -> AppModel {
        let suite = "pinator.snapshot.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let model = AppModel(defaults: defaults)
        let quotes = [
            Quote(id: 1, text: "Поспешишь — людей насмешишь.", author: "Русская пословица"),
            Quote(id: 2, text: "Утро вечера мудренее.", author: nil),
            Quote(id: 3, text: "Лучше поздно, чем никогда.", author: nil),
        ]
        model.quotes = quotes
        model.days = [
            DayAssignment(date: "2026-12-08", quote: quotes[1]),
            DayAssignment(date: "2026-12-09", quote: quotes[2]),
            DayAssignment(date: "2026-12-10", quote: quotes[0]),
        ]
        model.today = "2026-12-10"
        model.selectedDate = "2026-12-10"
        model.serverURL = "https://offline.invalid" // refresh() не достучится и оставит данные как есть
        model.isOffline = offline
        model.favorites = []
        return model
    }

    @MainActor
    private func snapshot(
        _ screen: (name: String, width: CGFloat, height: CGFloat, scale: CGFloat),
        dark: Bool,
        offline: Bool,
        selectedDate: String? = nil
    ) throws -> UIImage {
        let model = makeModel(offline: offline)
        if let selectedDate { model.selectedDate = selectedDate }
        return render(
            MainScreen().environment(model),
            screen: (screen.name, screen.width, screen.height, screen.scale),
            dark: dark
        )
    }

    @MainActor
    private func render<Content: View>(
        _ content: Content,
        screen: (name: String, width: CGFloat, height: CGFloat, scale: CGFloat),
        dark: Bool,
        prepare: ((UIView) -> Void)? = nil
    ) -> UIImage {
        let hosting = UIHostingController(
            rootView: content.environment(\.displayScale, screen.scale)
        )
        hosting.overrideUserInterfaceStyle = dark ? .dark : .light
        let hasIsland = screen.height > 800
        hosting.additionalSafeAreaInsets = UIEdgeInsets(
            top: hasIsland ? 62 : 20, left: 0, bottom: hasIsland ? 34 : 0, right: 0
        )
        let frame = CGRect(x: 0, y: 0, width: screen.width, height: screen.height)
        let window = UIWindow(frame: frame)
        window.rootViewController = hosting
        window.makeKeyAndVisible()
        hosting.view.frame = frame
        hosting.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        hosting.view.layoutIfNeeded()
        if let prepare {
            prepare(hosting.view)
            hosting.view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
            hosting.view.layoutIfNeeded()
        }

        let format = UIGraphicsImageRendererFormat()
        format.scale = screen.scale
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: frame.size, format: format).image { _ in
            hosting.view.drawHierarchy(in: frame, afterScreenUpdates: true)
        }
        window.isHidden = true
        return image
    }

    @MainActor
    func testMainScreenRendersOnAllScreens() throws {
        let directory = ProcessInfo.processInfo.environment["PINATOR_SNAPSHOT_DIR"]
        if let directory {
            try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        }
        for screen in pinatorScreens {
            for dark in [false, true] {
                let image = try snapshot(screen, dark: dark, offline: true)
                XCTAssertEqual(image.size, CGSize(width: screen.width, height: screen.height))
                let name = "\(screen.name)-\(dark ? "dark" : "light").png"
                if let directory, let data = image.pngData() {
                    try data.write(to: URL(fileURLWithPath: directory).appendingPathComponent(name))
                }
                let attachment = XCTAttachment(image: image)
                attachment.name = name
                attachment.lifetime = .keepAlways
                add(attachment)
            }
        }
    }

    @MainActor
    private func save(_ image: UIImage, name: String) throws {
        if let directory = ProcessInfo.processInfo.environment["PINATOR_SNAPSHOT_DIR"] {
            try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
            if let data = image.pngData() {
                try data.write(to: URL(fileURLWithPath: directory).appendingPathComponent(name))
            }
        }
        let attachment = XCTAttachment(image: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Страница «завтра» (за последней цитатой), страница «раньше» и настройки
    /// с блоком «О приложении» на iPhone 17 и 16 Pro Max.
    @MainActor
    func testTomorrowPageAndSettings() throws {
        let wanted = ["iPhone-17", "iPhone-16-Pro-Max"]
        for screen in pinatorScreens where wanted.contains(screen.name) {
            for dark in [false, true] {
                let theme = dark ? "dark" : "light"
                let tomorrow = try snapshot(screen, dark: dark, offline: true, selectedDate: AppModel.afterTag)
                XCTAssertEqual(tomorrow.size, CGSize(width: screen.width, height: screen.height))
                try save(tomorrow, name: "\(screen.name)-\(theme)-tomorrow.png")

                let before = try snapshot(screen, dark: dark, offline: false, selectedDate: AppModel.beforeTag)
                try save(before, name: "\(screen.name)-\(theme)-before.png")

                // Настройки: окно высотой в три экрана, чтобы «О приложении» поместилось целиком.
                let model = makeModel(offline: false)
                let tall = (name: screen.name, width: screen.width, height: screen.height * 2.2, scale: CGFloat(2))
                let settings = render(SettingsSheet().environment(model), screen: tall, dark: dark)
                try save(settings, name: "\(screen.name)-\(theme)-settings.png")
            }
        }
    }

    /// v0.1.9: главный экран без строки «Нет сети» (чтобы сравнить положение
    /// кнопки «в избранное») и скрытое меню сервера с пунктом «По умолчанию».
    @MainActor
    func testOnlineScreenAndServerMenu() throws {
        let wanted = ["iPhone-17", "iPhone-16-Pro-Max"]
        for screen in pinatorScreens where wanted.contains(screen.name) {
            for dark in [false, true] {
                let theme = dark ? "dark" : "light"
                setenv("PINATOR_SNAPSHOT_ONLINE", "1", 1)
                let online = try snapshot(screen, dark: dark, offline: false)
                unsetenv("PINATOR_SNAPSHOT_ONLINE")
                XCTAssertEqual(online.size, CGSize(width: screen.width, height: screen.height))
                try save(online, name: "\(screen.name)-\(theme)-online.png")

                let model = makeModel(offline: false)
                let server = render(ServerSettingsSheet().environment(model), screen: screen, dark: dark)
                try save(server, name: "\(screen.name)-\(theme)-server.png")
            }
        }
    }

    /// RGBA-пиксели прямоугольника `rect` (в точках) снимка.
    private func pixels(of image: UIImage, in rect: CGRect) -> [UInt8] {
        let scale = image.scale
        let px = CGRect(x: rect.minX * scale, y: rect.minY * scale,
                        width: rect.width * scale, height: rect.height * scale).integral
        guard let cg = image.cgImage?.cropping(to: px) else { return [] }
        let width = cg.width, height = cg.height
        var data = [UInt8](repeating: 0, count: width * height * 4)
        let space = CGColorSpaceCreateDeviceRGB()
        data.withUnsafeMutableBytes { buffer in
            if let ctx = CGContext(data: buffer.baseAddress, width: width, height: height,
                                   bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
            }
        }
        return data
    }

    /// v0.1.10: кнопка «в избранное» стоит на том же месте со строкой
    /// «Нет сети» и без неё. Сравниваем правую колонку экрана, где лежат
    /// кнопки «написать» и «в избранное»: она должна совпасть попиксельно.
    @MainActor
    func testFavoriteButtonDoesNotMoveWithOfflineBanner() throws {
        let wanted = ["iPhone-SE-3", "iPhone-17", "iPhone-16-Pro-Max"]
        for screen in pinatorScreens where wanted.contains(screen.name) {
            for dark in [false, true] {
                let offline = try snapshot(screen, dark: dark, offline: true)
                setenv("PINATOR_SNAPSHOT_ONLINE", "1", 1)
                let online = try snapshot(screen, dark: dark, offline: false)
                unsetenv("PINATOR_SNAPSHOT_ONLINE")

                let column = CGRect(x: screen.width - 64, y: 0, width: 52, height: (screen.height * 0.40).rounded(.down))
                let a = pixels(of: offline, in: column)
                let b = pixels(of: online, in: column)
                XCTAssertEqual(a.count, b.count)
                XCTAssertFalse(a.isEmpty)
                var differing = 0
                var i = 0
                while i + 3 < min(a.count, b.count) {
                    let d = max(abs(Int(a[i]) - Int(b[i])), abs(Int(a[i + 1]) - Int(b[i + 1])), abs(Int(a[i + 2]) - Int(b[i + 2])))
                    if d > 24 { differing += 1 }
                    i += 4
                }
                let total = max(1, a.count / 4)
                XCTAssertLessThan(
                    Double(differing) / Double(total), 0.002,
                    "\(screen.name) \(dark ? "dark" : "light"): кнопка «в избранное» сдвигается со строкой «Нет сети» (\(differing) из \(total) пикселей)"
                )
                let theme = dark ? "dark" : "light"
                try save(offline, name: "\(screen.name)-\(theme)-heartcheck-offline.png")
                try save(online, name: "\(screen.name)-\(theme)-heartcheck-online.png")
            }
        }
    }

    /// Горизонтальная листалка страниц (UIScrollView с постраничной прокруткой).
    @MainActor
    private func pagingScrollView(in view: UIView) -> UIScrollView? {
        if let scroll = view as? UIScrollView, scroll.isPagingEnabled,
           scroll.contentSize.width > scroll.bounds.width + 1 {
            return scroll
        }
        for sub in view.subviews {
            if let found = pagingScrollView(in: sub) { return found }
        }
        return nil
    }

    /// v0.1.11: узор листается вместе со страницами, но не «рвётся» на их стыке.
    /// Снимаем кадр посреди листания (листалка сдвинута примерно на 45 % ширины
    /// к предыдущей цитате, на целое число pt) и сверяем центры клеток в полосе
    /// между панелями с узором в координатах всей ленты страниц
    /// (x ленты = сдвиг листалки + x на экране). На стыке страниц шов дал бы
    /// расхождение клеток на одной из двух страниц.
    @MainActor
    func testPatternHasNoSeamMidSwipe() throws {
        let wanted = ["iPhone-SE-3", "iPhone-16", "iPhone-17", "iPhone-16-Plus", "iPhone-16-Pro-Max"]
        setenv("PINATOR_SNAPSHOT_ONLINE", "1", 1)
        defer { unsetenv("PINATOR_SNAPSHOT_ONLINE") }
        for screen in pinatorScreens where wanted.contains(screen.name) {
            for dark in [false, true] {
                let theme = dark ? "dark" : "light"
                let model = makeModel(offline: false)
                var moved = false
                var contentX: CGFloat = 0
                let image = render(
                    MainScreen().environment(model),
                    screen: (screen.name, screen.width, screen.height, screen.scale),
                    dark: dark,
                    prepare: { root in
                        guard let scroll = self.pagingScrollView(in: root) else { return }
                        let start = scroll.contentOffset
                        let target = CGPoint(x: max(0, start.x - (scroll.bounds.width * 0.45).rounded()), y: start.y)
                        scroll.setContentOffset(target, animated: false)
                        moved = abs(scroll.contentOffset.x - start.x) > 10
                        contentX = scroll.contentOffset.x + scroll.adjustedContentInset.left
                    }
                )
                XCTAssertTrue(moved, "\(screen.name) \(theme): листалку не удалось сдвинуть")
                try save(image, name: "\(screen.name)-\(theme)-midswipe.png")

                guard let cg = image.cgImage else { XCTFail("no cgImage"); continue }
                let width = cg.width, height = cg.height
                var data = [UInt8](repeating: 0, count: width * height * 4)
                let space = CGColorSpace(name: CGColorSpace.sRGB)!
                data.withUnsafeMutableBytes { buffer in
                    if let ctx = CGContext(data: buffer.baseAddress, width: width, height: height,
                                           bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                                           bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                        ctx.interpolationQuality = .none
                        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
                    }
                }
                let scale = screen.scale
                let cell = MosaicPattern.cell
                // Полоса между верхней панелью с кнопкой «избранное» и подписью цитаты;
                // справа не заходим в колонку кнопок.
                let firstRow = Int((screen.height * 0.27 / cell).rounded(.up))
                let lastRow = Int((screen.height * 0.36 / cell).rounded(.down))
                var checked = 0, bad = 0
                var firstBad = ""
                // Клетки ленты, центры которых видны на экране левее колонки кнопок.
                let firstBand = Int((contentX / cell).rounded(.down))
                let lastBand = Int(((contentX + screen.width - 72) / cell).rounded(.down))
                for row in firstRow ... lastRow {
                    for band in firstBand ... lastBand {
                        let screenX = CGFloat(band) * cell + cell / 2 - contentX
                        guard screenX >= 1, screenX <= screen.width - 72 else { continue }
                        let x = Int(screenX * scale)
                        let y = Int((CGFloat(row) * cell + cell / 2) * scale)
                        let i = (y * width + x) * 4
                        let got = CGFloat(data[i]) / 255
                        let expected = MosaicPattern.shade(row: row, column: band, dark: dark)
                        checked += 1
                        if abs(got - expected) > 3.0 / 255 {
                            bad += 1
                            if firstBad.isEmpty { firstBad = "row=\(row) band=\(band) x=\(screenX) got=\(got) expected=\(expected)" }
                        }
                    }
                }
                XCTAssertGreaterThan(checked, 100)
                XCTAssertLessThanOrEqual(
                    Double(bad) / Double(max(1, checked)), 0.01,
                    "\(screen.name) \(theme): шов узора посреди листания, \(bad) из \(checked) клеток не совпали, первая \(firstBad)"
                )
            }
        }
    }

    /// v0.1.12: снимки экрана «Отправить пинатор» (серые кнопки с видимым текстом,
    /// переключатель Публично/Локально) и верхней панели с жидким стеклом.
    @MainActor
    func testSubmitSheetAndLiquidGlassTopBar() throws {
        let wanted = ["iPhone-17"]
        setenv("PINATOR_SNAPSHOT_ONLINE", "1", 1)
        defer {
            unsetenv("PINATOR_SNAPSHOT_ONLINE")
            UserDefaults.standard.removeObject(forKey: "topBarLiquidGlass")
        }
        for screen in pinatorScreens where wanted.contains(screen.name) {
            for dark in [false, true] {
                let theme = dark ? "dark" : "light"
                let model = makeModel(offline: false)

                let submit = render(
                    SubmitSheet().environment(model),
                    screen: (screen.name, screen.width, screen.height, screen.scale),
                    dark: dark
                )
                try save(submit, name: "\(screen.name)-\(theme)-submit.png")

                UserDefaults.standard.set(true, forKey: "topBarLiquidGlass")
                let glass = try snapshot(screen, dark: dark, offline: false)
                UserDefaults.standard.set(false, forKey: "topBarLiquidGlass")
                try save(glass, name: "\(screen.name)-\(theme)-topglass.png")
            }
        }
    }

    /// v0.1.13: снимки экрана «Избранное» с открытым поиском в светлой и тёмной темах.
    @MainActor
    func testFavoritesSearchSnapshots() throws {
        let wanted = ["iPhone-17"]
        for screen in pinatorScreens where wanted.contains(screen.name) {
            for dark in [false, true] {
                let theme = dark ? "dark" : "light"
                let model = makeModel(offline: false)
                model.favorites = [
                    Quote(id: 1, text: "Поспешишь — людей насмешишь.", author: "Русская пословица"),
                    Quote(id: 2, text: "Краткость — сестра таланта.", author: "Антон Чехов"),
                    Quote(id: 3, text: "Всё проходит, пройдёт и это.", author: "Соломон"),
                ]
                let view = FavoritesSheet(initialSearching: true, initialQuery: "чехов")
                    .environment(model)
                let image = render(
                    view,
                    screen: (screen.name, screen.width, screen.height, screen.scale),
                    dark: dark
                )
                try save(image, name: "\(screen.name)-\(theme)-favorites-search.png")
            }
        }
    }
}
