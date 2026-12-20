import Combine
import CoreLocation
import Foundation

/// 首屏数据与刷新逻辑。
///
/// 刷新策略：
/// - 首次进入 / 下拉刷新：强制拉取。
/// - 回前台：数据超过 15 分钟才拉。
/// - 定位失败：回退上次坐标，再不行回退龙岩新罗（25.07485, 117.01775）并注明。
@MainActor
final class WeatherViewModel: ObservableObject {
    @Published private(set) var response: WeatherResponse?
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var placeName: String
    /// 当前坐标是不是兜底来的（上次坐标或龙岩新罗），界面上要注明。
    @Published private(set) var locationNote: String?
    @Published private(set) var isConfigured: Bool

    /// 当前看的收藏城市；nil 表示跟随定位。
    @Published private(set) var selectedCity: SavedCity?
    @Published private(set) var savedCities: [SavedCity] = SharedStore.savedCities

    private let locationManager = LocationManager()
    /// 当前数据坐标（历史天气卡用）
    private(set) var currentLatitude = SharedStore.fallbackLatitude
    private(set) var currentLongitude = SharedStore.fallbackLongitude
    private var lastFetchAt: Date?
    private var refreshQueued = false

    private var staleInterval: TimeInterval { TimeInterval(SharedStore.refreshMinutes * 60) }

    init() {
        isConfigured = SharedStore.isConfigured
        if let id = SharedStore.selectedCityID,
           let city = SharedStore.savedCities.first(where: { $0.id == id }) {
            selectedCity = city
            placeName = city.name
        } else {
            placeName = SharedStore.lastPlaceName ?? SharedStore.fallbackPlaceName
        }
        // 先用缓存秒开首屏，网络回来再覆盖。
        response = SharedStore.cachedResponse()
        if response != nil {
            lastFetchAt = SharedStore.cachedAt
        }
    }

    /// 设置保存后调用，刷新配置状态并重新拉取。
    func configurationDidChange() async {
        isConfigured = SharedStore.isConfigured
        if isConfigured {
            await refresh(force: true)
        }
    }

    /// 回前台时调用：超过 15 分钟才拉。
    func refreshIfStale() async {
        guard isConfigured else { return }
        if let lastFetchAt, Date().timeIntervalSince(lastFetchAt) < staleInterval,
           response != nil {
            return
        }
        await refresh(force: false)
    }

    func selectCity(_ city: SavedCity?) async {
        guard selectedCity?.id != city?.id else { return }
        selectedCity = city
        SharedStore.selectedCityID = city?.id
        lastFetchAt = nil
        // 切换后旧城市数据不能冒充新城市：先清空，界面走 loading。
        response = nil
        errorMessage = nil
        if let city { placeName = city.name }
        await refresh(force: true)
    }

    func addCity(_ city: SavedCity) {
        guard !savedCities.contains(where: { $0.id == city.id }) else { return }
        savedCities.append(city)
        SharedStore.savedCities = savedCities
    }

    func removeCity(_ city: SavedCity) {
        savedCities.removeAll { $0.id == city.id }
        SharedStore.savedCities = savedCities
        if selectedCity?.id == city.id {
            Task { await selectCity(nil) }
        }
    }

    func refresh(force: Bool) async {
        guard SharedStore.isConfigured else {
            isConfigured = false
            return
        }
        isConfigured = true
        guard !isLoading else {
            // 正在拉取时又切城市/下拉：排队，当前这轮结束立刻再拉，不丢请求。
            if force { refreshQueued = true }
            return
        }
        if !force, let lastFetchAt,
           Date().timeIntervalSince(lastFetchAt) < staleInterval,
           response != nil {
            return
        }

        isLoading = true
        defer {
            isLoading = false
            if refreshQueued {
                refreshQueued = false
                Task { await refresh(force: true) }
            }
        }

        // 1. 定位（失败回退上次坐标，再失败回退龙岩新罗）。
        var latitude = SharedStore.fallbackLatitude
        var longitude = SharedStore.fallbackLongitude
        var note: String?

        if let city = selectedCity {
            latitude = city.latitude
            longitude = city.longitude
            placeName = city.name
            note = nil
        } else if let coordinate = await locationManager.requestLocationOnce() {
            latitude = coordinate.latitude
            longitude = coordinate.longitude
            note = nil
            if let name = await locationManager.reverseGeocode(coordinate) {
                placeName = name
            }
            SharedStore.saveLastLocation(
                latitude: latitude,
                longitude: longitude,
                placeName: placeName
            )
        } else if let lastLat = SharedStore.lastLatitude,
                  let lastLon = SharedStore.lastLongitude {
            latitude = lastLat
            longitude = lastLon
            placeName = SharedStore.lastPlaceName ?? placeName
            note = "定位失败，使用上次位置"
        } else {
            placeName = SharedStore.fallbackPlaceName
            note = "定位失败，使用默认位置（龙岩新罗）"
            SharedStore.saveLastLocation(
                latitude: latitude,
                longitude: longitude,
                placeName: placeName
            )
        }
        locationNote = note
        currentLatitude = latitude
        currentLongitude = longitude

        // 2. 拉接口。
        do {
            let result = try await WeatherService.fetch(
                baseURL: SharedStore.baseURL,
                token: SharedStore.token,
                latitude: latitude,
                longitude: longitude
            )
            response = result.response
            errorMessage = nil
            lastFetchAt = Date()
            // 原始 JSON 存共享缓存，小组件拉不到时兜底。
            // 只存跟随定位的数据：收藏城市数据存进去会让小组件地名和数据对不上。
            if selectedCity == nil {
                SharedStore.saveCachedResponse(result.rawData)
            }
        } catch {
            errorMessage = error.localizedDescription
            // 拉失败但有缓存时继续展示缓存，只在顶部提示错误。
            if response == nil {
                response = SharedStore.cachedResponse()
            }
        }
    }
}
