import SwiftUI

extension DocumentKind {
    var tint: Color {
        switch self {
        case .pdf: Color(red: 0.86, green: 0.25, blue: 0.23)
        case .markdown: Color(red: 0.03, green: 0.53, blue: 0.47)
        case .word: Color(red: 0.14, green: 0.39, blue: 0.84)
        }
    }
    var abbreviation: String {
        switch self { case .pdf: "PDF"; case .word: "DOCX"; case .markdown: "MD" }
    }
}

/// A file-type mark drawn at the requested size. It never opens a history item.
struct DocumentMark: View {
    let kind: DocumentKind
    var width: CGFloat = 34
    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 40, y: size.height / 48)
            let paper = Path { path in
                path.move(to: CGPoint(x: 4, y: 5))
                path.addQuadCurve(to: CGPoint(x: 9, y: 0), control: CGPoint(x: 4, y: 0))
                path.addLine(to: CGPoint(x: 26, y: 0))
                path.addLine(to: CGPoint(x: 38, y: 12))
                path.addLine(to: CGPoint(x: 38, y: 43))
                path.addQuadCurve(to: CGPoint(x: 33, y: 48), control: CGPoint(x: 38, y: 48))
                path.addLine(to: CGPoint(x: 9, y: 48))
                path.addQuadCurve(to: CGPoint(x: 4, y: 43), control: CGPoint(x: 4, y: 48))
                path.closeSubpath()
            }
            context.fill(paper, with: .color(.white))
            context.fill(paper, with: .linearGradient(Gradient(colors: [kind.tint.opacity(0.04), kind.tint.opacity(0.21)]),
                startPoint: .zero, endPoint: CGPoint(x: 32, y: 48)))
            context.stroke(paper, with: .color(kind.tint.opacity(0.28)), lineWidth: 0.8)
            context.fill(Path { p in
                p.move(to: CGPoint(x: 26, y: 0))
                p.addLine(to: CGPoint(x: 26, y: 8))
                p.addQuadCurve(to: CGPoint(x: 30, y: 12), control: CGPoint(x: 26, y: 12))
                p.addLine(to: CGPoint(x: 38, y: 12))
            }, with: .color(kind.tint.opacity(0.44)))
            for i in 0..<3 {
                let rect = CGRect(x: 10, y: 12 + i * 5, width: i == 1 ? 20 : 12, height: 2)
                context.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(kind.tint.opacity(0.4)))
            }
            context.fill(Path(roundedRect: CGRect(x: 0, y: 28, width: 34, height: 15), cornerRadius: 3),
                         with: .color(kind.tint))
            context.draw(Text(kind.abbreviation).font(.system(size: 9, weight: .heavy)).foregroundColor(.white),
                         at: CGPoint(x: 17, y: 35.5))
        }.frame(width: width, height: width * 1.2).accessibilityHidden(true)
    }
}

/// A scalable lake panorama. Fixed sample points keep the ridgelines still on resize.
struct LibraryLandscape: View {
    @Environment(\.colorScheme) private var scheme
    var centered = false

    var body: some View {
        let dark = scheme == .dark
        Canvas { context, size in
            let w = size.width, h = size.height
            let horizon = h * 0.72
            let sunX = w * (centered ? 0.83 : 0.73)
            let sunY = h * (centered ? 0.5 : 0.32)
            let radius = min(w * 0.049, h * 0.14)
            func paint(_ rect: CGRect, _ colors: [Color]) {
                context.fill(Path(rect), with: .linearGradient(Gradient(colors: colors),
                    startPoint: rect.origin, endPoint: CGPoint(x: rect.minX, y: rect.maxY)))
            }
            let sky = dark ? [Color.indigo.opacity(0.42), Color(red: 0.18, green: 0.33, blue: 0.5)]
                           : [Color(red: 0.68, green: 0.83, blue: 0.98), Color(red: 1, green: 0.92, blue: 0.78)]
            paint(CGRect(x: 0, y: 0, width: w, height: horizon + 1), sky)
            let sun = CGPoint(x: sunX, y: sunY)
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(
                Gradient(colors: [(dark ? Color.cyan : Color.orange).opacity(0.26), .clear]),
                center: sun, startRadius: radius, endRadius: radius * 4))
            context.fill(Path(ellipseIn: CGRect(x: sunX - radius, y: sunY - radius, width: 2 * radius, height: 2 * radius)),
                         with: .color(dark ? .white.opacity(0.91) : Color(red: 1, green: 0.97, blue: 0.83)))
            if dark {
                for i in 1...70 {
                    let x = Double(i * 47 % 101) / 101, y = Double(i * 83 % 97) / 97
                    context.fill(Path(ellipseIn: CGRect(x: w * x, y: h * y * 0.52, width: 1.3, height: 1.3)), with: .color(.white.opacity(0.6)))
                }
            }
            let colors = dark ? [Color(red: 0.20, green: 0.32, blue: 0.49), Color(red: 0.12, green: 0.24, blue: 0.4), Color(red: 0.05, green: 0.15, blue: 0.28)]
                              : [Color(red: 0.61, green: 0.71, blue: 0.84), Color(red: 0.34, green: 0.54, blue: 0.72), Color(red: 0.13, green: 0.34, blue: 0.53)]
            let ridges: [[Double]] = [
                [0.37,0.42,0.33,0.5,0.39,0.51,0.36,0.48,0.32,0.43,0.51,0.36,0.47,0.55,0.43,0.5,0.38,0.27,0.38,0.29,0.36],
                [0.51,0.59,0.49,0.46,0.55,0.59,0.53,0.6,0.51,0.42,0.5,0.57,0.5,0.6,0.63,0.59,0.5,0.45,0.51,0.38,0.44],
                [0.47,0.54,0.61,0.64,0.57,0.62,0.69,0.72,0.68,0.59,0.55,0.62,0.68,0.7,0.73,0.69,0.64,0.6,0.52,0.5,0.45]
            ]
            for (layer, heights) in ridges.enumerated() {
                var path = Path()
                path.move(to: CGPoint(x: 0, y: horizon))
                for step in 0...480 {
                    let x = Double(step) / 480, t = x * 20, i = min(19, Int(t))
                    let base = heights[i] + (heights[i+1] - heights[i]) * (t - Double(i))
                    let sample = Double(step + layer * 21)
                    let noise = sin(sample * 0.41) * 0.006 + cos(sample * 1.82) * 0.004
                    let y = 0.72 - (0.72 - base + noise) * (centered ? 0.62 : 1)
                    path.addLine(to: CGPoint(x: x * w, y: min(horizon, y * h)))
                }
                path.addLine(to: CGPoint(x: w, y: horizon))
                context.fill(path, with: .color(colors[layer]))
            }
            paint(CGRect(x: 0, y: horizon, width: w, height: h - horizon),
                  dark ? [colors[0], colors[2]] : [Color(red: 0.78, green: 0.87, blue: 0.91), colors[1]])
            for i in 0..<46 {
                let y = Double(i) / 46
                let x = sunX + sin(Double(i * 73)) * radius * (0.4 + y)
                let length = radius * (0.18 + abs(sin(Double(i))) * 0.85)
                context.fill(Path(CGRect(x: x - length/2, y: horizon + y * h * 0.28, width: length, height: 1)),
                             with: .color(.white.opacity(0.5 - y * 0.4)))
            }
            for side in [1.0, -1.0] {
                let edge = side == 1 ? 0.0 : w
                let length = w * (side == 1 ? 0.39 : 0.25)
                let ink = dark ? Color(red: 0.035, green: 0.08, blue: 0.16) : Color(red: 0.06, green: 0.21, blue: 0.34)
                var forest = Path()
                forest.move(to: CGPoint(x: edge, y: h))
                for i in 0...90 {
                    let fraction = Double(i) / 90
                    let x = edge + length * side * fraction
                    let y = h * (0.68 + 0.35 * fraction + 0.02 * sin(fraction * 10))
                    forest.addLine(to: CGPoint(x: x, y: y))
                    let height = min(h * 0.38, 110) * (1 - fraction) * (0.16 + 0.84 * pow(abs(cos(Double(i * i) * 1.37)), 4))
                    for tier in 0..<4 {
                        let top = y - height + Double(tier) * height * 0.19
                        let width = height * (0.04 + Double(tier) * 0.025)
                        var pine = Path()
                        pine.move(to: CGPoint(x: x, y: top))
                        pine.addLine(to: CGPoint(x: x + width, y: top + height * 0.46))
                        pine.addLine(to: CGPoint(x: x - width, y: top + height * 0.46))
                        context.fill(pine, with: .color(ink))
                    }
                }
                forest.addLine(to: CGPoint(x: edge + length * side, y: h))
                context.fill(forest, with: .color(ink))
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}
