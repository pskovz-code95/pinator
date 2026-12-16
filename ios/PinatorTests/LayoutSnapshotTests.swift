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
        dark: Bool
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
}
