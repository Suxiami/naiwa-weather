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
                            Text(headline(diff: diff))
                                .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            Text(subtitle(ymax: ymax, tmax: tmax))
                                .font(.caption).foregroundStyle(.white.opacity(0.75))
                        }
                        Spacer()
                    }
                    .padding(14)
                }
            }
        }
    }

    /// 穿衣话术必须结合绝对体感，不能只看和昨天的温差：
    /// 体感 12° 就算比昨天热 3° 也还是冷，绝不能劝人少穿。
    /// 「少穿」只在体感足够暖（≥18°）时才说。
    private func headline(diff: Double) -> String {
        let feels = response.current?.feelsLike ?? response.current?.temp
        let n = Int(abs(diff).rounded())
        if diff > 0 {
            guard let feels else { return "今天比昨天热 \(n)°" }
            switch feels {
            case ..<10:
                return "比昨天暖一点，但还是很冷，注意保暖"
            case ..<18:
                return "比昨天暖 \(n)°，但体感仍凉，别急着减衣"
            case ..<26:
                return "今天比昨天热 \(n)°，可以少穿一点"
            default:
                return "今天比昨天热 \(n)°，注意防晒补水"
            }
        } else {
            guard let feels else { return "今天比昨天冷 \(n)°，注意增减衣物" }
            switch feels {
            case ..<10:
                return "今天比昨天冷 \(n)°，多穿点，注意保暖"
            case ..<18:
                return "今天比昨天冷 \(n)°，记得加件外套"
            case ..<26:
                return "今天比昨天凉 \(n)°，早晚加一层"
            default:
                return "今天比昨天凉快 \(n)°"
            }
        }
    }

    private func subtitle(ymax: Double, tmax: Double) -> String {
        var text = "昨天最高 \(WeatherFormat.temp(ymax)) · 今天最高 \(WeatherFormat.temp(tmax))"
        if let feels = response.current?.feelsLike {
            text += " · 现在体感 \(WeatherFormat.temp(feels))"
        }
        return text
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

// MARK: - 8 天横滑卡（与逐小时表按天对齐联动，见 ForecastLink）

/// 天卡自定义配置（持久化开关打包传递，Equatable 让卡片按需重绘）
struct DailyCardConfig: Equatable {
    var showDayNight = true    // 昼夜天气
    var showChange = true      // 升降温提醒
    var showAir = true         // 空气 AQI
    var showWind = true        // 风力
    var showGust = false       // 阵风
    var showRain = false       // 降雨概率
    var showConfidence = true  // 置信度
    var trendStyle = false     // false=高低温文字，true=温度趋势条
}

struct DailyScrollCard: View {
    let response: WeatherResponse
    @ObservedObject var link: ForecastLink
    var onSelect: (DailyWeather) -> Void = { _ in }

    @AppStorage("dailyShowDayNight") private var showDayNight = true
    @AppStorage("dailyShowChange") private var showChange = true
    @AppStorage("dailyShowAir") private var showAir = true
    @AppStorage("dailyShowWind") private var showWind = true
    @AppStorage("dailyShowGust") private var showGust = false
    @AppStorage("dailyShowRain") private var showRain = false
    @AppStorage("dailyShowConfidence") private var showConfidence = true
    @AppStorage("dailyTrendStyle") private var trendStyle = false

    private var config: DailyCardConfig {
        DailyCardConfig(showDayNight: showDayNight, showChange: showChange,
                        showAir: showAir, showWind: showWind, showGust: showGust,
                        showRain: showRain, showConfidence: showConfidence,
                        trendStyle: trendStyle)
    }

    /// 天卡高度随可见行数增减（UIKit 桥需要确切 contentSize）。
    /// 基准 266 对应默认行组合，每多/少一行约 23pt。
    private var cardHeight: CGFloat {
        var delta = 0
        if showGust { delta += 1 }
        if showRain { delta += 1 }
        if !showDayNight { delta -= 2 }
        if !showChange { delta -= 1 }
        if !showAir { delta -= 1 }
        if !showWind { delta -= 1 }
        if !showConfidence { delta -= 1 }
        if trendStyle { delta += 1 }
        return max(266 + CGFloat(delta) * 23, 150)
    }

    private let days: [DailyWeather]
    private let confidences: [Int?]
    private let confidenceColors: [Color]
    private let weekMin: Double?
    private let weekMax: Double?

    init(response: WeatherResponse, link: ForecastLink,
         onSelect: @escaping (DailyWeather) -> Void = { _ in }) {
        self.response = response
        self.link = link
        self.onSelect = onSelect
        let days = Array((response.daily ?? []).prefix(8))
        self.days = days
        // 置信度 init 算一次，滚动/高亮变化不重算
        let confs = days.indices.map { ConfidenceCalc.daily(days[$0], index: $0) }
        self.confidences = confs.map { $0?.percent }
        self.confidenceColors = confs.map { $0?.color ?? .white }
        self.weekMin = days.compactMap(\.tmin).min()
        self.weekMax = days.compactMap(\.tmax).max()
    }

    private var cardsWidth: CGFloat {
        let cards = CGFloat(days.count) * ForecastLink.dayCardW
        let gaps = CGFloat(max(days.count - 1, 0))
            * (ForecastLink.dayPitch - ForecastLink.dayCardW)
        return cards + gaps
    }

    private func contentVersion(viewportW: CGFloat) -> String {
        let dates = days.map(\.date).joined(separator: ",")
        let cfg = "\(showDayNight)\(showChange)\(showAir)\(showWind)\(showGust)\(showRain)\(showConfidence)\(trendStyle)"
        return "\(response.updatedAt ?? "")|\(dates)|\(link.dayIndex)|\(Int(viewportW))|\(cfg)"
    }

    /// 「自定义」勾选：开关天卡各行 + 温度样式，AppStorage 持久化
    private var customMenu: some View {
        Menu {
            Toggle("昼夜天气", isOn: $showDayNight)
            Toggle("升降温提醒", isOn: $showChange)
            Toggle("空气", isOn: $showAir)
            Toggle("风力", isOn: $showWind)
            Toggle("阵风", isOn: $showGust)
            Toggle("降雨概率", isOn: $showRain)
            Toggle("置信度", isOn: $showConfidence)
            Divider()
            Picker("温度样式", selection: $trendStyle) {
                Text("高低温").tag(false)
                Text("温度趋势").tag(true)
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "slider.horizontal.3")
                Text("自定义")
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(Color.white)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Color.white.opacity(0.16), in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.25), lineWidth: 1))
        }
        .accessibilityLabel("自定义天卡")
    }

    var body: some View {
        if !days.isEmpty {
            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        CardTitle(text: "未来 8 天", systemImage: "calendar")
                        Spacer()
                        customMenu
                    }
                    // UIKit 桥：联动每帧直接改 contentOffset，不走 SwiftUI 状态。
                    // 内容宽就是卡片总宽、不补尾部留白：联动映射做尾部钳制
                    // （见 ForecastLink.dayOffset），滚到尾最后几张排满视口。
                    // GeometryReader 只为拿到视口宽注册给联动算钳制上限。
                    GeometryReader { proxy in
                    LinkedScrollView(
                        contentSize: CGSize(
                            width: cardsWidth,
                            height: cardHeight),
                        contentVersion: contentVersion(viewportW: proxy.size.width),
                        requests: link.dayRequests,
                        onScroll: { x, viewportW in
                            link.dailyScrolled(offsetX: x, viewportW: viewportW)
                        },
                        onGrab: { link.userGrabbed(.daily) },
                        onDecelerate: { link.userDecelerating(.daily) },
                        onIdle: { link.userIdle(.daily) }
                    ) {
                        HStack(spacing: 10) {
                            ForEach(days.indices, id: \.self) { i in
                                DayColumnCard(
                                    day: days[i],
                                    index: i,
                                    prevTmax: prevTmax(i),
                                    confidence: confidences[i],
                                    confidenceColor: confidenceColors[i],
                                    linked: i == link.dayIndex,
                                    config: config,
                                    cardHeight: cardHeight,
                                    weekMin: weekMin,
                                    weekMax: weekMax,
                                    onTap: { tapDay(index: i) }
                                )
                                .equatable()
                            }
                        }
                    }
                    .frame(width: proxy.size.width, height: cardHeight)
                    .onAppear {
                        link.registerDayViewport(width: proxy.size.width,
                                                 cardsWidth: cardsWidth)
                    }
                    .onChange(of: proxy.size.width) { _, width in
                        link.registerDayViewport(width: width,
                                                 cardsWidth: cardsWidth)
                    }
                    }
                    .frame(height: cardHeight)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func prevTmax(_ i: Int) -> Double? {
        i > 0 ? days[i - 1].tmax : response.yesterday?.tmax
    }

    private func tapDay(index: Int) {
        Haptics.tap()
        if index == link.dayIndex {
            onSelect(days[index])
        } else {
            link.animateToDay(index)
        }
    }
}

/// 单张天卡。Equatable：联动滚动时只有高亮变化的那张重绘。
private struct DayColumnCard: View, Equatable {
    let day: DailyWeather
    let index: Int
    let prevTmax: Double?
    let confidence: Int?
    let confidenceColor: Color
    let linked: Bool
    var config = DailyCardConfig()
    var cardHeight: CGFloat = 266
    var weekMin: Double?
    var weekMax: Double?
    var onTap: () -> Void = {}

    static func == (lhs: DayColumnCard, rhs: DayColumnCard) -> Bool {
        lhs.day == rhs.day && lhs.index == rhs.index
            && lhs.prevTmax == rhs.prevTmax
            && lhs.confidence == rhs.confidence
            && lhs.linked == rhs.linked
            && lhs.config == rhs.config
            && lhs.cardHeight == rhs.cardHeight
            && lhs.weekMin == rhs.weekMin
            && lhs.weekMax == rhs.weekMax
    }

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 7) {
                topPart
                bottomPart
            }
            .frame(width: 96, height: cardHeight - 24, alignment: .top)
            .padding(.vertical, 12)
            .background(Color.white.opacity(linked ? 0.22 : 0.08),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(linked
                                  ? Color(red: 0.30, green: 0.95, blue: 0.55).opacity(0.9)
                                  : Color.clear,
                                  lineWidth: 1.5)
            }
            .animation(.easeInOut(duration: 0.25), value: linked)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var topPart: some View {
        Text(WeatherFormat.weekdayLabel(dateString: day.date, isToday: index == 0))
            .font(.subheadline.weight(index == 0 ? .bold : .medium))
            .foregroundStyle(Color.white)
        Text(WeatherFormat.monthDayLabel(dateString: day.date))
            .font(.caption2).foregroundStyle(Color.white.opacity(0.65))
        if config.showChange { changeTag }
        if config.showDayNight {
            Image(systemName: WeatherStyle.symbolName(condition: day.conditionDay ?? day.condition, isNight: false))
                .font(.title3)
                .foregroundStyle(WeatherStyle.symbolColor(condition: day.conditionDay ?? day.condition, isNight: false))
            Text(day.conditionDay ?? day.condition ?? "--")
                .font(.caption).foregroundStyle(Color.white.opacity(0.9)).lineLimit(1)
        }
    }

    @ViewBuilder
    private var bottomPart: some View {
        if config.trendStyle {
            trendBar
        } else {
            Text("\(WeatherFormat.tempValue(day.tmin))°–\(WeatherFormat.temp(day.tmax))")
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(Color.white)
        }
        if config.showDayNight {
            HStack(spacing: 3) {
                Image(systemName: "moon.fill").font(.caption2)
                Text(day.conditionNight ?? "--").font(.caption2).lineLimit(1)
            }
            .foregroundStyle(Color.white.opacity(0.75))
        }
        if config.showWind, let wind = day.windMaxKmh {
            Label("\(windArrow(day.windDirDegree))\(WeatherFormat.wind(wind))",
                  systemImage: "wind")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(Color.white.opacity(0.75))
        }
        if config.showGust, let gust = day.windGustMaxKmh {
            Label("阵风 \(WeatherFormat.wind(gust))", systemImage: "wind")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(Color.white.opacity(0.75))
        }
        if config.showRain {
            Label("降雨 \(WeatherFormat.percent(day.rainProb))",
                  systemImage: "cloud.rain.fill")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(Color.white.opacity(0.75))
        }
        if config.showAir, let aqi = day.aqi {
            Text("AQI \(Int(aqi.rounded()))")
                .font(.caption2.weight(.semibold).monospacedDigit())
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(aqiColor(aqi).opacity(0.35), in: Capsule())
                .foregroundStyle(Color.white)
        }
        if config.showConfidence, let confidence {
            Text("置信 \(confidence)%")
                .font(.caption2.weight(.semibold).monospacedDigit())
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(confidenceColor.opacity(0.35), in: Capsule())
                .foregroundStyle(Color.white)
        }
    }

    /// 温度趋势样式：8 天统一刻度的温度区间条 + 高低温小字
    private var trendBar: some View {
        VStack(spacing: 4) {
            HStack {
                Text(WeatherFormat.temp(day.tmin))
                Spacer()
                Text(WeatherFormat.temp(day.tmax))
            }
            .font(.caption2.weight(.semibold).monospacedDigit())
            .foregroundStyle(Color.white)
            GeometryReader { geo in
                let lo = weekMin ?? 0
                let span = max((weekMax ?? 1) - lo, 0.1)
                let start = CGFloat(((day.tmin ?? lo) - lo) / span)
                let end = CGFloat(((day.tmax ?? lo) - lo) / span)
                Capsule()
                    .fill(Color.white.opacity(0.18))
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(LinearGradient(
                                colors: [Color.cyan, Color.green, Color.orange],
                                startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(6, geo.size.width * (end - start)))
                            .offset(x: geo.size.width * start)
                    }
            }
            .frame(width: 76, height: 7)
        }
        .frame(width: 76)
    }

    /// 风向箭头（指向风吹去的方向，八方位）
    private func windArrow(_ direction: Double?) -> String {
        guard let direction else { return "" }
        let arrows = ["↑", "↗", "→", "↘", "↓", "↙", "←", "↖"]
        let toward = (direction + 180).truncatingRemainder(dividingBy: 360)
        let sector = Int(((toward + 22.5).truncatingRemainder(dividingBy: 360)) / 45)
        return arrows[sector]
    }

    @ViewBuilder
    private var changeTag: some View {
        if let tmax = day.tmax, let pmax = prevTmax {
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

// MARK: - 8 天列表（高亮跟随联动天，独立观察 link，不拖累整屏重绘）

struct DailyListCard: View {
    let response: WeatherResponse
    @ObservedObject var link: ForecastLink
    var onSelect: (DailyWeather) -> Void = { _ in }

    var body: some View {
        let days = Array((response.daily ?? []).prefix(8))
        let weekMin = days.compactMap(\.tmin).min()
        let weekMax = days.compactMap(\.tmax).max()
        GlassCard {
            VStack(alignment: .leading, spacing: 6) {
                CardTitle(text: "8 天预报", systemImage: "calendar")
                    .padding(.bottom, 4)
                if days.isEmpty {
                    Text("暂无逐日数据")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.8))
                } else {
                    ForEach(days.indices, id: \.self) { index in
                        let day = days[index]
                        Button {
                            Haptics.tap()
                            onSelect(day)
                        } label: {
                            dailyRow(day: day, isToday: index == 0,
                                     weekMin: weekMin, weekMax: weekMax)
                        }
                        .buttonStyle(.plain)
                        .background(index == link.dayIndex
                                    ? Color.white.opacity(0.14) : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        if index < days.count - 1 {
                            Divider().overlay(Color.white.opacity(0.18))
                        }
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .animation(.easeInOut(duration: 0.25), value: link.dayIndex)
        }
    }

    private func dailyRow(day: DailyWeather, isToday: Bool,
                          weekMin: Double?, weekMax: Double?) -> some View {
        HStack(spacing: 10) {
            Text(WeatherFormat.weekdayLabel(dateString: day.date, isToday: isToday))
                .font(.subheadline.weight(isToday ? .bold : .medium))
                .foregroundStyle(.white)
                .frame(width: 44, alignment: .leading)
            VStack(spacing: 2) {
                Image(systemName: WeatherStyle.symbolName(condition: day.condition, isNight: false))
                    .foregroundStyle(WeatherStyle.symbolColor(condition: day.condition, isNight: false))
                Text((day.rainProb ?? 0) > 0 ? WeatherFormat.percent(day.rainProb) : " ")
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Color(red: 0.65, green: 0.85, blue: 1.0))
            }
            .frame(width: 40)
            Text(WeatherFormat.temp(day.tmin))
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.white.opacity(0.8))
                .frame(width: 40, alignment: .trailing)
            temperatureBar(tmin: day.tmin, tmax: day.tmax,
                           weekMin: weekMin, weekMax: weekMax)
            Text(WeatherFormat.temp(day.tmax))
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(.white)
                .frame(width: 40, alignment: .leading)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }

    private func temperatureBar(tmin: Double?, tmax: Double?,
                                weekMin: Double?, weekMax: Double?) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.black.opacity(0.22))
                if let tmin, let tmax, let weekMin, let weekMax, weekMax > weekMin {
                    let span = weekMax - weekMin
                    let start = CGFloat((tmin - weekMin) / span)
                    let width = max(CGFloat((tmax - tmin) / span), 0.04)
                    Capsule()
                        .fill(LinearGradient(
                            colors: [
                                Color(red: 0.35, green: 0.75, blue: 1.0),
                                Color(red: 0.45, green: 0.90, blue: 0.75),
                                Color(red: 1.0, green: 0.80, blue: 0.35),
                                Color(red: 1.0, green: 0.55, blue: 0.30),
                            ],
                            startPoint: .leading, endPoint: .trailing))
                        .frame(width: proxy.size.width * width)
                        .offset(x: proxy.size.width * start)
                }
            }
        }
        .frame(height: 6)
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
                glowLabel(today: today)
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

    @ViewBuilder
    private func glowLabel(today: DailyWeather?) -> some View {
        if let glow = glowText(today: today) {
            Label(glow, systemImage: "camera.fill")
                .font(.footnote).foregroundStyle(Color.white.opacity(0.9))
        }
    }

    private typealias SunMoonEvent = (name: String, symbol: String, time: String?)

    private func events(today: DailyWeather?) -> some View {
        let items: [SunMoonEvent] = [
            (name: "月落", symbol: "moonset.fill", time: today?.moonset),
            (name: "日出", symbol: "sunrise.fill", time: today?.sunrise),
            (name: "月出", symbol: "moonrise.fill", time: today?.moonrise),
            (name: "日落", symbol: "sunset.fill", time: today?.sunset),
        ]
        let sorted: [SunMoonEvent] = items.sorted { lhs, rhs in
            let lhsDate = WeatherFormat.parseISO8601(lhs.time) ?? Date.distantFuture
            let rhsDate = WeatherFormat.parseISO8601(rhs.time) ?? Date.distantFuture
            return lhsDate < rhsDate
        }
        return HStack(spacing: 0) {
            ForEach(sorted.indices, id: \.self) { i in
                eventColumn(event: sorted[i])
            }
        }
    }

    private func eventColumn(event: SunMoonEvent) -> some View {
        let iconColor: Color = event.name.contains("日")
            ? Color.yellow
            : Color(red: 0.85, green: 0.88, blue: 1.0)
        return VStack(spacing: 3) {
            Image(systemName: event.symbol)
                .foregroundStyle(iconColor)
            Text(event.name).font(.caption)
                .foregroundStyle(Color.white.opacity(0.75))
            Text(WeatherFormat.timeLabel(iso8601: event.time,
                                         utcOffsetSeconds: response.utcOffsetSeconds) ?? "--")
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(Color.white)
        }
        .frame(maxWidth: .infinity)
    }

    /// 蓝调/金色时刻 + 朝晚霞概率（本地估算：云量适中、湿度不高时概率高）。
    private func glowText(today: DailyWeather?) -> String? {
        guard let sunrise = WeatherFormat.parseISO8601(today?.sunrise),
              let sunset = WeatherFormat.parseISO8601(today?.sunset) else { return nil }
        let fmt: (Date) -> String = { d in
            let f = DateFormatter()
            f.dateFormat = "HH:mm"
            if let off = response.utcOffsetSeconds,
               let tz = TimeZone(secondsFromGMT: off) {
                f.timeZone = tz
            }
            return f.string(from: d)
        }
        let cloud: Double = response.extras?.cloudCover ?? 40
        let humidity: Double = response.current?.humidity ?? 60
        // 云量 20–70 最容易出霞，太晴没云、太阴全遮；湿度低更通透
        let cloudScore: Double
        if cloud < 20 {
            cloudScore = cloud / 20 * 40
        } else if cloud <= 70 {
            cloudScore = 40 + (cloud - 20) / 50 * 45
        } else {
            cloudScore = max(85 - (cloud - 70) * 2.5, 5)
        }
        let humidityScore: Double = max(0, (90 - humidity) / 90 * 15)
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
                historyContent
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var historyContent: some View {
        if let months {
            HistoryChartView(months: months)
            Text("Open-Meteo 历史数据，月均温中位数。")
                .font(.caption).foregroundStyle(Color.white.opacity(0.65))
        } else if loading {
            HStack(spacing: 10) {
                ProgressView().tint(Color.white)
                Text("拉取中…").font(.subheadline)
                    .foregroundStyle(Color.white.opacity(0.85))
            }
        } else {
            Button {
                Task { await load() }
            } label: {
                Label("查看近一年每月温度", systemImage: "arrow.down.circle.fill")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color.white)
            }
            if let errorText {
                Text(errorText).font(.footnote).foregroundStyle(Color.orange)
            }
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

    /// 有月均温的点：(月份, 均温)。显式类型，避免 compactMap 元组推断。
    private var points: [(month: HistoryMonth, mean: Double)] {
        var result: [(month: HistoryMonth, mean: Double)] = []
        for m in months {
            if let mean = m.mean {
                result.append((month: m, mean: mean))
            }
        }
        return result
    }

    var body: some View {
        if points.count < 2 {
            Text("暂无历史数据").font(.subheadline)
                .foregroundStyle(Color.white.opacity(0.8))
        } else {
            VStack(spacing: 4) {
                GeometryReader { geo in
                    chart(size: geo.size)
                }
                .frame(height: 130)
                monthLabels
            }
        }
    }

    private func chart(size: CGSize) -> some View {
        let pts = points
        let values: [Double] = pts.map { $0.mean }
        let lo = (values.min() ?? 0) - 2
        let hi = (values.max() ?? 1) + 2
        let w = size.width
        let h = size.height
        let stepX = w / CGFloat(max(pts.count - 1, 1))
        return ZStack {
            bandPath(pts: pts, lo: lo, hi: hi, height: h, stepX: stepX)
                .fill(Color.white.opacity(0.14))
            meanPath(pts: pts, lo: lo, hi: hi, height: h, stepX: stepX)
                .stroke(LinearGradient(colors: [Color.cyan, Color.yellow, Color.orange],
                                       startPoint: .leading, endPoint: .trailing),
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            dots(pts: pts, lo: lo, hi: hi, width: w, height: h, stepX: stepX)
        }
    }

    private func yPosition(value: Double, lo: Double, hi: Double, height: CGFloat) -> CGFloat {
        height - CGFloat((value - lo) / max(hi - lo, 0.1)) * (height - 34) - 20
    }

    /// 最高/最低带
    private func bandPath(pts: [(month: HistoryMonth, mean: Double)],
                          lo: Double, hi: Double,
                          height: CGFloat, stepX: CGFloat) -> Path {
        Path { path in
            var started = false
            for (i, p) in pts.enumerated() {
                guard let v = p.month.tmax else { continue }
                let pt = CGPoint(x: CGFloat(i) * stepX,
                                 y: yPosition(value: v, lo: lo, hi: hi, height: height))
                if started { path.addLine(to: pt) } else { path.move(to: pt); started = true }
            }
            for i in pts.indices.reversed() {
                guard let v = pts[i].month.tmin else { continue }
                path.addLine(to: CGPoint(x: CGFloat(i) * stepX,
                                         y: yPosition(value: v, lo: lo, hi: hi, height: height)))
            }
            path.closeSubpath()
        }
    }

    private func meanPath(pts: [(month: HistoryMonth, mean: Double)],
                          lo: Double, hi: Double,
                          height: CGFloat, stepX: CGFloat) -> Path {
        Path { path in
            for (i, p) in pts.enumerated() {
                let pt = CGPoint(x: CGFloat(i) * stepX,
                                 y: yPosition(value: p.mean, lo: lo, hi: hi, height: height))
                if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
            }
        }
    }

    private func dots(pts: [(month: HistoryMonth, mean: Double)],
                      lo: Double, hi: Double,
                      width: CGFloat, height: CGFloat, stepX: CGFloat) -> some View {
        ForEach(pts.indices, id: \.self) { i in
            dot(point: pts[i], index: i, lo: lo, hi: hi,
                width: width, height: height, stepX: stepX)
        }
    }

    @ViewBuilder
    private func dot(point: (month: HistoryMonth, mean: Double), index i: Int,
                     lo: Double, hi: Double,
                     width: CGFloat, height: CGFloat, stepX: CGFloat) -> some View {
        let x = CGFloat(i) * stepX
        let y = yPosition(value: point.mean, lo: lo, hi: hi, height: height)
        Circle().fill(Color.white).frame(width: 5, height: 5)
            .position(x: x, y: y)
        Text(WeatherFormat.temp(point.mean))
            .font(.caption2.weight(.semibold).monospacedDigit())
            .foregroundStyle(Color.white)
            .position(x: min(max(x, 18), width - 18), y: max(y - 13, 8))
    }

    private var monthLabels: some View {
        HStack(spacing: 0) {
            ForEach(points.indices, id: \.self) { i in
                Text(monthLabel(points[i].month.month))
                    .font(.caption2)
                    .foregroundStyle(Color.white.opacity(0.65))
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private func monthLabel(_ month: String) -> String {
        let parts = month.split(separator: "-")
        guard parts.count == 2, let m = Int(parts[1]) else { return month }
        return "\(m)月"
    }
}
