import Combine
import CoreLocation
import Foundation
import WidgetKit

@MainActor
final class WeatherViewModel: ObservableObject {
    @Published private(set) var response: WeatherResponse?
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var placeName: String

    @Published private(set) var placeDetail: String?

    @Published private(set) var locationNote: String?
    @Published private(set) var isConfigured: Bool

    @Published private(set) var selectedCity: SavedCity?
    @Published private(set) var savedCities: [SavedCity] = SharedStore.savedCities

    private let locationManager = LocationManager()

    private(set) var currentLatitude = SharedStore.fallbackLatitude
    private(set) var currentLongitude = SharedStore.fallbackLongitude
    private var lastFetchAt: Date?
    private var refreshQueued = false
    private var queuedRefreshSource: String?
    private var pendingGeocode: Task<PlaceName?, Never>?

    private var staleInterval: TimeInterval { TimeInterval(SharedStore.refreshMinutes * 60) }

    init() {
        isConfigured = SharedStore.isConfigured
        if let id = SharedStore.selectedCityID,
           let city = SharedStore.savedCities.first(where: { $0.id == id }) {
            selectedCity = city
            placeName = city.name
            placeDetail = city.detail
        } else {
            placeName = SharedStore.lastPlaceName ?? SharedStore.fallbackPlaceName
            placeDetail = SharedStore.lastPlaceDetail ?? SharedStore.fallbackPlaceDetail
        }
        if selectedCity == nil {
            response = SharedStore.cachedResponse()
            if response != nil {
                lastFetchAt = SharedStore.cachedAt
            }
        }
    }

    func configurationDidChange() async {
        isConfigured = SharedStore.isConfigured
        if isConfigured {
            await refresh(force: true)
        }
    }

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

        response = nil
        errorMessage = nil
        if let city {
            placeName = city.name
            placeDetail = city.detail
        }
        await refresh(force: true)
    }

    func addCity(_ city: SavedCity) {
        guard !savedCities.contains(where: { $0.id == city.id }) else { return }
        savedCities.append(city)
        SharedStore.savedCities = savedCities
    }

    func moveCities(fromOffsets: IndexSet, toOffset: Int) {
        var cities = savedCities
        let moving = fromOffsets.sorted().map { cities[$0] }
        for index in fromOffsets.sorted(by: >) {
            cities.remove(at: index)
        }
        let insertAt = toOffset - fromOffsets.filter { $0 < toOffset }.count
        cities.insert(contentsOf: moving, at: min(max(insertAt, 0), cities.count))
        savedCities = cities
        SharedStore.savedCities = savedCities
    }

    func removeCity(_ city: SavedCity) {
        savedCities.removeAll { $0.id == city.id }
        SharedStore.savedCities = savedCities
        if selectedCity?.id == city.id {
            Task { await selectCity(nil) }
        }
    }

    func refresh(force: Bool, refreshSource: String? = nil,
                 queueIfLoading: Bool = true) async {
        guard SharedStore.isConfigured else {
            isConfigured = false
            return
        }
        isConfigured = true
        guard !isLoading else {

            if force, queueIfLoading {
                refreshQueued = true; queuedRefreshSource = refreshSource
            }
            return
        }
        if !force, let lastFetchAt,
           Date().timeIntervalSince(lastFetchAt) < staleInterval,
           response != nil {
            return
        }

        isLoading = true
        let cityIDAtStart = selectedCity?.id
        defer {
            isLoading = false
            if refreshQueued {
                refreshQueued = false
                let source = queuedRefreshSource
                queuedRefreshSource = nil
                Task { await refresh(force: true, refreshSource: source) }
            }
        }

        var latitude = SharedStore.fallbackLatitude
        var longitude = SharedStore.fallbackLongitude
        var note: String?

        if let city = selectedCity {

            latitude = city.latitude
            longitude = city.longitude
            placeName = city.name
            placeDetail = city.detail
            note = nil
        } else if let coordinate = await locationManager.requestLocationOnce() {
            latitude = coordinate.latitude
            longitude = coordinate.longitude
            note = nil
            SharedStore.saveLastLocation(
                latitude: latitude,
                longitude: longitude,
                placeName: placeName,
                placeDetail: placeDetail
            )
            pendingGeocode = Task { await locationManager.reverseGeocode(coordinate) }
        } else if let lastLat = SharedStore.lastLatitude,
                  let lastLon = SharedStore.lastLongitude {
            latitude = lastLat
            longitude = lastLon
            placeName = SharedStore.lastPlaceName ?? placeName
            placeDetail = SharedStore.lastPlaceDetail ?? placeDetail
            note = "定位失败，使用上次位置"
        } else {
            placeName = SharedStore.fallbackPlaceName
            placeDetail = SharedStore.fallbackPlaceDetail
            note = "定位失败，使用默认位置（龙岩新罗）"
            SharedStore.saveLastLocation(
                latitude: latitude,
                longitude: longitude,
                placeName: placeName,
                placeDetail: placeDetail
            )
        }
        locationNote = note
        currentLatitude = latitude
        currentLongitude = longitude

        do {
            let result = try await WeatherService.fetch(
                baseURL: SharedStore.baseURL,
                token: SharedStore.token,
                latitude: latitude,
                longitude: longitude,
                refreshSource: refreshSource
            )
            guard selectedCity?.id == cityIDAtStart else {
                pendingGeocode?.cancel()
                pendingGeocode = nil
                return
            }
            response = result.response
            errorMessage = nil
            lastFetchAt = Date()
            if selectedCity == nil {
                SharedStore.saveCachedResponse(result.rawData)
                WidgetCenter.shared.reloadAllTimelines()
            }
            if let geocodeTask = pendingGeocode {
                pendingGeocode = nil
                Task { [weak self] in
                    guard let name = await geocodeTask.value, let self,
                          self.selectedCity == nil,
                          abs(self.currentLatitude - latitude) < 0.00001,
                          abs(self.currentLongitude - longitude) < 0.00001 else { return }
                    self.placeName = name.short
                    self.placeDetail = name.full
                    SharedStore.saveLastLocation(
                        latitude: latitude,
                        longitude: longitude,
                        placeName: name.short,
                        placeDetail: name.full
                    )
                }
            }
        } catch {
            pendingGeocode?.cancel()
            pendingGeocode = nil
            guard selectedCity?.id == cityIDAtStart else { return }
            errorMessage = error.localizedDescription
            if response == nil, selectedCity == nil {
                response = SharedStore.cachedResponse()
            }
        }
    }
}
