import SwiftUI
import UIKit
import XCTest
@testable import Pinator

/// Экраны, под которые проверяется подложка (размер в pt, масштаб).
/// Ширина 402 pt (iPhone 17 / 16 Pro / 17 Pro) не делится на 8 и на 56:
/// именно на таких экранах узор раньше мог «разойтись» посередине.
let pinatorScreens: [(name: String, width: CGFloat, height: CGFloat, scale: CGFloat)] = [
    ("iPhone-SE-3", 375, 667, 2),
    ("iPhone-16e", 390, 844, 3),
    ("iPhone-16", 393, 852, 3),
    ("iPhone-17", 402, 874, 3),
    ("iPhone-17-Pro", 402, 874, 3),
    ("iPhone-Air", 420, 912, 3),
    ("iPhone-16-Plus", 430, 932, 3),
    ("iPhone-16-Pro-Max", 440, 956, 3),
    ("iPhone-17-Pro-Max", 440, 956, 3),
]

final class MosaicBackgroundTests: XCTestCase {
    func testPatternRepeatsEverySevenCells() {
        for dark in [false, true] {
            for row in 0 ..< 30 {
                for column in 0 ..< 60 {
                    XCTAssertEqual(
                        MosaicPattern.shade(row: row, column: column, dark: dark),
                        MosaicPattern.shade(row: row + MosaicPattern.period, column: column, dark: dark)
                    )
                    XCTAssertEqual(
                        MosaicPattern.shade(row: row, column: column, dark: dark),
                        MosaicPattern.shade(row: row, column: column + MosaicPattern.period, dark: dark)
                    )
                }
            }
        }
    }

    func testTileHasWholePixels() {
        for scale: CGFloat in [1, 2, 3] {
            let image = MosaicPattern.tile(scale: scale, dark: false)
            XCTAssertEqual(image.scale, scale)
            XCTAssertEqual(image.size, CGSize(width: 56, height: 56))
            XCTAssertEqual(CGFloat(image.cgImage?.width ?? 0), 56 * scale)
            XCTAssertEqual(CGFloat(image.cgImage?.height ?? 0), 56 * scale)
        }
    }

    /// Рисует подложку настоящим SwiftUI на каждый размер экрана и сверяет КАЖДЫЙ пиксель
    /// с ожидаемым узором. Шов посередине (смещение рисунка, зазор в 1 пиксель, другая
    /// клетка) дал бы расхождение хотя бы в одном пикселе.
    @MainActor
    func testEveryPixelMatchesThePatternOnAllScreens() throws {
        for screen in pinatorScreens {
            for dark in [false, true] {
                let size = CGSize(width: screen.width, height: screen.height)
                let view = MosaicBackground()
                    .frame(width: size.width, height: size.height)
                    .environment(\.colorScheme, dark ? .dark : .light)
                    .environment(\.displayScale, screen.scale)
                let renderer = ImageRenderer(content: view)
                renderer.scale = screen.scale
                let image = try XCTUnwrap(renderer.uiImage, "\(screen.name): no image")
                let pixels = try Self.rgbaPixels(of: image)
                let cell = Int(MosaicPattern.cell * screen.scale)
                XCTAssertEqual(pixels.width, Int(size.width * screen.scale), screen.name)
                XCTAssertEqual(pixels.height, Int(size.height * screen.scale), screen.name)

                var mismatches = 0
                var firstBad = ""
                for y in 0 ..< pixels.height {
                    let row = y / cell
                    for x in 0 ..< pixels.width {
                        let column = x / cell
                        let expected = MosaicPattern.shade(row: row, column: column, dark: dark)
                        let got = CGFloat(pixels.data[(y * pixels.width + x) * 4]) / 255
                        if abs(got - expected) > 2.5 / 255 {
                            mismatches += 1
                            if firstBad.isEmpty { firstBad = "x=\(x) y=\(y) got=\(got) expected=\(expected)" }
                        }
                    }
                }
                XCTAssertEqual(
                    mismatches, 0,
                    "\(screen.name) \(dark ? "dark" : "light"): \(mismatches) px differ, first \(firstBad)"
                )
            }
        }
    }

    /// v0.1.11: страницы листалки вместе — одна непрерывная лента узора.
    /// Страница i рисует узор так, как он выглядел бы на x = i × ширина
    /// общей ленты, при любой ширине экрана (375, 393, 402, 430, 440 pt).
    /// Сверяем КАЖДЫЙ пиксель страниц 1–3 с узором в координатах ленты.
    @MainActor
    func testPagesFormOneContinuousPatternOnAllWidths() throws {
        for screen in pinatorScreens {
            for dark in [false, true] {
                let size = CGSize(width: screen.width, height: 120)
                let cell = Int(MosaicPattern.cell * screen.scale)
                let pagePixels = Int((screen.width * screen.scale).rounded())
                for page in 1 ... 3 {
                    let view = MosaicBackground(pageIndex: page)
                        .frame(width: size.width, height: size.height)
                        .environment(\.colorScheme, dark ? .dark : .light)
                        .environment(\.displayScale, screen.scale)
                    let renderer = ImageRenderer(content: view)
                    renderer.scale = screen.scale
                    let image = try XCTUnwrap(renderer.uiImage, "\(screen.name): no image")
                    let pixels = try Self.rgbaPixels(of: image)
                    var mismatches = 0
                    var firstBad = ""
                    for y in 0 ..< pixels.height {
                        let row = y / cell
                        for x in 0 ..< pixels.width {
                            let column = (page * pagePixels + x) / cell
                            let expected = MosaicPattern.shade(row: row, column: column, dark: dark)
                            let got = CGFloat(pixels.data[(y * pixels.width + x) * 4]) / 255
                            if abs(got - expected) > 2.5 / 255 {
                                mismatches += 1
                                if firstBad.isEmpty { firstBad = "x=\(x) y=\(y) got=\(got) expected=\(expected)" }
                            }
                        }
                    }
                    XCTAssertEqual(
                        mismatches, 0,
                        "\(screen.name) \(dark ? "dark" : "light") page \(page): \(mismatches) px differ, first \(firstBad)"
                    )
                }
            }
        }
    }

    func testPhaseIsWholePixels() {
        for scale: CGFloat in [2, 3] {
            for width: CGFloat in [375, 390, 393, 402, 420, 430, 440] {
                for page in 0 ..< 20 {
                    let phase = MosaicPattern.phase(pageIndex: page, pageWidth: width, scale: scale)
                    XCTAssertGreaterThanOrEqual(phase, 0)
                    XCTAssertLessThan(phase, MosaicPattern.tileSide)
                    XCTAssertEqual((phase * scale).rounded(), phase * scale)
                }
            }
        }
    }

    private static func rgbaPixels(of image: UIImage) throws -> (data: [UInt8], width: Int, height: Int) {
        let cg = try XCTUnwrap(image.cgImage)
        let width = cg.width
        let height = cg.height
        var data = [UInt8](repeating: 0, count: width * height * 4)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let ok = data.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .none
            context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        XCTAssertTrue(ok)
        return (data, width, height)
    }
}
