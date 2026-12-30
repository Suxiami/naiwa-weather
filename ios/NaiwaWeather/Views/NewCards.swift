import SwiftUI

struct TempChangeCard: View {
    let response: WeatherResponse

    var body: some View {
        if let y = response.yesterday, let today = response.daily?.first,
           let tmax = today.tmax, let ymax = y.tmax {
            let diff = tmax - ymax
            if abs(diff) >= 2 {
                GlassCard() {
                    HStack(spacing: 12) {
                        Image(systemName: diff < 0 ? "thermometer.snowflake" : "thermometer.sun.fill")
                            .font(.title2)
                            .foregroundStyle(diff < 0 ? Color.cyan : Color.orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(headline(diff: diff))
                                .font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary)
                            Text(subtitle(ymax: ymax, tmax: tmax))
                                .font(.caption).foregroundStyle(Color.primary.opacity(0.75))
                        }
                        Spacer()
                    }
                    .padding(16)
                }
            }
        }
    }

    private func headline(diff: Double) -> String {
        let feels = response.current?.feelsLike ?? response.current?.temp
        let n = Int(abs(diff).rounded())
        if diff > 0 {
            guard let feels else { return "今天比昨天热 \(n)°" }
            switch feels {
            case ..<10:
                return "现在很冷，注意保暖"
            case ..<18:
                return "体感仍凉，别急着减衣"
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
            GlassCard() {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary.opacity(0.85))
                        Spacer()
                        Image(systemName: WeatherStyle.symbolName(condition: day.condition, isNight: false))
                            .foregroundStyle(WeatherStyle.symbolColor(condition: day.condition, isNight: false))
                    }
                    Text("\(WeatherFormat.tempValue(day.tmin))°–\(WeatherFormat.temp(day.tmax))")
                        .font(.title2.weight(.semibold).monospacedDigit()).foregroundStyle(Color.primary)
                    Text(day.condition ?? "--").font(.subheadline).foregroundStyle(Color.primary.opacity(0.9))
                    HStack(spacing: 8) {
                        if let aqi = day.aqi {
                            Label("AQI \(Int(aqi.rounded()))", systemImage: "aqi.medium")
                        }
                        if (day.rainProb ?? 0) > 0 {
                            Label(WeatherFormat.percent(day.rainProb), systemImage: "drop.fill")
                        }
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color(red: 0.15, green: 0.45, blue: 0.85))
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .buttonStyle(.plain)
    }
}

struct DailyCardConfig: Equatable {
    var showDayNight = true
    var showChange = true
    var showAir = true
    var showWind = true
    var showGust = false
    var showRain = false
    var showConfidence = true
    var trendStyle = false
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
        let confs = days.indices.map { ConfidenceCalc.daily(days[$0], index: $0) }
        self.confidences = confs.map { $0?.percent }
        self.confidenceColors = confs.map { $0?.color ?? Color.primary }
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
            .foregroundStyle(Color.primary)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Color.primary.opacity(0.16), in: Capsule())
            .overlay(Capsule().stroke(Color.primary.opacity(0.25), lineWidth: 1))
        }
        .accessibilityLabel("自定义天卡")
    }

    var body: some View {
        if !days.isEmpty {
            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        CardTitle(text: "未来 \(days.count) 天", systemImage: "calendar", badge: days.first?.votes.map { "共识 \($0) 票" })
                        Spacer()
                        customMenu
                    }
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
            .background(Color.primary.opacity(linked ? 0.22 : 0.08),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(linked
                                  ? WTheme.green.opacity(0.9)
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
            .foregroundStyle(Color.primary)
        Text(WeatherFormat.monthDayLabel(dateString: day.date))
            .font(.caption2).foregroundStyle(Color.primary.opacity(0.65))
        if config.showChange { changeTag }
        if config.showDayNight {
            Image(systemName: WeatherStyle.symbolName(condition: day.conditionDay ?? day.condition, isNight: false))
                .font(.title3)
                .foregroundStyle(WeatherStyle.symbolColor(condition: day.conditionDay ?? day.condition, isNight: false))
            Text(day.conditionDay ?? day.condition ?? "--")
                .font(.caption).foregroundStyle(Color.primary.opacity(0.9)).lineLimit(1)
        }
    }

    @ViewBuilder
    private var bottomPart: some View {
        if config.trendStyle {
            trendBar
        } else {
            Text("\(WeatherFormat.tempValue(day.tmin))°–\(WeatherFormat.temp(day.tmax))")
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(Color.primary)
        }
        if config.showDayNight {
            HStack(spacing: 3) {
                Image(systemName: "moon.fill").font(.caption2)
                Text(day.conditionNight ?? "--").font(.caption2).lineLimit(1)
            }
            .foregroundStyle(Color.primary.opacity(0.75))
        }
        if config.showWind, let wind = day.windMaxKmh {
            Label("\(windArrow(day.windDirDegree))\(WeatherFormat.wind(wind))",
                  systemImage: "wind")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(Color.primary.opacity(0.75))
        }
        if config.showGust, let gust = day.windGustMaxKmh {
            Label("阵风 \(WeatherFormat.wind(gust))", systemImage: "wind")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(Color.primary.opacity(0.75))
        }
        if config.showRain {
            Label("降雨 \(WeatherFormat.percent(day.rainProb))",
                  systemImage: "cloud.rain.fill")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(Color.primary.opacity(0.75))
        }
        if config.showAir, let aqi = day.aqi {
            Text("AQI \(Int(aqi.rounded()))")
                .font(.caption2.weight(.semibold).monospacedDigit())
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(aqiColor(aqi).opacity(0.35), in: Capsule())
                .foregroundStyle(Color.primary)
        }
        if config.showConfidence, let confidence {
            Text("置信 \(confidence)%")
                .font(.caption2.weight(.semibold).monospacedDigit())
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(confidenceColor.opacity(0.35), in: Capsule())
                .foregroundStyle(Color.primary)
        }
    }

    private var trendBar: some View {
        VStack(spacing: 4) {
            HStack {
                Text(WeatherFormat.temp(day.tmin))
                Spacer()
                Text(WeatherFormat.temp(day.tmax))
            }
            .font(.caption2.weight(.semibold).monospacedDigit())
            .foregroundStyle(Color.primary)
            GeometryReader { geo in
                let lo = weekMin ?? 0
                let span = max((weekMax ?? 1) - lo, 0.1)
                let start = CGFloat(((day.tmin ?? lo) - lo) / span)
                let end = CGFloat(((day.tmax ?? lo) - lo) / span)
                Capsule()
                    .fill(Color.primary.opacity(0.18))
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
                tag("平稳", Color.primary.opacity(0.5))
            }
        } else {
            tag("—", Color.primary.opacity(0.5))
        }
    }

    private func tag(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(color.opacity(0.30), in: Capsule())
            .foregroundStyle(Color.primary)
    }

    private func aqiColor(_ aqi: Double) -> Color {
        WeatherStyle.aqiColor(aqi)
    }
}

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
                CardTitle(text: "\(days.count) 天预报", systemImage: "calendar")
                    .padding(.bottom, 4)
                if days.isEmpty {
                    Text("暂无逐日数据")
                        .font(.subheadline)
                        .foregroundStyle(Color.primary.opacity(0.8))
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
                                    ? Color.primary.opacity(0.14) : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        if index < days.count - 1 {
                            Divider().overlay(Color.primary.opacity(0.18))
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
                .foregroundStyle(Color.primary)
                .frame(width: 44, alignment: .leading)
            VStack(spacing: 2) {
                Image(systemName: WeatherStyle.symbolName(condition: day.condition, isNight: false))
                    .foregroundStyle(WeatherStyle.symbolColor(condition: day.condition, isNight: false))
                Text((day.rainProb ?? 0) > 0 ? WeatherFormat.percent(day.rainProb) : " ")
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Color(red: 0.15, green: 0.45, blue: 0.85))
            }
            .frame(width: 40)
            Text(WeatherFormat.temp(day.tmin))
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(Color.primary.opacity(0.8))
                .frame(width: 40, alignment: .trailing)
            temperatureBar(tmin: day.tmin, tmax: day.tmax,
                           weekMin: weekMin, weekMax: weekMax)
            Text(WeatherFormat.temp(day.tmax))
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(Color.primary)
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

struct SunMoonCard: View {
    let response: WeatherResponse

    private var today: DailyWeather? {
        guard var day = response.daily?.first else { return nil }
        if let astro = response.astronomy {
            day.sunrise = day.sunrise ?? astro.sunrise
            day.sunset = day.sunset ?? astro.sunset
            day.moonrise = day.moonrise ?? astro.moonrise
            day.moonset = day.moonset ?? astro.moonset
            day.moonPhase = day.moonPhase ?? astro.moonPhase
        }
        return day
    }

    private var hasSunData: Bool {
        WeatherFormat.parseISO8601(today?.sunrise) != nil
            || WeatherFormat.parseISO8601(today?.sunset) != nil
            || WeatherFormat.parseISO8601(today?.moonrise) != nil
            || WeatherFormat.parseISO8601(today?.moonset) != nil
    }

    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                if hasSunData {
                    CardTitle(text: "日月之行", systemImage: "sun.and.horizon")
                    SunArcView(today: today, utcOffsetSeconds: response.utcOffsetSeconds,
                               showsLabels: false)
                    events(today: today)
                    glowLabel(today: today)
                    Divider().overlay(Color.primary.opacity(0.18))
                }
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
                .font(.footnote).foregroundStyle(Color.primary.opacity(0.9))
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
        let present = items.filter {
            WeatherFormat.parseISO8601($0.time) != nil
        }
        let sorted: [SunMoonEvent] = present.sorted { lhs, rhs in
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
                .foregroundStyle(Color.primary.opacity(0.75))
            Text(WeatherFormat.timeLabel(iso8601: event.time,
                                         utcOffsetSeconds: response.utcOffsetSeconds) ?? "--")
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(Color.primary)
        }
        .frame(maxWidth: .infinity)
    }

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

struct NearbyStationsCard: View {
    let stations: [NearbyStation]
    @State private var selected: NearbyStation?

    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                CardTitle(text: "附近气象站", systemImage: "antenna.radiowaves.left.and.right", badge: stations.first?.source)
                ForEach(stations) { station in
                    Button { selected = station } label: {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(station.name)
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                            Text(subtitle(station))
                                .font(.caption2)
                                .foregroundStyle(Color.primary.opacity(0.65))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        if let condition = station.condition, !condition.isEmpty {
                            Text(condition)
                                .font(.subheadline)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .frame(width: 48, alignment: .leading)
                                .layoutPriority(1)
                        }
                        Text(WeatherFormat.temp(station.temp))
                            .font(.subheadline.monospacedDigit())
                            .frame(width: 46, alignment: .trailing)
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.primary.opacity(0.45))
                    }
                    .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .sheet(item: $selected) { station in
            StationDetailView(station: station)
        }
    }

    private func subtitle(_ station: NearbyStation) -> String {
        var parts: [String] = []
        if let distance = station.distanceKm {
            parts.append(String(format: "%.1f km", distance))
        }
        if let source = station.source { parts.append(source) }
        if let observedAt = station.observedAt {
            let f = DateFormatter()
            f.dateFormat = "HH:mm"
            parts.append("\(f.string(from: Date(timeIntervalSince1970: observedAt))) 观测")
        }
        if let humidity = station.humidity {
            parts.append("湿度 \(Int(humidity.rounded()))%")
        }
        return parts.joined(separator: " · ")
    }
}

struct StationDetailView: View {
    let station: NearbyStation
    @Environment(\.dismiss) private var dismiss

    private var rows: [(String, String)] {
        var result: [(String, String)] = []
        if let v = station.temp { result.append(("温度", WeatherFormat.temp(v))) }
        if let v = station.condition, !v.isEmpty { result.append(("天气状况", v)) }
        if let v = station.humidity { result.append(("湿度", WeatherFormat.percent(v))) }
        if let v = station.dewPoint { result.append(("露点", WeatherFormat.temp(v))) }
        if let v = station.windKmh { result.append(("风速", WeatherFormat.wind(v))) }
        if let v = station.gustKmh { result.append(("极大风速", WeatherFormat.wind(v))) }
        if let v = station.distanceKm {
            result.append(("距离", String(format: "%.1f km", v)))
        }
        if let v = station.observedAt {
            let f = DateFormatter()
            f.dateFormat = "HH:mm"
            result.append(("观测时间", f.string(from: Date(timeIntervalSince1970: v))))
        }
        if let v = station.source { result.append(("来源", v)) }
        if let lat = station.lat, let lon = station.lon {
            result.append(("坐标", String(format: "%.4f, %.4f", lat, lon)))
        }
        return result
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Image(systemName: WeatherStyle.symbolName(
                            condition: station.condition, isNight: false))
                            .font(.title)
                            .foregroundStyle(WeatherStyle.symbolColor(
                                condition: station.condition, isNight: false))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(station.name)
                                .font(.title3.weight(.semibold))
                            Text(headline)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
                Section("详细数据") {
                    ForEach(rows, id: \.0) { row in
                        LabeledContent(row.0, value: row.1)
                    }
                }
            }
            .navigationTitle("气象站详情")
            .wListStyle()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationCornerRadius(28)
        .presentationDragIndicator(.visible)
    }

    private var headline: String {
        var parts: [String] = []
        if let condition = station.condition, !condition.isEmpty {
            parts.append(condition)
        }
        if station.temp != nil { parts.append(WeatherFormat.temp(station.temp)) }
        if let source = station.source { parts.append(source) }
        return parts.isEmpty ? "暂无实况数据" : parts.joined(separator: " · ")
    }
}

struct HistoryCard: View {
    let latitude: Double
    let longitude: Double
    var todayTmax: Double? = nil
    var todayTmin: Double? = nil
    var compact: Bool = false
    @State private var history: HistoryResponse?
    @State private var loading = false
    @State private var errorText: String?
    @State private var loadedKey: String?
    @State private var showDetail = false

    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    CardTitle(text: "历史天气", systemImage: "clock.arrow.circlepath", badge: "近一年")
                    Spacer()
                    if history != nil {
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.primary.opacity(0.45))
                    }
                }
                historyContent
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .onTapGesture {
            if history != nil { Haptics.tap(); showDetail = true }
        }
        .accessibilityLabel("历史天气，查看详情")
        .accessibilityAddTraits(.isButton)
        .sheet(isPresented: $showDetail) {
            if let history {
                HistoryDetailView(history: history,
                                  todayTmax: todayTmax, todayTmin: todayTmin)
            }
        }
        .task(id: "\(String(format: "%.2f", latitude)),\(String(format: "%.2f", longitude))") {
            await load()
        }
    }

    @ViewBuilder
    private var historyContent: some View {
        if let history {
            if let day = history.summary?.lastYearSameDay {
                LastYearTodayView(day: day, todayTmax: todayTmax, todayTmin: todayTmin)
            }
            Text("近一年月均温")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.primary.opacity(0.68))
            HistoryChartView(months: history.months,
                             chartHeight: compact ? 92 : 130)
            if compact {
                if let summary = history.summary {
                    HistoryKeyPointsView(summary: summary)
                }
            } else {
                HistoryMonthExtrasView(months: history.months)
                if let summary = history.summary {
                    HistorySummaryView(summary: summary)
                }
                Text("Open-Meteo 历史数据，月均温中位数。")
                    .font(.caption).foregroundStyle(Color.primary.opacity(0.65))
            }
        } else if loading {
            HStack(spacing: 10) {
                ProgressView().tint(Color.primary)
                Text("拉取中…").font(.subheadline)
                    .foregroundStyle(Color.primary.opacity(0.85))
            }
        } else {
            if let errorText {
                Text(errorText).font(.footnote).foregroundStyle(Color.orange)
                Button {
                    Task { await load() }
                } label: {
                    Label("重试", systemImage: "arrow.clockwise")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.primary)
                }
            } else {
                HStack(spacing: 10) {
                    ProgressView().tint(Color.primary)
                    Text("拉取中…").font(.subheadline)
                        .foregroundStyle(Color.primary.opacity(0.85))
                }
            }
        }
    }

    private func load() async {
        let key = "\(String(format: "%.2f", latitude)),\(String(format: "%.2f", longitude))"
        if loadedKey == key, history != nil { return }
        if loadedKey != key { history = nil }
        loading = true
        errorText = nil
        defer { loading = false }
        do {
            let result = try await WeatherService.fetchHistory(latitude: latitude, longitude: longitude)
            history = result
            loadedKey = key
        } catch is CancellationError {
        } catch {
            if !Task.isCancelled {
                errorText = ErrorText.chinese(for: error)
                    .map { "拉取失败：\($0)" }
            }
        }
    }
}

struct HistoryChartView: View {
    let months: [HistoryMonth]
    var chartHeight: CGFloat = 130
    var selectedMonth: String? = nil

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
                .foregroundStyle(Color.primary.opacity(0.8))
        } else {
            VStack(spacing: 4) {
                GeometryReader { geo in
                    chart(size: geo.size)
                }
                .frame(height: chartHeight)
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
                .fill(Color.primary.opacity(0.14))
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
        Circle().fill(Color.primary).frame(width: 5, height: 5)
            .position(x: x, y: y)
        Text(WeatherFormat.temp(point.mean))
            .font(.caption2.weight(.semibold).monospacedDigit())
            .foregroundStyle(Color.primary)
            .position(x: min(max(x, 16), width - 16),
                      y: max(y - (i % 2 == 0 ? 13 : 27), 8))
    }

    private var monthLabels: some View {
        HStack(spacing: 0) {
            ForEach(points.indices, id: \.self) { i in
                Text(monthLabel(points[i].month.month))
                    .font(.caption2)
                    .foregroundStyle(Color.primary.opacity(0.65))
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private func monthLabel(_ month: String) -> String {
        historyMonthAxisLabel(month, all: months.map(\.month))
    }
}

private func historyMonthLabel(_ month: String) -> String {
    let parts = month.split(separator: "-")
    guard parts.count == 2, let m = Int(parts[1]) else { return month }
    return "\(m)月"
}

func historyMonthAxisLabel(_ month: String, all: [String]) -> String {
    let parts = month.split(separator: "-")
    guard parts.count == 2, let m = Int(parts[1]) else { return month }
    let sameMonth = all.filter { $0.hasSuffix("-\(parts[1])") }
    if sameMonth.count > 1, let year = Int(parts[0]) {
        return "\(year % 100)年\(m)月"
    }
    return "\(m)月"
}

struct HistoryMonthExtrasView: View {
    let months: [HistoryMonth]

    private var precipMonths: [HistoryMonth] {
        months.filter { $0.precipMm != nil }
    }

    var body: some View {
        if !precipMonths.isEmpty {
            precipBars
        }
    }

    private var precipBars: some View {
        let pts = precipMonths
        let maxV = max(pts.compactMap(\.precipMm).max() ?? 0, 1)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("月降雨量")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.primary.opacity(0.75))
                Spacer()
                if let wettest = pts.max(by: { ($0.precipMm ?? 0) < ($1.precipMm ?? 0) }),
                   let value = wettest.precipMm {
                    Text("最多 \(historyMonthLabel(wettest.month)) \(Int(value.rounded())) mm")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Color.primary.opacity(0.75))
                }
            }
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(pts) { month in
                    let v = month.precipMm ?? 0
                    RoundedRectangle(cornerRadius: 2)
                        .fill(v > 0
                              ? Color(red: 0.45, green: 0.78, blue: 1.0).opacity(0.85)
                              : Color.primary.opacity(0.18))
                        .frame(height: max(CGFloat(v / maxV) * 44, 3))
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 48, alignment: .bottom)
            HStack(spacing: 0) {
                ForEach(pts) { month in
                    Text(historyMonthAxisLabel(month.month, all: pts.map(\.month)))
                        .font(.caption2)
                        .foregroundStyle(Color.primary.opacity(0.65))
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }

}

struct HistorySummaryView: View {
    let summary: HistorySummary

    private var cells: [(title: String, value: String)] {
        var result: [(title: String, value: String)] = []
        if let v = summary.annualPrecipMm {
            result.append(("年降雨量", "\(Int(v.rounded())) mm"))
        }
        if let v = summary.tmaxExtreme {
            result.append(("极端最高", String(format: "%.1f°", v)))
        }
        if let v = summary.tminExtreme {
            result.append(("极端最低", String(format: "%.1f°", v)))
        }
        if let v = summary.hotDays {
            result.append(("高温天数", "\(v) 天"))
        }
        return result
    }

    var body: some View {
        if !cells.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Divider().overlay(Color.primary.opacity(0.18))
                if !cells.isEmpty {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12),
                                        GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        ForEach(cells.indices, id: \.self) { i in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(cells[i].title)
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(Color.primary.opacity(0.75))
                                Text(cells[i].value)
                                    .font(.headline.monospacedDigit())
                                    .foregroundStyle(Color.primary)
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(WTheme.cardAlt,
                                        in: RoundedRectangle(cornerRadius: WTheme.innerRadius, style: .continuous))
                        }
                    }
                }
            }
        }
    }

}

struct LastYearTodayView: View {
    let day: HistoryLastYearSameDay
    var todayTmax: Double? = nil
    var todayTmin: Double? = nil

    private var compareText: String? {
        guard let today = todayTmax, let last = day.tmax else { return nil }
        let diff = Int((today - last).rounded())
        if diff > 0 { return "今天最高比去年高 \(diff)°" }
        if diff < 0 { return "今天最高比去年低 \(-diff)°" }
        return "今天最高和去年一样"
    }

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: WeatherStyle.symbolName(condition: day.condition, isNight: false))
                .font(.system(size: 30, weight: .medium))
                .foregroundStyle(WeatherStyle.symbolColor(condition: day.condition, isNight: false))
                .frame(width: 52, height: 52)
                .background(WTheme.green.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text("去年的今天")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.primary)
                    if let date = day.date, !date.isEmpty {
                        Text(WeatherFormat.monthDayLabel(dateString: date))
                            .font(.system(size: 12, weight: .medium).monospacedDigit())
                            .foregroundStyle(Color.primary.opacity(0.6))
                    }
                }
                Text("\(day.condition ?? "--") · \(WeatherFormat.tempRange(low: day.tmin, high: day.tmax))")
                    .font(.system(size: 17, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Color.primary)
                if let compareText {
                    Text(compareText)
                        .font(.system(size: 13))
                        .foregroundStyle(WTheme.green)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [WTheme.green.opacity(0.14), WTheme.cardAlt],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: WTheme.innerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: WTheme.innerRadius, style: .continuous)
                .strokeBorder(WTheme.line, lineWidth: 0.6)
        }
    }
}

struct HistoryKeyPointsView: View {
    let summary: HistorySummary

    var body: some View {
        let parts: [String] = [
            summary.annualPrecipMm.map { "年降雨 \(Int($0.rounded())) mm" },
            summary.tmaxExtreme.map { "极端最高 \(String(format: "%.1f°", $0))" },
            summary.tminExtreme.map { "极端最低 \(String(format: "%.1f°", $0))" },
            summary.hotDays.map { "高温 \($0) 天" },
        ].compactMap { $0 }
        if !parts.isEmpty {
            Text(parts.joined(separator: " · "))
                .font(.footnote.monospacedDigit())
                .foregroundStyle(Color.primary.opacity(0.8))
        }
    }
}

struct HistoryDetailView: View {
    let history: HistoryResponse
    var todayTmax: Double? = nil
    var todayTmin: Double? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var selectedMonth: String?

    private var selected: HistoryMonth? {
        history.months.first { $0.month == selectedMonth }
            ?? history.months.last
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 12) {
                    if let day = history.summary?.lastYearSameDay {
                        GlassCard {
                            VStack(alignment: .leading, spacing: 12) {
                                CardTitle(text: "去年的今天",
                                          systemImage: "clock.arrow.circlepath")
                                LastYearTodayView(day: day, todayTmax: todayTmax,
                                                  todayTmin: todayTmin)
                                sameDayYearsList
                            }
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    GlassCard {
                        VStack(alignment: .leading, spacing: 12) {
                            CardTitle(text: "近一年月均温",
                                      systemImage: "chart.line.uptrend.xyaxis",
                                      badge: "点月份看明细")
                            HistoryChartView(months: history.months,
                                             chartHeight: 150,
                                             selectedMonth: selected?.month)
                            monthPicker
                            if let selected { monthDetail(selected) }
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    GlassCard {
                        VStack(alignment: .leading, spacing: 12) {
                            CardTitle(text: "降雨与极值",
                                      systemImage: "cloud.rain")
                            HistoryMonthExtrasView(months: history.months)
                            if let summary = history.summary {
                                HistorySummaryView(summary: summary)
                            }
                            Text("Open-Meteo 历史数据，月均温中位数。")
                                .font(.caption)
                                .foregroundStyle(Color.primary.opacity(0.65))
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 32)
            }
            .background(PageBackground())
            .navigationTitle("历史天气")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
        .presentationCornerRadius(28)
        .presentationDragIndicator(.visible)
    }

    @ViewBuilder
    private var sameDayYearsList: some View {
        let years = (history.summary?.sameDayYears ?? [])
            .filter { $0.date != history.summary?.lastYearSameDay?.date }
        if !years.isEmpty {
            Divider().overlay(WTheme.line)
            Text("历年同一天")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.primary.opacity(0.68))
            ForEach(years, id: \.date) { day in
                HStack(spacing: 10) {
                    Image(systemName: WeatherStyle.symbolName(
                        condition: day.condition, isNight: false))
                        .foregroundStyle(WeatherStyle.symbolColor(
                            condition: day.condition, isNight: false))
                        .frame(width: 24)
                    Text(day.date.map { String($0.prefix(4)) + "年" } ?? "--")
                        .font(.subheadline.weight(.medium))
                    Text(day.condition ?? "--")
                        .font(.subheadline)
                        .foregroundStyle(Color.primary.opacity(0.8))
                    Spacer()
                    if let precip = day.precipMm, precip > 0 {
                        Text("雨 \(String(format: "%.1f", precip)) mm")
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(Color.primary.opacity(0.7))
                    }
                    Text(WeatherFormat.tempRange(low: day.tmin, high: day.tmax))
                        .font(.subheadline.monospacedDigit())
                }
            }
        }
    }

    private var monthPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(history.months) { month in
                    let isSelected = selected?.month == month.month
                    Button {
                        Haptics.tap()
                        withAnimation(WTheme.anim) { selectedMonth = month.month }
                    } label: {
                        Text(historyMonthAxisLabel(
                            month.month, all: history.months.map(\.month)))
                            .font(.footnote.weight(isSelected ? .semibold : .regular))
                            .foregroundStyle(isSelected ? Color.white : Color.primary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(isSelected ? WTheme.green : WTheme.cardAlt,
                                        in: Capsule())
                    }
                    .buttonStyle(PressableStyle())
                }
            }
        }
    }

    private func monthDetail(_ month: HistoryMonth) -> some View {
        let cells: [(String, String)] = [
            ("月均温", month.mean.map { String(format: "%.1f°", $0) } ?? "--"),
            ("平均最高", month.tmax.map { String(format: "%.1f°", $0) } ?? "--"),
            ("平均最低", month.tmin.map { String(format: "%.1f°", $0) } ?? "--"),
            ("月降雨量", month.precipMm.map { "\(Int($0.rounded())) mm" } ?? "--"),
            ("极端最高", month.tmaxExtreme.map { String(format: "%.1f°", $0) } ?? "--"),
            ("极端最低", month.tminExtreme.map { String(format: "%.1f°", $0) } ?? "--"),
            ("高温天数", month.hotDays.map { "\($0) 天" } ?? "--"),
        ]
        return LazyVGrid(
            columns: [GridItem(.flexible(), spacing: 12),
                      GridItem(.flexible(), spacing: 12)], spacing: 12) {
            ForEach(cells.indices, id: \.self) { i in
                VStack(alignment: .leading, spacing: 3) {
                    Text(cells[i].0)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.primary.opacity(0.75))
                    Text(cells[i].1)
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(Color.primary)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(WTheme.cardAlt,
                            in: RoundedRectangle(cornerRadius: WTheme.innerRadius,
                                                 style: .continuous))
            }
        }
    }
}
