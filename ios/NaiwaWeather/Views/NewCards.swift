import SwiftUI

// 借鉴彩云的信息组织（功能/排布），界面为自有玻璃卡风格。

// MARK: - 降温/升温提醒（与昨天对比，本地算）

struct TempChangeCard: View {
    let response: WeatherResponse

    var body: some View {
        if let y = response.yesterday, let today = response.daily?.first,
           let tmax = today.tmax, let ymax = y.tmax {
            let diff = tmax - ymax
            if abs(diff) >= 2 {
                GlassCard(cornerRadius: 16) {
                    HStack(spacing: 12) {
                        Image(systemName: diff < 0 ? "thermometer.snowflake" : "thermometer.sun.fill")
                            .font(.title2)
                            .foregroundStyle(diff < 0 ? Color.cyan : Color.orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(diff < 0
                                 ? "今天比昨天冷 \(Int(abs(diff).rounded()))°，注意增减衣物"
                                 : "今天比昨天热 \(Int(diff.rounded()))°，可以少穿点")
                                .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            Text("昨天最高 \(WeatherFormat.temp(ymax)) · 今天最高 \(WeatherFormat.temp(tmax))")
                                .font(.caption).foregroundStyle(.white.opacity(0.75))
                        }
                        Spacer()
                    }
                    .padding(14)
                }
            }
        }
    }
}

// MARK: - 今天 / 明天双卡

struct TodayTomorrowCard: View {
    let response: WeatherResponse
    var onSelect: (DailyWeather) -> Void = { _ in }

    var body: some View {
        let days = Array((response.daily ?? []).prefix(2))
        if days.count == 2 {
            HStack(spacing: 12) {
                dayCard(day: days[0], title: "今天")
                dayCard(day: days[1], title: "明天")
            }
        }
    }

    private func dayCard(day: DailyWeather, title: String) -> some View {
        Button {
            Haptics.tap()
            onSelect(day)
        } label: {
            GlassCard(cornerRadius: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.85))
                        Spacer()
                        Image(systemName: WeatherStyle.symbolName(condition: day.condition, isNight: false))
                            .foregroundStyle(WeatherStyle.symbolColor(condition: day.condition, isNight: false))
                    }
                    Text("\(WeatherFormat.tempValue(day.tmin))°–\(WeatherFormat.temp(day.tmax))")
                        .font(.title2.weight(.semibold).monospacedDigit()).foregroundStyle(.white)
                    Text(day.condition ?? "--").font(.subheadline).foregroundStyle(.white.opacity(0.9))
                    HStack(spacing: 8) {
                        if let aqi = day.aqi {
                            Label("AQI \(Int(aqi.rounded()))", systemImage: "aqi.medium")
                        }
                        if (day.rainProb ?? 0) > 0 {
                            Label(WeatherFormat.percent(day.rainProb), systemImage: "drop.fill")
                        }
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color(red: 0.75, green: 0.9, blue: 1.0))
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 7 天横滑卡

struct DailyScrollCard: View {
    let response: WeatherResponse
    var onSelect: (DailyWeather) -> Void = { _ in }

    var body: some View {
        let days = Array((response.daily ?? []).prefix(7))
        if !days.isEmpty {
            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    CardTitle(text: "未来 7 天", systemImage: "calendar")
                    ScrollView(.horizontal) {
                        HStack(spacing: 10) {
                            ForEach(days.indices, id: \.self) { i in
                                dayColumn(day: days[i], index: i, prev: prevDay(i, days))
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func prevDay(_ i: Int, _ days: [DailyWeather]) -> (tmax: Double?, tmin: Double?) {
        if i > 0 { return (days[i - 1].tmax, days[i - 1].tmin) }
        return (response.yesterday?.tmax, response.yesterday?.tmin)
    }

    private func dayColumn(day: DailyWeather, index: Int, prev: (tmax: Double?, tmin: Double?)) -> some View {
        Button {
            Haptics.tap()
            onSelect(day)
        } label: {
            VStack(spacing: 7) {
                // 9 个子视图接近 ViewBuilder 上限，拆两组降低类型检查负担，UI 不变。
                Group {
                Text(WeatherFormat.weekdayLabel(dateString: day.date, isToday: index == 0))
                    .font(.subheadline.weight(index == 0 ? .bold : .medium)).foregroundStyle(.white)
                Text(WeatherFormat.monthDayLabel(dateString: day.date))
                    .font(.caption2).foregroundStyle(.white.opacity(0.65))
                changeTag(day: day, prev: prev)
                Image(systemName: WeatherStyle.symbolName(condition: day.conditionDay ?? day.condition, isNight: false))
                    .font(.title3)
                    .foregroundStyle(WeatherStyle.symbolColor(condition: day.conditionDay ?? day.condition, isNight: false))
                Text(day.conditionDay ?? day.condition ?? "--")
                    .font(.caption).foregroundStyle(.white.opacity(0.9)).lineLimit(1)
                }
                Group {
                Text("\(WeatherFormat.tempValue(day.tmin))°–\(WeatherFormat.temp(day.tmax))")
                    .font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(.white)
                HStack(spacing: 3) {
                    Image(systemName: "moon.fill").font(.caption2)
                    Text(day.conditionNight ?? "--").font(.caption2).lineLimit(1)
                }
                .foregroundStyle(.white.opacity(0.75))
                if let wind = day.windMaxKmh {
                    Label(WeatherFormat.wind(wind), systemImage: "wind")
                        .font(.caption2.monospacedDigit()).foregroundStyle(.white.opacity(0.75))
                }
                if let aqi = day.aqi {
                    Text("AQI \(Int(aqi.rounded()))")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(aqiColor(aqi).opacity(0.35), in: Capsule())
                        .foregroundStyle(.white)
                }
                }
            }
            .frame(width: 96)
            .padding(.vertical, 12)
            .background(Color.white.opacity(index == 0 ? 0.18 : 0.08),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func changeTag(day: DailyWeather, prev: (tmax: Double?, tmin: Double?)) -> some View {
        if let tmax = day.tmax, let pmax = prev.tmax {
            let diff = tmax - pmax
            if diff >= 2 {
                tag("升温 \(Int(diff.rounded()))°", .orange)
            } else if diff <= -2 {
                tag("降温 \(Int(abs(diff).rounded()))°", .cyan)
            } else {
                tag("平稳", .white.opacity(0.5))
            }
        } else {
            tag("—", .white.opacity(0.5))
        }
    }

    private func tag(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(color.opacity(0.30), in: Capsule())
            .foregroundStyle(.white)
    }

    private func aqiColor(_ aqi: Double) -> Color {
        switch aqi {
        case ..<51: return .green
        case ..<101: return .yellow
        case ..<151: return .orange
        default: return .red
        }
    }
}

// MARK: - 日月之行

struct SunMoonCard: View {
    let response: WeatherResponse

    var body: some View {
        let today = response.daily?.first
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                CardTitle(text: "日月之行", systemImage: "sun.and.horizon.fill")
                SunArcView(today: today, utcOffsetSeconds: response.utcOffsetSeconds)
                Divider().overlay(Color.white.opacity(0.18))
                events(today: today)
                if let glow = glowText(today: today) {
                    Label(glow, systemImage: "camera.fill")
                        .font(.footnote).foregroundStyle(.white.opacity(0.9))
                }
                Divider().overlay(Color.white.opacity(0.18))
                CardTitle(text: "风向风力", systemImage: "wind")
                WindCompassView(degree: response.extras?.windDirDegree,
                                scale: response.extras?.windScale,
                                gustKmh: response.extras?.windGustKmh)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func events(today: DailyWeather?) -> some View {
        let items: [(String, String, String?)] = [
            ("月落", "moonset.fill", today?.moonset),
            ("日出", "sunrise.fill", today?.sunrise),
            ("月出", "moonrise.fill", today?.moonrise),
            ("日落", "sunset.fill", today?.sunset),
        ]
        let sorted = items.sorted {
            (WeatherFormat.parseISO8601($0.2) ?? .distantFuture) < (WeatherFormat.parseISO8601($1.2) ?? .distantFuture)
        }
        return HStack(spacing: 0) {
            ForEach(sorted.indices, id: \.self) { i in
                VStack(spacing: 3) {
                    Image(systemName: sorted[i].1)
                        .foregroundStyle(sorted[i].0.contains("日") ? Color.yellow : Color(red: 0.85, green: 0.88, blue: 1.0))
                    Text(sorted[i].0).font(.caption).foregroundStyle(.white.opacity(0.75))
                    Text(WeatherFormat.timeLabel(iso8601: sorted[i].2, utcOffsetSeconds: response.utcOffsetSeconds) ?? "--")
                        .font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(.white)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    /// 蓝调/金色时刻 + 朝晚霞概率（本地估算：云量适中、湿度不高时概率高）。
    private func glowText(today: DailyWeather?) -> String? {
        guard let sunrise = WeatherFormat.parseISO8601(today?.sunrise),
              let sunset = WeatherFormat.parseISO8601(today?.sunset) else { return nil }
        let fmt = { (d: Date) in
            let f = DateFormatter()
            f.dateFormat = "HH:mm"
            if let off = response.utcOffsetSeconds, let tz = TimeZone(secondsFromGMT: off) { f.timeZone = tz }
            return f.string(from: d)
        }
        let cloud = response.extras?.cloudCover ?? 40
        let humidity = response.current?.humidity ?? 60
        // 云量 20–70 最容易出霞，太晴没云、太阴全遮；湿度低更通透
        let cloudScore = cloud < 20 ? cloud / 20 * 40 : (cloud <= 70 ? 40 + (cloud - 20) / 50 * 45 : max(85 - (cloud - 70) * 2.5, 5))
        let humidityScore = max(0, (90 - humidity) / 90 * 15)
        let prob = Int(min(cloudScore + humidityScore, 95).rounded())
        let isMorning = Date() < sunrise.addingTimeInterval(3600)
        if isMorning {
            return "蓝调 \(fmt(sunrise.addingTimeInterval(-1800)))–\(fmt(sunrise)) · 金色 \(fmt(sunrise))–\(fmt(sunrise.addingTimeInterval(3600))) · 朝霞概率约 \(prob)%（本地估算）"
        }
        return "金色 \(fmt(sunset.addingTimeInterval(-3600)))–\(fmt(sunset)) · 蓝调 \(fmt(sunset))–\(fmt(sunset.addingTimeInterval(1800))) · 晚霞概率约 \(prob)%（本地估算）"
    }
}

// MARK: - 历史月均温（点开才拉，服务端长缓存）

struct HistoryCard: View {
    let latitude: Double
    let longitude: Double
    @State private var months: [HistoryMonth]?
    @State private var loading = false
    @State private var errorText: String?

    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                CardTitle(text: "历史天气 · 近一年月均温", systemImage: "chart.line.uptrend.xyaxis")
                if let months {
                    HistoryChartView(months: months)
                    Text("Open-Meteo 历史数据，月均温中位数。")
                        .font(.caption).foregroundStyle(.white.opacity(0.65))
                } else if loading {
                    HStack(spacing: 10) {
                        ProgressView().tint(.white)
                        Text("拉取中…").font(.subheadline).foregroundStyle(.white.opacity(0.85))
                    }
                } else {
                    Button {
                        Task { await load() }
                    } label: {
                        Label("查看近一年每月温度", systemImage: "arrow.down.circle.fill")
                            .font(.subheadline.weight(.medium)).foregroundStyle(.white)
                    }
                    if let errorText {
                        Text(errorText).font(.footnote).foregroundStyle(.orange)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func load() async {
        loading = true
        errorText = nil
        defer { loading = false }
        do {
            months = try await WeatherService.fetchHistory(latitude: latitude, longitude: longitude)
        } catch {
            errorText = "拉取失败：\(error.localizedDescription)"
        }
    }
}

struct HistoryChartView: View {
    let months: [HistoryMonth]

    var body: some View {
        let pts = months.compactMap { m in m.mean.map { (m, $0) } }
        if pts.count < 2 {
            Text("暂无历史数据").font(.subheadline).foregroundStyle(.white.opacity(0.8))
        } else {
            VStack(spacing: 4) {
                GeometryReader { geo in
                    let values = pts.map { $0.1 }
                    let lo = (values.min() ?? 0) - 2
                    let hi = (values.max() ?? 1) + 2
                    let w = geo.size.width, h = geo.size.height
                    let stepX = w / CGFloat(max(pts.count - 1, 1))
                    ZStack {
                        // 最高/最低带
                        Path { path in
                            var started = false
                            for (i, p) in pts.enumerated() {
                                guard let v = p.0.tmax else { continue }
                                let pt = CGPoint(x: CGFloat(i) * stepX,
                                                 y: h - CGFloat((v - lo) / max(hi - lo, 0.1)) * (h - 34) - 20)
                                if started { path.addLine(to: pt) } else { path.move(to: pt); started = true }
                            }
                            for i in pts.indices.reversed() {
                                let p = pts[i]
                                guard let v = p.0.tmin else { continue }
                                path.addLine(to: CGPoint(x: CGFloat(i) * stepX,
                                                         y: h - CGFloat((v - lo) / max(hi - lo, 0.1)) * (h - 34) - 20))
                            }
                            path.closeSubpath()
                        }
                        .fill(Color.white.opacity(0.14))
                        Path { path in
                            for (i, p) in pts.enumerated() {
                                let pt = CGPoint(x: CGFloat(i) * stepX,
                                                 y: h - CGFloat((p.1 - lo) / max(hi - lo, 0.1)) * (h - 34) - 20)
                                if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
                            }
                        }
                        .stroke(LinearGradient(colors: [.cyan, .yellow, .orange],
                                               startPoint: .leading, endPoint: .trailing),
                                style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        ForEach(pts.indices, id: \.self) { i in
                            let p = pts[i]
                            let x = CGFloat(i) * stepX
                            let y = h - CGFloat((p.1 - lo) / max(hi - lo, 0.1)) * (h - 34) - 20
                            Circle().fill(.white).frame(width: 5, height: 5).position(x: x, y: y)
                            Text(WeatherFormat.temp(p.1))
                                .font(.caption2.weight(.semibold).monospacedDigit())
                                .foregroundStyle(.white)
                                .position(x: min(max(x, 18), w - 18), y: max(y - 13, 8))
                        }
                    }
                }
                .frame(height: 130)
                HStack(spacing: 0) {
                    ForEach(pts.indices, id: \.self) { i in
                        Text(monthLabel(pts[i].0.month))
                            .font(.caption2).foregroundStyle(.white.opacity(0.65))
                            .frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }

    private func monthLabel(_ month: String) -> String {
        let parts = month.split(separator: "-")
        guard parts.count == 2, let m = Int(parts[1]) else { return month }
        return "\(m)月"
    }
}
