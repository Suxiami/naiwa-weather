import SwiftUI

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
                        .fill(pt.precip == nil ? Color.primary.opacity(0.06)
                              : (v > 0 ? Color(red: 0.45, green: 0.78, blue: 1.0) : Color.primary.opacity(0.18)))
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
                Text("+\(max(points.count * 5 / 60, 0))小时")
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
                        .fill(pt.aqi == nil ? Color.primary.opacity(0.06)
                              : Self.color(aqi: v).opacity(0.85))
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
        WeatherStyle.aqiColor(aqi)
    }
}

struct SunArcView: View {
    let today: DailyWeather?
    let utcOffsetSeconds: Int?
    var showsLabels: Bool = true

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
            if showsLabels {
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
                    let angle = Double(i) * 45 * Double.pi / 180
                    Text(["北", "东北", "东", "东南", "南", "西南", "西", "西北"][i])
                        .font(.caption2.weight(i % 2 == 0 ? .bold : .regular))
                        .foregroundStyle(Color.primary.opacity(i == 0 ? 1 : 0.65))
                        .offset(x: CGFloat(sin(angle)) * 34, y: -CGFloat(cos(angle)) * 34)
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

    private var color: Color { WeatherStyle.aqiColor(aqi) }
}
