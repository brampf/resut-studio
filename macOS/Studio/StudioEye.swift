import SwiftUI

struct StudioEye: View {
    var progress: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            EyeOpening(amount: 1)
                .fill(Color(red: 1, green: 0.86, blue: 0.65))
            ZStack {
                Circle().fill(Color(red: 0.88, green: 0.45, blue: 0.37)).frame(width: 45)
                Circle().fill(Color(red: 0.12, green: 0.11, blue: 0.29)).frame(width: 22)
            }
            .clipShape(EyeOpening(amount: 1))
            EyeLid(amount: progress, crease: false)
                .fill(Color(red: 0.32, green: 0.30, blue: 0.66))
            EyeLid(amount: progress, crease: true)
                .fill(Color(red: 0.20, green: 0.21, blue: 0.50))
            EyeLine(amount: progress)
                .stroke(Color(red: 0.12, green: 0.11, blue: 0.29),
                        style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
        }
        .frame(width: 174, height: 106)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.32), value: progress)
        .accessibilityHidden(true)
    }
}

private struct EyeOpening: Shape {
    var amount: Double
    var animatableData: Double {
        get { amount }
        set { amount = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let start = CGPoint(x: rect.width * 0.05, y: rect.height * 0.49)
        let end = CGPoint(x: rect.width * 0.95, y: start.y)
        return Path { p in
            p.move(to: start)
            p.addQuadCurve(to: end, control: CGPoint(x: rect.midX, y: rect.height * (1.01 - 1.03 * amount)))
            p.addQuadCurve(to: start, control: CGPoint(x: rect.midX, y: rect.height * 1.01))
        }
    }
}

private struct EyeLid: Shape {
    var amount: Double
    var crease: Bool
    var animatableData: Double {
        get { amount }
        set { amount = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let x = rect.width, y = rect.height
        let lift = crease ? 0.15 : 0
        return Path { p in
            p.move(to: CGPoint(x: 0.05 * x, y: (0.49 - lift) * y))
            p.addQuadCurve(to: CGPoint(x: 0.95 * x, y: (0.49 - lift) * y),
                           control: CGPoint(x: 0.5 * x, y: (1.01 - 1.03 * amount - lift) * y))
            p.addQuadCurve(to: CGPoint(x: 0.05 * x, y: (0.49 - lift) * y),
                           control: CGPoint(x: 0.5 * x, y: -0.07 * y))
        }
    }
}

private struct EyeLine: Shape {
    var amount: Double
    var animatableData: Double {
        get { amount }
        set { amount = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let x = rect.width, y = rect.height
        let control = (1.01 - 1.03 * amount) * y
        func point(_ t: Double) -> CGPoint {
            CGPoint(x: (0.05 + 0.90 * t) * x, y: (1 - 2 * t * (1 - t)) * 0.49 * y + 2 * t * (1 - t) * control)
        }
        return Path { p in
            p.move(to: point(0))
            p.addQuadCurve(to: point(1), control: CGPoint(x: x / 2, y: control))
            for (position, length) in [(0.23, 0.11), (0.34, 0.13)] {
                let origin = point(position)
                p.move(to: origin)
                p.addLine(to: CGPoint(x: origin.x - x * 0.04, y: origin.y + y * length * (1 - 2 * amount)))
            }
            let drop = point(0.47)
            p.move(to: drop)
            p.addQuadCurve(to: CGPoint(x: x * 0.46, y: y * 0.91),
                           control: CGPoint(x: x * 0.43, y: y * 0.86))
            let curl = point(0.60)
            p.move(to: curl)
            p.addCurve(to: CGPoint(x: x * 0.79, y: y * 0.82),
                       control1: CGPoint(x: x * 0.64, y: y * 0.88),
                       control2: CGPoint(x: x * 0.81, y: y * 0.99))
            p.addQuadCurve(to: CGPoint(x: x * 0.73, y: y * 0.83),
                           control: CGPoint(x: x * 0.76, y: y * 0.74))
        }
    }
}
