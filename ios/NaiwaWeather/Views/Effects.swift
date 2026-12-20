import SwiftUI

/// 动态天气背景：雨丝 / 雪花 / 星空 / 云朵飘移 / 阳光光晕，纯 Canvas 粒子，不吃数据。
struct WeatherEffectsView: View {
    let condition: String?
    let isNight: Bool
    /// 滚动时暂停粒子，不和滚动抢主线程/GPU
    var paused: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    /// 雨雪要顺滑 30 帧；云/星/光晕动得慢，10 帧足够，省电。
    private var frameInterval: Double {
        switch WeatherStyle.category(for: condition) {
        case .rain, .thunder, .snow: return 1 / 30
        default: return 1 / 10
        }
    }

    var body: some View {
        if reduceMotion || scenePhase != .active {
            Color.clear
        } else {
            animatedBody
        }
    }

    private var animatedBody: some View {
        TimelineView(.animation(minimumInterval: frameInterval, paused: paused)) { timeline in
            Canvas { context, size in
                let t = timeline.date.timeIntervalSinceReferenceDate
                switch WeatherStyle.category(for: condition) {
                case .rain, .thunder:
                    drawRain(context: &context, size: size, t: t, heavy: condition?.contains("大") == true || condition?.contains("暴") == true)
                    if WeatherStyle.category(for: condition) == .thunder {
                        drawLightning(context: &context, size: size, t: t)
                    }
                case .snow:
                    drawSnow(context: &context, size: size, t: t)
                case .clear:
                    if isNight { drawStars(context: &context, size: size, t: t) }
                    else { drawSunGlow(context: &context, size: size, t: t) }
                case .partly, .overcast, .fog:
                    drawClouds(context: &context, size: size, t: t, dense: WeatherStyle.category(for: condition) != .partly)
                    if isNight && WeatherStyle.category(for: condition) == .partly {
                        drawStars(context: &context, size: size, t: t)
                    }
                case .unknown:
                    if isNight { drawStars(context: &context, size: size, t: t) }
                }
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }

    /// 确定性伪随机，同一粒子的参数每帧一致。
    private func rand(_ seed: Int, _ salt: Double) -> Double {
        let x = sin(Double(seed) * 127.1 + salt * 311.7) * 43758.5453
        return x - floor(x)
    }

    private func drawRain(context: inout GraphicsContext, size: CGSize, t: Double, heavy: Bool) {
        let count = heavy ? 130 : 80
        for i in 0..<count {
            let speed = 620 + rand(i, 1) * 380
            let x0 = rand(i, 2) * Double(size.width + 120) - 60
            let y = (rand(i, 3) * Double(size.height) + t * speed).truncatingRemainder(dividingBy: Double(size.height) + 40) - 20
            let len = 14 + rand(i, 4) * 16
            var path = Path()
            path.move(to: CGPoint(x: x0, y: y))
            path.addLine(to: CGPoint(x: x0 - len * 0.18, y: y + len))
            context.stroke(path, with: .color(.white.opacity(0.28 + rand(i, 5) * 0.25)), lineWidth: 1.2)
        }
    }

    private func drawLightning(context: inout GraphicsContext, size: CGSize, t: Double) {
        // 每约 7 秒闪一下
        let phase = t.truncatingRemainder(dividingBy: 7)
        guard phase < 0.18 else { return }
        let alpha = 0.35 * (1 - phase / 0.18)
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white.opacity(alpha)))
    }

    private func drawSnow(context: inout GraphicsContext, size: CGSize, t: Double) {
        for i in 0..<90 {
            let speed = 28 + rand(i, 1) * 45
            let sway = sin(t * (0.6 + rand(i, 6)) + Double(i)) * 22
            let x = rand(i, 2) * Double(size.width) + sway
            let y = (rand(i, 3) * Double(size.height) + t * speed).truncatingRemainder(dividingBy: Double(size.height) + 20) - 10
            let r = 1.4 + rand(i, 4) * 2.6
            context.fill(
                Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                with: .color(.white.opacity(0.45 + rand(i, 5) * 0.45))
            )
        }
    }

    private func drawStars(context: inout GraphicsContext, size: CGSize, t: Double) {
        for i in 0..<110 {
            let x = rand(i, 2) * Double(size.width)
            let y = rand(i, 3) * Double(size.height) * 0.75
            let twinkle = 0.35 + 0.65 * abs(sin(t * (0.8 + rand(i, 6) * 1.6) + Double(i) * 1.7))
            let r = 0.7 + rand(i, 4) * 1.5
            context.fill(
                Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                with: .color(.white.opacity(twinkle * 0.9))
            )
        }
        // 月亮
        let moon = CGPoint(x: size.width * 0.82, y: size.height * 0.13)
        context.fill(
            Path(ellipseIn: CGRect(x: moon.x - 26, y: moon.y - 26, width: 52, height: 52)),
            with: .color(Color(red: 0.96, green: 0.95, blue: 0.85).opacity(0.95))
        )
        context.fill(
            Path(ellipseIn: CGRect(x: moon.x - 8, y: moon.y - 32, width: 48, height: 48)),
            with: .color(Color(red: 0.05, green: 0.10, blue: 0.26).opacity(0.55))
        )
    }

    private func drawSunGlow(context: inout GraphicsContext, size: CGSize, t: Double) {
        let center = CGPoint(x: size.width * 0.84, y: size.height * 0.12)
        let pulse = 1 + sin(t * 0.9) * 0.05
        for (radius, alpha) in [(150.0, 0.10), (105.0, 0.14), (68.0, 0.20)] {
            let r = radius * pulse
            context.fill(
                Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)),
                with: .color(Color(red: 1.0, green: 0.85, blue: 0.35).opacity(alpha))
            )
        }
        context.fill(
            Path(ellipseIn: CGRect(x: center.x - 30, y: center.y - 30, width: 60, height: 60)),
            with: .color(Color(red: 1.0, green: 0.88, blue: 0.40).opacity(0.95))
        )
    }

    private func drawClouds(context: inout GraphicsContext, size: CGSize, t: Double, dense: Bool) {
        let count = dense ? 9 : 6
        for i in 0..<count {
            let speed = 6 + rand(i, 1) * 12
            let w = 130 + rand(i, 4) * 190
            let x = (rand(i, 2) * Double(size.width + w * 2) + t * speed)
                .truncatingRemainder(dividingBy: Double(size.width) + w * 2) - w
            let y = rand(i, 3) * Double(size.height) * 0.45 + 20
            let alpha = (dense ? 0.16 : 0.12) + rand(i, 5) * 0.10
            for (dx, dy, scale) in [(0.0, 0.0, 1.0), (0.32, -0.16, 0.72), (-0.32, -0.10, 0.78), (0.12, 0.12, 0.85)] {
                let cw = w * scale
                let ch = cw * 0.42
                context.fill(
                    Path(ellipseIn: CGRect(x: x + dx * w - cw / 2, y: y + dy * w - ch / 2, width: cw, height: ch)),
                    with: .color(.white.opacity(alpha))
                )
            }
        }
    }
}

/// 卡片入场：上浮 + 淡入，按顺序错开。
struct CardAppear: ViewModifier {
    let index: Int
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 12)
            .onAppear {
                withAnimation(.spring(response: 0.45, dampingFraction: 0.9)
                    .delay(Double(min(index, 4)) * 0.04)) {
                    shown = true
                }
            }
    }
}

extension View {
    func cardAppear(_ index: Int) -> some View {
        modifier(CardAppear(index: index))
    }
}

/// 触感
enum Haptics {
    static func tap() {
        guard SharedStore.hapticsEnabled else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
    static func success() {
        guard SharedStore.hapticsEnabled else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}
