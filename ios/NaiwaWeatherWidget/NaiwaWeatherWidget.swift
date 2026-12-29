import SwiftUI
import WidgetKit


struct WeatherEntry: TimelineEntry {
    var date: Date
    var response: WeatherResponse?
    var placeName: String
    var isConfigured: Bool

    var isStaleCache: Bool = false
}


struct WeatherTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> WeatherEntry {
        WeatherEntry(
            date: Date(),
            response: Self.sampleResponse,
            placeName: SharedStore.fallbackPlaceName,
            isConfigured: true
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (WeatherEntry) -> Void) {

        if context.isPreview {
            completion(placeholder(in: context))
            return
        }
        completion(
            WeatherEntry(
                date: Date(),
                response: SharedStore.cachedResponse(),
                placeName: SharedStore.lastPlaceName ?? SharedStore.fallbackPlaceName,
                isConfigured: SharedStore.isConfigured,
                isStaleCache: true
            )
        )
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WeatherEntry>) -> Void) {
        Task {
            let entry = await loadEntry()


            let cacheAge = SharedStore.cachedAt.map { Date().timeIntervalSince($0) } ?? 0
            let nextRefresh = Date().addingTimeInterval(max(30 * 60 - cacheAge, 5 * 60))
            completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
        }
    }


    private func loadEntry() async -> WeatherEntry {
        let placeName = SharedStore.lastPlaceName ?? SharedStore.fallbackPlaceName
        guard SharedStore.isConfigured else {
            return WeatherEntry(
                date: Date(),
                response: nil,
                placeName: placeName,
                isConfigured: false
            )
        }
        if let cachedAt = SharedStore.cachedAt,
           Date().timeIntervalSince(cachedAt) < 20 * 60,
           let cached = SharedStore.cachedResponse() {
            return WeatherEntry(
                date: Date(),
                response: cached,
                placeName: placeName,
                isConfigured: true
            )
        }
        do {
            let result = try await WeatherService.fetchFromSharedStore()
            SharedStore.saveCachedResponse(result.rawData)
            return WeatherEntry(
                date: Date(),
                response: result.response,
                placeName: placeName,
                isConfigured: true
            )
        } catch {
            return WeatherEntry(
                date: Date(),
                response: SharedStore.cachedResponse(),
                placeName: placeName,
                isConfigured: true,
                isStaleCache: true
            )
        }
    }

    private static var sampleResponse: WeatherResponse {
        WeatherResponse(
            updatedAt: nil,
            timezone: "Asia/Shanghai",
            utcOffsetSeconds: 28800,
            location: CoordinateDTO(lat: 25.07485, lon: 117.01775),
            current: CurrentWeather(
                condition: "多云",
                temp: 12,
                feelsLike: 10,
                humidity: 65,
                windKmh: 8,
                votes: "5/8",
                voteDetail: ["多云": 5, "晴": 3],
                sources: nil
            ),
            hourly: (0..<8).map { offset in
                HourlyWeather(
                    time: Int64(Date().timeIntervalSince1970) + Int64(offset * 3600),
                    condition: "多云",
                    temp: 12 + Double(offset),
                    tempRange: nil,
                    rainProb: 20,
                    rainProbMax: nil,
                    votes: "5/8",
                    voteDetail: nil,
                    sources: nil
                )
            },
            daily: (0..<4).map { offset in
                DailyWeather(
                    date: "2026-12-\(20 + offset)",
                    condition: "多云",
                    tmax: 15,
                    tmin: 4,
                    rainProb: 20,
                    votes: "6/9",
                    voteDetail: nil,
                    sources: nil
                )
            },
            warnings: nil,
            minutelySummary: nil,
            sourceStatus: nil
        )
    }
}


struct NaiwaWeatherWidget: Widget {
    let kind = "NaiwaWeatherWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: WeatherTimelineProvider()) { entry in
            WeatherWidgetView(entry: entry)
        }
        .configurationDisplayName("W")
        .description("多源共识天气：当前、逐小时和逐日预报。")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
        .contentMarginsDisabled()
    }
}

@main
struct NaiwaWeatherWidgetBundle: WidgetBundle {
    var body: some Widget {
        NaiwaWeatherWidget()
    }
}


struct WeatherWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WeatherEntry

    var body: some View {
        content
            .containerBackground(for: .widget) {
                ZStack {
                    WeatherStyle.skyGradient(for: entry.response, at: entry.date)
                    RadialGradient(
                        colors: [Color.white.opacity(0.20), Color.clear],
                        center: .topTrailing, startRadius: 0, endRadius: 260)
                    LinearGradient(
                        colors: [Color.clear, Color.black.opacity(0.22)],
                        startPoint: .center, endPoint: .bottom)
                }
            }
            .widgetURL(URL(string: "naiwaweather://open"))
    }

    @ViewBuilder
    private var content: some View {
        if !entry.isConfigured {
            unconfiguredView
        } else if let response = entry.response {
            switch family {
            case .accessoryCircular:
                accessoryCircular(response: response)
            case .accessoryRectangular:
                accessoryRectangular(response: response)
            case .accessoryInline:
                accessoryInline(response: response)
            case .systemSmall:
                smallView(response: response)
            case .systemLarge:
                largeView(response: response)
            default:
                mediumView(response: response)
            }
        } else {
            emptyView
        }
    }


    private var placeLabel: some View {
        HStack(spacing: 3) {
            Image(systemName: "location.fill")
                .font(.caption2)
            Text(entry.placeName)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
        }
        .foregroundStyle(.white)
    }

    private func conditionLine(response: WeatherResponse) -> some View {
        HStack(spacing: 6) {
            Text(response.current?.condition ?? "--")
                .font(.subheadline.weight(.medium))
            if let feels = response.current?.feelsLike {
                Text("体感 \(WeatherFormat.temp(feels))")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.9))
            }
            if let conf = ConfidenceCalc.current(response.current) {
                Text("置信 \(conf.percent)%")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(conf.color.opacity(0.40), in: Capsule())
            }
        }
        .foregroundStyle(.white)
        .lineLimit(1)
        .minimumScaleFactor(0.75)
    }

    private func highLowLine(response: WeatherResponse) -> some View {
        let today = response.daily?.first
        return Text("最高 \(WeatherFormat.temp(today?.tmax))  最低 \(WeatherFormat.temp(today?.tmin))")
            .font(.caption)
            .foregroundStyle(.white.opacity(0.9))
    }

    private func currentIcon(response: WeatherResponse, size: CGFloat) -> some View {
        let night = WeatherStyle.isNight(at: entry.date, response: response)
        return Image(systemName: WeatherStyle.symbolName(
            condition: response.current?.condition,
            isNight: night
        ))
        .font(.system(size: size))
        .foregroundStyle(WeatherStyle.symbolColor(
            condition: response.current?.condition,
            isNight: night
        ))
    }

    private func hourlyColumns(response: WeatherResponse, count: Int) -> some View {
        let hours = Array((response.hourly ?? []).prefix(count))
        return HStack(spacing: 0) {
            ForEach(hours.indices, id: \.self) { index in
                let hour = hours[index]
                let night = WeatherStyle.isNight(unixTime: hour.time, response: response)
                VStack(spacing: 5) {
                    Text(
                        index == 0
                            ? "现在"
                            : WeatherFormat.hourLabel(
                                unixTime: hour.time,
                                utcOffsetSeconds: response.utcOffsetSeconds
                            )
                    )
                    .font(.caption2.weight(index == 0 ? .bold : .medium))
                    .foregroundStyle(.white.opacity(0.9))
                    Image(systemName: WeatherStyle.symbolName(condition: hour.condition, isNight: night))
                        .font(.body)
                        .foregroundStyle(WeatherStyle.symbolColor(condition: hour.condition, isNight: night))
                    Text((hour.rainProb ?? 0) > 0 ? WeatherFormat.percent(hour.rainProb) : " ")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Color(red: 0.65, green: 0.85, blue: 1.0))
                    Text(WeatherFormat.temp(hour.temp))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.white)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }


    private func accessoryCircular(response: WeatherResponse) -> some View {
        let today = response.daily?.first
        let lo = min(today?.tmin ?? -10, response.current?.temp ?? 0) - 5
        let hi = max(today?.tmax ?? 40, response.current?.temp ?? 0) + 5
        return Gauge(value: min(max(response.current?.temp ?? lo, lo), hi), in: lo...hi) {
            Image(systemName: WeatherStyle.symbolName(
                condition: response.current?.condition,
                isNight: WeatherStyle.isNight(at: entry.date, response: response)))
        } currentValueLabel: {
            Text(WeatherFormat.temp(response.current?.temp))
                .font(.headline.monospacedDigit())
        }
        .gaugeStyle(.accessoryCircular)
    }

    private func accessoryRectangular(response: WeatherResponse) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: WeatherStyle.symbolName(
                    condition: response.current?.condition,
                    isNight: WeatherStyle.isNight(at: entry.date, response: response)))
                Text("\(entry.placeName) \(WeatherFormat.temp(response.current?.temp))")
                    .font(.headline)
                    .lineLimit(1)
            }
            Text("\(response.current?.condition ?? "--") · 体感 \(WeatherFormat.temp(response.current?.feelsLike)) · 最高 \(WeatherFormat.temp(response.daily?.first?.tmax)) 最低 \(WeatherFormat.temp(response.daily?.first?.tmin))")
                .font(.caption)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            if let summary = response.minutelySummary, !summary.isEmpty {
                Text(summary).font(.caption2).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func accessoryInline(response: WeatherResponse) -> some View {
        Label(
            "\(WeatherFormat.temp(response.current?.temp)) \(response.current?.condition ?? "")",
            systemImage: WeatherStyle.symbolName(
                condition: response.current?.condition,
                isNight: WeatherStyle.isNight(at: entry.date, response: response))
        )
    }


    private func glassPanel<Content: View>(
        @ViewBuilder content: () -> Content
    ) -> some View {
        content()
            .background {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(Color.white.opacity(0.10))
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.20), lineWidth: 0.5)
                    }
            }
    }


    private func smallView(response: WeatherResponse) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top) {
                placeLabel
                Spacer()
                currentIcon(response: response, size: 26)
            }
            Spacer(minLength: 0)
            Text(WeatherFormat.temp(response.current?.temp))
                .font(.system(size: 52, weight: .thin))
                .foregroundStyle(.white)
            conditionLine(response: response)
            highLowLine(response: response)
            if entry.isStaleCache {
                Text("缓存数据").font(.caption2).foregroundStyle(.white.opacity(0.7))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func mediumView(response: WeatherResponse) -> some View {
        VStack(spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    placeLabel
                    Text(WeatherFormat.temp(response.current?.temp))
                        .font(.system(size: 44, weight: .thin))
                        .foregroundStyle(.white)
                    conditionLine(response: response)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 6) {
                    currentIcon(response: response, size: 34)
                    highLowLine(response: response)
                    if entry.isStaleCache {
                        Text("缓存数据")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }
            }
            glassPanel {
                hourlyColumns(response: response, count: 5)
                    .padding(.vertical, 10)
                    .padding(.horizontal, 8)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func largeView(response: WeatherResponse) -> some View {
        let days = Array((response.daily ?? []).prefix(6))
        let weekMin = (response.daily ?? []).compactMap(\.tmin).min()
        let weekMax = (response.daily ?? []).compactMap(\.tmax).max()
        return VStack(spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    placeLabel
                    Text(WeatherFormat.temp(response.current?.temp))
                        .font(.system(size: 48, weight: .thin))
                        .foregroundStyle(.white)
                    conditionLine(response: response)
                    highLowLine(response: response)
                }
                Spacer()
                currentIcon(response: response, size: 42)
            }

            glassPanel {
                hourlyColumns(response: response, count: 6)
                    .padding(.vertical, 10)
                    .padding(.horizontal, 8)
            }

            glassPanel {
                VStack(spacing: 0) {
                    ForEach(days.indices, id: \.self) { index in
                        dailyRow(
                            day: days[index],
                            isToday: index == 0,
                            weekMin: weekMin,
                            weekMax: weekMax
                        )
                        if index < days.count - 1 {
                            Divider()
                                .overlay(Color.white.opacity(0.18))
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func dailyRow(
        day: DailyWeather,
        isToday: Bool,
        weekMin: Double?,
        weekMax: Double?
    ) -> some View {
        HStack(spacing: 8) {
            Text(WeatherFormat.weekdayLabel(dateString: day.date, isToday: isToday))
                .font(.subheadline.weight(isToday ? .bold : .medium))
                .foregroundStyle(.white)
                .frame(width: 44, alignment: .leading)
            Image(systemName: WeatherStyle.symbolName(condition: day.condition, isNight: false))
                .foregroundStyle(WeatherStyle.symbolColor(condition: day.condition, isNight: false))
                .frame(width: 24)
            Text((day.rainProb ?? 0) > 0 ? WeatherFormat.percent(day.rainProb) : " ")
                .font(.caption2.weight(.semibold).monospacedDigit())
                .foregroundStyle(Color(red: 0.65, green: 0.85, blue: 1.0))
                .frame(width: 36, alignment: .leading)
            Text(WeatherFormat.temp(day.tmin))
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.white.opacity(0.8))
                .frame(width: 36, alignment: .trailing)
            temperatureBar(tmin: day.tmin, tmax: day.tmax, weekMin: weekMin, weekMax: weekMax)
            Text(WeatherFormat.temp(day.tmax))
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(.white)
                .frame(width: 36, alignment: .leading)
        }
        .padding(.vertical, 7)
    }

    private func temperatureBar(
        tmin: Double?,
        tmax: Double?,
        weekMin: Double?,
        weekMax: Double?
    ) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.black.opacity(0.22))
                if let tmin, let tmax, let weekMin, let weekMax, weekMax > weekMin {
                    let span = weekMax - weekMin
                    let start = CGFloat((tmin - weekMin) / span)
                    let width = max(CGFloat((tmax - tmin) / span), 0.04)
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.35, green: 0.75, blue: 1.0),
                                    Color(red: 0.45, green: 0.90, blue: 0.75),
                                    Color(red: 1.0, green: 0.80, blue: 0.35),
                                    Color(red: 1.0, green: 0.55, blue: 0.30),
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: proxy.size.width * width)
                        .offset(x: proxy.size.width * start)
                }
            }
        }
        .frame(height: 6)
    }


    private var unconfiguredView: some View {
        VStack(spacing: 10) {
            Image(systemName: "cloud.sun.fill")
                .font(.system(size: 36))
                .foregroundStyle(.yellow)
            Text("W")
                .font(.headline)
                .foregroundStyle(.white)
            Text("请先打开 App，在设置里填写接口地址和访问令牌。")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.85))
                .multilineTextAlignment(.center)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyView: some View {
        VStack(spacing: 10) {
            Image(systemName: "cloud.slash.fill")
                .font(.system(size: 36))
                .foregroundStyle(.white.opacity(0.8))
            Text("暂无数据")
                .font(.headline)
                .foregroundStyle(.white)
            Text("点开 App 刷新一下。")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.85))
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
