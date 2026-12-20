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
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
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

    /// 反查地名，如「龙岩 · 新罗」；失败返回 nil。
    func reverseGeocode(_ coordinate: CLLocationCoordinate2D) async -> String? {
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        let geocoder = CLGeocoder()
        guard let placemarks = try? await geocoder.reverseGeocodeLocation(location),
              let placemark = placemarks.first
        else {
            return nil
        }
        let locality = placemark.locality
        let subLocality = placemark.subLocality
        switch (locality, subLocality) {
        case let (city?, district?) where city != district:
            return "\(city) · \(district)"
        case let (city?, _):
            return city
        case let (nil, district?):
            return district
        default:
            return placemark.name
        }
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
