import SwiftUI

/// 首页四宫格指标，点开详情。曲线全部用已有逐小时数据本地画，零新增调用。
/// 四宫格每格显示什么可编辑（长按卡片），选择存 SharedStore。
/// 默认不用体感（头部已有体感胶囊，避免重复），默认紫外线/风力/湿度/空气。
enum MetricKind: String, Identifiable, CaseIterable {
    case uv, wind, humidity, air, feels, rain, sun, pressure, visibility, dewPoint
    var id: String { rawValue }
    var title: String {
        switch self {
        case .feels: return "体感温度"
        case .wind: return "风力阵风"
        case .humidity: return "湿度"
        case .air: return "空气质量"
        case .uv: return "紫外线"
        case .rain: return "降雨概率"
        case .sun: return "日出日落"
        case .pressure: return "气压"
        case .visibility: return "能见度"
        case .dewPoint: return "露点"
        }
    }
    var systemImage: String {
        switch self {
        case .feels: return "thermometer.medium"
        case .wind: return "wind"
        case .humidity: return "humidity.fill"
        case .air: return "aqi.medium"
        case .uv: return "sun.max.fill"
        case .rain: return "drop.fill"
        case .sun: return "sun.and.horizon.fill"
        case .pressure: return "gauge.medium"
        case .visibility: return "eye.fill"
        case .dewPoint: return "drop.degreesign.fill"
        }
    }

    static let defaultGrid: [MetricKind] = [.uv, .wind, .humidity, .air]

    /// 四宫格卡片上的大值 + 副行。
    func cardValue(response: WeatherResponse) -> (value: String, sub: String) {
        let extras = response.extras
        switch self {
        case .feels:
            return (WeatherFormat.temp(response.current?.feelsLike),
                    "实际 \(WeatherFormat.temp(response.current?.temp))")
        case .wind:
            return (WeatherFormat.wind(response.current?.windKmh),
                    "阵风 \(WeatherFormat.wind(extras?.windGustKmh))")
        case .humidity:
            return (WeatherFormat.percent(response.current?.humidity),
                    "露点 \(WeatherFormat.temp(extras?.dewPoint))")
        case .air:
            return (response.airQuality?.aqi.map { "AQI \(Int($0.rounded()))" } ?? "--",
                    response.airQuality?.category ?? "")
        case .uv:
            let uv = extras?.uvIndex ?? response.daily?.first?.uvMax
            let peak = response.daily?.first?.uvMax
            return (uv.map { "\(Int($0.rounded())) \(Self.uvLevel($0))" } ?? "--",
                    peak.map { "今日峰值 \(Int($0.rounded()))" } ?? "")
        case .rain:
            let now = response.hourly?.first?.rainProb
            let today = response.daily?.first?.rainProb
            return (WeatherFormat.percent(now),
                    today.map { "今日最高 \(WeatherFormat.percent($0))" } ?? "")
        case .sun:
            return Self.sunCardValue(response: response)
        case .pressure:
            return (extras?.pressure.map { "\(Int($0.rounded())) hPa" } ?? "--",
                    Self.pressureNote(extras?.pressure))
        case .visibility:
            return (extras?.visibilityKm.map { "\(Int($0.rounded())) km" } ?? "--",
                    Self.visibilityNote(extras?.visibilityKm))
        case .dewPoint:
            return (WeatherFormat.temp(extras?.dewPoint),
                    "湿度 \(WeatherFormat.percent(response.current?.humidity))")
        }
    }

    static func uvLevel(_ uv: Double) -> String {
        switch uv {
        case ..<1: return "无"
        case ..<3: return "很弱"
        case ..<6: return "弱"
        case ..<8: return "中等"
        case ..<11: return "强"
        default: return "极强"
        }
    }

    private static func pressureNote(_ p: Double?) -> String {
        guard let p else { return "" }
        if p < 1000 { return "偏低" }
        if p > 1025 { return "偏高" }
        return "正常范围"
    }

    private static func visibilityNote(_ km: Double?) -> String {
        guard let km else { return "" }
        switch km {
        case ..<1: return "很差，注意出行"
        case ..<5: return "较差"
        case ..<10: return "一般"
        case ..<20: return "良好"
        default: return "通透"
        }
    }

    /// 下一个日出/日落事件做大值，另一事件做副行。
    private static func sunCardValue(response: WeatherResponse) -> (value: String, sub: String) {
        let today = response.daily?.first
        let offset = response.utcOffsetSeconds
        let sunrise = WeatherFormat.parseISO8601(today?.sunrise)
        let sunset = WeatherFormat.parseISO8601(today?.sunset)
        let sunriseText = WeatherFormat.timeLabel(iso8601: today?.sunrise, utcOffsetSeconds: offset)
        let sunsetText = WeatherFormat.timeLabel(iso8601: today?.sunset, utcOffsetSeconds: offset)
        let now = Date()
        if let sunrise, now < sunrise {
            return ("日出 \(sunriseText ?? "--")", "日落 \(sunsetText ?? "--")")
        }
        if let sunset, now < sunset {
            return ("日落 \(sunsetText ?? "--")", "日出 \(sunriseText ?? "--")")
        }
        // 已日落：明天日出（逐日第二天）
        let tomorrow = response.daily?.dropFirst().first
        let tomorrowText = WeatherFormat.timeLabel(iso8601: tomorrow?.sunrise, utcOffsetSeconds: offset)
        return ("日出 \(tomorrowText ?? "--")", "明日 · 今天日落 \(sunsetText ?? "--")")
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
        case .uv:
            SeriesChartView(values: hours.map { $0.uvIndex },
                            fallback: nil,
                            color: .orange, unit: "",
                            utcOffsetSeconds: response.utcOffsetSeconds,
                            times: times)
            statsRow(values: hours.compactMap { $0.uvIndex }, unit: "")
        case .rain:
            SeriesChartView(values: hours.map { $0.rainProb },
                            fallback: hours.map { $0.rainProbMax },
                            color: .blue, unit: "%",
                            utcOffsetSeconds: response.utcOffsetSeconds,
                            times: times)
            Text("实线为多源共识概率，浅色为各源最高值").font(.caption).foregroundStyle(.secondary)
        case .pressure:
            SeriesChartView(values: hours.map { $0.pressure },
                            fallback: nil,
                            color: .purple, unit: " hPa",
                            utcOffsetSeconds: response.utcOffsetSeconds,
                            times: times)
            statsRow(values: hours.compactMap { $0.pressure }, unit: " hPa")
        case .sun, .visibility, .dewPoint:
            // 这三项接口没有逐小时序列，不编曲线，看下方说明。
            Text("暂无逐小时曲线数据。")
                .font(.subheadline).foregroundStyle(.secondary)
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
        case .uv, .rain, .sun, .pressure, .visibility, .dewPoint:
            genericHeadline
        }
    }

    private var genericHeadline: some View {
        let card = kind.cardValue(response: response)
        return VStack(alignment: .leading, spacing: 4) {
            Text(card.value)
                .font(.title.weight(.semibold))
            if !card.sub.isEmpty {
                Text(card.sub).font(.subheadline).foregroundStyle(.secondary)
            }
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
        case .uv: uvExtra
        case .rain: rainExtra
        case .sun: sunExtra
        case .pressure: pressureExtra
        case .visibility: visibilityExtra
        case .dewPoint: dewPointExtra
        }
    }

    private var uvExtra: some View {
        Section("说明") {
            Text("紫外线指数越高越要防晒：3–5 涂防晒，6–7 再加帽子墨镜，8 以上尽量避开正午户外。")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var rainExtra: some View {
        Section("说明") {
            Text("降雨概率是多家数据源投票后的共识中位数，各源最高值见曲线浅色线；概率高不等于雨大。")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var sunExtra: some View {
        Section("今天") {
            sunRow("日出", response.daily?.first?.sunrise)
            sunRow("日落", response.daily?.first?.sunset)
            sunRow("月出", response.daily?.first?.moonrise)
            sunRow("月落", response.daily?.first?.moonset)
            if let phase = response.daily?.first?.moonPhase, !phase.isEmpty {
                HStack { Text("月相"); Spacer(); Text(phase).foregroundStyle(.secondary) }
            }
        }
    }

    private func sunRow(_ name: String, _ iso: String?) -> some View {
        HStack {
            Text(name)
            Spacer()
            Text(WeatherFormat.timeLabel(iso8601: iso,
                                         utcOffsetSeconds: response.utcOffsetSeconds) ?? "--")
                .monospacedDigit().foregroundStyle(.secondary)
        }
    }

    private var pressureExtra: some View {
        Section("说明") {
            Text("海平面气压标准值约 1013 hPa。气压快速下降常预示天气转差，持续升高多为晴好。")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var visibilityExtra: some View {
        Section("说明") {
            Text("能见度低于 1 km 为雾，行车要开雾灯放慢速度；10 km 以上视野良好。")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var dewPointExtra: some View {
        Section("说明") {
            Text("露点是空气冷却到饱和的温度，越接近气温越潮湿闷热，也越容易起雾结露。")
                .font(.footnote).foregroundStyle(.secondary)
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

/// 四宫格编辑：四格各选一个指标，选了别格已有的就两格交换，不出现重复。
struct MetricGridEditorView: View {
    @Binding var kinds: [MetricKind]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(kinds.indices, id: \.self) { slot in
                        slotRow(slot: slot)
                    }
                } footer: {
                    Text("长按首页任意一张指标卡也能打开这里。选择会保存，下次打开还是这样。")
                }
                Section {
                    Button("恢复默认（紫外线/风力/湿度/空气）") {
                        kinds = MetricKind.defaultGrid
                    }
                }
            }
            .navigationTitle("编辑四宫格")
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

    private func slotRow(slot: Int) -> some View {
        HStack {
            Text("第 \(slot + 1) 格").foregroundStyle(.secondary)
            Spacer()
            Menu {
                ForEach(MetricKind.allCases) { kind in
                    Button {
                        select(kind, slot: slot)
                    } label: {
                        if kinds[slot] == kind {
                            Label(kind.title, systemImage: "checkmark")
                        } else {
                            Label(kind.title, systemImage: kind.systemImage)
                        }
                    }
                }
            } label: {
                Label(kinds[slot].title, systemImage: kinds[slot].systemImage)
                    .font(.body.weight(.medium))
            }
        }
    }

    private func select(_ kind: MetricKind, slot: Int) {
        Haptics.tap()
        if let other = kinds.firstIndex(of: kind), other != slot {
            kinds.swapAt(slot, other)
        } else {
            kinds[slot] = kind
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
