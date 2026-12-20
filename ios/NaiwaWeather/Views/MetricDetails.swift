import SwiftUI

/// 首页四宫格指标，点开详情。曲线全部用已有逐小时数据本地画，零新增调用。
enum MetricKind: String, Identifiable {
    case feels, wind, humidity, air
    var id: String { rawValue }
    var title: String {
        switch self {
        case .feels: return "体感温度"
        case .wind: return "风力阵风"
        case .humidity: return "湿度"
        case .air: return "空气质量"
        }
    }
}

struct MetricDetailView: View {
    let kind: MetricKind
    let response: WeatherResponse
    @Environment(\.dismiss) private var dismiss

    private var hours: [HourlyWeather] { Array((response.hourly ?? []).prefix(24)) }

    var body: some View {
        NavigationStack {
            List {
                Section { headline }
                Section("未来 24 小时") {
                    switch kind {
                    case .feels:
                        SeriesChartView(values: hours.map(\.feelsLike), fallback: hours.map(\.temp),
                                        color: .orange, unit: "°", utcOffsetSeconds: response.utcOffsetSeconds,
                                        times: hours.map(\.time))
                    case .wind:
                        SeriesChartView(values: hours.map(\.windKmh), fallback: hours.map(\.windGustKmh),
                                        color: .cyan, unit: " km/h", utcOffsetSeconds: response.utcOffsetSeconds,
                                        times: hours.map(\.time))
                        Text("实线风速，浅色为阵风参考").font(.caption).foregroundStyle(.secondary)
                    case .humidity:
                        SeriesChartView(values: hours.map(\.humidity), fallback: nil,
                                        color: .blue, unit: "%", utcOffsetSeconds: response.utcOffsetSeconds,
                                        times: hours.map(\.time))
                        statsRow(values: hours.compactMap(\.humidity), unit: "%")
                    case .air:
                        if hours.contains(where: { $0.aqi != nil }) {
                            SeriesChartView(values: hours.map(\.aqi), fallback: nil,
                                            color: .green, unit: "", utcOffsetSeconds: response.utcOffsetSeconds,
                                            times: hours.map(\.time))
                        } else {
                            Text("逐小时空气质量暂无数据，看下方当前污染物。")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
                extraSections
            }
            .navigationTitle(kind.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    @ViewBuilder
    private var headline: some View {
        switch kind {
        case .feels:
            VStack(alignment: .leading, spacing: 4) {
                Text("体感 \(WeatherFormat.temp(response.current?.feelsLike))")
                    .font(.title.weight(.semibold))
                Text("实际 \(WeatherFormat.temp(response.current?.temp))，\(feelsNote)")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        case .wind:
            VStack(alignment: .leading, spacing: 4) {
                Text("\(WeatherFormat.windDirectionName(degree: response.extras?.windDirDegree)) \(WeatherFormat.wind(response.current?.windKmh))")
                    .font(.title.weight(.semibold))
                if let gust = response.extras?.windGustKmh {
                    Text("阵风 \(WeatherFormat.wind(gust))").font(.subheadline).foregroundStyle(.secondary)
                }
            }
        case .humidity:
            VStack(alignment: .leading, spacing: 4) {
                Text(WeatherFormat.percent(response.current?.humidity))
                    .font(.title.weight(.semibold))
                Text("露点 \(WeatherFormat.temp(response.extras?.dewPoint))，\(humidityNote)")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        case .air:
            if let air = response.airQuality, let aqi = air.aqi {
                HStack(spacing: 16) {
                    AQIGaugeView(aqi: aqi)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(air.category ?? "--").font(.title3.weight(.semibold))
                        if let p = air.primaryPollutant { Text("首要污染物 \(p)").font(.subheadline).foregroundStyle(.secondary) }
                        if let advice = air.advice { Text(advice).font(.footnote).foregroundStyle(.secondary) }
                    }
                }
            } else {
                Text("暂无空气质量数据").foregroundStyle(.secondary)
            }
        }
    }

    private var feelsNote: String {
        guard let f = response.current?.feelsLike, let t = response.current?.temp else { return "" }
        let d = f - t
        if d <= -3 { return "风吹着明显更冷" }
        if d >= 3 { return "闷热感明显" }
        return "和实际温度接近"
    }

    private var humidityNote: String {
        guard let h = response.current?.humidity else { return "" }
        switch h {
        case ..<30: return "偏干，注意补水保湿"
        case ..<60: return "体感舒适"
        case ..<80: return "偏潮"
        default: return "很潮，注意防霉"
        }
    }

    @ViewBuilder
    private var extraSections: some View {
        switch kind {
        case .feels:
            Section("穿衣建议") {
                let c = WeatherInsights.clothing(response: response)
                Text(c.title).font(.headline)
                if !c.detail.isEmpty { Text(c.detail).font(.subheadline).foregroundStyle(.secondary) }
            }
            Section("说明") {
                Text("体感温度综合气温、湿度、风速算出，人实际感受到的冷热。冬天风大体感低于实际，夏天湿度高体感高于实际。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        case .wind:
            Section("风向") {
                WindCompassView(degree: response.extras?.windDirDegree,
                                scale: response.extras?.windScale,
                                gustKmh: response.extras?.windGustKmh)
                    .listRowBackground(Color.clear)
            }
        case .humidity:
            Section("说明") {
                Text("相对湿度是空气中水汽接近饱和的程度。露点越高越闷，露点接近气温时容易起雾结露。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        case .air:
            if let pollutants = response.airQuality?.pollutants, !pollutants.isEmpty {
                Section("污染物") {
                    ForEach(pollutants) { item in
                        HStack {
                            Text(item.name)
                            Spacer()
                            Text("\(item.value.map { $0 < 10 ? String(format: "%.1f", $0) : "\(Int($0.rounded()))" } ?? "--") \(item.unit ?? "")")
                                .monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private func statsRow(values: [Double], unit: String) -> some View {
        Group {
            if !values.isEmpty {
                HStack {
                    stat("平均", values.reduce(0, +) / Double(values.count), unit)
                    Spacer()
                    stat("最高", values.max() ?? 0, unit)
                    Spacer()
                    stat("最低", values.min() ?? 0, unit)
                }
                .padding(.vertical, 2)
            }
        }
    }

    private func stat(_ label: String, _ value: Double, _ unit: String) -> some View {
        VStack(spacing: 1) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text("\(Int(value.rounded()))\(unit)").font(.headline.monospacedDigit())
        }
    }
}

/// 通用逐小时折线（详情页用），fallback 画浅色参考线。
struct SeriesChartView: View {
    let values: [Double?]
    let fallback: [Double?]?
    let color: Color
    let unit: String
    let utcOffsetSeconds: Int?
    let times: [Int64]

    var body: some View {
        let pts = values.enumerated().compactMap { i, v in v.map { (i, $0) } }
        if pts.count < 2 {
            Text("暂无曲线数据").font(.subheadline).foregroundStyle(.secondary)
        } else {
            VStack(spacing: 4) {
                GeometryReader { geo in
                    let all = pts.map { $0.1 } + (fallback?.compactMap { $0 } ?? [])
                    let lo = (all.min() ?? 0) - 1
                    let hi = (all.max() ?? 1) + 1
                    let w = geo.size.width, h = geo.size.height
                    let stepX = w / CGFloat(max(values.count - 1, 1))
                    ZStack {
                        if let fallback {
                            linePath(fallback, lo: lo, hi: hi, w: w, h: h, stepX: stepX)
                                .stroke(color.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                        }
                        linePath(values, lo: lo, hi: hi, w: w, h: h, stepX: stepX)
                            .stroke(color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        ForEach(pts.indices, id: \.self) { j in
                            let (i, v) = pts[j]
                            let x = CGFloat(i) * stepX
                            let y = h - CGFloat((v - lo) / max(hi - lo, 0.1)) * (h - 30) - 16
                            Circle().fill(color).frame(width: 5, height: 5).position(x: x, y: y)
                            if i % 6 == 0 {
                                Text("\(Int(v.rounded()))\(unit)")
                                    .font(.caption2.weight(.semibold).monospacedDigit())
                                    .position(x: min(max(x, 26), w - 26), y: max(y - 13, 8))
                            }
                        }
                    }
                }
                .frame(height: 130)
                HStack {
                    ForEach([0, 6, 12, 18, 23], id: \.self) { i in
                        if i < times.count {
                            Text(WeatherFormat.hourLabel(unixTime: times[i], utcOffsetSeconds: utcOffsetSeconds))
                                .font(.caption2).foregroundStyle(.secondary)
                            if i != 23 { Spacer() }
                        }
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func linePath(_ series: [Double?], lo: Double, hi: Double, w: CGFloat, h: CGFloat, stepX: CGFloat) -> Path {
        Path { path in
            var started = false
            for (i, v) in series.enumerated() {
                guard let v else { started = false; continue }
                let p = CGPoint(x: CGFloat(i) * stepX,
                                y: h - CGFloat((v - lo) / max(hi - lo, 0.1)) * (h - 30) - 16)
                if started { path.addLine(to: p) } else { path.move(to: p); started = true }
            }
        }
    }
}
