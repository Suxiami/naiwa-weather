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
    private var times: [Int64] { hours.map { $0.time } }

    var body: some View {
        NavigationStack {
            List {
                Section { headline }
                Section("未来 24 小时") { chartContent }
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

    // MARK: - 曲线区（按指标拆开，避免一个 switch 塞进 List 导致类型检查超时）

    @ViewBuilder
    private var chartContent: some View {
        switch kind {
        case .feels:
            SeriesChartView(values: hours.map { $0.feelsLike },
                            fallback: hours.map { $0.temp },
                            color: .orange, unit: "°",
                            utcOffsetSeconds: response.utcOffsetSeconds,
                            times: times)
        case .wind:
            SeriesChartView(values: hours.map { $0.windKmh },
                            fallback: hours.map { $0.windGustKmh },
                            color: .cyan, unit: " km/h",
                            utcOffsetSeconds: response.utcOffsetSeconds,
                            times: times)
            Text("实线风速，浅色为阵风参考").font(.caption).foregroundStyle(.secondary)
        case .humidity:
            SeriesChartView(values: hours.map { $0.humidity },
                            fallback: nil,
                            color: .blue, unit: "%",
                            utcOffsetSeconds: response.utcOffsetSeconds,
                            times: times)
            statsRow(values: hours.compactMap { $0.humidity }, unit: "%")
        case .air:
            airChartContent
        }
    }

    @ViewBuilder
    private var airChartContent: some View {
        if hours.contains(where: { $0.aqi != nil }) {
            SeriesChartView(values: hours.map { $0.aqi },
                            fallback: nil,
                            color: .green, unit: "",
                            utcOffsetSeconds: response.utcOffsetSeconds,
                            times: times)
        } else {
            Text("逐小时空气质量暂无数据，看下方当前污染物。")
                .font(.subheadline).foregroundStyle(.secondary)
        }
    }

    // MARK: - 头部

    @ViewBuilder
    private var headline: some View {
        switch kind {
        case .feels: feelsHeadline
        case .wind: windHeadline
        case .humidity: humidityHeadline
        case .air: airHeadline
        }
    }

    private var feelsHeadline: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("体感 \(WeatherFormat.temp(response.current?.feelsLike))")
                .font(.title.weight(.semibold))
            Text("实际 \(WeatherFormat.temp(response.current?.temp))，\(feelsNote)")
                .font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private var windHeadline: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(WeatherFormat.windDirectionName(degree: response.extras?.windDirDegree)) \(WeatherFormat.wind(response.current?.windKmh))")
                .font(.title.weight(.semibold))
            if let gust = response.extras?.windGustKmh {
                Text("阵风 \(WeatherFormat.wind(gust))").font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private var humidityHeadline: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(WeatherFormat.percent(response.current?.humidity))
                .font(.title.weight(.semibold))
            Text("露点 \(WeatherFormat.temp(response.extras?.dewPoint))，\(humidityNote)")
                .font(.subheadline).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var airHeadline: some View {
        if let air = response.airQuality, let aqi = air.aqi {
            HStack(spacing: 16) {
                AQIGaugeView(aqi: aqi)
                VStack(alignment: .leading, spacing: 4) {
                    Text(air.category ?? "--").font(.title3.weight(.semibold))
                    if let p = air.primaryPollutant {
                        Text("首要污染物 \(p)").font(.subheadline).foregroundStyle(.secondary)
                    }
                    if let advice = air.advice {
                        Text(advice).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
        } else {
            Text("暂无空气质量数据").foregroundStyle(.secondary)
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

    // MARK: - 附加区（每种指标一个独立 ViewBuilder，不在一个 switch 里拼 Section）

    @ViewBuilder
    private var extraSections: some View {
        switch kind {
        case .feels: feelsExtra
        case .wind: windExtra
        case .humidity: humidityExtra
        case .air: airExtra
        }
    }

    @ViewBuilder
    private var feelsExtra: some View {
        Section("穿衣建议") {
            let c = WeatherInsights.clothing(response: response)
            Text(c.title).font(.headline)
            if !c.detail.isEmpty {
                Text(c.detail).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        Section("说明") {
            Text("体感温度综合气温、湿度、风速算出，人实际感受到的冷热。冬天风大体感低于实际，夏天湿度高体感高于实际。")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var windExtra: some View {
        Section("风向") {
            WindCompassView(degree: response.extras?.windDirDegree,
                            scale: response.extras?.windScale,
                            gustKmh: response.extras?.windGustKmh)
                .listRowBackground(Color.clear)
        }
    }

    private var humidityExtra: some View {
        Section("说明") {
            Text("相对湿度是空气中水汽接近饱和的程度。露点越高越闷，露点接近气温时容易起雾结露。")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var airExtra: some View {
        if let pollutants = response.airQuality?.pollutants, !pollutants.isEmpty {
            Section("污染物") {
                ForEach(pollutants) { item in
                    pollutantRow(item: item)
                }
            }
        }
    }

    private func pollutantRow(item: Pollutant) -> some View {
        HStack {
            Text(item.name)
            Spacer()
            Text(pollutantValueText(item: item))
                .monospacedDigit().foregroundStyle(.secondary)
        }
    }

    private func pollutantValueText(item: Pollutant) -> String {
        let valueText: String
        if let value = item.value {
            valueText = value < 10 ? String(format: "%.1f", value) : "\(Int(value.rounded()))"
        } else {
            valueText = "--"
        }
        return "\(valueText) \(item.unit ?? "")"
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

    /// 有数据的点：(下标, 数值)。显式标注类型，避免元组推断。
    private var points: [(index: Int, value: Double)] {
        var result: [(index: Int, value: Double)] = []
        for (i, v) in values.enumerated() {
            if let v { result.append((index: i, value: v)) }
        }
        return result
    }

    private var fallbackValues: [Double] {
        (fallback ?? []).compactMap { $0 }
    }

    private var range: (lo: Double, hi: Double) {
        let all: [Double] = points.map { $0.value } + fallbackValues
        return (lo: (all.min() ?? 0) - 1, hi: (all.max() ?? 1) + 1)
    }

    var body: some View {
        if points.count < 2 {
            Text("暂无曲线数据").font(.subheadline).foregroundStyle(.secondary)
        } else {
            VStack(spacing: 4) {
                GeometryReader { geo in
                    chart(size: geo.size)
                }
                .frame(height: 130)
                timeLabels
            }
            .padding(.vertical, 4)
        }
    }

    private func chart(size: CGSize) -> some View {
        let lo = range.lo
        let hi = range.hi
        let w = size.width
        let h = size.height
        let stepX = w / CGFloat(max(values.count - 1, 1))
        return ZStack {
            if let fallback {
                linePath(fallback, lo: lo, hi: hi, height: h, stepX: stepX)
                    .stroke(color.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            }
            linePath(values, lo: lo, hi: hi, height: h, stepX: stepX)
                .stroke(color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            dots(lo: lo, hi: hi, width: w, height: h, stepX: stepX)
        }
    }

    private func dots(lo: Double, hi: Double, width: CGFloat, height: CGFloat, stepX: CGFloat) -> some View {
        ForEach(points.indices, id: \.self) { j in
            dot(point: points[j], lo: lo, hi: hi, width: width, height: height, stepX: stepX)
        }
    }

    @ViewBuilder
    private func dot(point: (index: Int, value: Double),
                     lo: Double, hi: Double,
                     width: CGFloat, height: CGFloat, stepX: CGFloat) -> some View {
        let x = CGFloat(point.index) * stepX
        let y = height - CGFloat((point.value - lo) / max(hi - lo, 0.1)) * (height - 30) - 16
        Circle().fill(color).frame(width: 5, height: 5).position(x: x, y: y)
        if point.index % 6 == 0 {
            Text("\(Int(point.value.rounded()))\(unit)")
                .font(.caption2.weight(.semibold).monospacedDigit())
                .position(x: min(max(x, 26), width - 26), y: max(y - 13, 8))
        }
    }

    private var timeLabels: some View {
        HStack {
            ForEach([0, 6, 12, 18, 23], id: \.self) { i in
                timeLabel(index: i)
            }
        }
    }

    @ViewBuilder
    private func timeLabel(index i: Int) -> some View {
        if i < times.count {
            Text(WeatherFormat.hourLabel(unixTime: times[i], utcOffsetSeconds: utcOffsetSeconds))
                .font(.caption2).foregroundStyle(.secondary)
            if i != 23 { Spacer() }
        }
    }

    private func linePath(_ series: [Double?], lo: Double, hi: Double,
                          height: CGFloat, stepX: CGFloat) -> Path {
        Path { path in
            var started = false
            for (i, v) in series.enumerated() {
                guard let v else { started = false; continue }
                let p = CGPoint(x: CGFloat(i) * stepX,
                                y: height - CGFloat((v - lo) / max(hi - lo, 0.1)) * (height - 30) - 16)
                if started { path.addLine(to: p) } else { path.move(to: p); started = true }
            }
        }
    }
}
