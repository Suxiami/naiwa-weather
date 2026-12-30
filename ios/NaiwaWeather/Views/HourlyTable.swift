import SwiftUI
import Combine


struct ScrollOffsetRequest {
    var x: CGFloat
    var animated: Bool
}

final class ForecastLink: ObservableObject {
    @Published private(set) var dayIndex = 0

    let hourRequests = PassthroughSubject<ScrollOffsetRequest, Never>()
    let dayRequests = PassthroughSubject<ScrollOffsetRequest, Never>()

    weak var activity: ScrollActivity?

    enum Driver { case none, hourly, daily, programmatic }
    private(set) var driver: Driver = .none
    private var programmaticUntil = Date.distantPast

    private var dayStartHours: [Int] = [0]
    private var hourCount = 168
    var hourViewportW: CGFloat = 320
    var dayViewportW: CGFloat = 320
    var dayCardsWidth: CGFloat = CGFloat(ForecastLink.dayCount) * ForecastLink.dayCardW
        + CGFloat(ForecastLink.dayCount - 1) * (ForecastLink.dayPitch - ForecastLink.dayCardW)

    static let colW: CGFloat = 56
    static let dayPitch: CGFloat = 106
    static let dayCardW: CGFloat = 96
    static let dayCount = 8
    private(set) var activeDayCount = 8

    func register(dayStartHours: [Int], hourCount: Int) {
        self.dayStartHours = dayStartHours
        self.hourCount = max(hourCount, 1)
        activeDayCount = min(max(dayStartHours.count, 1), Self.dayCount)
        if dayIndex >= activeDayCount { dayIndex = activeDayCount - 1 }
    }

    func registerDayViewport(width: CGFloat, cardsWidth: CGFloat) {
        if width > 0 { dayViewportW = width }
        if cardsWidth > 0 { dayCardsWidth = cardsWidth }
    }

    func registerHourViewport(width: CGFloat) {
        if width > 0 { hourViewportW = width }
    }

    func setDay(_ index: Int) {
        let clamped = min(max(index, 0), activeDayCount - 1)
        if dayIndex != clamped { dayIndex = clamped }
    }


    func userGrabbed(_ side: Driver) {
        driver = side
        syncActivity()
    }

    func userDecelerating(_ side: Driver) {
        if driver == .none || driver == side { driver = side }
        syncActivity()
    }

    func userIdle(_ side: Driver) {
        if driver == side { driver = .none }
        syncActivity()
    }

    private func syncActivity() {
        activity?.setLinked(driver != .none)
    }

    var isProgrammatic: Bool {
        driver == .programmatic && Date() < programmaticUntil
    }


    private var extendedStarts: [Double] {
        var starts = dayStartHours.map(Double.init)
        while starts.count < activeDayCount { starts.append(Double(hourCount)) }
        for i in 1..<starts.count { starts[i] = max(starts[i], starts[i - 1]) }
        return starts
    }

    private var hourMaxOffset: CGFloat {
        max(CGFloat(hourCount) * Self.colW - hourViewportW, 0)
    }

    private var maxDayFraction: Double {
        rawDayFraction(forHourOffset: hourMaxOffset)
    }

    func hourOffset(forDayFraction fraction: Double) -> CGFloat {
        let starts = extendedStarts
        let f = min(max(fraction, 0), maxDayFraction)
        let anchors = starts + [Double(hourCount)]
        let i = min(Int(f.rounded(.down)), activeDayCount - 1)
        let t = f - Double(i)
        let hourIndex = anchors[i] + (anchors[i + 1] - anchors[i]) * t
        return min(CGFloat(hourIndex) * Self.colW, hourMaxOffset)
    }

    private func rawDayFraction(forHourOffset x: CGFloat) -> Double {
        let starts = extendedStarts
        let anchors = starts + [Double(hourCount)]
        let hourIndex = Double(x / Self.colW)
        if hourIndex <= 0 { return 0 }
        for i in 0..<activeDayCount {
            let span = anchors[i + 1] - anchors[i]
            if span > 0, hourIndex < anchors[i + 1] {
                return Double(i) + (hourIndex - anchors[i]) / span
            }
        }
        return Double(activeDayCount)
    }

    func dayFraction(forHourOffset x: CGFloat) -> Double {
        rawDayFraction(forHourOffset: x)
    }

    func dayIndex(forHourOffset x: CGFloat) -> Int {
        if x >= hourMaxOffset - 0.5 { return activeDayCount - 1 }
        let starts = extendedStarts
        let probe = Double(x / Self.colW) + 2
        var result = 0
        for i in 0..<activeDayCount where starts[i] <= probe {
            if starts[i] < Double(hourCount) || i == 0 { result = i }
        }
        return result
    }

    private var dayMaxOffset: CGFloat {
        max(dayCardsWidth - dayViewportW, 0)
    }

    func dayOffset(forDayFraction fraction: Double) -> CGFloat {
        let span = maxDayFraction
        let f = min(max(fraction, 0), span)
        let maxOffset = dayMaxOffset
        guard maxOffset > 0, span > 0 else { return 0 }
        guard maxOffset < CGFloat(span) * Self.dayPitch else {
            return CGFloat(f) * Self.dayPitch
        }
        let k = Double(CGFloat(span) * Self.dayPitch / maxOffset)
        let t = f / span
        return maxOffset * CGFloat(1 - pow(1 - t, k))
    }

    func dayFraction(forDayOffset x: CGFloat) -> Double {
        let span = maxDayFraction
        let maxOffset = dayMaxOffset
        guard maxOffset > 0, span > 0, maxOffset < CGFloat(span) * Self.dayPitch else {
            return min(max(Double(x / Self.dayPitch), 0), span)
        }
        let k = Double(CGFloat(span) * Self.dayPitch / maxOffset)
        let ratio = min(max(Double(x / maxOffset), 0), 1)
        let t = 1 - pow(1 - ratio, 1 / k)
        return min(max(t * span, 0), span)
    }


    func hourlyScrolled(offsetX: CGFloat, viewportW: CGFloat) {
        hourViewportW = viewportW
        guard driver == .hourly else { return }
        setDay(dayIndex(forHourOffset: offsetX))
        let fraction = dayFraction(forHourOffset: offsetX)
        dayRequests.send(ScrollOffsetRequest(x: dayOffset(forDayFraction: fraction),
                                             animated: false))
    }

    func dailyScrolled(offsetX: CGFloat, viewportW: CGFloat) {
        dayViewportW = viewportW
        guard driver == .daily else { return }
        let fraction = dayFraction(forDayOffset: offsetX)
        setDay(Int(fraction.rounded()))
        hourRequests.send(ScrollOffsetRequest(x: hourOffset(forDayFraction: fraction),
                                              animated: false))
    }

    func animateToDay(_ index: Int) {
        driver = .programmatic
        syncActivity()
        programmaticUntil = Date().addingTimeInterval(0.7)
        setDay(index)
        let fraction = Double(index)
        hourRequests.send(ScrollOffsetRequest(x: hourOffset(forDayFraction: fraction),
                                              animated: true))
        dayRequests.send(ScrollOffsetRequest(x: dayOffset(forDayFraction: fraction),
                                             animated: true))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) { [weak self] in
            guard let self, self.driver == .programmatic else { return }
            self.driver = .none
            self.syncActivity()
        }
    }
}


struct HourlyTableData {
    struct Header {
        var symbol: String
        var color: Color
        var condition: String
        var pill: String?
    }
    struct Cell {
        var text: String
        var color: Color
    }

    let version: String
    let hours: [HourlyWeather]
    let days: [DailyWeather]
    let hourDay: [Int]
    let dayStarts: [Int]
    let headers: [Header]
    let conditionSegments: [(start: Int, count: Int, condition: String, color: Color)]
    let rows: [[Cell]]
    let yesterdayTemps: [Double?]
    let timeLabels: [String]
    let tempLo: Double
    let tempHi: Double

    init(response: WeatherResponse) {
        let hours = Array((response.hourly ?? []).prefix(168))
        let days = Array((response.daily ?? []).prefix(8))
        self.hours = hours
        self.days = days
        self.version = Self.versionKey(response: response, hours: hours)

        let offset = Int64(response.utcOffsetSeconds ?? TimeZone.current.secondsFromGMT())
        let dayStartsUnix: [Int64] = days.map { Self.dayStartUnix($0.date, offset: offset) ?? 0 }
        let firstDayNumber = dayStartsUnix.first.map { ($0 + offset) / 86400 }
        var hourDay: [Int] = []
        hourDay.reserveCapacity(hours.count)
        for hour in hours {
            let dayNumber = (hour.time + offset) / 86400
            let diff = firstDayNumber.map { Int(dayNumber - $0) } ?? 0
            hourDay.append(min(max(diff, 0), 7))
        }
        self.hourDay = hourDay

        var starts: [Int] = []
        for day in days.indices {
            if let first = hourDay.firstIndex(of: day) {
                starts.append(first)
            } else {
                starts.append(hours.count)
            }
        }
        if starts.isEmpty { starts = [0] }
        starts[0] = 0
        self.dayStarts = starts

        var headers: [Header] = []
        headers.reserveCapacity(hours.count)
        for (i, hour) in hours.enumerated() {
            let night = WeatherStyle.isNight(unixTime: hour.time, response: response)
            let isNewDay = i == 0 || hourDay[i] != hourDay[i - 1]
            var pill: String?
            if isNewDay {
                if days.indices.contains(hourDay[i]) {
                    let day = days[hourDay[i]]
                    pill = "\(Self.shortDate(day.date)) "
                        + WeatherFormat.weekdayLabel(dateString: day.date, isToday: hourDay[i] == 0)
                } else {
                    pill = Self.datePill(unixTime: hour.time, offset: offset)
                }
            }
            headers.append(Header(
                symbol: WeatherStyle.symbolName(condition: hour.condition, isNight: night),
                color: WeatherStyle.symbolColor(condition: hour.condition, isNight: night),
                condition: hour.condition ?? "--",
                pill: pill
            ))
        }
        self.headers = headers

        var segments: [(start: Int, count: Int, condition: String, color: Color)] = []
        for (i, hour) in hours.enumerated() {
            let condition = hour.condition ?? "--"
            if var last = segments.last, last.condition == condition,
               last.start + last.count == i {
                last.count += 1
                segments[segments.count - 1] = last
            } else {
                segments.append((start: i, count: 1, condition: condition,
                                 color: Self.conditionColor(condition)))
            }
        }
        self.conditionSegments = segments

        let uvFallback = response.daily?.first?.uvMax
        self.rows = [
            hours.map { Self.airCell($0.aqi) },
            hours.map { Self.uvCell($0.uvIndex ?? uvFallback) },
            hours.map { Self.windCell($0.windKmh, direction: $0.windDirDegree) },
            hours.map { Self.windCell($0.windGustKmh, direction: nil) },
            hours.map { Self.rainCell($0.rainProb, precipMm: $0.precipMm) },
            hours.indices.map { i in
                guard let conf = ConfidenceCalc.hourly(hours[i], index: i) else {
                    return Cell(text: "--", color: Color.primary.opacity(0.3))
                }
                return Cell(text: "\(conf.percent)%", color: conf.color)
            },
            hours.map { Self.tempCell($0.feelsLike) },
            hours.map { Self.percentCell($0.humidity,
                                         color: Color(red: 0.15, green: 0.55, blue: 0.60)) },
            hours.map { Self.pressureCell($0.pressure) },
            hours.map { Self.percentCell($0.cloudCover,
                                         color: Color(red: 0.45, green: 0.50, blue: 0.65)) },
        ]

        var yesterdayByHour: [Int64: Double] = [:]
        for point in response.yesterdayHourly ?? [] {
            if let temp = point.temp { yesterdayByHour[point.time] = temp }
        }
        let yesterday: [Double?] = hours.indices.map { i in
            if i >= 24 { return hours[i - 24].temp }
            let hour = hours[i]
            return yesterdayByHour[hour.time - 86400]
                ?? yesterdayByHour[hour.time - 86400 + 1800]
                ?? yesterdayByHour[hour.time - 86400 - 1800]
        }
        self.yesterdayTemps = yesterday

        self.timeLabels = hours.enumerated().map { i, hour in
            if i == 0 { return "现在" }
            let h = WeatherFormat.hourOfDay(unixTime: hour.time,
                                            utcOffsetSeconds: response.utcOffsetSeconds)
            return String(format: "%02d:00", h)
        }

        let temps = hours.compactMap(\.temp) + yesterday.compactMap { $0 }
        self.tempLo = (temps.min() ?? 0) - 1.5
        self.tempHi = (temps.max() ?? 1) + 2.0
    }

    static func versionKey(response: WeatherResponse, hours: [HourlyWeather]) -> String {
        let lat = response.location?.lat ?? 0
        let lon = response.location?.lon ?? 0
        var fingerprint = 0.0
        for (i, hour) in hours.enumerated() {
            fingerprint += (hour.temp ?? 0) * Double(i + 1)
                + (hour.rainProb ?? 0) * 0.01
                + (hour.feelsLike ?? 0) * 0.1
        }
        let unit = SharedStore.useFahrenheit ? "F" : "C"
        let firstDate = response.daily?.first?.date ?? ""
        let yesterdayCount = response.yesterdayHourly?.count ?? 0
        return "\(response.updatedAt ?? "")|\(hours.first?.time ?? 0)|\(hours.count)|\(lat)|\(lon)|\(Int(fingerprint * 10))|\(unit)|\(firstDate)|\(yesterdayCount)"
    }

    private static var cached: HourlyTableData?

    static func make(response: WeatherResponse) -> HourlyTableData {
        let hours = Array((response.hourly ?? []).prefix(168))
        let key = versionKey(response: response, hours: hours)
        if let cached, cached.version == key { return cached }
        let data = HourlyTableData(response: response)
        cached = data
        return data
    }

    private static func dayStartUnix(_ dateString: String, offset: Int64) -> Int64? {
        let parts = dateString.split(separator: "-").compactMap { Int64($0) }
        guard parts.count == 3 else { return nil }
        var y = parts[0]
        let m = parts[1]
        let d = parts[2]
        if m <= 2 { y -= 1 }
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let mp = (m + 9) % 12
        let doy = (153 * mp + 2) / 5 + d - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        let daysSinceEpoch = era * 146097 + doe - 719468
        return daysSinceEpoch * 86400 - offset
    }

    private static func datePill(unixTime: Int64, offset: Int64) -> String {
        let dayNumber = (unixTime + offset) / 86400
        let weekday = Int(((dayNumber % 7) + 7 + 4) % 7)
        let names = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
        let z = dayNumber + 719468
        let era = (z >= 0 ? z : z - 146096) / 146097
        let doe = z - era * 146097
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        return "\(m)/\(d) \(names[weekday])"
    }

    private static func shortDate(_ dateString: String) -> String {
        let parts = dateString.split(separator: "-")
        guard parts.count == 3 else { return dateString }
        return "\(parts[1])/\(parts[2])"
    }

    private static func airCell(_ v: Double?) -> Cell {
        guard let v else { return Cell(text: "--", color: Color.primary.opacity(0.3)) }
        let n = Int(v.rounded())
        switch v {
        case ..<51: return Cell(text: "\(n)优", color: Color(red: 0.10, green: 0.65, blue: 0.55))
        case ..<101: return Cell(text: "\(n)良", color: Color(red: 0.75, green: 0.70, blue: 0.15))
        case ..<151: return Cell(text: "\(n)轻污", color: .orange)
        case ..<201: return Cell(text: "\(n)中污", color: .red)
        default: return Cell(text: "\(n)重污", color: .purple)
        }
    }

    private static func uvCell(_ v: Double?) -> Cell {
        guard let v else { return Cell(text: "--", color: Color.primary.opacity(0.3)) }
        let n = Int(v.rounded())
        switch v {
        case ..<1: return Cell(text: "\(n)无", color: Color(red: 0.15, green: 0.60, blue: 0.35))
        case ..<3: return Cell(text: "\(n)很弱", color: Color(red: 0.25, green: 0.70, blue: 0.30))
        case ..<6: return Cell(text: "\(n)弱", color: Color(red: 0.80, green: 0.75, blue: 0.20))
        case ..<8: return Cell(text: "\(n)中等", color: .orange)
        case ..<11: return Cell(text: "\(n)强", color: .red)
        default: return Cell(text: "\(n)极强", color: .purple)
        }
    }

    private static func windCell(_ v: Double?, direction: Double?) -> Cell {
        guard let v else { return Cell(text: "--", color: Color.primary.opacity(0.3)) }
        let bounds: [Double] = [1, 6, 12, 20, 29, 39, 50, 62, 75, 89, 103, 118]
        var level = 12
        for (i, bound) in bounds.enumerated() where v < bound {
            level = i
            break
        }
        let color: Color
        switch level {
        case ..<3: color = Color(red: 0.25, green: 0.45, blue: 0.65)
        case ..<5: color = Color(red: 0.20, green: 0.60, blue: 0.75)
        case ..<7: color = .orange
        default: color = .red
        }
        var text = "\(level)级"
        if let direction {
            let arrows = ["↑", "↗", "→", "↘", "↓", "↙", "←", "↖"]
            let toward = (direction + 180).truncatingRemainder(dividingBy: 360)
            let sector = Int(((toward + 22.5).truncatingRemainder(dividingBy: 360)) / 45)
            text = arrows[sector] + text
        }
        return Cell(text: text, color: color)
    }

    private static func tempCell(_ v: Double?) -> Cell {
        guard let v else { return Cell(text: "--", color: Color.primary.opacity(0.3)) }
        let color: Color
        switch v {
        case ..<5: color = Color(red: 0.20, green: 0.45, blue: 0.85)
        case ..<15: color = Color(red: 0.15, green: 0.65, blue: 0.60)
        case ..<25: color = Color(red: 0.35, green: 0.70, blue: 0.30)
        case ..<32: color = .orange
        default: color = .red
        }
        return Cell(text: WeatherFormat.temp(v), color: color)
    }

    private static func percentCell(_ v: Double?, color: Color) -> Cell {
        guard let v else { return Cell(text: "--", color: Color.primary.opacity(0.3)) }
        return Cell(text: "\(Int(v.rounded()))%", color: color)
    }

    private static func pressureCell(_ v: Double?) -> Cell {
        guard let v else { return Cell(text: "--", color: Color.primary.opacity(0.3)) }
        return Cell(text: "\(Int(v.rounded()))",
                    color: Color(red: 0.40, green: 0.35, blue: 0.65))
    }

    private static func conditionColor(_ condition: String) -> Color {
        if condition.contains("雷") { return Color(red: 0.45, green: 0.30, blue: 0.80) }
        if condition.contains("雪") { return Color(red: 0.55, green: 0.75, blue: 0.95) }
        if condition.contains("雨") { return Color(red: 0.15, green: 0.40, blue: 0.90) }
        if condition.contains("雾") || condition.contains("霾") {
            return Color(red: 0.45, green: 0.55, blue: 0.50)
        }
        if condition.contains("晴") { return Color(red: 0.95, green: 0.60, blue: 0.15) }
        if condition.contains("多云") { return Color(red: 0.35, green: 0.55, blue: 0.85) }
        if condition.contains("阴") { return Color(red: 0.45, green: 0.50, blue: 0.60) }
        return Color(red: 0.20, green: 0.60, blue: 0.65)
    }

    private static func rainCell(_ v: Double?, precipMm: Double?) -> Cell {
        guard let v else {
            if let precipMm, precipMm >= 0.1 {
                return Cell(text: Self.mmText(precipMm) + "mm",
                            color: Color(red: 0.15, green: 0.40, blue: 0.95))
            }
            return Cell(text: "--", color: Color.primary.opacity(0.3))
        }
        let n = Int(v.rounded())
        let color: Color
        switch v {
        case ..<10: color = Color(red: 0.30, green: 0.40, blue: 0.55)
        case ..<30: color = Color(red: 0.20, green: 0.50, blue: 0.85)
        case ..<60: color = Color(red: 0.15, green: 0.40, blue: 0.95)
        default: color = Color(red: 0.45, green: 0.25, blue: 0.85)
        }
        if let precipMm, precipMm >= 0.1 {
            return Cell(text: "\(n)%·\(Self.mmText(precipMm))", color: color)
        }
        return Cell(text: "\(n)%", color: color)
    }

    private static func mmText(_ v: Double) -> String {
        let text = String(format: "%.1f", v)
        return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
    }
}


struct HourlyTableCard: View {
    let response: WeatherResponse
    let link: ForecastLink
    var onSelect: (HourlyWeather) -> Void = { _ in }

    private let data: HourlyTableData

    @AppStorage("hourlyRowAir") private var showAir = true
    @AppStorage("hourlyRowUV") private var showUV = true
    @AppStorage("hourlyRowWind") private var showWind = true
    @AppStorage("hourlyRowGust") private var showGust = true
    @AppStorage("hourlyRowRain") private var showRain = true
    @AppStorage("hourlyRowConf") private var showConf = false
    @AppStorage("hourlyRowFeels") private var showFeels = false
    @AppStorage("hourlyRowHumidity") private var showHumidity = false
    @AppStorage("hourlyRowPressure") private var showPressure = false
    @AppStorage("hourlyRowCloud") private var showCloud = false
    @AppStorage("hourlyScatter") private var scatter = false
    @State private var selectedIndex: Int?

    init(response: WeatherResponse, link: ForecastLink,
         onSelect: @escaping (HourlyWeather) -> Void = { _ in }) {
        self.response = response
        self.link = link
        self.onSelect = onSelect
        self.data = HourlyTableData.make(response: response)
    }

    private var visibleRows: [Int] {
        var rows: [Int] = []
        if showAir { rows.append(0) }
        if showUV { rows.append(1) }
        if showWind { rows.append(2) }
        if showGust { rows.append(3) }
        if showRain { rows.append(4) }
        if showConf { rows.append(5) }
        if showFeels { rows.append(6) }
        if showHumidity { rows.append(7) }
        if showPressure { rows.append(8) }
        if showCloud { rows.append(9) }
        return rows
    }

    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                headerRow
                selectionLine
                tableBody
                legendRow
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear {
            link.register(dayStartHours: data.dayStarts, hourCount: data.hours.count)
        }
        .onChange(of: data.version) { _, _ in
            link.register(dayStartHours: data.dayStarts, hourCount: data.hours.count)
        }
    }


    private var headerRow: some View {
        HStack(spacing: 8) {
            CardTitle(text: "逐小时预报", systemImage: "clock",
                      badge: response.hourly?.first?.votes.map { "模型共识 \($0) 票" })
            Spacer()
            sunTimes
            settingsMenu
        }
    }

    @ViewBuilder
    private var sunTimes: some View {
        if let today = response.daily?.first,
           let sunrise = Self.timeText(today.sunrise),
           let sunset = Self.timeText(today.sunset) {
            HStack(spacing: 8) {
                Label(sunrise, systemImage: "sunrise.fill")
                Label(sunset, systemImage: "sunset.fill")
            }
            .font(.caption2.weight(.medium).monospacedDigit())
            .foregroundStyle(Color.primary.opacity(0.85))
            .lineLimit(1)
            .fixedSize()
        }
    }

    private static func timeText(_ iso: String?) -> String? {
        guard let iso, let t = iso.firstIndex(of: "T") else { return nil }
        let rest = iso[iso.index(after: t)...]
        guard rest.count >= 5 else { return nil }
        return String(rest.prefix(5))
    }

    private var settingsMenu: some View {
        Menu {
            Toggle("空气", isOn: $showAir)
            Toggle("紫外线", isOn: $showUV)
            Toggle("风力", isOn: $showWind)
            Toggle("阵风", isOn: $showGust)
            Toggle("降雨", isOn: $showRain)
            Toggle("置信度", isOn: $showConf)
            Toggle("体感", isOn: $showFeels)
            Toggle("湿度", isOn: $showHumidity)
            Toggle("气压", isOn: $showPressure)
            Toggle("云量", isOn: $showCloud)
            Divider()
            Toggle("散点图", isOn: $scatter)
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
        .accessibilityLabel("自定义逐小时行")
    }

    private var selectionLine: some View {
        ZStack(alignment: .leading) {
            if let i = selectedIndex, data.hours.indices.contains(i) {
                selectedLine(hour: data.hours[i], index: i)
            } else {
                Text("点一列看该小时各源明细")
                    .font(.caption)
                    .foregroundStyle(Color.primary.opacity(0.55))
            }
        }
        .frame(height: 24)
    }

    private func selectedLine(hour: HourlyWeather, index: Int) -> some View {
        HStack(spacing: 8) {
            Text("\(dayPrefix(index: index))\(WeatherFormat.hourLabel(unixTime: hour.time, utcOffsetSeconds: response.utcOffsetSeconds)) \(hour.condition ?? "") \(WeatherFormat.temp(hour.temp))")
                .font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary)
            diffTag(hour: hour, index: index)
            Spacer()
            Button("各源明细") { onSelect(hour) }
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.cyan)
        }
    }

    private func dayPrefix(index: Int) -> String {
        guard data.hourDay.indices.contains(index) else { return "" }
        switch data.hourDay[index] {
        case 0: return "今天 "
        case 1: return "明天 "
        default:
            let day = data.hourDay[index]
            if data.days.indices.contains(day) {
                return WeatherFormat.weekdayLabel(dateString: data.days[day].date,
                                                  isToday: false) + " "
            }
            return "第 8 天 "
        }
    }

    @ViewBuilder
    private func diffTag(hour: HourlyWeather, index: Int) -> some View {
        if data.yesterdayTemps.indices.contains(index),
           let yesterdayTemp = data.yesterdayTemps[index],
           let temp = hour.temp {
            let diff = temp - yesterdayTemp
            Text(diff >= 0
                 ? "比昨天同小时高 \(Int(diff.rounded()))°"
                 : "比昨天同小时低 \(Int(abs(diff).rounded()))°")
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background((diff >= 0 ? Color.orange : Color.cyan).opacity(0.35), in: Capsule())
                .foregroundStyle(Color.primary)
        }
    }

    private var legendRow: some View {
        HStack(spacing: 16) {
            HStack(spacing: 6) {
                Capsule().fill(Color(red: 0.0, green: 0.78, blue: 0.50))
                    .frame(width: 22, height: 3)
                Text("当前温度")
            }
            HStack(spacing: 6) {
                DashedLine()
                    .stroke(Color.primary.opacity(0.55),
                            style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
                    .frame(width: 22, height: 3)
                Text("24h 前温度")
            }
            Spacer()
        }
        .font(.caption)
        .foregroundStyle(Color.primary.opacity(0.7))
    }


    private var tableHeight: CGFloat {
        HourlyTableLayout.headerH + HourlyTableLayout.spacing
            + HourlyTableLayout.canvasHeight(rowCount: visibleRows.count)
    }

    private var tableContentVersion: String {
        "\(data.version)|\(visibleRows)|\(scatter)|\(selectedIndex ?? -1)"
    }

    private var tableBody: some View {
        HStack(alignment: .top, spacing: 4) {
            labelColumn
            GeometryReader { proxy in
            LinkedScrollView(
                contentSize: CGSize(
                    width: HourlyTableLayout.contentWidth(hourCount: data.hours.count),
                    height: tableHeight),
                contentVersion: tableContentVersion,
                requests: link.hourRequests,
                onScroll: { x, viewportW in
                    link.hourlyScrolled(offsetX: x, viewportW: viewportW)
                },
                onGrab: { link.userGrabbed(.hourly) },
                onDecelerate: { link.userDecelerating(.hourly) },
                onIdle: { link.userIdle(.hourly) }
            ) {
                HourlyTableContent(
                    data: data,
                    visibleRows: visibleRows,
                    scatter: scatter,
                    selectedIndex: selectedIndex,
                    onTapColumn: { index in
                        Haptics.tap()
                        selectedIndex = selectedIndex == index ? nil : index
                        if data.hourDay.indices.contains(index) {
                            link.setDay(data.hourDay[index])
                        }
                    }
                )
                .equatable()
            }
            .frame(width: proxy.size.width, height: tableHeight)
            .onAppear { link.registerHourViewport(width: proxy.size.width) }
            .onChange(of: proxy.size.width) { _, width in
                link.registerHourViewport(width: width)
            }
            }
            .frame(height: tableHeight)
        }
    }

    private var labelColumn: some View {
        let labels = ["空气", "紫外线", "风力", "阵风", "降雨", "置信", "体感", "湿度", "气压", "云量"]
        return VStack(alignment: .trailing, spacing: HourlyTableLayout.spacing) {
            Color.clear.frame(width: 40, height: HourlyTableLayout.headerH)
            rowLabel("温度", height: HourlyTableLayout.chartH)
            ForEach(visibleRows, id: \.self) { row in
                rowLabel(labels[row], height: HourlyTableLayout.rowH)
            }
            Color.clear.frame(width: 40, height: HourlyTableLayout.timeH)
        }
        .frame(width: 40)
    }

    private func rowLabel(_ text: String, height: CGFloat) -> some View {
        Text(text)
            .font(.caption.weight(.medium))
            .foregroundStyle(Color.primary.opacity(0.75))
            .frame(width: 40, height: height, alignment: .trailing)
    }
}

enum HourlyTableLayout {
    static let colW: CGFloat = 56
    static let headerH: CGFloat = 66
    static let chartH: CGFloat = 122
    static let bandH: CGFloat = 24
    static let rowH: CGFloat = 30
    static let timeH: CGFloat = 22
    static let spacing: CGFloat = 6

    static func contentWidth(hourCount: Int) -> CGFloat {
        CGFloat(max(hourCount, 1)) * colW
    }

    static func canvasHeight(rowCount: Int) -> CGFloat {
        chartH + CGFloat(rowCount) * (spacing + rowH) + spacing + timeH
    }
}

struct HourlyTableContent: View, Equatable {
    let data: HourlyTableData
    let visibleRows: [Int]
    let scatter: Bool
    let selectedIndex: Int?
    var onTapColumn: (Int) -> Void = { _ in }

    static func == (lhs: HourlyTableContent, rhs: HourlyTableContent) -> Bool {
        lhs.data.version == rhs.data.version
            && lhs.visibleRows == rhs.visibleRows
            && lhs.scatter == rhs.scatter
            && lhs.selectedIndex == rhs.selectedIndex
    }

    private var contentWidth: CGFloat {
        HourlyTableLayout.contentWidth(hourCount: data.hours.count)
    }

    private var canvasHeight: CGFloat {
        HourlyTableLayout.canvasHeight(rowCount: visibleRows.count)
    }

    private static let segmentColumns = 24

    private var segmentCount: Int {
        max(1, (data.hours.count + Self.segmentColumns - 1) / Self.segmentColumns)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: HourlyTableLayout.spacing) {
            headerColumns
            HStack(spacing: 0) {
                ForEach(0..<segmentCount, id: \.self) { segment in
                    let startColumn = segment * Self.segmentColumns
                    let columns = min(Self.segmentColumns,
                                      data.hours.count - startColumn)
                    Canvas { context, size in
                        context.translateBy(
                            x: -CGFloat(startColumn) * HourlyTableLayout.colW,
                            y: 0)
                        draw(context: &context,
                             size: CGSize(width: contentWidth,
                                          height: size.height),
                             columns: startColumn..<(startColumn + max(columns, 1)))
                    }
                    .frame(width: CGFloat(max(columns, 1)) * HourlyTableLayout.colW,
                           height: canvasHeight)
                }
            }
        }
        .frame(width: contentWidth)
        .contentShape(Rectangle())
        .onTapGesture { location in
            guard location.y < HourlyTableLayout.headerH else { return }
            let index = Int(location.x / HourlyTableLayout.colW)
            if data.headers.indices.contains(index) {
                onTapColumn(index)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("逐小时预报表，点一列看该小时各源明细")
    }

    private var headerColumns: some View {
        HStack(spacing: 0) {
            ForEach(0..<segmentCount, id: \.self) { segment in
                let startColumn = segment * Self.segmentColumns
                let columns = min(Self.segmentColumns,
                                  data.headers.count - startColumn)
                Canvas { context, _ in
                    context.translateBy(
                        x: -CGFloat(startColumn) * HourlyTableLayout.colW, y: 0)
                    drawHeaders(context: &context,
                                columns: startColumn..<(startColumn + max(columns, 1)))
                }
                .frame(width: CGFloat(max(columns, 1)) * HourlyTableLayout.colW,
                       height: HourlyTableLayout.headerH)
            }
        }
        .frame(height: HourlyTableLayout.headerH)
    }

    private func drawHeaders(context: inout GraphicsContext, columns: Range<Int>) {
        let colW = HourlyTableLayout.colW
        let headerH = HourlyTableLayout.headerH
        for i in columns where data.headers.indices.contains(i) {
            let header = data.headers[i]
            let x = CGFloat(i) * colW
            let rect = CGRect(x: x + 2, y: 0, width: colW - 4, height: headerH)
            let shape = Path(roundedRect: rect, cornerRadius: 10)
            context.fill(shape, with: .color(Color.primary.opacity(
                selectedIndex == i ? 0.28 : 0.10)))
            context.stroke(shape, with: .color(Color.primary.opacity(
                selectedIndex == i ? 0.55 : 0.16)), lineWidth: 1)
            let centerX = x + colW / 2
            if let pill = header.pill {
                let text = context.resolve(
                    Text(pill).font(.caption2.weight(.bold))
                        .foregroundColor(.primary))
                let textSize = text.measure(in: CGSize(width: colW, height: 20))
                let pillRect = CGRect(x: centerX - textSize.width / 2 - 6, y: 4,
                                      width: textSize.width + 12, height: 17)
                context.fill(Path(roundedRect: pillRect, cornerRadius: 8.5),
                             with: .color(Color(red: 0.15, green: 0.55, blue: 0.45)
                                 .opacity(0.75)))
                context.draw(text, at: CGPoint(x: centerX, y: 12.5), anchor: .center)
            }
            if let symbol = UIImage(systemName: header.symbol)?
                .withTintColor(UIColor(header.color), renderingMode: .alwaysOriginal) {
                let side: CGFloat = 22
                context.draw(Image(uiImage: symbol),
                             in: CGRect(x: centerX - side / 2, y: 24,
                                        width: side, height: side))
            }
            let condition = context.resolve(
                Text(header.condition).font(.caption2)
                    .foregroundColor(Color.primary.opacity(0.85)))
            context.draw(condition, at: CGPoint(x: centerX, y: headerH - 9),
                         anchor: .center)
        }
    }


    private func chartPoint(_ i: Int, _ v: Double) -> CGPoint {
        let plotH = HourlyTableLayout.chartH - HourlyTableLayout.bandH
        return CGPoint(
            x: CGFloat(i) * HourlyTableLayout.colW + HourlyTableLayout.colW / 2,
            y: plotH - CGFloat((v - data.tempLo) / max(data.tempHi - data.tempLo, 0.1))
                * (plotH - 34) - 8
        )
    }

    private func draw(context: inout GraphicsContext, size: CGSize,
                      columns: Range<Int>) {
        let padded = max(columns.lowerBound - 1, 0)..<min(columns.upperBound + 1, data.hours.count)
        let green = Color(red: 0.0, green: 0.78, blue: 0.50)
        let chartH = HourlyTableLayout.chartH

        if let selected = selectedIndex, data.hours.indices.contains(selected) {
            let x = CGFloat(selected) * HourlyTableLayout.colW
            let rect = CGRect(x: x + 2, y: 0,
                              width: HourlyTableLayout.colW - 4, height: size.height)
            context.fill(Path(roundedRect: rect, cornerRadius: 12),
                         with: .color(Color.primary.opacity(0.10)))
            var guide = Path()
            guide.move(to: CGPoint(x: x + HourlyTableLayout.colW / 2, y: 0))
            guide.addLine(to: CGPoint(x: x + HourlyTableLayout.colW / 2, y: chartH))
            context.stroke(guide, with: .color(Color.primary.opacity(0.25)), lineWidth: 1)
        }

        var fill = Path()
        var started = false
        var firstX: CGFloat = 0
        var lastX: CGFloat = 0
        for (i, hour) in data.hours.enumerated() where padded.contains(i) {
            guard let v = hour.temp else { continue }
            let p = chartPoint(i, v)
            if started {
                fill.addLine(to: p)
            } else {
                fill.move(to: CGPoint(x: p.x, y: chartH - HourlyTableLayout.bandH))
                fill.addLine(to: p)
                firstX = p.x
                started = true
            }
            lastX = p.x
        }
        if started {
            fill.addLine(to: CGPoint(x: lastX, y: chartH - HourlyTableLayout.bandH))
            fill.addLine(to: CGPoint(x: firstX, y: chartH - HourlyTableLayout.bandH))
            fill.closeSubpath()
            context.fill(fill, with: .linearGradient(
                Gradient(colors: [green.opacity(0.35), green.opacity(0.02)]),
                startPoint: CGPoint(x: 0, y: 0),
                endPoint: CGPoint(x: 0, y: chartH)))
        }

        var yesterday = Path()
        started = false
        for i in data.yesterdayTemps.indices where padded.contains(i) {
            guard let v = data.yesterdayTemps[i] else { continue }
            let p = chartPoint(i, v)
            if started { yesterday.addLine(to: p) } else { yesterday.move(to: p); started = true }
        }
        context.stroke(yesterday, with: .color(Color.primary.opacity(0.55)),
                       style: StrokeStyle(lineWidth: 2, dash: [5, 4]))

        if !scatter {
            var line = Path()
            started = false
            for (i, hour) in data.hours.enumerated() where padded.contains(i) {
                guard let v = hour.temp else { continue }
                let p = chartPoint(i, v)
                if started { line.addLine(to: p) } else { line.move(to: p); started = true }
            }
            context.stroke(line, with: .color(green),
                           style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
        }

        for (i, hour) in data.hours.enumerated() where padded.contains(i) {
            guard let v = hour.temp else { continue }
            let p = chartPoint(i, v)
            let r: CGFloat = selectedIndex == i ? 5.5 : 3.5
            let dotRect = CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)
            context.fill(Path(ellipseIn: dotRect),
                         with: .color(Color(red: 0.10, green: 0.25, blue: 0.18)))
            context.stroke(Path(ellipseIn: dotRect), with: .color(green), lineWidth: 2)
            let label = Text(WeatherFormat.temp(v))
                .font(.caption.weight(.bold).monospacedDigit())
                .foregroundStyle(selectedIndex == i
                                 ? Color(red: 0.0, green: 0.72, blue: 0.48)
                                 : Color.primary)
            context.draw(label, at: CGPoint(x: p.x, y: max(p.y - 14, 8)), anchor: .center)
        }

        let bandY = chartH - HourlyTableLayout.bandH + 2
        for segment in data.conditionSegments where segment.start + segment.count > columns.lowerBound && segment.start < columns.upperBound {
            let rect = CGRect(
                x: CGFloat(segment.start) * HourlyTableLayout.colW + 2,
                y: bandY,
                width: CGFloat(segment.count) * HourlyTableLayout.colW - 4,
                height: HourlyTableLayout.bandH - 4
            )
            context.fill(Path(roundedRect: rect, cornerRadius: 6),
                         with: .color(segment.color.opacity(0.85)))
            if segment.count >= 2 {
                let text = Text(segment.condition)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Color.white)
                context.draw(text, at: CGPoint(x: rect.midX, y: rect.midY),
                             anchor: .center)
            }
        }

        var rowY = chartH + HourlyTableLayout.spacing
        for row in visibleRows {
            let cells = data.rows[row]
            for (i, cell) in cells.enumerated() where columns.contains(i) {
                let rect = CGRect(
                    x: CGFloat(i) * HourlyTableLayout.colW + 2,
                    y: rowY + 2,
                    width: HourlyTableLayout.colW - 4,
                    height: HourlyTableLayout.rowH - 4
                )
                context.fill(Path(roundedRect: rect, cornerRadius: 8),
                             with: .color(cell.color.opacity(0.95)))
                context.stroke(Path(roundedRect: rect, cornerRadius: 8),
                               with: .color(Color.primary.opacity(0.22)), lineWidth: 1)
                let text = Text(cell.text)
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(Color.white)
                context.draw(text, at: CGPoint(x: rect.midX, y: rect.midY), anchor: .center)
            }
            rowY += HourlyTableLayout.rowH + HourlyTableLayout.spacing
        }

        for (i, label) in data.timeLabels.enumerated() where columns.contains(i) {
            let isNow = i == 0
            let text = Text(label)
                .font(.caption.weight(isNow ? .bold : .medium).monospacedDigit())
                .foregroundStyle(isNow
                                 ? Color.primary
                                 : Color.primary.opacity(0.80))
            context.draw(text,
                         at: CGPoint(x: CGFloat(i) * HourlyTableLayout.colW
                                     + HourlyTableLayout.colW / 2,
                                     y: rowY + HourlyTableLayout.timeH / 2),
                         anchor: .center)
        }
    }
}

private struct DashedLine: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return path
    }
}
