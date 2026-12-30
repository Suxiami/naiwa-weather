import Foundation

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
    var airQualitySources: [AirQualitySource]? = nil
    var indices: [LifeIndex]?
    var sourceStatus: [SourceStatus]?
    var yesterday: YesterdayWeather?
    var yesterdayHourly: [YesterdayHour]?
    var forecastKeypoint: String? = nil
    var rain2hSummary: String? = nil
    var airQualityHourly: [AirQualityHour]? = nil
    var nearbyStations: [NearbyStation]? = nil
    var debug: DebugInfo? = nil
    var astronomy: AstronomyInfo? = nil
    var perceivedTip: String? = nil
    var extremeText: String? = nil
    var fjArea: FjAreaInfo? = nil
    var attributions: [String]? = nil
}

struct AstronomyInfo: Codable, Equatable {
    var sunrise: String? = nil
    var sunset: String? = nil
    var moonrise: String? = nil
    var moonset: String? = nil
    var moonPhase: String? = nil
    var moonIllumination: Double? = nil
}

struct FjAreaInfo: Codable, Equatable {
    var name: String? = nil
    var distanceKm: Double? = nil
}

struct NearbyStation: Codable, Identifiable, Equatable {
    var name: String
    var lat: Double?
    var lon: Double?
    var temp: Double?
    var condition: String?
    var humidity: Double? = nil
    var windKmh: Double?
    var gustKmh: Double?
    var dewPoint: Double?
    var distanceKm: Double?
    var source: String? = nil
    var observedAt: Double? = nil

    var id: String { "\(source ?? "")-\(name)-\(lat ?? 0)-\(lon ?? 0)" }
}

struct AirQualityHour: Codable, Identifiable, Equatable {
    var time: Int64
    var aqi: Double? = nil
    var id: Int64 { time }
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
    var votes: String?
    var voteDetail: [String: Int]?
    var sources: [SourceCurrent]?
}

struct SourceCurrent: Codable, Identifiable, Equatable {
    var source: String
    var condition: String?
    var temp: Double?
    var rainProb: Double?
    var observedAt: Double?
    var note: String? = nil

    var id: String { source }
}

struct HourlyWeather: Codable, Identifiable, Equatable {
    var time: Int64
    var condition: String?
    var temp: Double?
    var tempRange: [Double]?
    var rainProb: Double?
    var rainProbMax: Double?
    var votes: String?
    var voteDetail: [String: Int]?
    var feelsLike: Double?
    var humidity: Double?
    var windKmh: Double?
    var windGustKmh: Double?
    var windDirDegree: Double?
    var uvIndex: Double?
    var pressure: Double?
    var cloudCover: Double?
    var aqi: Double?
    var sources: [SourceCurrent]?
    var precipMm: Double? = nil
    var dewPoint: Double? = nil
    var visibilityKm: Double? = nil
    var snowfallCm: Double? = nil

    var id: Int64 { time }
}

struct DailyWeather: Codable, Identifiable, Equatable {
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
    var precipMm: Double? = nil
    var humidity: Double? = nil
    var cloudCover: Double? = nil
    var visibilityKm: Double? = nil
    var snowfallCm: Double? = nil
    var sunshineHours: Double? = nil
    var feelsLikeMax: Double? = nil
    var feelsLikeMin: Double? = nil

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
    var source: String? = nil

    var id: String { [title ?? "", expireAt ?? "", type ?? "", sender ?? "", source ?? "", String((text ?? "").prefix(40))].joined(separator: "|") }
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
    var source: String? = nil
}

struct AirQualitySource: Codable, Identifiable, Equatable {
    var source: String
    var aqi: Double?
    var category: String? = nil
    var id: String { source }
}

struct Pollutant: Codable, Identifiable, Equatable {
    var name: String
    var value: Double?
    var unit: String?
    var id: String { "\(name)|\(unit ?? "")" }
}

struct LifeIndex: Codable, Identifiable, Equatable {
    var name: String
    var category: String?
    var level: String?
    var text: String?
    var source: String? = nil
    var id: String { "\(source ?? "")|\(name)" }
}

struct SavedCity: Codable, Identifiable, Equatable {
    var name: String
    var detail: String?
    var latitude: Double
    var longitude: Double
    var elevation: Double? = nil
    var admin2: String? = nil
    var admin3: String? = nil
    var population: Int? = nil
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
    var summary: HistorySummary? = nil
}

struct HistoryMonth: Codable, Identifiable, Equatable {
    var month: String
    var mean: Double?
    var tmax: Double?
    var tmin: Double?
    var precipMm: Double? = nil
    var tmaxExtreme: Double? = nil
    var tminExtreme: Double? = nil
    var hotDays: Int? = nil
    var id: String { month }
}

struct HistorySummary: Codable, Equatable {
    var annualPrecipMm: Double? = nil
    var tmaxExtreme: Double? = nil
    var tminExtreme: Double? = nil
    var hotDays: Int? = nil
    var lastYearSameDay: HistoryLastYearSameDay? = nil
    var sameDayYears: [HistoryLastYearSameDay]? = nil
}

struct HistoryLastYearSameDay: Codable, Equatable {
    var date: String? = nil
    var tmax: Double? = nil
    var tmin: Double? = nil
    var condition: String? = nil
    var precipMm: Double? = nil
}

struct DebugInfo: Codable, Equatable {
    var generatedAt: String?
    var totalMs: Int?
    var entries: [DebugEntry]?
    var quota: [QuotaInfo]? = nil
}

struct QuotaInfo: Codable, Equatable, Identifiable {
    var key: String
    var name: String
    var used: Int
    var limit: Int
    var window: String? = nil
    var note: String? = nil
    var id: String { key }
}

struct DebugEntry: Codable, Identifiable, Equatable {
    var source: String
    var label: String
    var status: String
    var httpStatus: Int? = nil
    var ms: Int? = nil
    var ageSec: Int? = nil
    var error: String? = nil
    var attempts: [DebugAttempt]? = nil

    var id: String { source + "|" + label + "|" + status + "|" + String(ms ?? -1) }
}

struct DebugAttempt: Codable, Equatable {
    var host: String
    var status: Int? = nil
    var ms: Int? = nil
    var result: String
}
