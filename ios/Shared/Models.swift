import Foundation

// MARK: - 接口契约模型
//
// GET {baseURL}/weather?lat=..&lon=..
// Header: X-Api-Token: {token}
//
// 数值字段都可能为 null，统一用 Optional。
// sources 已由服务端按「国内源在前」排序，App / 小组件直接按序显示，不要重排。

struct WeatherResponse: Codable {
    var updatedAt: String?
    var timezone: String?
    var utcOffsetSeconds: Int?
    var location: CoordinateDTO?
    var current: CurrentWeather?
    var hourly: [HourlyWeather]?
    var daily: [DailyWeather]?
    var warnings: [WeatherWarning]?
    var minutelySummary: String?
    var sourceStatus: [SourceStatus]?
}

struct CoordinateDTO: Codable {
    var lat: Double?
    var lon: Double?
}

struct CurrentWeather: Codable {
    var condition: String?
    var temp: Double?
    var feelsLike: Double?
    var humidity: Double?
    var windKmh: Double?
    /// 共识票数，如 "5/8"
    var votes: String?
    /// 投票拆分，如 {"多云": 5, "晴": 3}
    var voteDetail: [String: Int]?
    var sources: [SourceCurrent]?
}

struct SourceCurrent: Codable, Identifiable {
    var source: String
    var condition: String?
    var temp: Double?
    var rainProb: Double?

    var id: String { source }
}

struct HourlyWeather: Codable, Identifiable {
    /// Unix 秒（整点）
    var time: Int64
    var condition: String?
    var temp: Double?
    /// 各源温度范围 [min, max]
    var tempRange: [Double]?
    var rainProb: Double?
    var rainProbMax: Double?
    var votes: String?
    var voteDetail: [String: Int]?
    var sources: [SourceCurrent]?

    var id: Int64 { time }
}

struct DailyWeather: Codable, Identifiable {
    /// 当地日期 "yyyy-MM-dd"
    var date: String
    var condition: String?
    var tmax: Double?
    var tmin: Double?
    var rainProb: Double?
    var votes: String?
    var voteDetail: [String: Int]?
    var sources: [SourceDaily]?

    var id: String { date }
}

struct SourceDaily: Codable, Identifiable {
    var source: String
    var condition: String?
    var tmax: Double?
    var tmin: Double?
    var rainProb: Double?

    var id: String { source }
}

struct WeatherWarning: Codable, Identifiable {
    var title: String?
    var sender: String?
    var level: String?
    var type: String?
    var text: String?
    var expireAt: String?

    var id: String { (title ?? "") + "|" + (expireAt ?? "") + "|" + (type ?? "") }
}

struct SourceStatus: Codable, Identifiable {
    var source: String
    var ok: Bool
    var error: String?

    var id: String { source }
}
