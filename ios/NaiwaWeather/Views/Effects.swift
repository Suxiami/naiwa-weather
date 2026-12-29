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

    private var isFrozen: Bool {
        paused || scenePhase != .active
    }


    private var frameInterval: Double {
        switch category {
        case .rain, .thunder, .snow: return 1 / 30
        default: return 1 / 15
        }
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
                if motionEnabled {
                    TimelineView(.animation(minimumInterval: frameInterval,
                                            paused: isFrozen)) { timeline in
                        Canvas { context, size in
                            let t = timeline.date.timeIntervalSinceReferenceDate
                                .truncatingRemainder(dividingBy: 100_000)
                            DynamicSky.draw(context: &context, size: size, t: t,
                                            category: category, phase: phase,
                                            condition: condition)
                        }
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }
}


struct WeatherBackgroundLayer: View {
    @ObservedObject var activity: ScrollActivity
    let condition: String?
    let phase: WeatherBackgroundView.Phase
    var temperature: Double? = nil
    let animated: Bool

    var body: some View {
        WeatherBackgroundView(condition: condition,
                              phase: phase,
                              temperature: temperature,
                              animated: animated,
                              paused: activity.isScrolling)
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
            DynamicSky.drawClouds(context: &context, size: size, t: 40,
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
            if !heavy {
                drawSun(context: &context, size: size,
                        center: CGPoint(x: size.width * 0.82, y: size.height * 0.15),
                        radius: 30,
                        strength: category == .clear ? 1 : 0.5)
            }
        case .twilight:
            if !heavy {
                drawSun(context: &context, size: size,
                        center: CGPoint(x: size.width * 0.80, y: size.height * 0.32),
                        radius: 36, strength: 0.85)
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
        softCircle(context: &context, center: center, radius: radius * 6.5,
                   color: rgb(255, 206, 110), alpha: 0.28 * strength)
        softCircle(context: &context, center: center, radius: radius * 3.0,
                   color: rgb(255, 222, 140), alpha: 0.38 * strength)
        let disc = CGRect(x: center.x - radius, y: center.y - radius,
                          width: radius * 2, height: radius * 2)
        context.fill(
            Path(ellipseIn: disc),
            with: .radialGradient(
                Gradient(colors: [rgb(255, 254, 240),
                                  rgb(255, 238, 178),
                                  rgb(255, 214, 120)]),
                center: center, startRadius: 0, endRadius: radius))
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


private enum DynamicSky {
    static func draw(context: inout GraphicsContext, size: CGSize, t: Double,
                     category: WeatherStyle.Category,
                     phase: WeatherBackgroundView.Phase,
                     condition: String?) {
        if phase == .night, category == .clear {
            drawTwinkle(context: &context, size: size, t: t)
        }
        drawClouds(context: &context, size: size, t: t, category: category, phase: phase)
        switch category {
        case .rain, .thunder:
            drawRain(context: &context, size: size, t: t, condition: condition)
            if category == .thunder {
                drawLightning(context: &context, size: size, t: t)
            }
        case .snow:
            drawSnow(context: &context, size: size, t: t)
        case .fog:
            drawFog(context: &context, size: size, t: t, phase: phase)
        default:
            break
        }
    }


    private static func drawTwinkle(context: inout GraphicsContext, size: CGSize, t: Double) {
        for i in stride(from: 0, to: 90, by: 3) {
            let x = SkyPainter.rand(i, 2) * Double(size.width)
            let y = pow(SkyPainter.rand(i, 3), 1.4) * Double(size.height) * 0.72
            let twinkle = 0.5 + 0.5 * sin(t * (0.6 + SkyPainter.rand(i, 6) * 1.2)
                                          + Double(i) * 1.7)
            let r = 0.5 + SkyPainter.rand(i, 4) * 0.9
            context.fill(
                Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                with: .color(Color.white.opacity(0.35 * twinkle)))
        }
    }


    static func cloudTint(category: WeatherStyle.Category,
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

    static func drawClouds(context: inout GraphicsContext, size: CGSize, t: Double,
                           category: WeatherStyle.Category,
                           phase: WeatherBackgroundView.Phase) {
        let sprite = CloudSprite.image(tint: cloudTint(category: category, phase: phase))
        switch category {
        case .clear, .unknown:
            cloudLayer(context: &context, size: size, t: t, sprite: sprite, seed: 100,
                       count: 3, yRange: 0.04...0.28,
                       widthRange: 240...400, speed: 4,
                       alpha: phase == .night ? 0.08 : 0.16)
        case .partly:
            cloudLayer(context: &context, size: size, t: t, sprite: sprite, seed: 200,
                       count: 4, yRange: 0.03...0.32,
                       widthRange: 220...360, speed: 5,
                       alpha: phase == .night ? 0.22 : 0.30)
            cloudLayer(context: &context, size: size, t: t, sprite: sprite, seed: 300,
                       count: 3, yRange: 0.12...0.46,
                       widthRange: 340...560, speed: 10,
                       alpha: phase == .night ? 0.18 : 0.24)
        case .overcast, .fog:
            cloudLayer(context: &context, size: size, t: t, sprite: sprite, seed: 400,
                       count: 6, yRange: -0.02...0.38,
                       widthRange: 320...580, speed: 6,
                       alpha: phase == .night ? 0.20 : 0.38)
            cloudLayer(context: &context, size: size, t: t, sprite: sprite, seed: 500,
                       count: 4, yRange: 0.18...0.56,
                       widthRange: 420...680, speed: 11,
                       alpha: phase == .night ? 0.14 : 0.28)
        case .rain, .thunder, .snow:
            cloudLayer(context: &context, size: size, t: t, sprite: sprite, seed: 600,
                       count: 7, yRange: -0.06...0.20,
                       widthRange: 360...640, speed: 8,
                       alpha: phase == .night ? 0.28 : 0.46)
            cloudLayer(context: &context, size: size, t: t, sprite: sprite, seed: 700,
                       count: 3, yRange: 0.22...0.50,
                       widthRange: 340...560, speed: 13,
                       alpha: phase == .night ? 0.12 : 0.22)
        }
    }

    private static func cloudLayer(context: inout GraphicsContext, size: CGSize, t: Double,
                                   sprite: Image, seed: Int, count: Int,
                                   yRange: ClosedRange<Double>,
                                   widthRange: ClosedRange<Double>,
                                   speed: Double, alpha: Double) {
        for i in 0..<count {
            let id = seed + i
            let w = widthRange.lowerBound
                + SkyPainter.rand(id, 4) * (widthRange.upperBound - widthRange.lowerBound)
            let travel = Double(size.width) + w * 1.4
            let x = SkyPainter.wrap(
                SkyPainter.rand(id, 2) * travel + t * speed * (0.7 + SkyPainter.rand(id, 1) * 0.7),
                travel) - w * 0.7
            let y = Double(size.height)
                * (yRange.lowerBound
                   + SkyPainter.rand(id, 3) * (yRange.upperBound - yRange.lowerBound))
            let h = w * 0.42
            var ctx = context
            ctx.opacity = alpha * (0.7 + SkyPainter.rand(id, 5) * 0.5)
            ctx.draw(sprite, in: CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h))
        }
    }


    private static func drawRain(context: inout GraphicsContext, size: CGSize, t: Double,
                                 condition: String?) {
        let heavy = condition?.contains("大") == true
            || condition?.contains("暴") == true
        let count = heavy ? 180 : 130
        for i in 0..<count {
            let layer = i % 3
            let speed = 620 + Double(layer) * 220 + SkyPainter.rand(i, 1) * 260
            let x0 = SkyPainter.rand(i, 2) * Double(size.width + 160) - 80
            let y = SkyPainter.wrap(
                SkyPainter.rand(i, 3) * Double(size.height) + t * speed,
                Double(size.height) + 60) - 30
            let len = 11 + Double(layer) * 7 + SkyPainter.rand(i, 4) * 11
            var drop = Path()
            drop.move(to: CGPoint(x: x0, y: y))
            drop.addLine(to: CGPoint(x: x0 - len * 0.14, y: y + len))
            let alpha = 0.10 + Double(layer) * 0.09 + SkyPainter.rand(i, 5) * 0.14
            context.stroke(drop,
                           with: .color(SkyPainter.rgb(208, 230, 255).opacity(alpha)),
                           style: StrokeStyle(lineWidth: 0.7 + Double(layer) * 0.4,
                                              lineCap: .round))
        }
    }


    private static func drawLightning(context: inout GraphicsContext, size: CGSize, t: Double) {
        let cycle = 7.3
        let phase = t.truncatingRemainder(dividingBy: cycle)
        guard phase < 0.30 else { return }
        let strength: Double
        switch phase {
        case ..<0.07: strength = 1
        case ..<0.13: strength = 0.25
        case ..<0.21: strength = 0.85
        default: strength = max(0, 1 - (phase - 0.21) / 0.09)
        }
        context.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .color(Color.white.opacity(0.13 * strength)))
    }


    private static func drawSnow(context: inout GraphicsContext, size: CGSize, t: Double) {
        for i in 0..<120 {
            let layer = i % 3
            let speed = 24 + Double(layer) * 22 + SkyPainter.rand(i, 1) * 32
            let sway = sin(t * (0.5 + SkyPainter.rand(i, 6) * 0.8) + Double(i) * 1.3)
                * (10 + Double(layer) * 9)
            let x = SkyPainter.rand(i, 2) * Double(size.width) + sway
            let y = SkyPainter.wrap(
                SkyPainter.rand(i, 3) * Double(size.height) + t * speed,
                Double(size.height) + 30) - 15
            let r = 1.0 + Double(layer) * 1.1 + SkyPainter.rand(i, 4) * 1.4
            let alpha = 0.30 + Double(layer) * 0.20 + SkyPainter.rand(i, 5) * 0.26
            context.fill(
                Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                with: .color(Color.white.opacity(alpha)))
        }
    }


    private static func drawFog(context: inout GraphicsContext, size: CGSize, t: Double,
                                phase: WeatherBackgroundView.Phase) {
        let tint = phase == .night
            ? UIColor(red: 0.75, green: 0.80, blue: 0.90, alpha: 1)
            : UIColor.white
        let sprite = CloudSprite.image(tint: tint)
        for i in 0..<7 {
            let direction: Double = i % 2 == 0 ? 1 : -1
            let w = 520 + SkyPainter.rand(i, 51) * 420
            let h = 90 + SkyPainter.rand(i, 52) * 70
            let travel = Double(size.width) + w
            let moved = SkyPainter.rand(i, 53) * travel
                + direction * t * (6 + SkyPainter.rand(i, 54) * 9)
            let x = SkyPainter.wrap(moved, travel) - w / 2
            let y = Double(size.height) * (0.16 + Double(i) * 0.11)
                + sin(t * 0.12 + Double(i) * 1.8) * 8
            var ctx = context
            ctx.opacity = 0.10 + SkyPainter.rand(i, 55) * 0.08
            ctx.draw(sprite, in: CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h))
        }
    }
}


private enum CloudSprite {
    private static var cache: [String: Image] = [:]
    private static let lock = NSLock()

    static func image(tint: UIColor) -> Image {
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
        let image = Image(uiImage: uiImage)
        cache[key] = image
        return image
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
