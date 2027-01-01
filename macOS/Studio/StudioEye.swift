import SwiftUI

struct StudioEye: View {
    var progress: Double
    var compact = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        PaperEye(opening: min(1, max(0, progress)))
            .frame(width: compact ? 170 : 220, height: compact ? 112 : 150)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.38), value: progress)
            .accessibilityHidden(true)
    }
}

struct PaperEye: View, @MainActor Animatable {
    var opening: Double
    var small = false
    @Environment(\.colorScheme) private var appearance

    var animatableData: Double {
        get { opening }
        set { opening = newValue }
    }

    var body: some View {
        Canvas { context, size in
            var paper = context
            paper.scaleBy(x: size.width / 320, y: size.height / 216)
            let ink = color(appearance == .dark ? 0x8F8CF0 : 0x1B1C4C)
            let y = 205 - 235 * opening
            let almond = Path { path in
                path = lidEdge(-30)
                path.addQuadCurve(to: point(28, 100), control: point(160, 205))
                path.closeSubpath()
            }
            paper.drawLayer { clipped in
                clipped.clip(to: almond)
                clipped.fill(almond, with: gradient(0xFFE7BC, 0xFBC98A))
                cut(in: clipped) { layer in
                    layer.fill(Path(ellipseIn: CGRect(x: 116, y: 48, width: 88, height: 88)), with: .color(color(0xE58672)))
                }
                clipped.fill(Path(ellipseIn: CGRect(x: 140, y: 72, width: 40, height: 40)), with: .color(color(0x1B1C4C)))
                cut(in: clipped) { layer in
                    let lower = Path { p in
                        p.move(to: point(0, 108))
                        p.addQuadCurve(to: point(320, 108), control: point(160, 205))
                        p.addLine(to: point(320, 216))
                        p.addLine(to: point(0, 216))
                        p.closeSubpath()
                    }
                    layer.fill(lower, with: .color(color(0xF3A978)))
                }
                cut(in: clipped) {
                    $0.fill(sheet(y, edge: 100), with: gradient(0x33357F, 0x5E5BBE, from: -60, to: max(100, (100 + y) / 2)))
                }
                cut(in: clipped) { $0.fill(sheet(y - 72, edge: 60), with: .color(color(0x282A6E))) }
            }
            cut(in: paper) { layer in
                func stroke(_ path: Path, _ width: CGFloat, _ opacity: Double = 1) {
                    layer.stroke(path, with: .color(ink.opacity(opacity)),
                                 style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
                }
                if small {
                    stroke(lidEdge(205), 16, opening)
                    stroke(lidEdge(y), 17)
                    return
                }
                for (t, angle, length) in [(0.2, -0.62, 34.0), (0.33, -0.36, 36.0)] {
                    let x = 28 + 264 * t
                    let edge = 100 + 2 * t * (1 - t) * (y - 100)
                    stroke(Path { p in
                        p.move(to: point(x, edge))
                        p.addLine(to: point(x + sin(angle) * length, edge + cos(angle) * length * (1 - 2 * opening)))
                    }, 10)
                }
                stroke(lidEdge(205), 8, opening)
                stroke(lidEdge(y), 10)
                let drop = Path { p in
                    p.move(to: point(150, 150))
                    p.addQuadCurve(to: point(146, 206), control: point(144, 184))
                    p.addQuadCurve(to: point(168, 150), control: point(158, 182))
                    p.closeSubpath()
                }
                layer.fill(drop, with: .color(ink))
                stroke(drop, 3)
                stroke(Path { p in
                    p.move(to: point(196, 146))
                    p.addCurve(to: point(248, 202), control1: point(206, 180), control2: point(226, 202))
                    p.addCurve(to: point(258, 168), control1: point(272, 202), control2: point(278, 172))
                    p.addCurve(to: point(252, 186), control1: point(244, 166), control2: point(240, 184))
                }, 9)
            }
        }
    }

    private func point(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }

    private func lidEdge(_ control: Double, edge: Double = 100) -> Path {
        Path { p in
            p.move(to: point(28, edge))
            p.addQuadCurve(to: point(292, edge), control: point(160, control))
        }
    }

    private func sheet(_ control: Double, edge: Double) -> Path {
        var path = lidEdge(control, edge: edge)
        path.addLine(to: point(292, -60))
        path.addLine(to: point(28, -60))
        path.closeSubpath()
        return path
    }

    private func cut(in context: GraphicsContext, _ draw: (GraphicsContext) -> Void) {
        var shadow = context
        if small { draw(context); return }
        shadow.addFilter(.shadow(color: color(0x0A0820).opacity(0.38), radius: 5, y: 4))
        shadow.drawLayer { draw($0) }
    }

    private func gradient(_ top: UInt32, _ bottom: UInt32, from start: Double = 0, to end: Double = 216) -> GraphicsContext.Shading {
        .linearGradient(Gradient(colors: [color(top), color(bottom)]),
                        startPoint: point(0, start), endPoint: point(0, end))
    }

    private func color(_ rgb: UInt32) -> Color {
        Color(red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }
}
