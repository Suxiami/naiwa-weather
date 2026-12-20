import SwiftUI

/// 全屏动态天气背景。
///
/// 一张 Canvas 分层绘制：多段天空渐变 → 环境光晕 → 星空/日月 →
/// 多层视差云雾 → 雨雪雷电 → 远山与暗角。所有粒子都是确定性伪随机，
/// 不吃数据、零 API 调用。滚动时由外部 paused 冻结最后一帧，
/// 不和滚动抢主线程；减弱动效/切后台/设置关闭动效时只画静态一帧。
struct WeatherBackgroundView: View {
    enum Phase {
        case day
        case twilight
        case night
    }

    let condition: String?
    let phase: Phase
    var animated: Bool = true
    /// 主滚动中暂停动画，保住滑动丝滑
    var paused: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    private var category: WeatherStyle.Category {
        WeatherStyle.category(for: condition)
    }

    /// 雨雪雷需要顺滑；云雾星空动得慢，降帧省电也不丢质感。
    private var frameInterval: Double {
        switch category {
        case .rain, .thunder, .snow: return 1 / 30
        case .fog, .overcast: return 1 / 15
        default: return 1 / 20
        }
    }

    private var isFrozen: Bool {
        paused || !animated || reduceMotion || scenePhase != .active
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: frameInterval, paused: isFrozen)) { timeline in
            Canvas { context, size in
                // 时间取模，避免大数让 sin/取模丢精度
                let t = timeline.date.timeIntervalSinceReferenceDate
                    .truncatingRemainder(dividingBy: 100_000)
                draw(context: &context, size: size, t: t)
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }

    // MARK: - 主绘制

    private func draw(context: inout GraphicsContext, size: CGSize, t: Double) {
        drawSky(context: &context, size: size, t: t)

        switch phase {
        case .night:
            if category == .clear || category == .partly || category == .unknown {
                drawMilkyWay(context: &context, size: size, t: t)
                drawStars(context: &context, size: size, t: t, alphaScale: 1)
                drawMeteor(context: &context, size: size, t: t)
            }
        case .twilight:
            if category == .clear || category == .partly || category == .unknown {
                drawStars(context: &context, size: size, t: t, alphaScale: 0.35)
            }
        case .day:
            break
        }

        drawCelestial(context: &context, size: size, t: t)
        drawCloudLayers(context: &context, size: size, t: t)
        drawHills(context: &context, size: size, t: t)

        switch category {
        case .rain, .thunder:
            drawRain(context: &context, size: size, t: t)
            if category == .thunder {
                drawLightning(context: &context, size: size, t: t)
            }
        case .snow:
            drawSnow(context: &context, size: size, t: t)
        case .fog:
            drawFog(context: &context, size: size, t: t)
        default:
            break
        }

        drawVignette(context: &context, size: size)
    }

    // MARK: - 天空与环境光

    private func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color {
        Color(red: r / 255, green: g / 255, blue: b / 255)
    }

    /// 五段天空色，自上而下。夜里压深、地平线留一点光，层次才出来。
    private var skyStops: [Color] {
        switch phase {
        case .night:
            switch category {
            case .clear, .partly, .unknown:
                return [rgb(2, 6, 23), rgb(6, 17, 43), rgb(12, 34, 74),
                        rgb(22, 55, 102), rgb(38, 82, 125)]
            case .rain, .thunder:
                return [rgb(4, 8, 18), rgb(9, 16, 32), rgb(16, 28, 50),
                        rgb(26, 42, 68), rgb(38, 58, 86)]
            case .snow:
                return [rgb(8, 12, 34), rgb(18, 26, 58), rgb(34, 46, 88),
                        rgb(56, 72, 118), rgb(88, 104, 148)]
            case .overcast, .fog:
                return [rgb(10, 15, 28), rgb(20, 28, 46), rgb(34, 44, 66),
                        rgb(50, 62, 86), rgb(70, 84, 108)]
            }
        case .twilight:
            switch category {
            case .clear, .partly, .unknown:
                return [rgb(24, 34, 82), rgb(64, 52, 112), rgb(130, 74, 116),
                        rgb(214, 110, 92), rgb(246, 166, 96)]
            default:
                return [rgb(38, 48, 78), rgb(72, 74, 104), rgb(116, 96, 112),
                        rgb(168, 118, 104), rgb(205, 150, 112)]
            }
        case .day:
            switch category {
            case .clear:
                return [rgb(16, 82, 196), rgb(28, 116, 226), rgb(58, 152, 240),
                        rgb(116, 188, 248), rgb(178, 220, 252)]
            case .partly, .unknown:
                return [rgb(30, 96, 196), rgb(52, 128, 222), rgb(88, 162, 238),
                        rgb(140, 196, 248), rgb(196, 228, 252)]
            case .overcast, .fog:
                return [rgb(72, 96, 132), rgb(98, 122, 156), rgb(128, 150, 180),
                        rgb(160, 178, 202), rgb(192, 204, 220)]
            case .rain, .thunder:
                return [rgb(34, 52, 88), rgb(52, 74, 112), rgb(74, 100, 140),
                        rgb(102, 128, 166), rgb(136, 158, 190)]
            case .snow:
                return [rgb(84, 116, 176), rgb(116, 148, 204), rgb(152, 180, 226),
                        rgb(190, 210, 240), rgb(224, 236, 250)]
            }
        }
    }

    private func drawSky(context: inout GraphicsContext, size: CGSize, t: Double) {
        let stops = skyStops
        let gradient = Gradient(stops: stops.indices.map { i in
            Gradient.Stop(color: stops[i],
                          location: Double(i) / Double(max(stops.count - 1, 1)))
        })
        context.fill(
            Path(CGRect(origin: .zero, size: size)),
            with: .linearGradient(gradient,
                                  startPoint: CGPoint(x: size.width / 2, y: 0),
                                  endPoint: CGPoint(x: size.width / 2, y: size.height)))

        // 两团缓慢漂移的环境光，给纯渐变加空气感
        let driftX = sin(t * 0.05) * size.width * 0.06
        let driftY = cos(t * 0.04) * size.height * 0.03
        let glowA: Color
        let glowB: Color
        switch phase {
        case .night:
            glowA = rgb(56, 110, 200)
            glowB = rgb(90, 70, 180)
        case .twilight:
            glowA = rgb(255, 150, 90)
            glowB = rgb(150, 90, 190)
        case .day:
            glowA = rgb(255, 220, 140)
            glowB = rgb(120, 210, 255)
        }
        softCircle(context: &context,
                   center: CGPoint(x: size.width * 0.82 + driftX,
                                   y: size.height * 0.16 + driftY),
                   radius: size.width * 0.85, color: glowA, alpha: 0.20)
        softCircle(context: &context,
                   center: CGPoint(x: size.width * 0.08 - driftX,
                                   y: size.height * 0.62 - driftY),
                   radius: size.width * 0.95, color: glowB, alpha: 0.14)
    }

    private func drawHills(context: inout GraphicsContext, size: CGSize, t: Double) {
        let tint: Color = phase == .day ? rgb(20, 60, 110) : rgb(4, 12, 30)
        hillLayer(context: &context, size: size,
                  baseY: size.height * 0.90, amplitude: 26,
                  wavelength: size.width * 0.9, phaseShift: t * 0.008,
                  color: tint.opacity(0.16))
        hillLayer(context: &context, size: size,
                  baseY: size.height * 0.96, amplitude: 18,
                  wavelength: size.width * 0.62, phaseShift: 2.1 + t * 0.012,
                  color: tint.opacity(0.24))
    }

    private func hillLayer(context: inout GraphicsContext, size: CGSize,
                           baseY: CGFloat, amplitude: CGFloat,
                           wavelength: CGFloat, phaseShift: Double,
                           color: Color) {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: size.height))
        let step: CGFloat = 24
        var x: CGFloat = 0
        while x <= size.width + step {
            let y = baseY + CGFloat(sin(Double(x / wavelength) * 2 * Double.pi + phaseShift)) * amplitude
            path.addLine(to: CGPoint(x: x, y: y))
            x += step
        }
        path.addLine(to: CGPoint(x: size.width, y: size.height))
        path.closeSubpath()
        context.fill(path, with: .color(color))
    }

    private func drawVignette(context: inout GraphicsContext, size: CGSize) {
        let center = CGPoint(x: size.width / 2, y: size.height * 0.42)
        context.fill(
            Path(CGRect(origin: .zero, size: size)),
            with: .radialGradient(
                Gradient(colors: [Color.clear, Color.black.opacity(0.20)]),
                center: center,
                startRadius: min(size.width, size.height) * 0.42,
                endRadius: max(size.width, size.height) * 0.78))
        // 顶部轻压暗，工具栏图标更清楚
        context.fill(
            Path(CGRect(x: 0, y: 0, width: size.width, height: size.height * 0.16)),
            with: .linearGradient(
                Gradient(colors: [Color.black.opacity(0.14), Color.clear]),
                startPoint: .zero,
                endPoint: CGPoint(x: 0, y: size.height * 0.16)))
    }

    // MARK: - 日月

    private func drawCelestial(context: inout GraphicsContext, size: CGSize, t: Double) {
        let heavy = category == .rain || category == .thunder
        switch phase {
        case .day:
            if !heavy {
                drawSun(context: &context, size: size, t: t,
                        center: CGPoint(x: size.width * 0.82, y: size.height * 0.16),
                        radius: 34,
                        strength: category == .clear ? 1 : 0.55)
            }
        case .twilight:
            if !heavy {
                drawSun(context: &context, size: size, t: t,
                        center: CGPoint(x: size.width * 0.80, y: size.height * 0.34),
                        radius: 40, strength: 0.9)
            }
        case .night:
            if category == .clear || category == .partly || category == .unknown {
                drawMoon(context: &context, size: size, t: t)
            }
        }
    }

    private func drawSun(context: inout GraphicsContext, size: CGSize, t: Double,
                         center: CGPoint, radius: CGFloat, strength: Double) {
        let breathe = 1 + sin(t * 0.7) * 0.04
        softCircle(context: &context, center: center,
                   radius: radius * 5.2 * breathe,
                   color: rgb(255, 196, 92), alpha: 0.34 * strength)
        softCircle(context: &context, center: center,
                   radius: radius * 2.6 * breathe,
                   color: rgb(255, 214, 120), alpha: 0.42 * strength)

        // 缓慢旋转的柔和光线
        if strength > 0.8 {
            for i in 0..<12 {
                let angle = t * 0.03 + Double(i) * Double.pi / 6
                let inner = radius * 1.45
                let outer = radius * (2.15 + 0.25 * sin(t * 0.9 + Double(i) * 1.3))
                var ray = Path()
                ray.move(to: CGPoint(x: center.x + CGFloat(cos(angle)) * inner,
                                     y: center.y + CGFloat(sin(angle)) * inner))
                ray.addLine(to: CGPoint(x: center.x + CGFloat(cos(angle)) * outer,
                                        y: center.y + CGFloat(sin(angle)) * outer))
                context.stroke(ray,
                               with: .color(rgb(255, 224, 150).opacity(0.13 * strength)),
                               style: StrokeStyle(lineWidth: 5, lineCap: .round))
            }
        }

        let disc = CGRect(x: center.x - radius, y: center.y - radius,
                          width: radius * 2, height: radius * 2)
        context.fill(
            Path(ellipseIn: disc),
            with: .radialGradient(
                Gradient(colors: [rgb(255, 252, 235),
                                  rgb(255, 232, 160),
                                  rgb(255, 196, 92).opacity(0.92)]),
                center: CGPoint(x: center.x - radius * 0.25,
                                y: center.y - radius * 0.25),
                startRadius: 0, endRadius: radius * 1.25))
    }

    private func drawMoon(context: inout GraphicsContext, size: CGSize, t: Double) {
        let center = CGPoint(x: size.width * 0.82, y: size.height * 0.17)
        let radius: CGFloat = 27
        let breathe = 1 + sin(t * 0.5) * 0.03
        softCircle(context: &context, center: center,
                   radius: radius * 4.6 * breathe,
                   color: rgb(170, 196, 255), alpha: 0.26)
        softCircle(context: &context, center: center,
                   radius: radius * 2.2 * breathe,
                   color: rgb(210, 226, 255), alpha: 0.30)

        let disc = CGRect(x: center.x - radius, y: center.y - radius,
                          width: radius * 2, height: radius * 2)
        context.fill(
            Path(ellipseIn: disc),
            with: .radialGradient(
                Gradient(colors: [rgb(253, 252, 244),
                                  rgb(232, 236, 248),
                                  rgb(196, 206, 230)]),
                center: CGPoint(x: center.x - radius * 0.35,
                                y: center.y - radius * 0.35),
                startRadius: 0, endRadius: radius * 1.35))

        // 月海/环形山，淡淡的就够了
        let craters: [(CGFloat, CGFloat, CGFloat)] = [
            (-0.34, -0.18, 0.20), (0.22, -0.38, 0.14), (0.38, 0.16, 0.24),
            (-0.10, 0.34, 0.16), (-0.48, 0.28, 0.11), (0.10, 0.02, 0.10),
        ]
        for (dx, dy, scale) in craters {
            let r = radius * scale
            let rect = CGRect(x: center.x + dx * radius - r,
                              y: center.y + dy * radius - r,
                              width: r * 2, height: r * 2)
            context.fill(Path(ellipseIn: rect),
                         with: .color(rgb(168, 180, 208).opacity(0.35)))
        }

        // 右下 terminator 阴影，让月亮有体积
        context.fill(
            Path(ellipseIn: disc),
            with: .linearGradient(
                Gradient(colors: [Color.clear, rgb(40, 58, 104).opacity(0.28)]),
                startPoint: CGPoint(x: center.x - radius, y: center.y - radius),
                endPoint: CGPoint(x: center.x + radius, y: center.y + radius)))
    }

    // MARK: - 星空

    private func drawStars(context: inout GraphicsContext, size: CGSize,
                           t: Double, alphaScale: Double) {
        for i in 0..<150 {
            let x = rand(i, 2) * Double(size.width)
            // 越靠上越密
            let y = pow(rand(i, 3), 1.55) * Double(size.height) * 0.78
            let twinkle = 0.45 + 0.55 * abs(sin(t * (0.7 + rand(i, 6) * 1.7) + Double(i) * 1.7))
            let r = 0.5 + rand(i, 4) * 1.25
            let tint: Color
            switch rand(i, 7) {
            case ..<0.62: tint = .white
            case ..<0.85: tint = rgb(190, 214, 255)
            default: tint = rgb(255, 232, 196)
            }
            let alpha = twinkle * alphaScale * (0.35 + rand(i, 5) * 0.65)
            context.fill(
                Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                with: .color(tint.opacity(alpha)))

            // 少数亮星带十字星芒
            if i % 23 == 0 {
                let arm = 5 + rand(i, 8) * 6
                var sparkle = Path()
                sparkle.move(to: CGPoint(x: x - arm, y: y))
                sparkle.addLine(to: CGPoint(x: x + arm, y: y))
                sparkle.move(to: CGPoint(x: x, y: y - arm))
                sparkle.addLine(to: CGPoint(x: x, y: y + arm))
                context.stroke(sparkle,
                               with: .color(tint.opacity(alpha * 0.45)),
                               style: StrokeStyle(lineWidth: 0.8, lineCap: .round))
            }
        }
    }

    private func drawMilkyWay(context: inout GraphicsContext, size: CGSize, t: Double) {
        // 一条斜贯的淡淡银河带：软光晕 + 沿带密集小星
        for i in 0..<6 {
            let f = Double(i) / 5
            let center = CGPoint(
                x: size.width * CGFloat(0.06 + f * 0.66),
                y: size.height * CGFloat(0.44 - f * 0.40))
            softCircle(context: &context, center: center,
                       radius: size.width * 0.30,
                       color: rgb(150, 180, 255), alpha: 0.055)
        }
        for i in 0..<110 {
            let f = rand(i, 11)
            let spread = (rand(i, 12) + rand(i, 13) - 1) * 52
            let x = Double(size.width) * (0.06 + f * 0.66) + spread * 0.55
            let y = Double(size.height) * (0.44 - f * 0.40) + spread
            let r = 0.4 + rand(i, 14) * 0.8
            let alpha = 0.16 + rand(i, 15) * 0.4
            context.fill(
                Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                with: .color(rgb(214, 228, 255).opacity(alpha)))
        }
    }

    private func drawMeteor(context: inout GraphicsContext, size: CGSize, t: Double) {
        let cycle = 11.0
        let phase = t.truncatingRemainder(dividingBy: cycle)
        guard phase < 1.15 else { return }
        let seed = Int(t / cycle)
        let startX = Double(size.width) * (0.38 + rand(seed, 21) * 0.52)
        let startY = Double(size.height) * (0.04 + rand(seed, 22) * 0.18)
        let vx = -Double(size.width) * 0.92
        let vy = Double(size.height) * 0.30
        let fade = sin(min(phase / 1.15, 1) * Double.pi)

        for step in 0..<16 {
            let back = Double(step) * 0.035
            let p0 = phase - back
            let p1 = phase - back - 0.035
            guard p1 >= 0 else { break }
            var segment = Path()
            segment.move(to: CGPoint(x: startX + vx * p0, y: startY + vy * p0))
            segment.addLine(to: CGPoint(x: startX + vx * p1, y: startY + vy * p1))
            let alpha = fade * (1 - Double(step) / 16) * 0.85
            context.stroke(segment,
                           with: .color(.white.opacity(alpha)),
                           style: StrokeStyle(lineWidth: max(2.4 - Double(step) * 0.13, 0.4),
                                              lineCap: .round))
        }
    }

    // MARK: - 云层（多层视差，径向渐变软边）

    private var cloudTint: Color {
        switch phase {
        case .day:
            return category == .rain || category == .thunder
                ? rgb(96, 114, 140) : .white
        case .twilight:
            return rgb(255, 214, 196)
        case .night:
            return rgb(148, 170, 214)
        }
    }

    private func drawCloudLayers(context: inout GraphicsContext, size: CGSize, t: Double) {
        switch category {
        case .clear, .unknown:
            // 晴天只有几缕高空薄云
            cloudLayer(context: &context, size: size, t: t, seed: 100,
                       count: 4, yRange: 0.04...0.30,
                       widthRange: 220...380, speed: 5,
                       alpha: phase == .night ? 0.10 : 0.20)
        case .partly:
            cloudLayer(context: &context, size: size, t: t, seed: 200,
                       count: 5, yRange: 0.03...0.34,
                       widthRange: 200...340, speed: 6,
                       alpha: phase == .night ? 0.16 : 0.34)
            cloudLayer(context: &context, size: size, t: t, seed: 300,
                       count: 4, yRange: 0.10...0.48,
                       widthRange: 300...520, speed: 11,
                       alpha: phase == .night ? 0.13 : 0.28)
        case .overcast, .fog:
            cloudLayer(context: &context, size: size, t: t, seed: 400,
                       count: 7, yRange: -0.02...0.40,
                       widthRange: 300...560, speed: 7,
                       alpha: phase == .night ? 0.22 : 0.42)
            cloudLayer(context: &context, size: size, t: t, seed: 500,
                       count: 5, yRange: 0.16...0.58,
                       widthRange: 380...640, speed: 12,
                       alpha: phase == .night ? 0.16 : 0.32)
        case .rain, .thunder, .snow:
            // 头顶压着的云层
            cloudLayer(context: &context, size: size, t: t, seed: 600,
                       count: 8, yRange: -0.06...0.22,
                       widthRange: 340...620, speed: 9,
                       alpha: phase == .night ? 0.30 : 0.50)
            cloudLayer(context: &context, size: size, t: t, seed: 700,
                       count: 4, yRange: 0.20...0.52,
                       widthRange: 300...520, speed: 14,
                       alpha: phase == .night ? 0.14 : 0.26)
        }
    }

    private func cloudLayer(context: inout GraphicsContext, size: CGSize, t: Double,
                            seed: Int, count: Int,
                            yRange: ClosedRange<Double>,
                            widthRange: ClosedRange<Double>,
                            speed: Double, alpha: Double) {
        let offsets: [CGPoint] = [
            CGPoint(x: -0.34, y: 0.08), CGPoint(x: -0.18, y: -0.10),
            CGPoint(x: 0, y: -0.18), CGPoint(x: 0.20, y: -0.08),
            CGPoint(x: 0.36, y: 0.08), CGPoint(x: 0.05, y: 0.12),
        ]
        let scales: [CGFloat] = [0.62, 0.78, 0.92, 0.82, 0.66, 0.90]

        for i in 0..<count {
            let id = seed + i
            let w = widthRange.lowerBound
                + rand(id, 4) * (widthRange.upperBound - widthRange.lowerBound)
            let travel = Double(size.width) + w * 1.7
            let x = wrap(rand(id, 2) * travel + t * speed * (0.7 + rand(id, 1) * 0.7),
                         travel) - w * 0.85
            let y = Double(size.height)
                * (yRange.lowerBound + rand(id, 3) * (yRange.upperBound - yRange.lowerBound))
            let cloudAlpha = alpha * (0.7 + rand(id, 5) * 0.5)

            for (offset, scale) in zip(offsets, scales) {
                let puffW = w * Double(scale)
                let puffH = puffW * 0.36
                let rect = CGRect(
                    x: x + Double(offset.x) * w - puffW / 2,
                    y: y + Double(offset.y) * w - puffH / 2,
                    width: puffW, height: puffH)
                softEllipse(context: &context, rect: rect,
                            color: cloudTint, alpha: cloudAlpha)
            }
        }
    }

    // MARK: - 雨 / 雷 / 雪 / 雾

    private func drawRain(context: inout GraphicsContext, size: CGSize, t: Double) {
        let heavy = condition?.contains("大") == true
            || condition?.contains("暴") == true
        let count = heavy ? 170 : 120
        for i in 0..<count {
            let layer = i % 3
            let speed = 560 + Double(layer) * 190 + rand(i, 1) * 240
            let x0 = rand(i, 2) * Double(size.width + 160) - 80
            let y = wrap(rand(i, 3) * Double(size.height) + t * speed,
                         Double(size.height) + 60) - 30
            let len = 12 + Double(layer) * 7 + rand(i, 4) * 12
            var drop = Path()
            drop.move(to: CGPoint(x: x0, y: y))
            drop.addLine(to: CGPoint(x: x0 - len * 0.16, y: y + len))
            let alpha = 0.14 + Double(layer) * 0.10 + rand(i, 5) * 0.16
            context.stroke(drop,
                           with: .color(rgb(205, 228, 255).opacity(alpha)),
                           style: StrokeStyle(lineWidth: 0.8 + Double(layer) * 0.45,
                                              lineCap: .round))
        }

        // 地面涟漪
        for i in 0..<18 {
            let cycle = 1.7
            let phase = (t / cycle + rand(i, 31)).truncatingRemainder(dividingBy: 1)
            let cx = rand(i, 32) * Double(size.width)
            let cy = Double(size.height) * (0.70 + rand(i, 33) * 0.28)
            let rx = 4 + phase * 26
            let ry = rx * 0.28
            context.stroke(
                Path(ellipseIn: CGRect(x: cx - rx, y: cy - ry,
                                       width: rx * 2, height: ry * 2)),
                with: .color(.white.opacity((1 - phase) * 0.20)),
                lineWidth: 1)
        }
    }

    private func drawLightning(context: inout GraphicsContext, size: CGSize, t: Double) {
        let cycle = 7.3
        let phase = t.truncatingRemainder(dividingBy: cycle)
        guard phase < 0.30 else { return }
        // 双闪：亮—暗—再亮—熄
        let strength: Double
        switch phase {
        case ..<0.07: strength = 1
        case ..<0.13: strength = 0.25
        case ..<0.21: strength = 0.9
        default: strength = max(0, 1 - (phase - 0.21) / 0.09)
        }

        context.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .color(.white.opacity(0.16 * strength)))

        let seed = Int(t / cycle)
        let x = Double(size.width) * (0.16 + rand(seed, 41) * 0.68)
        let topY = Double(size.height) * 0.04
        let scale = Double(size.height) / 850
        let points: [(Double, Double)] = [
            (0, 0), (-20, 78), (9, 76), (-30, 162), (26, 142), (-8, 236),
        ]
        var bolt = Path()
        for (index, point) in points.enumerated() {
            let p = CGPoint(x: x + point.0 * scale, y: topY + point.1 * scale)
            if index == 0 { bolt.move(to: p) } else { bolt.addLine(to: p) }
        }
        context.stroke(bolt,
                       with: .color(rgb(190, 214, 255).opacity(0.35 * strength)),
                       style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
        context.stroke(bolt,
                       with: .color(.white.opacity(0.95 * strength)),
                       style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))
    }

    private func drawSnow(context: inout GraphicsContext, size: CGSize, t: Double) {
        for i in 0..<120 {
            let layer = i % 3
            let speed = 26 + Double(layer) * 24 + rand(i, 1) * 34
            let sway = sin(t * (0.5 + rand(i, 6) * 0.8) + Double(i) * 1.3)
                * (12 + Double(layer) * 10)
            let x = rand(i, 2) * Double(size.width) + sway
            let y = wrap(rand(i, 3) * Double(size.height) + t * speed,
                         Double(size.height) + 30) - 15
            let r = 1.1 + Double(layer) * 1.15 + rand(i, 4) * 1.5
            let alpha = 0.34 + Double(layer) * 0.20 + rand(i, 5) * 0.28
            if layer == 2 {
                // 前景大雪花带柔边
                softCircle(context: &context,
                           center: CGPoint(x: x, y: y),
                           radius: r * 2.1, color: .white, alpha: alpha)
            } else {
                context.fill(
                    Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                    with: .color(.white.opacity(alpha)))
            }
        }
    }

    private func drawFog(context: inout GraphicsContext, size: CGSize, t: Double) {
        let tint = phase == .night ? rgb(190, 204, 230) : .white
        for i in 0..<8 {
            let direction: Double = i % 2 == 0 ? 1 : -1
            let w = 430 + rand(i, 51) * 380
            let h = 56 + rand(i, 52) * 64
            let travel = Double(size.width) + w
            let moved = rand(i, 53) * travel + direction * t * (7 + rand(i, 54) * 10)
            let x = wrap(moved, travel) - w / 2
            let y = Double(size.height) * (0.14 + Double(i) * 0.105)
                + sin(t * 0.12 + Double(i) * 1.8) * 10
            softEllipse(context: &context,
                        rect: CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h),
                        color: tint,
                        alpha: 0.13 + rand(i, 55) * 0.10)
        }
    }

    // MARK: - 工具

    /// 确定性伪随机，同一粒子的参数每帧一致。
    private func rand(_ seed: Int, _ salt: Double) -> Double {
        let x = sin(Double(seed) * 127.1 + salt * 311.7) * 43758.5453
        return x - floor(x)
    }

    private func wrap(_ value: Double, _ modulus: Double) -> Double {
        let r = value.truncatingRemainder(dividingBy: modulus)
        return r >= 0 ? r : r + modulus
    }

    private func softCircle(context: inout GraphicsContext, center: CGPoint,
                            radius: CGFloat, color: Color, alpha: Double) {
        let rect = CGRect(x: center.x - radius, y: center.y - radius,
                          width: radius * 2, height: radius * 2)
        context.fill(
            Path(ellipseIn: rect),
            with: .radialGradient(
                Gradient(stops: [
                    .init(color: color.opacity(alpha), location: 0),
                    .init(color: color.opacity(alpha * 0.45), location: 0.55),
                    .init(color: color.opacity(0), location: 1),
                ]),
                center: center, startRadius: 0, endRadius: radius))
    }

    private func softEllipse(context: inout GraphicsContext, rect: CGRect,
                             color: Color, alpha: Double) {
        context.fill(
            Path(ellipseIn: rect),
            with: .radialGradient(
                Gradient(stops: [
                    .init(color: color.opacity(alpha), location: 0),
                    .init(color: color.opacity(alpha * 0.5), location: 0.48),
                    .init(color: color.opacity(0), location: 0.78),
                ]),
                center: CGPoint(x: rect.midX, y: rect.midY),
                startRadius: 0, endRadius: rect.width / 2))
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
