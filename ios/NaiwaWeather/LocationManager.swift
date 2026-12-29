import CoreLocation
import Foundation


final class LocationManager: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocationCoordinate2D?, Never>?
    private var timeoutTask: Task<Void, Never>?
    private var generation = 0
    private var pendingTimeout: Double = 8
    private var geocodeCache: (key: String, name: PlaceName)?

    private let lock = NSLock()

    override init() {
        super.init()
        manager.delegate = self

        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    var authorizationStatus: CLAuthorizationStatus {
        manager.authorizationStatus
    }


    func requestLocationOnce(timeoutSeconds: Double = 8) async -> CLLocationCoordinate2D? {

        guard continuation == nil else { return nil }

        switch manager.authorizationStatus {
        case .denied, .restricted:
            return nil
        case .notDetermined, .authorizedWhenInUse, .authorizedAlways:
            break
        @unknown default:
            break
        }

        if manager.authorizationStatus == .authorizedWhenInUse
            || manager.authorizationStatus == .authorizedAlways,
           let cached = manager.location,
           cached.horizontalAccuracy >= 0, cached.horizontalAccuracy <= 500,
           Date().timeIntervalSince(cached.timestamp) < 300 {
            return cached.coordinate
        }

        return await withCheckedContinuation { continuation in
            lock.lock()
            generation += 1
            let gen = generation
            self.continuation = continuation
            pendingTimeout = timeoutSeconds
            lock.unlock()
            if manager.authorizationStatus == .notDetermined {


                manager.requestWhenInUseAuthorization()
            } else {
                manager.requestLocation()
                startTimeout(generation: gen)
            }
        }
    }


    func reverseGeocode(_ coordinate: CLLocationCoordinate2D) async -> PlaceName? {
        let key = "\(String(format: "%.3f", coordinate.latitude)),\(String(format: "%.3f", coordinate.longitude))"
        if let geocodeCache, geocodeCache.key == key {
            return geocodeCache.name
        }
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        let geocoder = CLGeocoder()
        guard let placemarks = try? await geocoder.reverseGeocodeLocation(location),
              let placemark = placemarks.first,
              let name = PlaceName.from(placemark)
        else {
            return nil
        }
        geocodeCache = (key, name)
        return name
    }

    private func startTimeout(generation gen: Int) {
        lock.lock()
        let seconds = pendingTimeout
        lock.unlock()
        let task = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.finish(with: nil, generation: gen)
        }
        lock.lock()
        if generation == gen, continuation != nil {
            timeoutTask = task
            lock.unlock()
        } else {
            lock.unlock()
            task.cancel()
        }
    }

    private func finish(with coordinate: CLLocationCoordinate2D?, generation gen: Int? = nil) {
        lock.lock()
        if let gen, gen != generation {
            lock.unlock()
            return
        }
        let pending = continuation
        continuation = nil
        let task = timeoutTask
        timeoutTask = nil
        lock.unlock()
        task?.cancel()
        pending?.resume(returning: coordinate)
    }


    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard continuation != nil else { return }
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            manager.requestLocation()
            lock.lock(); let gen = generation; lock.unlock()
            startTimeout(generation: gen)
        case .denied, .restricted:
            finish(with: nil)
        case .notDetermined:
            break
        @unknown default:
            break
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {

        let usable = locations.last {
            $0.horizontalAccuracy >= 0 && $0.horizontalAccuracy <= 1000
                && Date().timeIntervalSince($0.timestamp) < 900
        }
        finish(with: usable?.coordinate)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        finish(with: nil)
    }
}


struct PlaceName {
    var short: String
    var full: String

    static func from(_ placemark: CLPlacemark) -> PlaceName? {
        let province = clean(placemark.administrativeArea)
        let city = clean(placemark.locality)

        var district = clean(placemark.subLocality) ?? clean(placemark.subAdministrativeArea)
        if let districtValue = district, districtValue == city || districtValue == province {
            district = nil
        }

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
