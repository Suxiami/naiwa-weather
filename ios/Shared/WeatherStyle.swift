import Foundation
import SwiftUI

enum WeatherStyle {

    enum Category {
        case clear
        case partly
        case overcast
        case rain
        case thunder
        case snow
        case fog
        case unknown
    }

    static func category(for condition: String?) -> Category {
        guard let raw = condition, !raw.isEmpty else { return .unknown }
        let condition = raw.split(separator: "转").first.map(String.init) ?? raw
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

    static func localHour(for date: Date, utcOffsetSeconds: Int?) -> Int {
        if let utcOffsetSeconds {
            let seconds = Int(date.timeIntervalSince1970) + utcOffsetSeconds
            let hour = (seconds / 3600) % 24
            return hour >= 0 ? hour : hour + 24
        }
        return Calendar.current.component(.hour, from: date)
    }

    static func isNight(hour: Int) -> Bool {
        hour < 6 || hour >= 18
    }

    private static var sunCache: [String: (rise: Int, set: Int)?] = [:]
    private static let sunCacheLock = NSLock()

    static func isNight(at date: Date, response: WeatherResponse?) -> Bool {
        if let today = response?.daily?.first,
           let sunriseText = today.sunrise, let sunsetText = today.sunset {
            let offset = response?.utcOffsetSeconds
                ?? TimeZone.current.secondsFromGMT()
            let key = "\(sunriseText)|\(sunsetText)|\(offset)"
            sunCacheLock.lock()
            let hit = sunCache[key]
            sunCacheLock.unlock()
            var cached: (rise: Int, set: Int)?
            if let hit {
                cached = hit
            } else {
                if let sunrise = WeatherFormat.parseISO8601(sunriseText),
                   let sunset = WeatherFormat.parseISO8601(sunsetText) {
                    cached = (rise: secondsOfDay(sunrise, offset: offset),
                              set: secondsOfDay(sunset, offset: offset))
                }
                sunCacheLock.lock()
                if sunCache.count > 8 { sunCache.removeAll() }
                sunCache[key] = cached
                sunCacheLock.unlock()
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
            return [Color(red: 0.32, green: 0.42, blue: 0.58),
                    Color(red: 0.46, green: 0.56, blue: 0.70),
                    Color(red: 0.62, green: 0.70, blue: 0.80)]
        case .rain, .thunder, .snow:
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

    static func skyGradient(for response: WeatherResponse?) -> LinearGradient {
        skyGradient(for: response, at: Date())
    }

    static func skyGradient(for response: WeatherResponse?, at date: Date) -> LinearGradient {
        let hour = localHour(for: date, utcOffsetSeconds: response?.utcOffsetSeconds)
        return skyGradient(condition: response?.current?.condition, hour: hour)
    }

    static func aqiColor(_ aqi: Double) -> Color {
        switch aqi {
        case ..<51: return Color(red: 0.0, green: 0.72, blue: 0.47)
        case ..<101: return Color(red: 0.85, green: 0.65, blue: 0.0)
        case ..<151: return .orange
        case ..<201: return .red
        case ..<301: return .purple
        default: return Color(red: 0.5, green: 0.1, blue: 0.15)
        }
    }

    static func symbolName(condition: String?, isNight: Bool) -> String {
        guard let raw = condition, !raw.isEmpty else { return "cloud.fill" }
        let condition = raw.split(separator: "转").first.map(String.init) ?? raw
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
            return Color(red: 0.25, green: 0.55, blue: 0.95)
        case .snow:
            return Color(red: 0.55, green: 0.72, blue: 0.92)
        case .fog, .overcast, .unknown:
            return Color(red: 0.55, green: 0.62, blue: 0.72)
        }
    }
}

enum WeatherFormat {
    static func converted(_ celsius: Double) -> Double {
        SharedStore.useFahrenheit ? celsius * 9 / 5 + 32 : celsius
    }

    static func temp(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "--°" }
        return "\(Int(converted(value).rounded()))°"
    }

    static func tempRange(low: Double?, high: Double?) -> String {
        "\(temp(low))–\(temp(high))"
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

    static func tempValue(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "--" }
        return "\(Int(converted(value).rounded()))"
    }

    static func wind(_ kmh: Double?) -> String {
        guard let kmh, kmh.isFinite, kmh >= 0 else { return "--" }
        if SharedStore.useMph {
            return "\(Int((kmh * 0.621371).rounded())) mph"
        }
        return "\(Int(kmh.rounded())) km/h"
    }

    static func windDirectionName(degree: Double?) -> String {
        guard let degree, degree.isFinite else { return "--" }
        let names = ["北风", "东北风", "东风", "东南风", "南风", "西南风", "西风", "西北风"]
        let idx = Int(((degree.truncatingRemainder(dividingBy: 360) + 360 + 22.5) / 45)) % 8
        return names[idx]
    }

    static func percent(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "--" }
        return "\(Int(min(max(value, 0), 100).rounded()))%"
    }

    static func precipMm(_ value: Double?) -> String {
        guard let value, value.isFinite, value >= 0 else { return "--" }
        return String(format: "%.1f mm", value)
    }

    static func visibilityKm(_ value: Double?) -> String {
        guard let value, value.isFinite, value >= 0 else { return "--" }
        if value < 10 {
            return String(format: "%.1f km", value)
        }
        return "\(Int(value.rounded())) km"
    }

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

    static func weekdayLabel(dateString: String, isToday: Bool) -> String {
        if isToday { return "今天" }
        let parts = dateString.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return dateString }
        var components = DateComponents()
        components.year = parts[0]
        components.month = parts[1]
        components.day = parts[2]
        components.hour = 12
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        guard let date = calendar.date(from: components) else { return dateString }
        let weekday = calendar.component(.weekday, from: date)
        let names = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
        guard (1...7).contains(weekday) else { return dateString }
        return names[weekday - 1]
    }

    static func monthDayLabel(dateString: String) -> String {
        let parts = dateString.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return dateString }
        return "\(parts[1])月\(parts[2])日"
    }

    static func timeLabel(iso8601: String?, utcOffsetSeconds: Int?) -> String? {
        guard let date = parseISO8601(iso8601) else { return nil }
        let offset = utcOffsetSeconds ?? TimeZone.current.secondsFromGMT(for: date)
        let seconds = Int(date.timeIntervalSince1970) + offset
        let daySeconds = ((seconds % 86400) + 86400) % 86400
        return String(format: "%02d:%02d", daySeconds / 3600, (daySeconds % 3600) / 60)
    }

    private static let isoFractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let isoPlain: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    static func parseISO8601(_ value: String?) -> Date? {
        guard let value else { return nil }
        let text = value.trimmingCharacters(in: .whitespaces)
        if let date = isoFractional.date(from: text) { return date }
        if let date = isoPlain.date(from: text) { return date }
        let parts = text.split(separator: " ")
        let hm = parts.count == 2 ? String(parts[1]) : text
        let hmParts = hm.split(separator: ":").compactMap { Int($0) }
        guard hmParts.count >= 2, (0...23).contains(hmParts[0]),
              (0...59).contains(hmParts[1]) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        var components: DateComponents
        if parts.count == 2 {
            let ymd = parts[0].split(separator: "-").compactMap { Int($0) }
            guard ymd.count == 3 else { return nil }
            components = DateComponents(year: ymd[0], month: ymd[1], day: ymd[2],
                                        hour: hmParts[0], minute: hmParts[1])
        } else {
            let now = calendar.dateComponents([.year, .month, .day], from: Date())
            components = DateComponents(year: now.year, month: now.month,
                                        day: now.day, hour: hmParts[0],
                                        minute: hmParts[1])
        }
        return calendar.date(from: components)
    }
}

enum SourceLabel {
    static func displayName(_ short: String) -> String {
        switch short {
        case "和风": return "和风天气"
        case "彩云": return "彩云天气"
        case "GRAPES": return "GRAPES 中国气象局"
        case "心知": return "心知天气"
        case "福建气象": return "福建气象（知天气）"
        case "ECMWF": return "ECMWF 欧洲"
        case "GFS": return "GFS 美国"
        case "ICON": return "ICON 德国"
        case "GSM": return "GSM 日本"
        case "MET": return "MET 挪威"
        default: return short
        }
    }
}
