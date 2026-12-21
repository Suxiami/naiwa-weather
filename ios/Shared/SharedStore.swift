import Foundation

/// App 与小组件共享的存储（App Group UserDefaults）。
///
/// 存：接口地址、访问令牌、最后坐标、最后地名、最后一份成功响应的原始 JSON。
/// App 里不保存任何数据源密钥，只有用户在设置里填写的 Worker 地址 + 令牌。
enum SharedStore {
    static let appGroupID = "group.com.suxiami.naiwaweather"

    private enum Key {
        static let baseURL = "baseURL"
        static let token = "token"
        static let lastLatitude = "lastLatitude"
        static let lastLongitude = "lastLongitude"
        static let lastPlaceName = "lastPlaceName"
        static let lastPlaceDetail = "lastPlaceDetail"
        static let cachedResponseJSON = "cachedResponseJSON"
        static let cachedAt = "cachedAt"
        static let useFahrenheit = "useFahrenheit"
        static let useMph = "useMph"
        static let refreshMinutes = "refreshMinutes"
        static let savedCities = "savedCities"
        static let hapticsEnabled = "hapticsEnabled"
        static let effectsEnabled = "effectsEnabled"
        static let selectedCityID = "selectedCityID"
        static let metricGridKinds = "metricGridKinds"
        static let aiBaseURL = "aiBaseURL"
        static let aiModel = "aiModel"
        static let aiFormat = "aiFormat"
    }

    /// 龙岩新罗兜底坐标（定位与上次坐标都不可用时使用）。
    static let fallbackLatitude = 25.07485
    static let fallbackLongitude = 117.01775
    static let fallbackPlaceName = "龙岩新罗"
    static let fallbackPlaceDetail = "福建省龙岩市新罗区"

    private static var defaults: UserDefaults {
        UserDefaults(suiteName: appGroupID) ?? .standard
    }

    // MARK: - 接口配置

    static var baseURL: String {
        get { defaults.string(forKey: Key.baseURL) ?? "" }
        set { defaults.set(newValue, forKey: Key.baseURL) }
    }

    static var token: String {
        get { defaults.string(forKey: Key.token) ?? "" }
        set { defaults.set(newValue, forKey: Key.token) }
    }

    static var isConfigured: Bool {
        !baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func saveConfiguration(baseURL: String, token: String) {
        self.baseURL = normalizedBaseURL(baseURL)
        self.token = token.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 去掉首尾空白和末尾斜杠，方便后面拼 "/weather"。
    static func normalizedBaseURL(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while value.hasSuffix("/") {
            value.removeLast()
        }
        return value
    }

    // MARK: - 最后坐标 / 地名

    static var lastLatitude: Double? {
        guard defaults.object(forKey: Key.lastLatitude) != nil else { return nil }
        return defaults.double(forKey: Key.lastLatitude)
    }

    static var lastLongitude: Double? {
        guard defaults.object(forKey: Key.lastLongitude) != nil else { return nil }
        return defaults.double(forKey: Key.lastLongitude)
    }

    static var lastPlaceName: String? {
        defaults.string(forKey: Key.lastPlaceName)
    }

    static var lastPlaceDetail: String? {
        defaults.string(forKey: Key.lastPlaceDetail)
    }

    static func saveLastLocation(latitude: Double, longitude: Double,
                                 placeName: String?, placeDetail: String? = nil) {
        defaults.set(latitude, forKey: Key.lastLatitude)
        defaults.set(longitude, forKey: Key.lastLongitude)
        if let placeName, !placeName.isEmpty {
            defaults.set(placeName, forKey: Key.lastPlaceName)
        }
        if let placeDetail, !placeDetail.isEmpty {
            defaults.set(placeDetail, forKey: Key.lastPlaceDetail)
        }
    }

    /// 小组件取数坐标：最后坐标优先，否则龙岩新罗兜底。
    static var coordinateForWidget: (latitude: Double, longitude: Double) {
        if let lat = lastLatitude, let lon = lastLongitude {
            return (lat, lon)
        }
        return (fallbackLatitude, fallbackLongitude)
    }

    // MARK: - 最后一份响应缓存（小组件离线兜底）

    static func saveCachedResponse(_ data: Data) {
        defaults.set(data, forKey: Key.cachedResponseJSON)
        defaults.set(Date().timeIntervalSince1970, forKey: Key.cachedAt)
    }

    static func cachedResponse() -> WeatherResponse? {
        guard let data = defaults.data(forKey: Key.cachedResponseJSON) else { return nil }
        return try? JSONDecoder().decode(WeatherResponse.self, from: data)
    }

    // MARK: - 偏好

    static var useFahrenheit: Bool {
        get { defaults.bool(forKey: Key.useFahrenheit) }
        set { defaults.set(newValue, forKey: Key.useFahrenheit) }
    }
    static var useMph: Bool {
        get { defaults.bool(forKey: Key.useMph) }
        set { defaults.set(newValue, forKey: Key.useMph) }
    }
    static var refreshMinutes: Int {
        get { let v = defaults.integer(forKey: Key.refreshMinutes); return v > 0 ? v : 15 }
        set { defaults.set(newValue, forKey: Key.refreshMinutes) }
    }
    static var hapticsEnabled: Bool {
        get { defaults.object(forKey: Key.hapticsEnabled) == nil ? true : defaults.bool(forKey: Key.hapticsEnabled) }
        set { defaults.set(newValue, forKey: Key.hapticsEnabled) }
    }
    static var effectsEnabled: Bool {
        get { defaults.object(forKey: Key.effectsEnabled) == nil ? true : defaults.bool(forKey: Key.effectsEnabled) }
        set { defaults.set(newValue, forKey: Key.effectsEnabled) }
    }
    static var savedCities: [SavedCity] {
        get {
            guard let data = defaults.data(forKey: Key.savedCities) else { return [] }
            return (try? JSONDecoder().decode([SavedCity].self, from: data)) ?? []
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: Key.savedCities)
            }
        }
    }

    /// 当前选中的收藏城市 id；nil = 跟随定位。重启后恢复，避免缓存是城市数据却显示定位地名。
    static var selectedCityID: String? {
        get { defaults.string(forKey: Key.selectedCityID) }
        set {
            if let newValue { defaults.set(newValue, forKey: Key.selectedCityID) }
            else { defaults.removeObject(forKey: Key.selectedCityID) }
        }
    }

    /// 首页四宫格四格指标的 rawValue（MetricKind 在 App target，这里只存字符串）。
    static var metricGridKindRaws: [String]? {
        get { defaults.stringArray(forKey: Key.metricGridKinds) }
        set { defaults.set(newValue, forKey: Key.metricGridKinds) }
    }

    // MARK: - AI 配置（API Key 不在这里，在 Keychain；这里只有地址/模型/格式）

    static var aiBaseURL: String {
        get { defaults.string(forKey: Key.aiBaseURL) ?? "" }
        set { defaults.set(newValue, forKey: Key.aiBaseURL) }
    }
    static var aiModel: String {
        get { defaults.string(forKey: Key.aiModel) ?? "" }
        set { defaults.set(newValue, forKey: Key.aiModel) }
    }
    static var aiFormatRaw: String {
        get { defaults.string(forKey: Key.aiFormat) ?? "openai" }
        set { defaults.set(newValue, forKey: Key.aiFormat) }
    }

    static var cachedAt: Date? {
        let value = defaults.double(forKey: Key.cachedAt)
        return value > 0 ? Date(timeIntervalSince1970: value) : nil
    }
}
