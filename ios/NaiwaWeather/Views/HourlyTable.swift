import SwiftUI
import Combine

// MARK: - 逐小时表 ↔ 8 天卡 联动协调器
//
// 按天对齐的共享进度映射（学彩云的跟手联动），不是 scrollTo 跳转：
// - 划天卡：天卡 offset → 天进度（小数）→ 逐小时表 offset，逐帧跟随手指
// - 划逐小时表：表 offset → 天进度 → 天卡 offset 逐帧跟随，高亮只在跨天时发布
// - 谁在被用户划谁是 driver，另一边只接收不回传，避免两边打架/抖动
// - 点天卡：两边一起动画到对应位置（programmatic 期间屏蔽映射回传）
//
// 性能要点：两边都是 UIKit UIScrollView 桥（LinkedScrollView），
// 联动每帧直接改对面 contentOffset，不进 SwiftUI 状态、不触发整树重算；
// dayIndex 只在跨天时 @Published 一次。

struct ScrollOffsetRequest {
    var x: CGFloat
    var animated: Bool
}

final class ForecastLink: ObservableObject {
    /// 联动高亮的天（0=今天）。只在跨天时变化，观察它的只有天卡/天列表。
    @Published private(set) var dayIndex = 0

    let hourRequests = PassthroughSubject<ScrollOffsetRequest, Never>()
    let dayRequests = PassthroughSubject<ScrollOffsetRequest, Never>()

    /// 滚动状态上报（背景暂停用），ContentView 注入。
    weak var activity: ScrollActivity?

    enum Driver { case none, hourly, daily, programmatic }
    private(set) var driver: Driver = .none
    private var programmaticUntil = Date.distantPast

    /// 每天在逐小时表中的起始小时下标（由逐小时表注册，如 [0, 3, 27]）
    private var dayStartHours: [Int] = [0]
    private var hourCount = 168
    var hourViewportW: CGFloat = 320
    var dayViewportW: CGFloat = 320
    /// 天卡条内容总宽（8 张卡 + 间距），由 DailyScrollCard 注册。
    /// 尾部钳制要用它算最大 offset，默认按 8 天算。
    var dayCardsWidth: CGFloat = CGFloat(ForecastLink.dayCount) * ForecastLink.dayCardW
        + CGFloat(ForecastLink.dayCount - 1) * (ForecastLink.dayPitch - ForecastLink.dayCardW)

    static let colW: CGFloat = 56
    static let dayPitch: CGFloat = 106   // 天卡 96 + 间距 10
    static let dayCardW: CGFloat = 96
    static let dayCount = 8

    func register(dayStartHours: [Int], hourCount: Int) {
        self.dayStartHours = dayStartHours
        self.hourCount = max(hourCount, 1)
    }

    /// 天卡条视口宽 + 内容总宽（DailyScrollCard 出现/尺寸变化时注册，
    /// 尾部钳制的上限靠这两个数；滚动中不变，不进热路径）。
    func registerDayViewport(width: CGFloat, cardsWidth: CGFloat) {
        if width > 0 { dayViewportW = width }
        if cardsWidth > 0 { dayCardsWidth = cardsWidth }
    }

    /// 逐小时表视口宽（表格出现/尺寸变化时注册）：算逐小时最大 offset 用，
    /// 联动终点要对准它，两边才同时到底。
    func registerHourViewport(width: CGFloat) {
        if width > 0 { hourViewportW = width }
    }

    func setDay(_ index: Int) {
        let clamped = min(max(index, 0), Self.dayCount - 1)
        if dayIndex != clamped { dayIndex = clamped }
    }

    // MARK: driver 管理

    /// 手指按下（tracking）永远抢占；惯性（decelerating）只在没人驱动时接管。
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

    // MARK: 映射

    /// 补齐到 8 天的起始小时：168 小时从当前整点起跨 8 个日历日，
    /// 8 张天卡每一天在表里都有真实对应小时（凌晨 0 点整时第 8 天
    /// 恰好没有小时，起始记为表尾，映射靠尾部钳制对齐）。
    private var extendedStarts: [Double] {
        var starts = dayStartHours.map(Double.init)
        while starts.count < Self.dayCount { starts.append(Double(hourCount)) }
        for i in 1..<starts.count { starts[i] = max(starts[i], starts[i - 1]) }
        return starts
    }

    /// 逐小时表最大 offset：内容总宽 − 视口宽。
    private var hourMaxOffset: CGFloat {
        max(CGFloat(hourCount) * Self.colW - hourViewportW, 0)
    }

    /// 联动进度上限：逐小时滚到底时的天进度。
    /// 进度定义为分段线性过 (每天起始小时, 天序) 再加虚拟终点
    /// (表尾小时数, 8)：最后一天那截尾巴（不足 24 小时）也占一段进度，
    /// 所以逐小时到底 ↔ 进度上限 ↔ 天卡到底，两边同时停，
    /// 不再出现天卡到底了逐小时后面还有一大坨可划。
    private var maxDayFraction: Double {
        rawDayFraction(forHourOffset: hourMaxOffset)
    }

    /// 天进度 → 逐小时表 offset（分段线性，终点钳到表尾最大 offset）
    func hourOffset(forDayFraction fraction: Double) -> CGFloat {
        let starts = extendedStarts
        let f = min(max(fraction, 0), maxDayFraction)
        // 锚点：每天起始小时对应整数进度，表尾对应进度 8
        let anchors = starts + [Double(hourCount)]
        let i = min(Int(f.rounded(.down)), Self.dayCount - 1)
        let t = f - Double(i)
        let hourIndex = anchors[i] + (anchors[i + 1] - anchors[i]) * t
        return min(CGFloat(hourIndex) * Self.colW, hourMaxOffset)
    }

    /// 逐小时表 offset → 天进度（上式的逆映射，不做上限钳制，
    /// 橡皮筋越界时进度可略超上限，天卡侧再钳）
    private func rawDayFraction(forHourOffset x: CGFloat) -> Double {
        let starts = extendedStarts
        let anchors = starts + [Double(hourCount)]
        let hourIndex = Double(x / Self.colW)
        if hourIndex <= 0 { return 0 }
        for i in 0..<Self.dayCount {
            let span = anchors[i + 1] - anchors[i]
            if span > 0, hourIndex < anchors[i + 1] {
                return Double(i) + (hourIndex - anchors[i]) / span
            }
        }
        return Double(Self.dayCount)
    }

    func dayFraction(forHourOffset x: CGFloat) -> Double {
        rawDayFraction(forHourOffset: x)
    }

    /// 逐小时表 offset → 高亮哪天（探针取左缘后 2 列，和旧版行为一致；
    /// 滚到底直接高亮最后一天，凌晨尾巴为零时也对得上）
    func dayIndex(forHourOffset x: CGFloat) -> Int {
        if x >= hourMaxOffset - 0.5 { return Self.dayCount - 1 }
        let starts = extendedStarts
        let probe = Double(x / Self.colW) + 2
        var result = 0
        for i in 0..<Self.dayCount where starts[i] <= probe {
            if starts[i] < Double(hourCount) || i == 0 { result = i }
        }
        return result
    }

    /// 天卡条最大 offset：卡片总宽 − 视口宽（尾部钳制）。
    /// 滚到这里最后一天右缘正好贴视口右缘、最后几张卡排满，
    /// 不再靠尾部留白把最后一天顶到左缘（2.0 那样右边露大片空白，
    /// 看着像数据丢了）。
    private var dayMaxOffset: CGFloat {
        max(dayCardsWidth - dayViewportW, 0)
    }

    /// 天进度 → 天卡条 offset：按天对齐 + 尾部钳制。
    ///
    /// 8 张卡总宽 838pt、视口约 361pt，最大 offset 约 477pt，
    /// 不够进度上限 × 卡距让每一天都顶到左缘。所以用平滑曲线
    /// offset = maxOffset × (1 − (1 − t)^k)，t = 进度 / 进度上限：
    /// k 取 (进度上限 × 卡距) / maxOffset，起点斜率正好是一天一张卡距，
    /// 前几天接近顶左缘对齐；越靠尾部斜率越小、自然减速，
    /// 进度到上限时 offset = maxOffset，最后一天高亮但不顶左缘，
    /// 最后几张卡正常排满视口、右边不露空白。
    /// 曲线严格单调，有解析逆映射（见下），两端严格对应、全程可逆：
    /// 进度 0 ↔ offset 0（今天、现在），进度上限 ↔ 两边同时到底，
    /// 中间逐帧跟手无折点，划回最左逐小时也回得来。
    func dayOffset(forDayFraction fraction: Double) -> CGFloat {
        let span = maxDayFraction
        let f = min(max(fraction, 0), span)
        let maxOffset = dayMaxOffset
        // 卡片全装得下不用滚；视口极窄、maxOffset 够进度上限 × 卡距时
        // 退化为纯左缘对齐
        guard maxOffset > 0, span > 0 else { return 0 }
        guard maxOffset < CGFloat(span) * Self.dayPitch else {
            return CGFloat(f) * Self.dayPitch
        }
        let k = Double(CGFloat(span) * Self.dayPitch / maxOffset)
        let t = f / span
        return maxOffset * CGFloat(1 - pow(1 - t, k))
    }

    /// 天卡条 offset → 天进度（上式的逆映射，边界严格对应；
    /// 橡皮筋越界 offset 先钳到 0…maxOffset 再反算）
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

    // MARK: 两边滚动回调（只在 driver 是自己时回传对面）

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

    /// 点天卡：两边一起平滑滚到对应天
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

// MARK: - 预计算数据（init 时算一次，滚动/选中变化不重算）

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
    /// 状况分段（连续同状况合并）：温度线下方底色带 + 状况文字对齐时段
    let conditionSegments: [(start: Int, count: Int, condition: String, color: Color)]
    /// 固定顺序：空气 / 紫外线 / 风力 / 阵风 / 降雨 / 置信 / 体感 / 湿度 / 气压 / 云量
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
        // 168 小时从现在起算会跨到第 8 个日历日，那几小时归属记为 7，
        // 与第 8 张天卡一一对应。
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
                    // 逐日数据缺第 8 天时（旧接口）按真实日期显示，不冒充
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
            hours.map { Self.rainCell($0.rainProb) },
            hours.indices.map { i in
                guard let conf = ConfidenceCalc.hourly(hours[i], index: i) else {
                    return Cell(text: "--", color: .white.opacity(0.3))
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

        // 昨天同小时温度：建字典一次查，不要每列线性扫
        var yesterdayByHour: [Int64: Double] = [:]
        for point in response.yesterdayHourly ?? [] {
            if let temp = point.temp { yesterdayByHour[point.time] = temp }
        }
        // 24h 前温度：每个时刻往前 24 小时。前 24 格用昨天实测，
        // 之后直接错位 24 格取已有逐小时数据，全程连续不断。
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
        return "\(response.updatedAt ?? "")|\(hours.first?.time ?? 0)|\(hours.count)|\(lat)|\(lon)"
    }

    /// 最近一份预计算缓存：LazyVStack 滑走再滑回来会重建卡片，
    /// 没有缓存每次都要重算 168 小时表头/色块/置信度，滚动必卡一下。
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

    /// "12/28 周日"：由时间戳+时区偏移算（民用历算法逆运算），不新建 DateFormatter。
    private static func datePill(unixTime: Int64, offset: Int64) -> String {
        let dayNumber = (unixTime + offset) / 86400
        // 1970-01-01 是周四
        let weekday = Int(((dayNumber % 7) + 7 + 4) % 7) // 0=周日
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
        guard let v else { return Cell(text: "--", color: .white.opacity(0.3)) }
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
        guard let v else { return Cell(text: "--", color: .white.opacity(0.3)) }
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
        guard let v else { return Cell(text: "--", color: .white.opacity(0.3)) }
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
        // 箭头指向风吹去的方向（来向 + 180°），八方位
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
        guard let v else { return Cell(text: "--", color: .white.opacity(0.3)) }
        let color: Color
        switch v {
        case ..<5: color = Color(red: 0.20, green: 0.45, blue: 0.85)
        case ..<15: color = Color(red: 0.15, green: 0.65, blue: 0.60)
        case ..<25: color = Color(red: 0.35, green: 0.70, blue: 0.30)
        case ..<32: color = .orange
        default: color = .red
        }
        return Cell(text: "\(Int(v.rounded()))°", color: color)
    }

    private static func percentCell(_ v: Double?, color: Color) -> Cell {
        guard let v else { return Cell(text: "--", color: .white.opacity(0.3)) }
        return Cell(text: "\(Int(v.rounded()))%", color: color)
    }

    private static func pressureCell(_ v: Double?) -> Cell {
        guard let v else { return Cell(text: "--", color: .white.opacity(0.3)) }
        return Cell(text: "\(Int(v.rounded()))",
                    color: Color(red: 0.40, green: 0.35, blue: 0.65))
    }

    /// 状况分段带底色：对比强、一眼分清时段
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

    private static func rainCell(_ v: Double?) -> Cell {
        guard let v else { return Cell(text: "--", color: .white.opacity(0.3)) }
        let n = Int(v.rounded())
        let color: Color
        switch v {
        case ..<10: color = Color(red: 0.30, green: 0.40, blue: 0.55)
        case ..<30: color = Color(red: 0.20, green: 0.50, blue: 0.85)
        case ..<60: color = Color(red: 0.15, green: 0.40, blue: 0.95)
        default: color = Color(red: 0.45, green: 0.25, blue: 0.85)
        }
        return Cell(text: "\(n)%", color: color)
    }
}

// MARK: - 逐小时预报表

/// 顶部日期/图标/状况，温度折线（数字标注 + 24h 前虚线 + 图例），
/// 下面空气/紫外线/风力/阵风/降雨色块行（Canvas 一次画完），底部时间轴。
/// 与 8 天卡共享滚动进度联动，见 ForecastLink。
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

    // MARK: 头部

    private var headerRow: some View {
        HStack(spacing: 8) {
            CardTitle(text: "逐小时预报", systemImage: "clock.fill")
            Spacer()
            sunTimes
            settingsMenu
        }
    }

    /// 右上角今日日出日落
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
            .foregroundStyle(Color.white.opacity(0.85))
            .lineLimit(1)
            .fixedSize()
        }
    }

    /// "2026-12-22T06:52+08:00" -> "06:52"
    private static func timeText(_ iso: String?) -> String? {
        guard let iso, let t = iso.firstIndex(of: "T") else { return nil }
        let rest = iso[iso.index(after: t)...]
        guard rest.count >= 5 else { return nil }
        return String(rest.prefix(5))
    }

    /// 「自定义」勾选：开关各行，AppStorage 持久化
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
            .foregroundStyle(Color.white)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Color.white.opacity(0.16), in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.25), lineWidth: 1))
        }
        .accessibilityLabel("自定义逐小时行")
    }

    @ViewBuilder
    private var selectionLine: some View {
        if let i = selectedIndex, data.hours.indices.contains(i) {
            selectedLine(hour: data.hours[i], index: i)
        }
    }

    private func selectedLine(hour: HourlyWeather, index: Int) -> some View {
        HStack(spacing: 8) {
            Text("\(dayPrefix(index: index))\(WeatherFormat.hourLabel(unixTime: hour.time, utcOffsetSeconds: response.utcOffsetSeconds)) \(hour.condition ?? "") \(WeatherFormat.temp(hour.temp))")
                .font(.subheadline.weight(.semibold)).foregroundStyle(Color.white)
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
                .foregroundStyle(Color.white)
        }
    }

    private var legendRow: some View {
        HStack(spacing: 16) {
            HStack(spacing: 6) {
                Capsule().fill(Color(red: 0.30, green: 0.95, blue: 0.55))
                    .frame(width: 22, height: 3)
                Text("当前温度")
            }
            HStack(spacing: 6) {
                DashedLine()
                    .stroke(Color.white.opacity(0.55),
                            style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
                    .frame(width: 22, height: 3)
                Text("24h 前温度")
            }
            Spacer()
        }
        .font(.caption)
        .foregroundStyle(Color.white.opacity(0.7))
    }

    // MARK: 表格主体（左固定行名 + 右横滑）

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
            // UIKit 桥：联动每帧直接改 contentOffset，不走 SwiftUI 状态重算。
            // GeometryReader 只为拿到视口宽注册给联动算逐小时最大 offset。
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
            .foregroundStyle(Color.white.opacity(0.75))
            .frame(width: 40, height: height, alignment: .trailing)
    }
}

enum HourlyTableLayout {
    static let colW: CGFloat = 56
    static let headerH: CGFloat = 66
    static let chartH: CGFloat = 122
    /// 温度线下方状况分段带高度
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

/// 表格内容：列头是 168 个小按钮，下面折线+色块+时间轴分段 Canvas 画完
///（整块宽 9408pt 超纹理上限会整块不绘制，见 segmentColumns）。
/// Equatable：滚动时 wrapper 每帧重算 body，这里输入没变就整块跳过。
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

    /// 每段 24 列（1344pt）。168 列整块 Canvas 宽 9408pt，@3x 是
    /// 28224px，超出 GPU 纹理上限（16384px），整块不绘制——1.7 加长
    /// 到 168 小时后折线/色块全消失就是这个原因。分段后每段
    /// 4032px，安全；段内平移坐标系复用同一套绘制，超出段界的
    /// 部分被 Canvas 裁掉，折线在段界处自然衔接。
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
                                          height: size.height))
                    }
                    .frame(width: CGFloat(max(columns, 1)) * HourlyTableLayout.colW,
                           height: canvasHeight)
                }
            }
        }
        .frame(width: contentWidth)
    }

    private var headerColumns: some View {
        HStack(spacing: 0) {
            ForEach(data.headers.indices, id: \.self) { i in
                columnHeader(header: data.headers[i], index: i)
            }
        }
        .frame(height: HourlyTableLayout.headerH)
    }

    private func columnHeader(header: HourlyTableData.Header, index: Int) -> some View {
        Button {
            onTapColumn(index)
        } label: {
            VStack(spacing: 4) {
                if let pill = header.pill {
                    Text(pill)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color(red: 0.15, green: 0.55, blue: 0.45).opacity(0.75),
                                    in: Capsule())
                        .fixedSize()
                } else {
                    Text(" ").font(.caption2).padding(.vertical, 2)
                }
                Image(systemName: header.symbol)
                    .font(.title3)
                    .foregroundStyle(header.color)
                    .frame(height: 24)
                Text(header.condition)
                    .font(.caption2)
                    .foregroundStyle(Color.white.opacity(0.85))
                    .lineLimit(1)
            }
            .frame(width: HourlyTableLayout.colW - 4, height: HourlyTableLayout.headerH)
            .background(selectedIndex == index
                        ? Color.white.opacity(0.28) : Color.white.opacity(0.10),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.white.opacity(selectedIndex == index ? 0.55 : 0.16),
                        lineWidth: 1))
            .frame(width: HourlyTableLayout.colW, height: HourlyTableLayout.headerH)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Canvas 绘制

    private func chartPoint(_ i: Int, _ v: Double) -> CGPoint {
        // 绘图区在状况带上方
        let plotH = HourlyTableLayout.chartH - HourlyTableLayout.bandH
        return CGPoint(
            x: CGFloat(i) * HourlyTableLayout.colW + HourlyTableLayout.colW / 2,
            y: plotH - CGFloat((v - data.tempLo) / max(data.tempHi - data.tempLo, 0.1))
                * (plotH - 34) - 8
        )
    }

    private func draw(context: inout GraphicsContext, size: CGSize) {
        let green = Color(red: 0.30, green: 0.95, blue: 0.55)
        let chartH = HourlyTableLayout.chartH

        // 选中列底色 + 引导线
        if let selected = selectedIndex, data.hours.indices.contains(selected) {
            let x = CGFloat(selected) * HourlyTableLayout.colW
            let rect = CGRect(x: x + 2, y: 0,
                              width: HourlyTableLayout.colW - 4, height: size.height)
            context.fill(Path(roundedRect: rect, cornerRadius: 12),
                         with: .color(.white.opacity(0.10)))
            var guide = Path()
            guide.move(to: CGPoint(x: x + HourlyTableLayout.colW / 2, y: 0))
            guide.addLine(to: CGPoint(x: x + HourlyTableLayout.colW / 2, y: chartH))
            context.stroke(guide, with: .color(.white.opacity(0.25)), lineWidth: 1)
        }

        // 折线渐变填充
        var fill = Path()
        var started = false
        var firstX: CGFloat = 0
        var lastX: CGFloat = 0
        for (i, hour) in data.hours.enumerated() {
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

        // 24h 前虚线
        var yesterday = Path()
        started = false
        for i in data.yesterdayTemps.indices {
            guard let v = data.yesterdayTemps[i] else { continue }
            let p = chartPoint(i, v)
            if started { yesterday.addLine(to: p) } else { yesterday.move(to: p); started = true }
        }
        context.stroke(yesterday, with: .color(.white.opacity(0.55)),
                       style: StrokeStyle(lineWidth: 2, dash: [5, 4]))

        // 当前温度折线
        if !scatter {
            var line = Path()
            started = false
            for (i, hour) in data.hours.enumerated() {
                guard let v = hour.temp else { continue }
                let p = chartPoint(i, v)
                if started { line.addLine(to: p) } else { line.move(to: p); started = true }
            }
            context.stroke(line, with: .color(green),
                           style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
        }

        // 点 + 温度数字
        for (i, hour) in data.hours.enumerated() {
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
                                 ? Color.yellow
                                 : Color(red: 0.55, green: 1.0, blue: 0.70))
            context.draw(label, at: CGPoint(x: p.x, y: max(p.y - 14, 8)), anchor: .center)
        }

        // 状况分段带：温度线下方按状况分段底色 + 状况文字对齐时段
        let bandY = chartH - HourlyTableLayout.bandH + 2
        for segment in data.conditionSegments {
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

        // 色块行：一格一格独立强色块
        var rowY = chartH + HourlyTableLayout.spacing
        for row in visibleRows {
            let cells = data.rows[row]
            for (i, cell) in cells.enumerated() {
                let rect = CGRect(
                    x: CGFloat(i) * HourlyTableLayout.colW + 2,
                    y: rowY + 2,
                    width: HourlyTableLayout.colW - 4,
                    height: HourlyTableLayout.rowH - 4
                )
                context.fill(Path(roundedRect: rect, cornerRadius: 8),
                             with: .color(cell.color.opacity(0.95)))
                context.stroke(Path(roundedRect: rect, cornerRadius: 8),
                               with: .color(.white.opacity(0.22)), lineWidth: 1)
                let text = Text(cell.text)
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(Color.white)
                context.draw(text, at: CGPoint(x: rect.midX, y: rect.midY), anchor: .center)
            }
            rowY += HourlyTableLayout.rowH + HourlyTableLayout.spacing
        }

        // 时间轴
        for (i, label) in data.timeLabels.enumerated() {
            let isNow = i == 0
            let text = Text(label)
                .font(.caption.weight(isNow ? .bold : .medium).monospacedDigit())
                .foregroundStyle(isNow
                                 ? Color(red: 0.55, green: 1.0, blue: 0.70)
                                 : Color.white.opacity(0.80))
            context.draw(text,
                         at: CGPoint(x: CGFloat(i) * HourlyTableLayout.colW
                                     + HourlyTableLayout.colW / 2,
                                     y: rowY + HourlyTableLayout.timeH / 2),
                         anchor: .center)
        }
    }
}

/// 图例虚线
private struct DashedLine: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return path
    }
}
