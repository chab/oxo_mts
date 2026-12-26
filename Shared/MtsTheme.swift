import CoreText
import SwiftUI

enum MtsTheme {
    // Palette matching Oxo Simple / Oxo Drums default dark theme.
    static let bg = Color(hex: 0x101113)
    static let panelBg = Color(hex: 0x141518)
    static let panelBorder = Color(red: 138 / 255, green: 143 / 255, blue: 152 / 255).opacity(0.14)
    static let gridLine = Color(red: 138 / 255, green: 143 / 255, blue: 152 / 255).opacity(0.10)
    static let blackColTint = Color(hex: 0x0C0D10).opacity(0.65)

    static let text = Color(hex: 0xD7D9DD)
    static let textLight = Color(hex: 0x9A9EA5)
    static let muted = Color(hex: 0x6E7480)
    static let accent = Color(hex: 0xBCB6A3)      // Oxo beige accent
    static let accentText = Color(hex: 0x101113)

    static let topBarStep = Color(hex: 0x1C1C20)
    static let topBarBorder = Color(hex: 0x232326)
    static let topBarMuted = Color(hex: 0x6B6B70)
    static let topBarText = Color(hex: 0xD0D0D3)
    static let topBarTextAccent = Color(hex: 0x8AC8D4)
    static let logo = Color(hex: 0x8B8468).opacity(0.65)

    static let miniKnobBody = Color(hex: 0x121418)
    static let miniKnobBorder = Color(hex: 0x4A555D)
    static let miniKnobInnerBorder = Color(hex: 0x20272D)
    static let miniKnobDial = Color(hex: 0x8AC8D4)
    static let miniKnobLabel = Color(red: 138 / 255, green: 143 / 255, blue: 152 / 255).opacity(0.72)

    static let seqButtonBg = Color(hex: 0x16181C)
    static let seqButtonText = Color(hex: 0x9A9EA5)
    static let seqButtonRadius: CGFloat = 3

    static let buttonBg = Color(hex: 0x1D1F27)
    static let buttonText = Color(hex: 0x8F96A3)

    static let whiteKeyBg = Color(hex: 0x4A505B)
    static let whiteKeyText = Color(hex: 0xF2F4F7)
    static let blackKeyBg = Color(hex: 0x121418)
    static let blackKeyText = Color(hex: 0x8A8F98)

    static let playYes = Color(hex: 0xBCB6A3)
    static let playNo = Color(hex: 0xB8433D)
    static let playSnap = Color(hex: 0x64A5B6)

    static let statusConnected = Color(hex: 0x48A35A)
    static let statusWarning = Color(hex: 0xD9A441)
    static let statusError = Color(hex: 0xCF4C47)

    static let bypassBg = Color(hex: 0x632926)
    static let bypassBorder = Color(hex: 0xCB585B).opacity(0.8)
    static let bypassText = Color(hex: 0xF2DEDE)

    static let dialogBg = Color(hex: 0x16181D)
    static let dialogFieldBg = Color(hex: 0x101217)
    static let dialogBorder = Color(red: 124 / 255, green: 132 / 255, blue: 144 / 255).opacity(0.35)
    static let dialogText = Color(hex: 0xD7D9DD)
    static let dialogMutedText = Color(hex: 0x8F96A3)

    private static let fontsRegistered: Bool = {
        let bundle = Bundle(for: MtsStore.self)
        guard let url = bundle.url(forResource: "Michroma-Regular", withExtension: "ttf") else {
            return false
        }
        return CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }()

    static func modelFont(size: CGFloat) -> Font {
        _ = fontsRegistered
        return Font.custom("Michroma", size: size)
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: alpha
        )
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}

func withoutAnimation(_ body: () -> Void) {
    var tx = Transaction()
    tx.disablesAnimations = true
    withTransaction(tx, body)
}

/// Oxo SVG wordmark (verbatim geometry from Oxo Simple).
struct OxoLogoMark: View {
    var color: Color = MtsTheme.logo

    private static let letterGap: CGFloat = 120
    private static let pathWidth: CGFloat = 3032.23 + letterGap * 2
    private static let pathHeight: CGFloat = 781.25
    private static let strokeWidth: CGFloat = 56.14
    static let aspect: CGFloat = (pathWidth + strokeWidth) / (pathHeight + strokeWidth)

    private static let pathData = """
M362.79 781.25 Q252.93 781.25 182.13 766.36 Q111.33 751.46 71.53 711.43 Q31.74 671.39 15.87 596.19 Q0.00 521.00 0.00 400.39 L0.00 380.86 Q0.00 281.25 9.77 213.62 Q19.53 146.00 43.46 103.52 Q67.38 61.04 108.64 38.57 Q149.90 16.11 212.40 8.06 Q274.90 0.00 362.79 0.00 L559.57 0.00 Q647.46 0.00 709.96 8.06 Q772.46 16.11 813.72 38.57 Q854.98 61.04 878.91 103.52 Q902.83 146.00 912.60 213.62 Q922.36 281.25 922.36 380.86 L922.36 400.39 Q922.36 521.00 906.49 596.19 Q890.62 671.39 850.83 711.43 Q811.04 751.46 740.23 766.36 Q669.43 781.25 559.57 781.25 Z M362.79 700.20 L559.57 700.20 Q629.39 700.20 677.25 695.31 Q725.10 690.43 755.13 674.32 Q785.16 658.20 801.03 625.49 Q816.89 592.77 822.75 538.09 Q828.61 483.40 828.61 400.39 L828.61 380.86 Q828.61 294.92 822.75 239.26 Q816.89 183.59 801.03 151.37 Q785.16 119.14 755.13 104.25 Q725.10 89.36 677.25 85.21 Q629.39 81.05 559.57 81.05 L362.79 81.05 Q292.97 81.05 245.12 85.21 Q197.27 89.36 167.24 104.25 Q137.21 119.14 121.34 151.37 Q105.47 183.59 99.61 239.26 Q93.75 294.92 93.75 380.86 L93.75 400.39 Q93.75 483.40 99.61 538.09 Q105.47 592.77 121.34 625.49 Q137.21 658.20 167.24 674.32 Q197.27 690.43 245.12 695.31 Q292.97 700.20 362.79 700.20 Z M1016.11 765.62 L1442.38 370.12 L1047.36 15.62 L1180.18 15.62 L1507.32 309.57 L1824.22 15.62 L1957.03 15.62 L1575.20 370.12 L2016.11 765.62 L1883.30 765.62 L1509.77 430.66 L1148.93 765.62 Z M2472.66 781.25 Q2362.79 781.25 2291.99 766.36 Q2221.19 751.46 2181.40 711.43 Q2141.60 671.39 2125.73 596.19 Q2109.86 521.00 2109.86 400.39 L2109.86 380.86 Q2109.86 281.25 2119.63 213.62 Q2129.39 146.00 2153.32 103.52 Q2177.25 61.04 2218.51 38.57 Q2259.77 16.11 2322.27 8.06 Q2384.77 0.00 2472.66 0.00 L2669.43 0.00 Q2757.32 0.00 2819.82 8.06 Q2882.32 16.11 2923.58 38.57 Q2964.84 61.04 2988.77 103.52 Q3012.70 146.00 3022.46 213.62 Q3032.23 281.25 3032.23 380.86 L3032.23 400.39 Q3032.23 521.00 3016.36 596.19 Q3000.49 671.39 2960.69 711.43 Q2920.90 751.46 2850.10 766.36 Q2779.30 781.25 2669.43 781.25 Z M2472.66 700.20 L2669.43 700.20 Q2739.26 700.20 2787.11 695.31 Q2834.96 690.43 2864.99 674.32 Q2895.02 658.20 2910.89 625.49 Q2926.76 592.77 2932.62 538.09 Q2938.48 483.40 2938.48 400.39 L2938.48 380.86 Q2938.48 294.92 2932.62 239.26 Q2926.76 183.59 2910.89 151.37 Q2895.02 119.14 2864.99 104.25 Q2834.96 89.36 2787.11 85.21 Q2739.26 81.05 2669.43 81.05 L2472.66 81.05 Q2402.83 81.05 2354.98 85.21 Q2307.13 89.36 2277.10 104.25 Q2247.07 119.14 2231.20 151.37 Q2215.33 183.59 2209.47 239.26 Q2203.61 294.92 2203.61 380.86 L2203.61 400.39 Q2203.61 483.40 2209.47 538.09 Q2215.33 592.77 2231.20 625.49 Q2247.07 658.20 2277.10 674.32 Q2307.13 690.43 2354.98 695.31 Q2402.83 700.20 2472.66 700.20 Z
"""

    private static let artwork: Path = {
        var path = Path()
        for contour in pathData.split(separator: "M") where !contour.trimmingCharacters(in: .whitespaces).isEmpty {
            let firstX = Double(contour.trimmingCharacters(in: .whitespaces).split(separator: " ").first ?? "") ?? 0
            let letter: CGFloat = firstX < 1000 ? 0 : (firstX < 2100 ? 1 : 2)
            path.addPath(parseSvg("M" + contour)
                .applying(CGAffineTransform(translationX: letter * letterGap, y: 0)))
        }
        return path
    }()

    var body: some View {
        GeometryReader { geo in
            let drawnHeight = min(geo.size.height, geo.size.width / Self.aspect)
            let scale = drawnHeight / (Self.pathHeight + Self.strokeWidth)
            let transform = CGAffineTransform(translationX: Self.strokeWidth / 2, y: Self.strokeWidth / 2)
                .concatenating(CGAffineTransform(scaleX: scale, y: scale))
            Self.artwork
                .applying(transform)
                .stroke(color, style: StrokeStyle(lineWidth: Self.strokeWidth * scale,
                                                  lineJoin: .miter, miterLimit: 10))
                .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
        }
    }

    private static func parseSvg(_ data: String) -> Path {
        var path = Path()
        var numbers: [CGFloat] = []
        var command: Character = "M"
        func flush() {
            var i = 0
            while i < numbers.count {
                switch command {
                case "M":
                    guard i + 1 < numbers.count else { i = numbers.count; break }
                    path.move(to: CGPoint(x: numbers[i], y: numbers[i + 1])); i += 2
                    command = "L"
                case "L":
                    guard i + 1 < numbers.count else { i = numbers.count; break }
                    path.addLine(to: CGPoint(x: numbers[i], y: numbers[i + 1])); i += 2
                case "Q":
                    guard i + 3 < numbers.count else { i = numbers.count; break }
                    path.addQuadCurve(to: CGPoint(x: numbers[i + 2], y: numbers[i + 3]),
                                      control: CGPoint(x: numbers[i], y: numbers[i + 1]))
                    i += 4
                default:
                    i = numbers.count
                }
            }
            numbers.removeAll()
        }
        for tok in data.split(whereSeparator: { $0.isWhitespace }) {
            if let first = tok.first, first.isLetter {
                flush()
                command = first
                if command == "Z" {
                    path.closeSubpath()
                } else if tok.count > 1, let n = Double(tok.dropFirst()) {
                    numbers.append(CGFloat(n))
                }
            } else if let n = Double(tok) {
                numbers.append(CGFloat(n))
            }
        }
        flush()
        return path
    }
}
