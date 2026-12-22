import Foundation

// MARK: - 接口契约模型
//
// GET {baseURL}/weather?lat=..&lon=..
// Header: X-Api-Token: {token}
//
// 数值字段都可能为 null，统一用 Optional。
// sources 已由服务端按「国内源在前」排序，App / 小组件直接按序显示，不要重排。

struct WeatherResponse: Codable, Equatable {
    var updatedAt: String?
    var timezone: String?
    var utcOffsetSeconds: Int?
    var location: CoordinateDTO?
    var current: CurrentWeather?
    var hourly: [HourlyWeather]?
    var daily: [DailyWeather]?
    var warnings: [WeatherWarning]?
    var minutelySummary: String?
    var minutely: [MinutelyPoint]?
    var extras: WeatherExtras?
    var airQuality: AirQuality?
    var indices: [LifeIndex]?
    var sourceStatus: [SourceStatus]?
    var yesterday: YesterdayWeather?
    var yesterdayHourly: [YesterdayHour]?
}

struct CoordinateDTO: Codable, Equatable {
    var lat: Double?
    var lon: Double?
}

struct CurrentWeather: Codable, Equatable {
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

struct SourceCurrent: Codable, Identifiable, Equatable {
    var source: String
    var condition: String?
    var temp: Double?
    var rainProb: Double?
    /// 站实况观测时间 epoch 秒（中央气象台），其余源为空
    var observedAt: Double?

    var id: String { source }
}

struct HourlyWeather: Codable, Identifiable, Equatable {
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
    var feelsLike: Double?
    var humidity: Double?
    var windKmh: Double?
    var windGustKmh: Double?
    /// 风向（来向角度，0=北风）
    var windDirDegree: Double?
    var uvIndex: Double?
    var pressure: Double?
    var cloudCover: Double?
    var aqi: Double?
    var sources: [SourceCurrent]?

    var id: Int64 { time }
}

struct DailyWeather: Codable, Identifiable, Equatable {
    /// 当地日期 "yyyy-MM-dd"
    var date: String
    var condition: String?
    var tmax: Double?
    var tmin: Double?
    var rainProb: Double?
    var votes: String?
    var voteDetail: [String: Int]?
    var sunrise: String?
    var sunset: String?
    var moonrise: String?
    var moonset: String?
    var moonPhase: String?
    var uvMax: Double?
    var conditionDay: String?
    var conditionNight: String?
    var aqi: Double?
    var windMaxKmh: Double?
    var windGustMaxKmh: Double?
    var windDirDegree: Double?
    var sources: [SourceDaily]?

    var id: String { date }
}

struct SourceDaily: Codable, Identifiable, Equatable {
    var source: String
    var condition: String?
    var tmax: Double?
    var tmin: Double?
    var rainProb: Double?

    var id: String { source }
}

struct WeatherWarning: Codable, Identifiable, Equatable {
    var title: String?
    var sender: String?
    var level: String?
    var type: String?
    var text: String?
    var expireAt: String?

    var id: String { (title ?? "") + "|" + (expireAt ?? "") + "|" + (type ?? "") }
}

struct SourceStatus: Codable, Identifiable, Equatable {
    var source: String
    var ok: Bool
    var error: String?

    var id: String { source }
}


struct MinutelyPoint: Codable, Identifiable, Equatable {
    var time: Int64
    var precip: Double?
    var type: String?
    var id: Int64 { time }
}

struct WeatherExtras: Codable, Equatable {
    var pressure: Double?
    var visibilityKm: Double?
    var dewPoint: Double?
    var uvIndex: Double?
    var cloudCover: Double?
    var windDirDegree: Double?
    var windScale: Double?
    var windGustKmh: Double?
    var precipMm: Double?
}

struct AirQuality: Codable, Equatable {
    var aqi: Double?
    var category: String?
    var level: String?
    var primaryPollutant: String?
    var advice: String?
    var pollutants: [Pollutant]?
}

struct Pollutant: Codable, Identifiable, Equatable {
    var name: String
    var value: Double?
    var unit: String?
    var id: String { name }
}

struct LifeIndex: Codable, Identifiable, Equatable {
    var name: String
    var category: String?
    var level: String?
    var text: String?
    var id: String { name }
}

/// 收藏城市
struct SavedCity: Codable, Identifiable, Equatable {
    /// 简显示名，如「龙岩新罗」「厦门思明」
    var name: String
    /// 完整层级名，如「福建省龙岩市新罗区」（旧数据可能没有）
    var detail: String?
    /// 选中结果的精确坐标，天气就按这个坐标请求，不取整到市中心
    var latitude: Double
    var longitude: Double
    var id: String { "\(name)|\(latitude)|\(longitude)" }
}

struct YesterdayWeather: Codable, Equatable {
    var date: String?
    var condition: String?
    var tmax: Double?
    var tmin: Double?
}

struct YesterdayHour: Codable, Identifiable, Equatable {
    var time: Int64
    var temp: Double?
    var id: Int64 { time }
}

struct HistoryResponse: Codable, Equatable {
    var months: [HistoryMonth]
}

struct HistoryMonth: Codable, Identifiable, Equatable {
    var month: String
    var mean: Double?
    var tmax: Double?
    var tmin: Double?
    var id: String { month }
}
