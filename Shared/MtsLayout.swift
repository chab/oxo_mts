import SwiftUI

struct MtsRect: Equatable {
    let x: CGFloat
    let y: CGFloat
    let w: CGFloat
    let h: CGFloat

    var midX: CGFloat { x + w * 0.5 }
    var midY: CGFloat { y + h * 0.5 }
    var maxX: CGFloat { x + w }
    var maxY: CGFloat { y + h }
    var cgRect: CGRect { CGRect(x: x, y: y, width: w, height: h) }
}

extension View {
    func mtsPlace(_ rect: MtsRect, _ alignment: Alignment = .center) -> some View {
        self
            .frame(width: rect.w, height: rect.h, alignment: alignment)
            .offset(x: rect.x, y: rect.y)
    }
}

enum MtsL {
    static let canvas = CGSize(width: 780, height: 310)
    static let aspect = canvas.width / canvas.height

    static func contentHeight(forWidth width: CGFloat) -> CGFloat {
        (width / aspect).rounded()
    }

    enum TopBar {
        static let height: CGFloat = 44
        static let logoHit = MtsRect(x: 8, y: 6, w: 104, h: 32)
        static let logoMark = MtsRect(x: 10, y: 14, w: 54, h: 15)
        static let modelBadge = MtsRect(x: 68, y: 13, w: 42, h: 18)

        static let lastChanged = MtsRect(x: 118, y: 7, w: 124, h: 30)

        static let presetPrev = MtsRect(x: 246, y: 10, w: 22, h: 24)
        static let presetName = MtsRect(x: 270, y: 10, w: 148, h: 24)
        static let presetNext = MtsRect(x: 420, y: 10, w: 22, h: 24)
        static let save = MtsRect(x: 447, y: 10, w: 54, h: 24)

        static let masterTune = MtsRect(x: 506, y: 4, w: 52, h: 36)
        static let bypass = MtsRect(x: 562, y: 10, w: 54, h: 24)
        static let mtsStatus = MtsRect(x: 621, y: 10, w: 70, h: 24)

        static let undo = MtsRect(x: 696, y: 10, w: 22, h: 24)
        static let redo = MtsRect(x: 720, y: 10, w: 22, h: 24)
        static let menu = MtsRect(x: 746, y: 10, w: 24, h: 24)
    }

    enum Table {
        static let panel = MtsRect(x: 10, y: 48, w: 760, h: 210)
        static let labelWidth: CGFloat = 88
        static let colWidth: CGFloat = 56 // 12 * 56 = 672, 88 + 672 = 760
        static let headerHeight: CGFloat = 46
        static let knobRowHeight: CGFloat = 40
        static let playRowHeight: CGFloat = 44
        static let miniKnobSize: CGFloat = 16

        static func colX(_ note: Int) -> CGFloat {
            panel.x + labelWidth + CGFloat(note) * colWidth
        }

        static func playCellRect(_ note: Int) -> MtsRect {
            MtsRect(
                x: colX(note),
                y: panel.y + headerHeight + knobRowHeight * 3,
                w: colWidth,
                h: playRowHeight
            )
        }
    }

    enum Scenes {
        static let y: CGFloat = 266
        static let h: CGFloat = 34
        static let chipW: CGFloat = 80
        static let gap: CGFloat = 5
        static let startX: CGFloat = 10

        static func button(_ index: Int) -> MtsRect {
            MtsRect(x: startX + CGFloat(index) * (chipW + gap), y: y, w: chipW, h: h)
        }

        static let launchGrid = MtsRect(x: 693, y: y, w: 77, h: h)
    }
}
