import SwiftUI
import UIKit

/// Светлая «пиксельная» подложка со старых экранов: почти белый клетчатый шум.
///
/// Узор повторяется каждые 7 клеток по горизонтали и вертикали
/// (шум зависит от `(row * 17 + column * 13) % 7`), поэтому вся подложка —
/// это одна плитка 7×7 клеток, размноженная от верхнего левого угла экрана.
/// Размер плитки (56 pt) кратен физическому пикселю при любом масштабе
/// 1x/2x/3x, значит граница клетки всегда попадает ровно на пиксель, а ширина
/// экрана (402, 430, 440 pt и т. д.) на рисунок не влияет: никаких половинок,
/// зазоров и «шва» посередине.
enum MosaicPattern {
    static let cell: CGFloat = 8
    static let period = 7
    static var tileSide: CGFloat { cell * CGFloat(period) }

    /// Оттенок клетки (0...1). Зависит только от индексов строки и столбца
    /// по модулю периода, так что плитка и экран дают одинаковый результат.
    static func shade(row: Int, column: Int, dark: Bool) -> CGFloat {
        let noise = ((row * 17 + column * 13) % period + period) % period
        if dark {
            switch noise {
            case 0: return 0.09
            case 1: return 0.13
            case 2: return 0.11
            default: return 0.105
            }
        }
        switch noise {
        case 0: return 0.945
        case 1: return 0.975
        case 2: return 0.955
        default: return 0.968
        }
    }

    private static var cache: [String: UIImage] = [:]

    /// Плитка 56×56 pt с целым числом пикселей при масштабе `scale`.
    static func tile(scale: CGFloat, dark: Bool) -> UIImage {
        let scale = max(1, scale.rounded())
        let key = "\(Int(scale))-\(dark ? "d" : "l")"
        if let cached = cache[key] { return cached }

        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        format.preferredRange = .standard
        let side = tileSide
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format)
        let image = renderer.image { context in
            let cg = context.cgContext
            cg.setShouldAntialias(false)
            cg.interpolationQuality = .none
            for row in 0 ..< period {
                for column in 0 ..< period {
                    let white = shade(row: row, column: column, dark: dark)
                    cg.setFillColor(UIColor(white: white, alpha: 1).cgColor)
                    cg.fill(CGRect(
                        x: CGFloat(column) * cell,
                        y: CGFloat(row) * cell,
                        width: cell,
                        height: cell
                    ))
                }
            }
        }
        cache[key] = image
        return image
    }
}

struct MosaicBackground: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale

    /// Номер страницы в листалке. nil — подложка не в листалке (рисуется от
    /// своего левого края). Для страницы узор сдвигается так, будто все страницы
    /// листалки — одна длинная лента: страница i начинается с x = i × ширина.
    var pageIndex: Int? = nil

    var body: some View {
        GeometryReader { proxy in
            let side = MosaicPattern.tileSide
            let phase = MosaicPattern.phase(
                pageIndex: pageIndex ?? 0,
                pageWidth: proxy.size.width,
                scale: displayScale
            )
            Image(uiImage: MosaicPattern.tile(scale: displayScale, dark: colorScheme == .dark))
                .resizable(resizingMode: .tile)
                .interpolation(.none)
                .frame(width: proxy.size.width + side, height: proxy.size.height)
                .offset(x: -phase)
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .leading)
                .clipped()
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

extension MosaicPattern {
    /// Сдвиг узора (в pt, 0 ..< tileSide) для страницы с номером `pageIndex`
    /// шириной `pageWidth`: (pageIndex × pageWidth) по модулю плитки.
    /// Ширина экрана (375, 393, 402, 430, 440 pt…) не кратна плитке 56 pt,
    /// без сдвига на стыке страниц был бы шов. Сдвиг округлён до целого
    /// физического пикселя при масштабе `scale`, чтобы не было волосяной линии.
    static func phase(pageIndex: Int, pageWidth: CGFloat, scale: CGFloat) -> CGFloat {
        let scale = max(1, scale.rounded())
        let pixelWidth = (pageWidth * scale).rounded()
        let tilePixels = tileSide * scale
        let raw = (CGFloat(pageIndex) * pixelWidth).truncatingRemainder(dividingBy: tilePixels)
        let pixels = raw < 0 ? raw + tilePixels : raw
        return pixels / scale
    }
}
