import Foundation

enum WeatherServiceError: LocalizedError {
    case notConfigured
    case invalidBaseURL(String)
    case httpStatus(Int)
    case decodingFailed
    case network(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "还没填写接口地址和访问令牌，请先到设置里填写。"
        case .invalidBaseURL(let value):
            return "接口地址不合法：\(value)"
        case .httpStatus(let code):
            if code == 401 || code == 403 {
                return "访问令牌可能不正确（\(code)），请到设置里检查。"
            }
            if code == 429 {
                return "请求太频繁（429），稍后再下拉刷新。"
            }
            if code >= 500 {
                return "天气服务暂时异常（\(code)），稍后再下拉刷新。"
            }
            return "接口返回 \(code)，请检查设置里的接口地址。"
        case .decodingFailed:
            return "接口返回的数据看不懂，可能是接口地址填错了。"
        case .network(let message):
            return message
        }
    }
}

enum WeatherService {

    private static func perform(_ request: URLRequest) async throws -> Data {
        do {
            let (data, urlResponse) = try await URLSession.shared.data(for: request)
            if let http = urlResponse as? HTTPURLResponse, http.statusCode != 200 {
                throw WeatherServiceError.httpStatus(http.statusCode)
            }
            return data
        } catch let error as WeatherServiceError {
            throw error
        } catch let error as URLError {
            if Task.isCancelled || error.code == .cancelled {
                throw CancellationError()
            }
            throw WeatherServiceError.network(networkMessagePublic(error))
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw WeatherServiceError.network("网络请求失败，下拉刷新再试。")
        }
    }

    static func networkMessagePublic(_ error: URLError) -> String {
        switch error.code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
            return "当前没网，联网后下拉刷新。"
        case .timedOut:
            return "请求超时，下拉刷新再试。"
        case .cannotFindHost, .dnsLookupFailed:
            return "接口地址解析不了，请到设置里检查地址。"
        case .cannotConnectToHost:
            return "连不上天气接口，下拉刷新再试。"
        case .secureConnectionFailed, .serverCertificateUntrusted,
             .serverCertificateHasBadDate, .serverCertificateNotYetValid,
             .serverCertificateHasUnknownRoot, .clientCertificateRejected,
             .clientCertificateRequired:
            return "接口的 HTTPS 证书有问题，请到设置里检查地址。"
        default:
            return "网络请求失败，下拉刷新再试。"
        }
    }

    static func fetch(
        baseURL: String,
        token: String,
        latitude: Double,
        longitude: Double,
        refreshSource: String? = nil
    ) async throws -> (response: WeatherResponse, rawData: Data) {
        let normalized = SharedStore.normalizedBaseURL(baseURL)
        let trimmedToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty, !trimmedToken.isEmpty else {
            throw WeatherServiceError.notConfigured
        }
        guard var components = URLComponents(string: normalized + "/weather"),
              components.scheme?.lowercased() == "https" || components.scheme?.lowercased() == "http",
              components.host != nil
        else {
            throw WeatherServiceError.invalidBaseURL(normalized)
        }
        components.queryItems = [
            URLQueryItem(name: "lat", value: String(format: "%.5f", latitude)),
            URLQueryItem(name: "lon", value: String(format: "%.5f", longitude)),
        ]
        if let refreshSource, !refreshSource.isEmpty {
            components.queryItems?.append(
                URLQueryItem(name: "refresh", value: refreshSource))
        }
        guard let url = components.url else {
            throw WeatherServiceError.invalidBaseURL(normalized)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 20
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue(trimmedToken, forHTTPHeaderField: "X-Api-Token")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let data = try await perform(request)
        do {
            let decoded = try JSONDecoder().decode(WeatherResponse.self, from: data)
            return (decoded, data)
        } catch {
            throw WeatherServiceError.decodingFailed
        }
    }

    private static var historyCache: [String: (at: Date, value: HistoryResponse)] = [:]
    private static var historyInFlight: [String: Task<HistoryResponse, Error>] = [:]
    private static let historyLock = NSLock()

    static func fetchHistory(latitude: Double, longitude: Double) async throws -> HistoryResponse {
        let cacheKey = "\(String(format: "%.2f", latitude)),\(String(format: "%.2f", longitude))"
        historyLock.lock()
        if let hit = historyCache[cacheKey], Date().timeIntervalSince(hit.at) < 1800 {
            historyLock.unlock()
            return hit.value
        }
        if let running = historyInFlight[cacheKey] {
            historyLock.unlock()
            return try await running.value
        }
        let task = Task { try await fetchHistoryUncached(latitude: latitude, longitude: longitude) }
        historyInFlight[cacheKey] = task
        historyLock.unlock()
        do {
            let value = try await task.value
            historyLock.lock()
            historyCache[cacheKey] = (Date(), value)
            historyInFlight[cacheKey] = nil
            historyLock.unlock()
            return value
        } catch {
            historyLock.lock()
            historyInFlight[cacheKey] = nil
            historyLock.unlock()
            throw error
        }
    }

    private static func fetchHistoryUncached(latitude: Double, longitude: Double) async throws -> HistoryResponse {
        let normalized = SharedStore.normalizedBaseURL(SharedStore.baseURL)
        let trimmedToken = SharedStore.token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty, !trimmedToken.isEmpty,
              var components = URLComponents(string: normalized + "/history"),
              components.scheme?.lowercased() == "https" || components.scheme?.lowercased() == "http",
              components.host != nil else {
            throw WeatherServiceError.notConfigured
        }
        components.queryItems = [
            URLQueryItem(name: "lat", value: String(format: "%.5f", latitude)),
            URLQueryItem(name: "lon", value: String(format: "%.5f", longitude)),
        ]
        guard let url = components.url else { throw WeatherServiceError.invalidBaseURL(normalized) }
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue(trimmedToken, forHTTPHeaderField: "X-Api-Token")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let data = try await perform(request)
        do {
            return try JSONDecoder().decode(HistoryResponse.self, from: data)
        } catch {
            throw WeatherServiceError.decodingFailed
        }
    }

    static func fetchFromSharedStore() async throws -> (response: WeatherResponse, rawData: Data) {
        let coordinate = SharedStore.coordinateForWidget
        return try await fetch(
            baseURL: SharedStore.baseURL,
            token: SharedStore.token,
            latitude: coordinate.latitude,
            longitude: coordinate.longitude
        )
    }
}

enum ErrorText {
    static func chinese(for error: Error) -> String? {
        if error is CancellationError { return nil }
        if let urlError = error as? URLError {
            if urlError.code == .cancelled { return nil }
            return WeatherService.networkMessagePublic(urlError)
        }
        if let serviceError = error as? WeatherServiceError {
            return serviceError.errorDescription ?? "请求失败，下拉刷新再试。"
        }
        let raw = error.localizedDescription
        if raw.contains("CancellationError") || raw.contains("cancelled")
            || raw.contains("canceled") { return nil }
        if raw.contains("timed out") || raw.contains("Timeout") {
            return "请求超时，下拉刷新再试。"
        }
        if raw.contains("offline") || raw.contains("not connected")
            || raw.contains("network connection was lost") {
            return "当前没网，联网后下拉刷新。"
        }
        if raw.contains("401") || raw.contains("403") {
            return "访问令牌可能不正确，请到设置里检查。"
        }
        if raw.contains("429") { return "请求太频繁，稍后再下拉刷新。" }
        if raw.range(of: "5[0-9][0-9]", options: .regularExpression) != nil {
            return "天气服务暂时异常，稍后再下拉刷新。"
        }
        if raw.range(of: "[\u{4e00}-\u{9fff}]", options: .regularExpression) != nil {
            return raw
        }
        return "请求失败，下拉刷新再试。"
    }

    static func chineseSourceNote(_ text: String?) -> String? {
        guard let text, !text.isEmpty else { return nil }
        let lower = text.lowercased()
        if lower.contains("timeout") || lower.contains("timed out") {
            return "请求超时"
        }
        if lower.contains("http 5") || lower.contains("502")
            || lower.contains("503") || lower.contains("504") {
            return "服务暂时异常"
        }
        if lower.contains("http 4") || lower.contains("401")
            || lower.contains("403") { return "接口拒绝访问" }
        if lower.contains("cancel") { return "请求被取消" }
        if lower.contains("upstream") { return "上游暂时无数据" }
        if lower.contains("deadline") { return "本轮耗时较长已跳过" }
        if text.range(of: "[\u{4e00}-\u{9fff}]", options: .regularExpression) != nil {
            return text
        }
        return "暂时异常"
    }
}
