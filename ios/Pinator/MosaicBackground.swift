import SwiftUI

/// Светлая «пиксельная» подложка со старых экранов: почти белый клетчатый шум.
struct MosaicBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Canvas { context, size in
            let cell: CGFloat = 8
            let columns = Int(size.width / cell) + 1
            let rows = Int(size.height / cell) + 1
            let dark = colorScheme == .dark
            for row in 0 ..< rows {
                for column in 0 ..< columns {
                    let noise = (row * 17 &+ column * 13) % 7
                    let shade: CGFloat
                    if dark {
                        switch noise {
                        case 0: shade = 0.09
                        case 1: shade = 0.13
                        case 2: shade = 0.11
                        default: shade = 0.105
                        }
                    } else {
                        switch noise {
                        case 0: shade = 0.945
                        case 1: shade = 0.975
                        case 2: shade = 0.955
                        default: shade = 0.968
                        }
                    }
                    let rect = CGRect(
                        x: CGFloat(column) * cell,
                        y: CGFloat(row) * cell,
                        width: cell + 0.6,
                        height: cell + 0.6
                    )
                    context.fill(Path(rect), with: .color(Color(white: shade)))
                }
            }
        }
        .ignoresSafeArea()
    }
}
