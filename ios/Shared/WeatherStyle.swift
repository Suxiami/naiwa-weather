import Foundation
import SwiftUI

/// 天空渐变、天气图标、数值格式化。App 与小组件共用，保证风格一致。
enum WeatherStyle {

    // MARK: - 天气分类

    enum Category {
        case clear      // 晴
        case partly     // 多云 / 少云
        case overcast   // 阴
        case rain
        case thunder
        case snow
        case fog        // 雾 / 霾 / 沙尘
        case unknown
    }

    static func category(for condition: String?) -> Category {
        guard let condition, !condition.isEmpty else { return .unknown }
        if condition.contains("雷") { return .thunder }
        if condition.contains("雪") || condition.contains("冰雹") || condition.contains("冻雨") {
            return .snow
        }
        if condition.contains("雨") { return .rain }
        if condition.contains("雾") || condition.contains("霾") || condition.contains("沙") {
            return .fog
        }
        if condition.contains("阴") { return .overcast }
        if condition.contains("多云") || condition.contains("少云") || condition.contains("云") {
            return .partly
        }
        if condition.contains("晴") { return .clear }
        return .unknown
    }

    // MARK: - 昼夜

    /// 按接口返回的时区偏移算当地小时（0-23）；没有偏移时用设备时区。
    static func localHour(for date: Date, utcOffsetSeconds: Int?) -> Int {
        if let utcOffsetSeconds {
            let seconds = Int(date.timeIntervalSince1970) + utcOffsetSeconds
            let hour = (seconds / 3600) % 24
            return hour >= 0 ? hour : hour + 24
        }
        return Calendar.current.component(.hour, from: date)
    }

    static func isNight(hour: Int) -> Bool {
        // 冬天 17 点多就日落了, 18 点按夜晚算; 有日出日落数据时优先用 isNight(at:response:)
        hour < 6 || hour >= 18
    }

    /// 日出/日落的「当地秒数」缓存：逐小时表一次要判断 48 个小时，
    /// 每次都新建 ISO8601DateFormatter 解析两遍又慢又费电。
    private static var sunCache: (key: String, rise: Int, set: Int)?
    private static let sunCacheLock = NSLock()

    /// 按日出日落的当地时刻判断是不是夜晚; 没数据时退回按小时估。
    /// 注意不能拿「今天日落的绝对时间」比明天上午——那样明天白天全变月亮。
    /// 要比一天内的秒数，明天/后天的小时也对。
    static func isNight(at date: Date, response: WeatherResponse?) -> Bool {
        if let today = response?.daily?.first,
           let sunriseText = today.sunrise, let sunsetText = today.sunset {
            let offset = response?.utcOffsetSeconds
                ?? TimeZone.current.secondsFromGMT()
            let key = "\(sunriseText)|\(sunsetText)|\(offset)"
            sunCacheLock.lock()
            var cached = sunCache
            sunCacheLock.unlock()
            if cached?.key != key {
                if let sunrise = WeatherFormat.parseISO8601(sunriseText),
                   let sunset = WeatherFormat.parseISO8601(sunsetText) {
                    cached = (key: key,
                              rise: secondsOfDay(sunrise, offset: offset),
                              set: secondsOfDay(sunset, offset: offset))
                    sunCacheLock.lock()
                    sunCache = cached
                    sunCacheLock.unlock()
                } else {
                    cached = nil
                }
            }
            if let cached, cached.rise < cached.set {
                let now = secondsOfDay(date, offset: offset)
                return now < cached.rise || now >= cached.set
            }
        }
        return isNight(hour: localHour(for: date, utcOffsetSeconds: response?.utcOffsetSeconds))
    }

    private static func secondsOfDay(_ date: Date, offset: Int) -> Int {
        let seconds = Int(date.timeIntervalSince1970) + offset
        let remainder = seconds % 86400
        return remainder >= 0 ? remainder : remainder + 86400
    }

    static func isNight(unixTime: Int64, response: WeatherResponse?) -> Bool {
        isNight(at: Date(timeIntervalSince1970: TimeInterval(unixTime)), response: response)
    }

    static func isDawnOrDusk(hour: Int) -> Bool {
        (6..<8).contains(hour) || (16..<18).contains(hour)
    }

    // MARK: - 天空渐变

    /// 全幅天空渐变色（自上而下），随天气和昼夜变色。
    static func skyColors(condition: String?, hour: Int) -> [Color] {
        let category = category(for: condition)

        if isNight(hour: hour) {
            switch category {
            case .clear, .partly:
                return [Color(red: 0.03, green: 0.07, blue: 0.20),
                        Color(red: 0.07, green: 0.14, blue: 0.34),
                        Color(red: 0.13, green: 0.22, blue: 0.45)]
            case .rain, .thunder, .snow:
                return [Color(red: 0.05, green: 0.08, blue: 0.16),
                        Color(red: 0.10, green: 0.15, blue: 0.26),
                        Color(red: 0.17, green: 0.23, blue: 0.36)]
            default:
                return [Color(red: 0.06, green: 0.09, blue: 0.18),
                        Color(red: 0.12, green: 0.17, blue: 0.30),
                        Color(red: 0.20, green: 0.26, blue: 0.40)]
            }
        }

        if isDawnOrDusk(hour: hour) {
            switch category {
            case .clear, .partly:
                // 清晨 / 傍晚暖色
                return [Color(red: 0.20, green: 0.32, blue: 0.62),
                        Color(red: 0.55, green: 0.42, blue: 0.58),
                        Color(red: 0.95, green: 0.60, blue: 0.38)]
            case .rain, .thunder, .snow, .overcast, .fog:
                return [Color(red: 0.22, green: 0.28, blue: 0.42),
                        Color(red: 0.38, green: 0.38, blue: 0.50),
                        Color(red: 0.62, green: 0.50, blue: 0.48)]
            case .unknown:
                return [Color(red: 0.20, green: 0.32, blue: 0.62),
                        Color(red: 0.55, green: 0.42, blue: 0.58),
                        Color(red: 0.95, green: 0.60, blue: 0.38)]
            }
        }

        switch category {
        case .clear:
            return [Color(red: 0.10, green: 0.38, blue: 0.85),
                    Color(red: 0.20, green: 0.55, blue: 0.95),
                    Color(red: 0.45, green: 0.75, blue: 0.98)]
        case .partly:
            return [Color(red: 0.16, green: 0.42, blue: 0.80),
                    Color(red: 0.32, green: 0.58, blue: 0.90),
                    Color(red: 0.58, green: 0.76, blue: 0.94)]
        case .overcast, .fog:
            // 阴：灰蓝
            return [Color(red: 0.32, green: 0.42, blue: 0.58),
                    Color(red: 0.46, green: 0.56, blue: 0.70),
                    Color(red: 0.62, green: 0.70, blue: 0.80)]
        case .rain, .thunder, .snow:
            // 雨：深蓝灰
            return [Color(red: 0.16, green: 0.24, blue: 0.40),
                    Color(red: 0.26, green: 0.36, blue: 0.54),
                    Color(red: 0.40, green: 0.50, blue: 0.66)]
        case .unknown:
            return [Color(red: 0.16, green: 0.42, blue: 0.80),
                    Color(red: 0.32, green: 0.58, blue: 0.90),
                    Color(red: 0.58, green: 0.76, blue: 0.94)]
        }
    }

    static func skyGradient(condition: String?, hour: Int) -> LinearGradient {
        LinearGradient(
            colors: skyColors(condition: condition, hour: hour),
            startPoint: .top,
            endPoint: .bottom
        )
    }

    /// 当前时刻（按接口时区）的渐变。
    static func skyGradient(for response: WeatherResponse?) -> LinearGradient {
        let hour = localHour(for: Date(), utcOffsetSeconds: response?.utcOffsetSeconds)
        return skyGradient(condition: response?.current?.condition, hour: hour)
    }

    // MARK: - SF Symbols 图标

    static func symbolName(condition: String?, isNight: Bool) -> String {
        guard let condition, !condition.isEmpty else { return "cloud.fill" }
        if condition.contains("雷") { return "cloud.bolt.rain.fill" }
        if condition.contains("冰雹") { return "cloud.hail.fill" }
        if condition.contains("暴雪") || condition.contains("大雪") { return "cloud.snow.fill" }
        if condition.contains("雪") { return "cloud.snow.fill" }
        if condition.contains("暴雨") || condition.contains("大雨") { return "cloud.heavyrain.fill" }
        if condition.contains("小雨") || condition.contains("毛毛雨") { return "cloud.drizzle.fill" }
        if condition.contains("雨") { return "cloud.rain.fill" }
        if condition.contains("雾") || condition.contains("霾") { return "cloud.fog.fill" }
        if condition.contains("沙") || condition.contains("尘") { return "sun.dust.fill" }
        if condition.contains("阴") { return "cloud.fill" }
        if condition.contains("多云") || condition.contains("少云") || condition.contains("云") {
            return isNight ? "cloud.moon.fill" : "cloud.sun.fill"
        }
        if condition.contains("晴") {
            return isNight ? "moon.stars.fill" : "sun.max.fill"
        }
        if condition.contains("风") { return "wind" }
        return "cloud.fill"
    }

    static func symbolColor(condition: String?, isNight: Bool) -> Color {
        switch category(for: condition) {
        case .clear:
            return isNight ? Color(red: 0.85, green: 0.88, blue: 1.0)
                           : Color(red: 1.0, green: 0.80, blue: 0.25)
        case .partly:
            return isNight ? Color(red: 0.85, green: 0.88, blue: 1.0)
                           : Color(red: 1.0, green: 0.85, blue: 0.40)
        case .rain, .thunder:
            return Color(red: 0.65, green: 0.85, blue: 1.0)
        case .snow, .fog, .overcast, .unknown:
            return .white
        }
    }
}

// MARK: - 格式化

enum WeatherFormat {
    /// 摄氏转当前单位
    static func converted(_ celsius: Double) -> Double {
        SharedStore.useFahrenheit ? celsius * 9 / 5 + 32 : celsius
    }

    /// "12°"，无数据 "--°"
    static func temp(_ value: Double?) -> String {
        guard let value else { return "--°" }
        return "\(Int(converted(value).rounded()))°"
    }

    /// "12"（不带度号），无数据 "--"
    static func tempValue(_ value: Double?) -> String {
        guard let value else { return "--" }
        return "\(Int(converted(value).rounded()))"
    }

    static func wind(_ kmh: Double?) -> String {
        guard let kmh else { return "--" }
        if SharedStore.useMph {
            return "\(Int((kmh * 0.621371).rounded())) mph"
        }
        return "\(Int(kmh.rounded())) km/h"
    }

    static func windDirectionName(degree: Double?) -> String {
        guard let degree else { return "--" }
        let names = ["北风", "东北风", "东风", "东南风", "南风", "西南风", "西风", "西北风"]
        let idx = Int(((degree.truncatingRemainder(dividingBy: 360) + 360 + 22.5) / 45)) % 8
        return names[idx]
    }

    /// 降雨概率 "20%"，无数据 "--"
    static func percent(_ value: Double?) -> String {
        guard let value else { return "--" }
        return "\(Int(value.rounded()))%"
    }

    /// 逐小时时间标签，如 "14时"（按接口时区偏移计算）。
    static func hourLabel(unixTime: Int64, utcOffsetSeconds: Int?) -> String {
        let offset = Int64(utcOffsetSeconds ?? TimeZone.current.secondsFromGMT())
        var hour = Int(((unixTime + offset) / 3600) % 24)
        if hour < 0 { hour += 24 }
        return "\(hour)时"
    }

    static func hourOfDay(unixTime: Int64, utcOffsetSeconds: Int?) -> Int {
        let offset = Int64(utcOffsetSeconds ?? TimeZone.current.secondsFromGMT())
        var hour = Int(((unixTime + offset) / 3600) % 24)
        if hour < 0 { hour += 24 }
        return hour
    }

    /// 逐日星期标签。第一条是今天，其余按日期算星期。
    static func weekdayLabel(dateString: String, isToday: Bool) -> String {
        if isToday { return "今天" }
        let parts = dateString.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return dateString }
        var components = DateComponents()
        components.year = parts[0]
        components.month = parts[1]
        components.day = parts[2]
        // 用 UTC 中午构造，避免时区把日期推偏一天；星期只取决于年月日。
        components.hour = 12
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        guard let date = calendar.date(from: components) else { return dateString }
        let weekday = calendar.component(.weekday, from: date) // 1 = 周日
        let names = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
        guard (1...7).contains(weekday) else { return dateString }
        return names[weekday - 1]
    }

    /// "12月20日"
    static func monthDayLabel(dateString: String) -> String {
        let parts = dateString.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return dateString }
        return "\(parts[1])月\(parts[2])日"
    }

    /// ISO8601 -> "HH:mm"（按接口时区偏移显示）。
    static func timeLabel(iso8601: String?, utcOffsetSeconds: Int?) -> String? {
        guard let date = parseISO8601(iso8601) else { return nil }
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        if let utcOffsetSeconds, let timeZone = TimeZone(secondsFromGMT: utcOffsetSeconds) {
            formatter.timeZone = timeZone
        }
        return formatter.string(from: date)
    }

    static func parseISO8601(_ value: String?) -> Date? {
        guard let value else { return nil }
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFraction.date(from: value) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: value)
    }
}

/// 数据源简称 -> 带中文标注的显示名（接口只回简称，显示处统一换）
enum SourceLabel {
    static func displayName(_ short: String) -> String {
        switch short {
        case "和风": return "和风天气"
        case "彩云": return "彩云天气"
        case "GRAPES": return "GRAPES 中国气象局"
        case "心知": return "心知天气"
        case "ECMWF": return "ECMWF 欧洲"
        case "GFS": return "GFS 美国"
        case "ICON": return "ICON 德国"
        case "GSM": return "GSM 日本"
        case "MET": return "MET 挪威"
        default: return short
        }
    }
}
