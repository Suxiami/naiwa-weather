import SwiftUI

/// 逐小时温度折线（带各源范围带）+ 降雨概率柱，纯 Path 画，不引第三方库。
struct HourlyChartView: View {
    let hours: [HourlyWeather]
    let utcOffsetSeconds: Int?
    var onSelect: (HourlyWeather) -> Void = { _ in }
    @State private var scrubIndex: Int?

    var body: some View {
        let pts = Array(hours.prefix(24)).filter { $0.temp != nil }
        if pts.count < 2 {
            Text("暂无曲线数据").font(.subheadline).foregroundStyle(.white.opacity(0.8))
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
                                .font(.caption2).foregroundStyle(.white.opacity(0.65))
                            if i != 23 { Spacer() }
                        }
                    }
                }
            }
        }
    }

    private func chart(pts: [HourlyWeather], size: CGSize) -> some View {
        let temps = pts.compactMap(\.temp)
        let lo = (temps.min() ?? 0) - 1.5
        let hi = (temps.max() ?? 1) + 1.5
        let w = size.width, h = size.height
        let stepX = w / CGFloat(max(pts.count - 1, 1))
        func point(_ i: Int, _ v: Double) -> CGPoint {
            CGPoint(x: CGFloat(i) * stepX, y: h - CGFloat((v - lo) / max(hi - lo, 0.1)) * (h - 34) - 20)
        }
        return ZStack {
            // 降雨概率柱
            ForEach(pts.indices, id: \.self) { i in
                if let p = pts[i].rainProb, p > 0 {
                    let bh = CGFloat(p / 100) * (h - 40)
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color(red: 0.45, green: 0.75, blue: 1.0).opacity(0.45))
                        .frame(width: max(stepX * 0.55, 3), height: bh)
                        .position(x: CGFloat(i) * stepX, y: h - bh / 2)
                }
            }
            // 各源范围带
            Path { path in
                var started = false
                for (i, pt) in pts.enumerated() {
                    guard let r = pt.tempRange, r.count == 2 else { continue }
                    let p = point(i, r[1])
                    if started { path.addLine(to: p) } else { path.move(to: p); started = true }
                }
                for (i, pt) in pts.enumerated().reversed() {
                    guard let r = pt.tempRange, r.count == 2 else { continue }
                    path.addLine(to: point(i, r[0]))
                }
                path.closeSubpath()
            }
            .fill(Color.white.opacity(0.14))
            // 温度线（平滑）
            Path { path in
                let points = pts.enumerated().map { point($0.offset, $0.element.temp ?? lo) }
                path.move(to: points[0])
                for i in 1..<points.count {
                    let mid = CGPoint(x: (points[i - 1].x + points[i].x) / 2,
                                      y: (points[i - 1].y + points[i].y) / 2)
                    path.addQuadCurve(to: mid, control: points[i - 1])
                    if i == points.count - 1 {
                        path.addQuadCurve(to: points[i], control: mid)
                    }
                }
            }
            .stroke(
                LinearGradient(colors: [.cyan, .yellow, .orange], startPoint: .leading, endPoint: .trailing),
                style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
            )
            // 点 + 温度标注（每 3 小时）
            ForEach(pts.indices, id: \.self) { i in
                let p = point(i, pts[i].temp ?? lo)
                Circle().fill(.white).frame(width: 5, height: 5).position(p)
                if i % 3 == 0 {
                    Text(WeatherFormat.temp(pts[i].temp))
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.white)
                        .position(x: p.x, y: p.y - 13)
                }
            }
            // scrub 指示线 + 气泡
            if let i = scrubIndex, pts.indices.contains(i) {
                let p = point(i, pts[i].temp ?? lo)
                Path { path in
                    path.move(to: CGPoint(x: p.x, y: 0))
                    path.addLine(to: CGPoint(x: p.x, y: h))
                }
                .stroke(Color.white.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                Circle().fill(.white).frame(width: 9, height: 9)
                    .overlay(Circle().stroke(Color.cyan, lineWidth: 2))
                    .position(p)
                Text("\(WeatherFormat.hourLabel(unixTime: pts[i].time, utcOffsetSeconds: utcOffsetSeconds)) \(WeatherFormat.temp(pts[i].temp))\((pts[i].rainProb ?? 0) > 0 ? " 💧" + WeatherFormat.percent(pts[i].rainProb) : "")")
                    .font(.caption2.weight(.bold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Color.black.opacity(0.45), in: Capsule())
                    .position(x: min(max(p.x, 44), w - 44), y: 12)
            }
            // 点按开详情，拖动 scrub 看数值
            Color.clear
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let i = Int((value.location.x / max(stepX, 1)).rounded())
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
}

/// 分钟降水柱状图（未来两小时，每 5 分钟一根）。
struct MinutelyChartView: View {
    let points: [MinutelyPoint]
    let utcOffsetSeconds: Int?

    var body: some View {
        let maxV = max(points.compactMap(\.precip).max() ?? 0, 0.5)
        VStack(spacing: 6) {
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(points) { pt in
                    let v = pt.precip ?? 0
                    RoundedRectangle(cornerRadius: 2)
                        .fill(v > 0 ? Color(red: 0.45, green: 0.78, blue: 1.0) : Color.white.opacity(0.18))
                        .frame(height: max(CGFloat(v / maxV) * 56, 3))
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 60, alignment: .bottom)
            HStack {
                Text("现在")
                Spacer()
                Text("+1小时")
                Spacer()
                Text("+2小时")
            }
            .font(.caption2)
            .foregroundStyle(.white.opacity(0.65))
        }
    }
}

/// 日出日落弧线：太阳沿弧线走，夜间显示月亮位置和下次日出。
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
                    // 地平线
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: h - 6))
                        p.addLine(to: CGPoint(x: w, y: h - 6))
                    }
                    .stroke(Color.white.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    // 弧线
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
                        // 二次贝塞尔点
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
                            .shadow(color: (isDay ? Color.yellow : Color.blue).opacity(0.7), radius: 8)
                            .position(x: x, y: y)
                    }
                }
            }
            .frame(height: 92)
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Label("日出", systemImage: "sunrise.fill").font(.caption).foregroundStyle(.white.opacity(0.75))
                    Text(WeatherFormat.timeLabel(iso8601: today?.sunrise, utcOffsetSeconds: utcOffsetSeconds) ?? "--")
                        .font(.headline.monospacedDigit()).foregroundStyle(.white)
                }
                Spacer()
                if let phase = today?.moonPhase {
                    VStack(spacing: 1) {
                        Text(moonPhaseName(phase)).font(.caption).foregroundStyle(.white.opacity(0.75))
                        Text("\(WeatherFormat.timeLabel(iso8601: today?.moonrise, utcOffsetSeconds: utcOffsetSeconds) ?? "--") 月升")
                            .font(.subheadline.monospacedDigit()).foregroundStyle(.white)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    Label("日落", systemImage: "sunset.fill").font(.caption).foregroundStyle(.white.opacity(0.75))
                    Text(WeatherFormat.timeLabel(iso8601: today?.sunset, utcOffsetSeconds: utcOffsetSeconds) ?? "--")
                        .font(.headline.monospacedDigit()).foregroundStyle(.white)
                }
            }
        }
    }

    private func moonPhaseName(_ phase: String) -> String {
        switch phase {
        case "new": return "🌑 新月"
        case "waxing-crescent": return "🌒 娥眉月"
        case "first-quarter": return "🌓 上弦月"
        case "waxing-gibbous": return "🌔 盈凸月"
        case "full": return "🌕 满月"
        case "waning-gibbous": return "🌖 亏凸月"
        case "last-quarter": return "🌗 下弦月"
        case "waning-crescent": return "🌘 残月"
        default: return "月相"
        }
    }
}

/// 风向罗盘
struct WindCompassView: View {
    let degree: Double?
    let scale: Double?
    let gustKmh: Double?

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                Circle().stroke(Color.white.opacity(0.3), lineWidth: 1.5)
                ForEach(0..<8, id: \.self) { i in
                    Text(["北", "东北", "东", "东南", "南", "西南", "西", "西北"][i])
                        .font(.caption2.weight(i % 2 == 0 ? .bold : .regular))
                        .foregroundStyle(.white.opacity(i == 0 ? 1 : 0.65))
                        .offset(y: -34)
                        .rotationEffect(.degrees(Double(i) * 45))
                }
                Image(systemName: "location.north.fill")
                    .font(.title3)
                    .foregroundStyle(.cyan)
                    .rotationEffect(.degrees((degree ?? 0) + 180))
                    .animation(.spring(response: 0.8, dampingFraction: 0.7), value: degree)
                Circle().fill(.white).frame(width: 6, height: 6)
            }
            .frame(width: 92, height: 92)
            VStack(alignment: .leading, spacing: 5) {
                Text(WeatherFormat.windDirectionName(degree: degree))
                    .font(.title3.weight(.semibold)).foregroundStyle(.white)
                if let scale {
                    Text("\(Int(scale)) 级风").font(.subheadline).foregroundStyle(.white.opacity(0.85))
                }
                if let gustKmh {
                    Text("阵风 \(WeatherFormat.wind(gustKmh))").font(.subheadline).foregroundStyle(.white.opacity(0.85))
                }
            }
            Spacer()
        }
    }
}

/// AQI 环形仪表
struct AQIGaugeView: View {
    let aqi: Double

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.2), lineWidth: 9)
            Circle()
                .trim(from: 0, to: min(aqi / 300, 1))
                .stroke(color, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.spring(response: 0.9, dampingFraction: 0.8), value: aqi)
            VStack(spacing: 0) {
                Text("\(Int(aqi.rounded()))")
                    .font(.title.weight(.bold).monospacedDigit()).foregroundStyle(.white)
                Text("AQI").font(.caption2).foregroundStyle(.white.opacity(0.7))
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
