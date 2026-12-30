import Foundation
import SwiftUI
import UIKit

struct WeatherBackgroundView: View {
    enum Phase: Equatable {
        case day
        case twilight
        case night
    }

    let condition: String?
    let phase: Phase
    var temperature: Double? = nil
    var animated: Bool = true
    var paused: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    private var category: WeatherStyle.Category {
        WeatherStyle.category(for: condition)
    }

    private var motionEnabled: Bool {
        animated && !reduceMotion
            && !ProcessInfo.processInfo.isLowPowerModeEnabled
            && ProcessInfo.processInfo.thermalState != .serious
            && ProcessInfo.processInfo.thermalState != .critical
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                StaticSkyLayer(condition: condition,
                               phase: phase,
                               temperature: temperature,
                               size: geo.size,
                               includeClouds: !motionEnabled)
                    .equatable()
                    .id("sky-\(condition ?? "")-\(phase)")
                    .transition(.opacity)
                if motionEnabled, scenePhase == .active {
                    DynamicSkyLayer(category: category, phase: phase,
                                    condition: condition, size: geo.size)
                        .id("dyn-\(category)-\(phase)")
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.9), value: category)
            .animation(.easeInOut(duration: 0.9), value: phase)
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }
}

struct WeatherBackgroundLayer: View {
    let activity: ScrollActivity
    let condition: String?
    let phase: WeatherBackgroundView.Phase
    var temperature: Double? = nil
    let animated: Bool

    var body: some View {
        WeatherBackgroundView(condition: condition,
                              phase: phase,
                              temperature: temperature,
                              animated: animated)
    }
}

private struct StaticSkyLayer: View, Equatable {
    let condition: String?
    let phase: WeatherBackgroundView.Phase
    let temperature: Double?
    let size: CGSize
    let includeClouds: Bool

    static func == (lhs: StaticSkyLayer, rhs: StaticSkyLayer) -> Bool {
        lhs.condition == rhs.condition
            && lhs.phase == rhs.phase
            && lhs.temperature == rhs.temperature
            && lhs.size == rhs.size
            && lhs.includeClouds == rhs.includeClouds
    }

    private var category: WeatherStyle.Category {
        WeatherStyle.category(for: condition)
    }

    var body: some View {
        Canvas { context, canvasSize in
            SkyPainter.drawStatic(context: &context, size: canvasSize,
                                  category: category, phase: phase,
                                  temperature: temperature,
                                  includeClouds: includeClouds)
        }
    }
}

private enum SkyPainter {
    static func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color {
        Color(red: r / 255, green: g / 255, blue: b / 255)
    }

    static func rand(_ seed: Int, _ salt: Double) -> Double {
        let x = sin(Double(seed) * 127.1 + salt * 311.7) * 43758.5453
        return x - floor(x)
    }

    static func wrap(_ value: Double, _ modulus: Double) -> Double {
        let r = value.truncatingRemainder(dividingBy: modulus)
        return r >= 0 ? r : r + modulus
    }

    static func skyStops(category: WeatherStyle.Category,
                         phase: WeatherBackgroundView.Phase) -> [Color] {
        switch phase {
        case .night:
            switch category {
            case .clear, .partly, .unknown:
                return [rgb(2, 5, 18), rgb(6, 14, 38), rgb(13, 32, 70), rgb(28, 58, 102)]
            case .rain, .thunder:
                return [rgb(5, 9, 18), rgb(11, 18, 34), rgb(20, 32, 54), rgb(34, 50, 76)]
            case .snow:
                return [rgb(10, 15, 36), rgb(22, 30, 62), rgb(40, 52, 94), rgb(66, 82, 126)]
            case .overcast, .fog:
                return [rgb(12, 17, 30), rgb(24, 32, 50), rgb(40, 50, 72), rgb(60, 72, 96)]
            }
        case .twilight:
            switch category {
            case .clear, .partly, .unknown:
                return [rgb(28, 38, 86), rgb(74, 58, 112), rgb(142, 82, 112), rgb(226, 128, 92)]
            default:
                return [rgb(42, 52, 82), rgb(80, 80, 108), rgb(126, 102, 114), rgb(196, 140, 110)]
            }
        case .day:
            switch category {
            case .clear:
                return [rgb(12, 72, 186), rgb(28, 112, 222), rgb(66, 152, 240), rgb(140, 196, 248)]
            case .partly, .unknown:
                return [rgb(34, 98, 196), rgb(60, 132, 222), rgb(98, 166, 238), rgb(164, 208, 250)]
            case .overcast, .fog:
                return [rgb(78, 100, 134), rgb(104, 126, 158), rgb(134, 154, 182), rgb(172, 188, 208)]
            case .rain, .thunder:
                return [rgb(38, 56, 92), rgb(58, 80, 116), rgb(82, 106, 144), rgb(116, 140, 176)]
            case .snow:
                return [rgb(90, 122, 180), rgb(124, 154, 206), rgb(162, 188, 228), rgb(202, 220, 244)]
            }
        }
    }

    static func drawStatic(context: inout GraphicsContext, size: CGSize,
                           category: WeatherStyle.Category,
                           phase: WeatherBackgroundView.Phase,
                           temperature: Double?,
                           includeClouds: Bool) {
        let stops = skyStops(category: category, phase: phase)
        let gradient = Gradient(stops: stops.indices.map { i in
            Gradient.Stop(color: stops[i],
                          location: Double(i) / Double(max(stops.count - 1, 1)))
        })
        context.fill(
            Path(CGRect(origin: .zero, size: size)),
            with: .linearGradient(gradient,
                                  startPoint: CGPoint(x: size.width / 2, y: 0),
                                  endPoint: CGPoint(x: size.width / 2, y: size.height)))

        context.fill(
            Path(CGRect(x: 0, y: size.height * 0.62,
                        width: size.width, height: size.height * 0.38)),
            with: .linearGradient(
                Gradient(colors: [Color.clear, Color.white.opacity(phase == .night ? 0.05 : 0.10)]),
                startPoint: CGPoint(x: 0, y: size.height * 0.62),
                endPoint: CGPoint(x: 0, y: size.height)))

        drawColorFields(context: &context, size: size, category: category,
                        phase: phase, temperature: temperature)

        if phase == .night {
            switch category {
            case .clear:
                drawStars(context: &context, size: size, count: 90, alphaScale: 1)
            case .partly:
                drawStars(context: &context, size: size, count: 26, alphaScale: 0.45)
            case .unknown:
                drawStars(context: &context, size: size, count: 40, alphaScale: 0.6)
            default:
                break
            }
        } else if phase == .twilight, category == .clear {
            drawStars(context: &context, size: size, count: 36, alphaScale: 0.3)
        }

        drawCelestial(context: &context, size: size, category: category, phase: phase)

        if includeClouds {
            DynamicSkyLayer.drawStaticClouds(context: &context, size: size,
                                             category: category, phase: phase)
        }

        drawVignetteAndGrain(context: &context, size: size, phase: phase)

        context.fill(
            Path(CGRect(x: 0, y: 0, width: size.width, height: size.height * 0.14)),
            with: .linearGradient(
                Gradient(colors: [Color.black.opacity(0.12), Color.clear]),
                startPoint: .zero,
                endPoint: CGPoint(x: 0, y: size.height * 0.14)))
    }

    static func drawColorFields(context: inout GraphicsContext, size: CGSize,
                                category: WeatherStyle.Category,
                                phase: WeatherBackgroundView.Phase,
                                temperature: Double?) {
        let warm = min(max(((temperature ?? 18) - 8) / 26, 0), 1)
        let coolColor = rgb(64, 140, 255)
        let warmColor = rgb(255, 166, 88)
        let tint = phase == .night ? rgb(88, 120, 255) : (warm > 0.55 ? warmColor : coolColor)
        softCircle(context: &context,
                   center: CGPoint(x: size.width * 0.16, y: size.height * 0.10),
                   radius: size.width * 0.85, color: tint,
                   alpha: phase == .day ? 0.16 : 0.20)
        softCircle(context: &context,
                   center: CGPoint(x: size.width * 0.92, y: size.height * 0.34),
                   radius: size.width * 0.72,
                   color: phase == .twilight ? rgb(255, 138, 101) : rgb(72, 199, 190),
                   alpha: category == .rain || category == .thunder ? 0.07 : 0.13)
        softCircle(context: &context,
                   center: CGPoint(x: size.width * 0.48, y: size.height * 0.78),
                   radius: size.width * 0.95, color: rgb(36, 92, 180),
                   alpha: phase == .night ? 0.16 : 0.10)
    }

    static func drawVignetteAndGrain(context: inout GraphicsContext, size: CGSize,
                                     phase: WeatherBackgroundView.Phase) {
        let center = CGPoint(x: size.width / 2, y: size.height * 0.42)
        let radius = max(size.width, size.height) * 0.78
        context.fill(
            Path(CGRect(origin: .zero, size: size)),
            with: .radialGradient(
                Gradient(stops: [
                    .init(color: Color.clear, location: 0.55),
                    .init(color: Color.black.opacity(phase == .day ? 0.10 : 0.24), location: 1),
                ]),
                center: center, startRadius: 0, endRadius: radius))
        for i in 0..<420 {
            let x = rand(i, 91) * Double(size.width)
            let y = rand(i, 92) * Double(size.height)
            let a = 0.012 + rand(i, 93) * 0.028
            context.fill(
                Path(CGRect(x: x, y: y, width: 1, height: 1)),
                with: .color(Color.white.opacity(a)))
        }
    }

    static func drawStars(context: inout GraphicsContext, size: CGSize,
                          count: Int, alphaScale: Double) {
        for i in 0..<count {
            let x = rand(i, 2) * Double(size.width)
            let y = pow(rand(i, 3), 1.4) * Double(size.height) * 0.72
            let r = 0.4 + rand(i, 4) * 0.9
            let tint: Color
            switch rand(i, 7) {
            case ..<0.7: tint = .white
            case ..<0.9: tint = rgb(196, 216, 255)
            default: tint = rgb(255, 236, 204)
            }
            let alpha = (0.25 + rand(i, 5) * 0.6) * alphaScale
            context.fill(
                Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                with: .color(tint.opacity(alpha)))
        }
    }

    static func drawCelestial(context: inout GraphicsContext, size: CGSize,
                              category: WeatherStyle.Category,
                              phase: WeatherBackgroundView.Phase) {
        let heavy = category == .rain || category == .thunder
        switch phase {
        case .day:
            if category == .clear || category == .partly || category == .unknown {
                drawSun(context: &context, size: size,
                        center: CGPoint(x: size.width * 0.76, y: size.height * 0.16),
                        radius: 22,
                        strength: category == .clear ? 0.9 : 0.45)
            }
        case .twilight:
            if !heavy, category != .overcast, category != .fog {
                drawSun(context: &context, size: size,
                        center: CGPoint(x: size.width * 0.76, y: size.height * 0.34),
                        radius: 27, strength: 0.8)
            }
        case .night:
            if category == .clear || category == .unknown {
                drawMoon(context: &context, size: size, strength: 1)
            } else if category == .partly {
                drawMoon(context: &context, size: size, strength: 0.45)
            }
        }
    }

    static func drawSun(context: inout GraphicsContext, size: CGSize,
                        center: CGPoint, radius: CGFloat, strength: Double) {
        softCircle(context: &context, center: center, radius: radius * 9,
                   color: rgb(255, 206, 110), alpha: 0.30 * strength)
        softCircle(context: &context, center: center, radius: radius * 4.2,
                   color: rgb(255, 226, 150), alpha: 0.42 * strength)
        softCircle(context: &context, center: center, radius: radius * 1.9,
                   color: rgb(255, 242, 200), alpha: 0.55 * strength)
        let core = radius * 0.62
        let disc = CGRect(x: center.x - core, y: center.y - core,
                          width: core * 2, height: core * 2)
        context.fill(
            Path(ellipseIn: disc),
            with: .radialGradient(
                Gradient(stops: [
                    .init(color: Color.white.opacity(0.95 * strength), location: 0),
                    .init(color: rgb(255, 244, 205).opacity(0.85 * strength), location: 0.55),
                    .init(color: rgb(255, 224, 150).opacity(0), location: 1),
                ]),
                center: center, startRadius: 0, endRadius: core))
    }

    static func drawMoon(context: inout GraphicsContext, size: CGSize, strength: Double) {
        let center = CGPoint(x: size.width * 0.84, y: size.height * 0.10)
        let radius: CGFloat = 18
        softCircle(context: &context, center: center, radius: radius * 5.0,
                   color: rgb(176, 200, 255), alpha: 0.20 * strength)
        softCircle(context: &context, center: center, radius: radius * 2.4,
                   color: rgb(214, 230, 255), alpha: 0.24 * strength)
        let disc = CGRect(x: center.x - radius, y: center.y - radius,
                          width: radius * 2, height: radius * 2)
        context.fill(
            Path(ellipseIn: disc),
            with: .radialGradient(
                Gradient(colors: [rgb(254, 253, 246),
                                  rgb(234, 238, 250),
                                  rgb(200, 210, 234)]),
                center: CGPoint(x: center.x - radius * 0.35,
                                y: center.y - radius * 0.35),
                startRadius: 0, endRadius: radius * 1.35))
        let craters: [(CGFloat, CGFloat, CGFloat)] = [
            (-0.34, -0.18, 0.20), (0.22, -0.38, 0.14), (0.38, 0.16, 0.24),
            (-0.10, 0.34, 0.16), (-0.48, 0.28, 0.11),
        ]
        for (dx, dy, scale) in craters {
            let r = radius * scale
            let rect = CGRect(x: center.x + dx * radius - r,
                              y: center.y + dy * radius - r,
                              width: r * 2, height: r * 2)
            context.fill(Path(ellipseIn: rect),
                         with: .color(rgb(172, 184, 212).opacity(0.30)))
        }
        context.fill(
            Path(ellipseIn: disc),
            with: .linearGradient(
                Gradient(colors: [Color.clear, rgb(44, 62, 108).opacity(0.26)]),
                startPoint: CGPoint(x: center.x - radius, y: center.y - radius),
                endPoint: CGPoint(x: center.x + radius, y: center.y + radius)))
    }

    static func softCircle(context: inout GraphicsContext, center: CGPoint,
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
}

private struct DynamicSkyLayer: View {
    let category: WeatherStyle.Category
    let phase: WeatherBackgroundView.Phase
    let condition: String?
    let size: CGSize

    var body: some View {
        ZStack {
            if phase == .night, category == .clear {
                TwinkleLayer(size: size)
            }
            if phase == .day || phase == .twilight {
                SunGlowLayer(category: category, phase: phase, size: size)
            }
            CloudDriftLayer(category: category, phase: phase, size: size)
            switch category {
            case .rain, .thunder:
                RainLayer(heavy: condition?.contains("大") == true
                          || condition?.contains("暴") == true,
                          size: size)
                if category == .thunder { LightningLayer() }
            case .snow:
                SnowLayer(size: size)
            case .fog:
                FogLayer(phase: phase, size: size)
            default:
                EmptyView()
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    static func drawStaticClouds(context: inout GraphicsContext, size: CGSize,
                                 category: WeatherStyle.Category,
                                 phase: WeatherBackgroundView.Phase) {
        let sprite = CloudSprite.image(tint: CloudDriftLayer.tint(category: category, phase: phase))
        for spec in CloudDriftLayer.specs(category: category, phase: phase) {
            let x = SkyPainter.rand(spec.seed, 2) * Double(size.width)
            let y = Double(size.height) * spec.y
            let h = spec.width * 0.42
            var ctx = context
            ctx.opacity = spec.alpha
            ctx.draw(sprite, in: CGRect(x: x - spec.width / 2, y: y - h / 2,
                                        width: spec.width, height: h))
        }
    }
}

private struct SpriteMotionView: UIViewRepresentable {
    let uiImage: UIImage
    let frame: CGRect
    let translation: CGPoint
    let duration: Double
    var phase: Double = 0
    var autoreverses: Bool = false
    var easeInOut: Bool = false
    var opacity: Float = 1
    var breatheDuration: Double = 0
    var swayAmplitude: CGFloat = 0

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.isUserInteractionEnabled = false
        container.backgroundColor = .clear
        let view = UIImageView(image: uiImage)
        view.contentMode = .scaleToFill
        view.frame = frame
        view.alpha = CGFloat(opacity)
        view.isUserInteractionEnabled = false
        container.addSubview(view)
        let layer = view.layer

        let move = CABasicAnimation(keyPath: "transform.translation")
        move.fromValue = NSValue(cgPoint: .zero)
        move.toValue = NSValue(cgPoint: translation)
        move.duration = duration
        move.repeatCount = .infinity
        move.autoreverses = autoreverses
        move.timingFunction = CAMediaTimingFunction(
            name: easeInOut ? .easeInEaseOut : .linear)
        move.timeOffset = phase * duration * (autoreverses ? 2 : 1)
        move.beginTime = CACurrentMediaTime()
        layer.add(move, forKey: "move")

        if breatheDuration > 0 {
            let breathe = CABasicAnimation(keyPath: "transform.scale")
            breathe.fromValue = 0.985
            breathe.toValue = 1.045
            breathe.duration = breatheDuration
            breathe.repeatCount = .infinity
            breathe.autoreverses = true
            breathe.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            breathe.timeOffset = phase * breatheDuration * 2
            breathe.beginTime = CACurrentMediaTime()
            layer.add(breathe, forKey: "breathe")
        }
        if swayAmplitude > 0 {
            let sway = CABasicAnimation(keyPath: "transform.translation.x")
            sway.fromValue = -swayAmplitude
            sway.toValue = swayAmplitude
            sway.duration = 3.4
            sway.repeatCount = .infinity
            sway.autoreverses = true
            sway.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            sway.timeOffset = phase * 6.8
            sway.beginTime = CACurrentMediaTime()
            layer.add(sway, forKey: "sway")
        }
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {
    }
}

private struct CloudDriftLayer: View {
    let category: WeatherStyle.Category
    let phase: WeatherBackgroundView.Phase
    let size: CGSize

    struct Spec {
        let seed: Int
        let width: Double
        let y: Double
        let alpha: Double
        let speed: Double
    }

    static func tint(category: WeatherStyle.Category,
                     phase: WeatherBackgroundView.Phase) -> UIColor {
        switch phase {
        case .day:
            return category == .rain || category == .thunder
                ? UIColor(red: 0.42, green: 0.48, blue: 0.58, alpha: 1)
                : UIColor.white
        case .twilight:
            return UIColor(red: 1.0, green: 0.85, blue: 0.76, alpha: 1)
        case .night:
            return UIColor(red: 0.60, green: 0.68, blue: 0.85, alpha: 1)
        }
    }

    static func specs(category: WeatherStyle.Category,
                      phase: WeatherBackgroundView.Phase) -> [Spec] {
        func layer(seed: Int, count: Int, y: ClosedRange<Double>,
                   w: ClosedRange<Double>, speed: Double, alpha: Double) -> [Spec] {
            (0..<count).map { i in
                let id = seed + i
                return Spec(
                    seed: id,
                    width: w.lowerBound + SkyPainter.rand(id, 4) * (w.upperBound - w.lowerBound),
                    y: y.lowerBound + SkyPainter.rand(id, 3) * (y.upperBound - y.lowerBound),
                    alpha: alpha * (0.7 + SkyPainter.rand(id, 5) * 0.5),
                    speed: speed * (0.7 + SkyPainter.rand(id, 1) * 0.7))
            }
        }
        switch category {
        case .clear, .unknown:
            return layer(seed: 100, count: 3, y: 0.04...0.28, w: 240...400,
                         speed: 4, alpha: phase == .night ? 0.08 : 0.16)
        case .partly:
            return layer(seed: 200, count: 4, y: 0.03...0.32, w: 220...360,
                         speed: 5, alpha: phase == .night ? 0.22 : 0.30)
                + layer(seed: 300, count: 3, y: 0.12...0.46, w: 340...560,
                        speed: 10, alpha: phase == .night ? 0.18 : 0.24)
        case .overcast, .fog:
            return layer(seed: 400, count: 6, y: -0.02...0.38, w: 320...580,
                         speed: 6, alpha: phase == .night ? 0.20 : 0.38)
                + layer(seed: 500, count: 4, y: 0.18...0.56, w: 420...680,
                        speed: 11, alpha: phase == .night ? 0.14 : 0.28)
        case .rain, .thunder, .snow:
            return layer(seed: 600, count: 7, y: -0.06...0.20, w: 360...640,
                         speed: 8, alpha: phase == .night ? 0.28 : 0.46)
                + layer(seed: 700, count: 3, y: 0.22...0.50, w: 340...560,
                        speed: 13, alpha: phase == .night ? 0.12 : 0.22)
        }
    }

    var body: some View {
        let uiImage = CloudSprite.uiImage(tint: Self.tint(category: category, phase: phase))
        ZStack(alignment: .topLeading) {
            ForEach(Self.specs(category: category, phase: phase), id: \.seed) { spec in
                let w = CGFloat(spec.width)
                let h = w * 0.42
                let travel = size.width + w * 1.6
                SpriteMotionView(
                    uiImage: uiImage,
                    frame: CGRect(x: -w * 0.8,
                                  y: CGFloat(spec.y) * size.height - h / 2,
                                  width: w, height: h),
                    translation: CGPoint(x: travel, y: 0),
                    duration: Double(travel) / max(spec.speed, 1),
                    phase: SkyPainter.rand(spec.seed, 2),
                    opacity: Float(spec.alpha),
                    breatheDuration: 7 + SkyPainter.rand(spec.seed, 8) * 6)
                .frame(width: size.width, height: size.height)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }
}

private struct ParticleTileLayer: View {
    let tileImage: UIImage
    let tile: CGSize
    let driftX: CGFloat
    let duration: Double
    let size: CGSize
    let sway: Bool
    var opacity: Double = 1

    var body: some View {
        SpriteMotionView(
            uiImage: ParticleSprite.tiled(tileImage, tile: tile, screen: size),
            frame: CGRect(x: -tile.width, y: -tile.height,
                          width: size.width + tile.width * 2,
                          height: size.height + tile.height * 2),
            translation: CGPoint(x: driftX, y: tile.height),
            duration: duration,
            opacity: Float(opacity),
            swayAmplitude: sway ? 14 : 0)
        .frame(width: size.width, height: size.height)
    }
}

private struct RainLayer: View {
    let heavy: Bool
    let size: CGSize

    var body: some View {
        ZStack {
            ParticleTileLayer(tileImage: ParticleSprite.rain(heavy: heavy, near: false),
                              tile: CGSize(width: 260, height: 520),
                              driftX: -73, duration: heavy ? 0.62 : 0.78,
                              size: size, sway: false, opacity: 0.55)
            ParticleTileLayer(tileImage: ParticleSprite.rain(heavy: heavy, near: true),
                              tile: CGSize(width: 300, height: 600),
                              driftX: -84, duration: heavy ? 0.45 : 0.56,
                              size: size, sway: false)
        }
    }
}

private struct SnowLayer: View {
    let size: CGSize

    var body: some View {
        ZStack {
            ParticleTileLayer(tileImage: ParticleSprite.snow(near: false),
                              tile: CGSize(width: 320, height: 640),
                              driftX: 0, duration: 16,
                              size: size, sway: true, opacity: 0.7)
            ParticleTileLayer(tileImage: ParticleSprite.snow(near: true),
                              tile: CGSize(width: 360, height: 720),
                              driftX: 0, duration: 10,
                              size: size, sway: true)
        }
    }
}

private struct FogLayer: View {
    let phase: WeatherBackgroundView.Phase
    let size: CGSize

    var body: some View {
        let tint = phase == .night
            ? UIColor(red: 0.75, green: 0.80, blue: 0.90, alpha: 1)
            : UIColor.white
        let uiImage = CloudSprite.uiImage(tint: tint)
        ZStack(alignment: .topLeading) {
            ForEach(0..<7, id: \.self) { i in
                let w = CGFloat(520 + SkyPainter.rand(i, 51) * 420)
                let h = CGFloat(90 + SkyPainter.rand(i, 52) * 70)
                let direction: CGFloat = i % 2 == 0 ? 1 : -1
                SpriteMotionView(
                    uiImage: uiImage,
                    frame: CGRect(
                        x: CGFloat(SkyPainter.rand(i, 53)) * size.width - w / 2,
                        y: size.height * (0.16 + CGFloat(i) * 0.11) - h / 2,
                        width: w, height: h),
                    translation: CGPoint(x: direction * 180, y: 0),
                    duration: 16 + SkyPainter.rand(i, 54) * 14,
                    phase: SkyPainter.rand(i, 56),
                    autoreverses: true,
                    easeInOut: true,
                    opacity: Float(0.10 + SkyPainter.rand(i, 55) * 0.08))
                .frame(width: size.width, height: size.height)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }
}

private struct TwinkleLayer: View {
    let size: CGSize
    @State private var on = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(stride(from: 0, to: 90, by: 3)), id: \.self) { i in
                let r = 0.5 + SkyPainter.rand(i, 4) * 0.9
                Circle()
                    .fill(Color.white)
                    .frame(width: r * 2, height: r * 2)
                    .opacity(on ? 0.15 + SkyPainter.rand(i, 9) * 0.4 : 0.05)
                    .offset(x: CGFloat(SkyPainter.rand(i, 2)) * size.width,
                            y: CGFloat(pow(SkyPainter.rand(i, 3), 1.4)) * size.height * 0.72)
                    .animation(.easeInOut(duration: 1.4 + SkyPainter.rand(i, 6) * 2.2)
                        .repeatForever(autoreverses: true)
                        .delay(SkyPainter.rand(i, 10) * 2), value: on)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .onAppear { on = true }
    }
}

private struct SunGlowLayer: View {
    let category: WeatherStyle.Category
    let phase: WeatherBackgroundView.Phase
    let size: CGSize
    @State private var breathe = false

    var body: some View {
        let heavy = category == .rain || category == .thunder
            || category == .overcast || category == .fog
        if !heavy {
            let center = phase == .twilight
                ? CGPoint(x: size.width * 0.76, y: size.height * 0.34)
                : CGPoint(x: size.width * 0.76, y: size.height * 0.16)
            let radius = size.width * 0.55
            Circle()
                .fill(RadialGradient(
                    colors: [Color(red: 1, green: 0.85, blue: 0.55)
                                .opacity(phase == .twilight ? 0.30 : 0.22),
                             Color.clear],
                    center: .center, startRadius: 0, endRadius: radius))
                .frame(width: radius * 2, height: radius * 2)
                .scaleEffect(breathe ? 1.10 : 0.94)
                .opacity(breathe ? 1 : 0.75)
                .position(center)
                .animation(.easeInOut(duration: 6.5).repeatForever(autoreverses: true),
                           value: breathe)
                .onAppear { breathe = true }
        }
    }
}

private struct LightningLayer: View {
    @State private var flash = false

    var body: some View {
        Color.white
            .opacity(flash ? 0.10 : 0)
            .animation(.easeInOut(duration: 0.09)
                .repeatForever(autoreverses: true)
                .delay(3.4), value: flash)
            .onAppear { flash = true }
    }
}

private enum ParticleSprite {
    private static var cache: [String: UIImage] = [:]
    private static let lock = NSLock()

    static func rain(heavy: Bool, near: Bool) -> UIImage {
        cached("rain-\(heavy)-\(near)") {
            let tile = near ? CGSize(width: 300, height: 600)
                            : CGSize(width: 260, height: 520)
            let count = heavy ? (near ? 70 : 90) : (near ? 48 : 64)
            return render(tile) { cg in
                cg.setLineCap(.round)
                for i in 0..<count {
                    let seed = near ? 900 + i : 800 + i
                    let x = SkyPainter.rand(seed, 2) * Double(tile.width)
                    let y = SkyPainter.rand(seed, 3) * Double(tile.height)
                    let len = (near ? 26 : 15) + SkyPainter.rand(seed, 4) * (near ? 22 : 14)
                    let alpha = (near ? 0.28 : 0.16) + SkyPainter.rand(seed, 5) * 0.22
                    cg.setStrokeColor(UIColor(red: 0.82, green: 0.90, blue: 1,
                                              alpha: alpha).cgColor)
                    cg.setLineWidth(near ? 1.5 : 1.0)
                    for dx in [-tile.width, 0, tile.width] {
                        for dy in [-tile.height, 0, tile.height] {
                            cg.move(to: CGPoint(x: x + dx, y: y + dy))
                            cg.addLine(to: CGPoint(x: x + dx - len * 0.14,
                                                   y: y + dy + len))
                        }
                    }
                    cg.strokePath()
                }
            }
        }
    }

    static func snow(near: Bool) -> UIImage {
        cached("snow-\(near)") {
            let tile = near ? CGSize(width: 360, height: 720)
                            : CGSize(width: 320, height: 640)
            let count = near ? 42 : 64
            return render(tile) { cg in
                for i in 0..<count {
                    let seed = near ? 1200 + i : 1100 + i
                    let x = SkyPainter.rand(seed, 2) * Double(tile.width)
                    let y = SkyPainter.rand(seed, 3) * Double(tile.height)
                    let r = (near ? 2.2 : 1.1) + SkyPainter.rand(seed, 4) * (near ? 2.4 : 1.3)
                    let alpha = (near ? 0.55 : 0.35) + SkyPainter.rand(seed, 5) * 0.35
                    cg.setFillColor(UIColor.white.withAlphaComponent(alpha).cgColor)
                    for dx in [-tile.width, 0, tile.width] {
                        for dy in [-tile.height, 0, tile.height] {
                            cg.fillEllipse(in: CGRect(x: x + dx - r, y: y + dy - r,
                                                      width: r * 2, height: r * 2))
                        }
                    }
                }
            }
        }
    }

    private static func cached(_ key: String, _ make: () -> UIImage) -> UIImage {
        lock.lock()
        defer { lock.unlock() }
        if let hit = cache[key] { return hit }
        let image = make()
        cache[key] = image
        return image
    }

    private static func render(_ size: CGSize,
                               _ draw: (CGContext) -> Void) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { draw($0.cgContext) }
    }

    static func tiled(_ tileImage: UIImage, tile: CGSize, screen: CGSize) -> UIImage {
        let key = "tiled-\(Int(tile.width))x\(Int(tile.height))-\(Int(screen.width))x\(Int(screen.height))-\(ObjectIdentifier(tileImage).hashValue)"
        return cached(key) {
            let size = CGSize(width: screen.width + tile.width * 2,
                              height: screen.height + tile.height * 2)
            let renderer = UIGraphicsImageRenderer(size: size)
            return renderer.image { ctx in
                var y: CGFloat = 0
                while y < size.height {
                    var x: CGFloat = 0
                    while x < size.width {
                        tileImage.draw(in: CGRect(x: x, y: y,
                                                  width: tile.width, height: tile.height))
                        x += tile.width
                    }
                    y += tile.height
                }
                _ = ctx
            }
        }
    }
}

private enum CloudSprite {
    private static var cache: [String: UIImage] = [:]
    private static let lock = NSLock()

    static func image(tint: UIColor) -> Image { Image(uiImage: uiImage(tint: tint)) }

    static func uiImage(tint: UIColor) -> UIImage {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        _ = tint.getRed(&r, green: &g, blue: &b, alpha: &a)
        let key = "\(Int(r * 255))-\(Int(g * 255))-\(Int(b * 255))"
        lock.lock()
        defer { lock.unlock() }
        if let cached = cache[key] { return cached }

        let size = CGSize(width: 420, height: 176)
        let renderer = UIGraphicsImageRenderer(size: size)
        let uiImage = renderer.image { rendererContext in
            let cg = rendererContext.cgContext
            let puffs: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
                (0.24, 0.62, 0.30, 0.52),
                (0.40, 0.48, 0.36, 0.66),
                (0.58, 0.42, 0.40, 0.74),
                (0.74, 0.54, 0.34, 0.58),
                (0.50, 0.66, 0.52, 0.52),
            ]
            let shadow = UIColor(red: 0.32, green: 0.42, blue: 0.62, alpha: 1)
            for (cx, cy, w, h) in puffs {
                let rect = CGRect(x: (cx - w / 2) * size.width,
                                  y: (cy - h / 2 + 0.07) * size.height,
                                  width: w * size.width,
                                  height: h * size.height)
                drawSoftEllipse(cg: cg, rect: rect, tint: shadow)
            }
            for (cx, cy, w, h) in puffs {
                let rect = CGRect(x: (cx - w / 2) * size.width,
                                  y: (cy - h / 2) * size.height,
                                  width: w * size.width,
                                  height: h * size.height)
                drawSoftEllipse(cg: cg, rect: rect, tint: tint)
            }
            for (cx, cy, w, h) in puffs.prefix(3) {
                let rect = CGRect(x: (cx - w * 0.32) * size.width,
                                  y: (cy - h * 0.62) * size.height,
                                  width: w * 0.64 * size.width,
                                  height: h * 0.55 * size.height)
                drawSoftEllipse(cg: cg, rect: rect, tint: UIColor.white)
            }
        }
        cache[key] = uiImage
        return uiImage
    }

    private static func drawSoftEllipse(cg: CGContext, rect: CGRect, tint: UIColor) {
        let colors = [
            tint.withAlphaComponent(0.85).cgColor,
            tint.withAlphaComponent(0.42).cgColor,
            tint.withAlphaComponent(0).cgColor,
        ] as CFArray
        let locations: [CGFloat] = [0, 0.55, 1]
        guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                        colors: colors,
                                        locations: locations) else { return }
        cg.saveGState()
        cg.translateBy(x: rect.midX, y: rect.midY)
        cg.scaleBy(x: 1, y: rect.height / rect.width)
        cg.translateBy(x: -rect.midX, y: -rect.midY)
        cg.drawRadialGradient(
            gradient,
            startCenter: CGPoint(x: rect.midX, y: rect.midY), startRadius: 0,
            endCenter: CGPoint(x: rect.midX, y: rect.midY), endRadius: rect.width / 2,
            options: [])
        cg.restoreGState()
    }
}

struct CardAppear: ViewModifier {
    let index: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Bool

    private static var playedIndices: Set<Int> = []

    init(index: Int) {
        self.index = index
        _shown = State(initialValue: Self.playedIndices.contains(index))
    }

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 16)
            .scaleEffect(shown ? 1 : 0.985, anchor: .top)
            .onAppear {
                guard !shown else { return }
                Self.playedIndices.insert(index)
                if reduceMotion {
                    shown = true
                } else {
                    withAnimation(.spring(response: 0.55, dampingFraction: 0.90)
                        .delay(Double(min(index, 5)) * 0.05)) {
                        shown = true
                    }
                }
            }
    }
}

extension View {
    func cardAppear(_ index: Int) -> some View {
        modifier(CardAppear(index: index))
    }
}

enum Haptics {
    private static let impact = UIImpactFeedbackGenerator(style: .light)
    private static let notification = UINotificationFeedbackGenerator()
    static func tap() {
        guard SharedStore.hapticsEnabled else { return }
        impact.prepare()
        impact.impactOccurred()
    }
    static func success() {
        guard SharedStore.hapticsEnabled else { return }
        notification.prepare()
        notification.notificationOccurred(.success)
    }
}
