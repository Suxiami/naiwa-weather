import SwiftUI

struct HourlyChartView: View {
    let hours: [HourlyWeather]
    let utcOffsetSeconds: Int?
    var onSelect: (HourlyWeather) -> Void = { _ in }
    @State private var scrubIndex: Int?
    @State private var drawProgress: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let pts = Array(hours.prefix(24)).filter { $0.temp != nil }
        if pts.count < 2 {
            Text("暂无曲线数据").font(.subheadline).foregroundStyle(Color.primary.opacity(0.8))
        } else {
            VStack(spacing: 4) {
                GeometryReader { geo in
                    chart(pts: pts, size: geo.size)
                }
                .frame(height: 120)
                HStack {
                    ForEach([0, 6, 12, 18, 23], id: \.self) { i in
                        if i < pts.count {
                            Text(WeatherFormat.hourLabel(unixTime: pts[i].time, utcOffsetSeconds: utcOffsetSeconds))
                                .font(.caption2).foregroundStyle(Color.primary.opacity(0.65))
                            if i != 23 { Spacer() }
                        }
                    }
                }
            }
        }
    }

    private func chart(pts: [HourlyWeather], size: CGSize) -> some View {
        let stepX = (size.width - HourlyChartBase.insetX * 2) / CGFloat(max(pts.count - 1, 1))
        return ZStack {
            HourlyChartBase(pts: pts)
                .equatable()
                .mask(alignment: .leading) {
                    Rectangle().frame(width: max(size.width * drawProgress, 0))
                }
                .onAppear {
                    if reduceMotion { drawProgress = 1 }
                    else {
                        withAnimation(.easeOut(duration: 0.9)) { drawProgress = 1 }
                    }
                }
            scrubOverlay(pts: pts, size: size, stepX: stepX)
            Color.clear
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let i = Int(((value.location.x - HourlyChartBase.insetX) / max(stepX, 1)).rounded())
                            let clamped = min(max(i, 0), pts.count - 1)
                            if scrubIndex != clamped {
                                scrubIndex = clamped
                                Haptics.tap()
                            }
                        }
                        .onEnded { value in
                            let moved = abs(value.translation.width) + abs(value.translation.height)
                            if moved < 8, let i = scrubIndex {
                                onSelect(pts[i])
                            }
                            scrubIndex = nil
                        }
                )
        }
    }

    @ViewBuilder
    private func scrubOverlay(pts: [HourlyWeather], size: CGSize, stepX: CGFloat) -> some View {
        if let i = scrubIndex, pts.indices.contains(i) {
            let temps = pts.compactMap(\.temp)
            let lo = (temps.min() ?? 0) - 1.5
            let hi = (temps.max() ?? 1) + 1.5
            let p = HourlyChartBase.point(i, pts[i].temp ?? lo, lo: lo, hi: hi,
                                          width: size.width, height: size.height,
                                          count: pts.count)
            Path { path in
                path.move(to: CGPoint(x: p.x, y: 0))
                path.addLine(to: CGPoint(x: p.x, y: size.height))
            }
            .stroke(Color.primary.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            Circle().fill(Color.primary).frame(width: 9, height: 9)
                .overlay(Circle().stroke(Color.cyan, lineWidth: 2))
                .position(p)
            Text("\(WeatherFormat.hourLabel(unixTime: pts[i].time, utcOffsetSeconds: utcOffsetSeconds)) \(WeatherFormat.temp(pts[i].temp))\((pts[i].rainProb ?? 0) > 0 ? " 雨" + WeatherFormat.percent(pts[i].rainProb) : "")\((pts[i].precipMm ?? 0) >= 0.1 ? " " + WeatherFormat.precipMm(pts[i].precipMm) : "")")
                .font(.caption2.weight(.bold).monospacedDigit())
                .foregroundStyle(Color.primary)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(WTheme.card, in: Capsule())
                .overlay(Capsule().strokeBorder(WTheme.line, lineWidth: 0.7))
                .shadow(color: Color.black.opacity(0.12), radius: 8, y: 3)
                .position(x: min(max(p.x, 44), size.width - 44), y: 12)
        }
    }
}

private struct HourlyChartBase: View, Equatable {
    let pts: [HourlyWeather]

    static let insetX: CGFloat = 16

    static func point(_ i: Int, _ v: Double, lo: Double, hi: Double,
                      width: CGFloat, height: CGFloat, count: Int) -> CGPoint {
        let stepX = (width - insetX * 2) / CGFloat(max(count - 1, 1))
        return CGPoint(x: insetX + CGFloat(i) * stepX,
                       y: height - CGFloat((v - lo) / max(hi - lo, 0.1)) * (height - 34) - 20)
    }

    var body: some View {
        Canvas { context, size in
            draw(context: &context, size: size)
        }
    }

    private func draw(context: inout GraphicsContext, size: CGSize) {
        let temps = pts.compactMap(\.temp)
        let lo = (temps.min() ?? 0) - 1.5
        let hi = (temps.max() ?? 1) + 1.5
        let w = size.width
        let h = size.height
        let stepX = (w - Self.insetX * 2) / CGFloat(max(pts.count - 1, 1))
        func point(_ i: Int, _ v: Double) -> CGPoint {
            Self.point(i, v, lo: lo, hi: hi, width: w, height: h, count: pts.count)
        }

        for (i, pt) in pts.enumerated() {
            guard let prob = pt.rainProb, prob > 0 else { continue }
            let bh = CGFloat(min(max(prob, 0), 100) / 100) * (h - 40)
            let rect = CGRect(x: Self.insetX + CGFloat(i) * stepX - max(stepX * 0.55, 3) / 2,
                              y: h - bh, width: max(stepX * 0.55, 3), height: bh)
            context.fill(Path(roundedRect: rect, cornerRadius: 2),
                         with: .color(Color(red: 0.45, green: 0.75, blue: 1.0).opacity(0.45)))
        }

        var band = Path()
        var started = false
        for (i, pt) in pts.enumerated() {
            guard let r = pt.tempRange, r.count == 2 else { continue }
            let p = point(i, r[1])
            if started { band.addLine(to: p) } else { band.move(to: p); started = true }
        }
        for (i, pt) in pts.enumerated().reversed() {
            guard let r = pt.tempRange, r.count == 2 else { continue }
            band.addLine(to: point(i, r[0]))
        }
        band.closeSubpath()
        context.fill(band, with: .color(Color.primary.opacity(0.14)))

        let points = pts.enumerated().map { point($0.offset, $0.element.temp ?? lo) }
        if points.count > 1 {
            var line = Path()
            line.move(to: points[0])
            for i in 1..<points.count {
                let mid = CGPoint(x: (points[i - 1].x + points[i].x) / 2,
                                  y: (points[i - 1].y + points[i].y) / 2)
                line.addQuadCurve(to: mid, control: points[i - 1])
                if i == points.count - 1 {
                    line.addQuadCurve(to: points[i], control: mid)
                }
            }
            context.stroke(line, with: .linearGradient(
                Gradient(colors: [.cyan, .yellow, .orange]),
                startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: w, y: 0)),
                style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
        }

        for (i, pt) in pts.enumerated() {
            let p = point(i, pt.temp ?? lo)
            context.fill(Path(ellipseIn: CGRect(x: p.x - 2.5, y: p.y - 2.5,
                                                width: 5, height: 5)),
                         with: .color(Color.primary))
            if i % 3 == 0 {
                let label = Text(WeatherFormat.temp(pt.temp))
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Color.primary)
                context.draw(label, at: CGPoint(x: p.x, y: p.y - 13), anchor: .center)
            }
        }
    }
}

struct MinutelyChartView: View {
    let points: [MinutelyPoint]
    let utcOffsetSeconds: Int?
    @State private var grown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let maxV = max(points.compactMap(\.precip).max() ?? 0, 0.5)
        VStack(spacing: 6) {
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(points) { pt in
                    let v = max(pt.precip ?? 0, 0)
                    RoundedRectangle(cornerRadius: 2)
                        .fill(v > 0 ? Color(red: 0.45, green: 0.78, blue: 1.0) : Color.primary.opacity(0.18))
                        .frame(height: max(CGFloat(v / maxV) * 56 * (grown ? 1 : 0.04), 3))
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 60, alignment: .bottom)
            .onAppear {
                if reduceMotion { grown = true }
                else { withAnimation(WTheme.animSlow) { grown = true } }
            }
            HStack {
                Text("现在")
                Spacer()
                Text("+1小时")
                Spacer()
                Text("+2小时")
            }
            .font(.caption2)
            .foregroundStyle(Color.primary.opacity(0.65))
        }
    }
}

struct AirQualityHourlyView: View {
    let points: [AirQualityHour]
    let utcOffsetSeconds: Int?
    @State private var grown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let pts = Array(points.prefix(24))
        let values = pts.compactMap(\.aqi)
        let maxV = max(values.max() ?? 0, 100)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("未来逐小时 AQI")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.primary.opacity(0.75))
                Spacer()
                if let peak = values.max() {
                    Text("最高 \(Int(peak.rounded()))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Color.primary.opacity(0.75))
                }
            }
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(pts) { pt in
                    let v = max(pt.aqi ?? 0, 0)
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Self.color(aqi: v).opacity(0.85))
                        .frame(height: max(CGFloat(v / maxV) * 48 * (grown ? 1 : 0.04), 3))
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 52, alignment: .bottom)
            .onAppear {
                if reduceMotion { grown = true }
                else { withAnimation(WTheme.animSlow) { grown = true } }
            }
            HStack {
                Text(WeatherFormat.hourLabel(unixTime: pts.first?.time ?? 0,
                                             utcOffsetSeconds: utcOffsetSeconds))
                Spacer()
                if pts.count > 2 {
                    Text(WeatherFormat.hourLabel(unixTime: pts[pts.count / 2].time,
                                                 utcOffsetSeconds: utcOffsetSeconds))
                    Spacer()
                }
                Text(WeatherFormat.hourLabel(unixTime: pts.last?.time ?? 0,
                                             utcOffsetSeconds: utcOffsetSeconds))
            }
            .font(.caption2)
            .foregroundStyle(Color.primary.opacity(0.65))
        }
    }

    private static func color(aqi: Double) -> Color {
        switch aqi {
        case ..<51: return .green
        case ..<101: return .yellow
        case ..<151: return .orange
        case ..<201: return .red
        case ..<301: return .purple
        default: return Color(red: 0.5, green: 0.1, blue: 0.15)
        }
    }
}

struct SunArcView: View {
    let today: DailyWeather?
    let utcOffsetSeconds: Int?

    var body: some View {
        let sunrise = WeatherFormat.parseISO8601(today?.sunrise)
        let sunset = WeatherFormat.parseISO8601(today?.sunset)
        VStack(spacing: 8) {
            GeometryReader { geo in
                let w = geo.size.width, h = geo.size.height
                ZStack {

                    Path { p in
                        p.move(to: CGPoint(x: 0, y: h - 6))
                        p.addLine(to: CGPoint(x: w, y: h - 6))
                    }
                    .stroke(Color.primary.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

                    Path { p in
                        p.move(to: CGPoint(x: 14, y: h - 6))
                        p.addQuadCurve(to: CGPoint(x: w - 14, y: h - 6),
                                       control: CGPoint(x: w / 2, y: -h * 0.55))
                    }
                    .stroke(Color.yellow.opacity(0.55), style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
                    if let sunrise, let sunset {
                        let now = Date()
                        let frac = now.timeIntervalSince(sunrise) / max(sunset.timeIntervalSince(sunrise), 1)
                        let clamped = min(max(frac, 0), 1)

                        let p0 = CGPoint(x: 14, y: h - 6)
                        let p1 = CGPoint(x: w / 2, y: -h * 0.55)
                        let p2 = CGPoint(x: w - 14, y: h - 6)
                        let t = CGFloat(clamped)
                        let x = (1 - t) * (1 - t) * p0.x + 2 * (1 - t) * t * p1.x + t * t * p2.x
                        let y = (1 - t) * (1 - t) * p0.y + 2 * (1 - t) * t * p1.y + t * t * p2.y
                        let isDay = frac >= 0 && frac <= 1
                        Image(systemName: isDay ? "sun.max.fill" : "moon.stars.fill")
                            .font(.title3)
                            .foregroundStyle(isDay ? .yellow : Color(red: 0.85, green: 0.88, blue: 1.0))
                            .position(x: x, y: y)
                    }
                }
            }
            .frame(height: 92)
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Label("日出", systemImage: "sunrise.fill").font(.caption).foregroundStyle(Color.primary.opacity(0.75))
                    Text(WeatherFormat.timeLabel(iso8601: today?.sunrise, utcOffsetSeconds: utcOffsetSeconds) ?? "--")
                        .font(.headline.monospacedDigit()).foregroundStyle(Color.primary)
                }
                Spacer()
                if let phase = today?.moonPhase {
                    VStack(spacing: 1) {
                        Text(moonPhaseName(phase)).font(.caption).foregroundStyle(Color.primary.opacity(0.75))
                        Text("\(WeatherFormat.timeLabel(iso8601: today?.moonrise, utcOffsetSeconds: utcOffsetSeconds) ?? "--") 月升")
                            .font(.subheadline.monospacedDigit()).foregroundStyle(Color.primary)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    Label("日落", systemImage: "sunset.fill").font(.caption).foregroundStyle(Color.primary.opacity(0.75))
                    Text(WeatherFormat.timeLabel(iso8601: today?.sunset, utcOffsetSeconds: utcOffsetSeconds) ?? "--")
                        .font(.headline.monospacedDigit()).foregroundStyle(Color.primary)
                }
            }
        }
    }

    private func moonPhaseName(_ phase: String) -> String {
        switch phase {
        case "new": return "新月"
        case "waxing-crescent": return "娥眉月"
        case "first-quarter": return "上弦月"
        case "waxing-gibbous": return "盈凸月"
        case "full": return "满月"
        case "waning-gibbous": return "亏凸月"
        case "last-quarter": return "下弦月"
        case "waning-crescent": return "残月"
        default: return "月相"
        }
    }
}

struct WindCompassView: View {
    let degree: Double?
    let scale: Double?
    let gustKmh: Double?

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                Circle().stroke(Color.primary.opacity(0.3), lineWidth: 1.5)
                ForEach(0..<8, id: \.self) { i in
                    Text(["北", "东北", "东", "东南", "南", "西南", "西", "西北"][i])
                        .font(.caption2.weight(i % 2 == 0 ? .bold : .regular))
                        .foregroundStyle(Color.primary.opacity(i == 0 ? 1 : 0.65))
                        .offset(y: -34)
                        .rotationEffect(.degrees(Double(i) * 45))
                }
                if let degree, degree.isFinite {
                    Image(systemName: "location.north.fill")
                        .font(.title3)
                        .foregroundStyle(.cyan)
                        .rotationEffect(.degrees(degree + 180))
                        .animation(.spring(response: 0.8, dampingFraction: 0.7), value: degree)
                }
                Circle().fill(Color.primary).frame(width: 6, height: 6)
            }
            .frame(width: 92, height: 92)
            VStack(alignment: .leading, spacing: 5) {
                Text(WeatherFormat.windDirectionName(degree: degree))
                    .font(.title3.weight(.semibold)).foregroundStyle(Color.primary)
                if let scale {
                    Text("\(Int(scale.rounded())) 级风").font(.subheadline).foregroundStyle(Color.primary.opacity(0.85))
                }
                if let gustKmh {
                    Text("阵风 \(WeatherFormat.wind(gustKmh))").font(.subheadline).foregroundStyle(Color.primary.opacity(0.85))
                }
            }
            Spacer()
        }
    }
}

struct AQIGaugeView: View {
    let aqi: Double

    var body: some View {
        ZStack {
            Circle().stroke(Color.primary.opacity(0.2), lineWidth: 9)
            Circle()
                .trim(from: 0, to: min(max(aqi / 300, 0), 1))
                .stroke(color, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.spring(response: 0.9, dampingFraction: 0.8), value: aqi)
            VStack(spacing: 0) {
                Text("\(Int(aqi.rounded()))")
                    .font(.title.weight(.bold).monospacedDigit()).foregroundStyle(Color.primary)
                Text("AQI").font(.caption2).foregroundStyle(Color.primary.opacity(0.7))
            }
        }
        .frame(width: 92, height: 92)
    }

    private var color: Color {
        switch aqi {
        case ..<51: return .green
        case ..<101: return .yellow
        case ..<151: return .orange
        case ..<201: return .red
        case ..<301: return .purple
        default: return Color(red: 0.5, green: 0.1, blue: 0.15)
        }
    }
}
