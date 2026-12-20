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
    private var lastFetchAt: Date?

    private var staleInterval: TimeInterval { TimeInterval(SharedStore.refreshMinutes * 60) }

    init() {
        isConfigured = SharedStore.isConfigured
        placeName = SharedStore.lastPlaceName ?? SharedStore.fallbackPlaceName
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
        selectedCity = city
        lastFetchAt = nil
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
        guard !isLoading else { return }
        if !force, let lastFetchAt,
           Date().timeIntervalSince(lastFetchAt) < staleInterval,
           response != nil {
            return
        }

        isLoading = true
        defer { isLoading = false }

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
            SharedStore.saveCachedResponse(result.rawData)
        } catch {
            errorMessage = error.localizedDescription
            // 拉失败但有缓存时继续展示缓存，只在顶部提示错误。
            if response == nil {
                response = SharedStore.cachedResponse()
            }
        }
    }
}
