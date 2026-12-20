import CoreLocation
import Foundation

/// 一次性定位：请求权限 -> 拿一个坐标 -> 反查地名。
/// 拿不到时返回 nil，由 ViewModel 回退到上次坐标 / 龙岩新罗。
///
/// 注意：本类不在 @MainActor 上（CLLocationManagerDelegate 回调在主队列），
/// continuation 的恢复只发生一次，靠 finish(with:) 统一收口。
final class LocationManager: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocationCoordinate2D?, Never>?
    private var timeoutTask: Task<Void, Never>?
    /// 超时任务与定位回调可能同时收口，用锁保证 continuation 只恢复一次。
    private let lock = NSLock()

    override init() {
        super.init()
        manager.delegate = self
        // 精度到区/镇：百米级足够区分区县，天气按实际 GPS 坐标请求。
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    var authorizationStatus: CLAuthorizationStatus {
        manager.authorizationStatus
    }

    /// 请求一次定位，超时（默认 8 秒）或失败返回 nil。
    func requestLocationOnce(timeoutSeconds: Double = 8) async -> CLLocationCoordinate2D? {
        // 已有进行中的请求时不重复发起。
        guard continuation == nil else { return nil }

        switch manager.authorizationStatus {
        case .denied, .restricted:
            return nil
        case .notDetermined, .authorizedWhenInUse, .authorizedAlways:
            break
        @unknown default:
            break
        }

        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            if manager.authorizationStatus == .notDetermined {
                manager.requestWhenInUseAuthorization()
                // 授权结果在 locationManagerDidChangeAuthorization 里继续。
            } else {
                manager.requestLocation()
            }
            timeoutTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
                guard !Task.isCancelled else { return }
                self?.finish(with: nil)
            }
        }
    }

    /// 反查地名：简名「龙岩新罗」+ 完整层级「福建省龙岩市新罗区」。
    /// 只用反编码真实返回的层级，拿不到区就只显示市，不编造。
    func reverseGeocode(_ coordinate: CLLocationCoordinate2D) async -> PlaceName? {
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        let geocoder = CLGeocoder()
        guard let placemarks = try? await geocoder.reverseGeocodeLocation(location),
              let placemark = placemarks.first
        else {
            return nil
        }
        return PlaceName.from(placemark)
    }

    private func finish(with coordinate: CLLocationCoordinate2D?) {
        lock.lock()
        let pending = continuation
        continuation = nil
        let task = timeoutTask
        timeoutTask = nil
        lock.unlock()
        task?.cancel()
        pending?.resume(returning: coordinate)
    }

    // MARK: - CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard continuation != nil else { return }
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            manager.requestLocation()
        case .denied, .restricted:
            finish(with: nil)
        case .notDetermined:
            break
        @unknown default:
            break
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        finish(with: locations.last?.coordinate)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        finish(with: nil)
    }
}

/// 地名层级拼装：省 / 市 / 区县，简名去后缀拼接，完整名保留原样。
/// 定位反编码和搜索选城市共用，保证显示名和请求坐标对应同一地点。
struct PlaceName {
    var short: String
    var full: String

    static func from(_ placemark: CLPlacemark) -> PlaceName? {
        let province = clean(placemark.administrativeArea)
        let city = clean(placemark.locality)
        // 区/县：subLocality 优先；县级市（如漳平）常在 subAdministrativeArea
        var district = clean(placemark.subLocality) ?? clean(placemark.subAdministrativeArea)
        if let districtValue = district, districtValue == city || districtValue == province {
            district = nil
        }
        // 直辖市 province == city（如北京市），只留一份
        let cityPart = (city != nil && city == province) ? nil : city

        var fullParts: [String] = []
        for part in [province, cityPart, district] {
            if let part, !fullParts.contains(part) {
                fullParts.append(part)
            }
        }
        guard !fullParts.isEmpty else {
            if let name = clean(placemark.name) {
                return PlaceName(short: name, full: name)
            }
            return nil
        }

        // 简名：市 + 区（去后缀），如龙岩新罗、厦门思明、龙岩漳平；
        // 直辖市：北京朝阳；只有市：厦门；只有区：思明
        var shortParts: [String] = []
        if let city {
            shortParts.append(stripSuffix(city))
        } else if let province {
            shortParts.append(stripSuffix(province))
        }
        if let district {
            let stripped = stripSuffix(district)
            if !shortParts.contains(stripped) {
                shortParts.append(stripped)
            }
        }
        let short = shortParts.joined()
        return PlaceName(short: short.isEmpty ? fullParts.joined() : short,
                         full: fullParts.joined())
    }

    private static func clean(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func stripSuffix(_ name: String) -> String {
        let suffixes = ["特别行政区", "自治区", "自治州", "地区", "省", "市", "区", "县", "盟"]
        for suffix in suffixes where name.hasSuffix(suffix) && name.count > suffix.count + 1 {
            return String(name.dropLast(suffix.count))
        }
        return name
    }
}
