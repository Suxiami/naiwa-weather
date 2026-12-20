import Foundation

enum WeatherServiceError: LocalizedError {
    case notConfigured
    case invalidBaseURL(String)
    case httpStatus(Int, String)
    case decodingFailed(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "还没填写接口地址和访问令牌，请先到设置里填写。"
        case .invalidBaseURL(let value):
            return "接口地址不合法：\(value)"
        case .httpStatus(let code, let body):
            if code == 401 || code == 403 {
                return "接口返回 \(code)，访问令牌可能不正确。"
            }
            let detail = body.isEmpty ? "" : "（\(body)）"
            return "接口返回 \(code)\(detail)"
        case .decodingFailed(let message):
            return "接口返回的数据解析失败：\(message)"
        }
    }
}

/// 只调一个 Cloudflare Worker 接口，不直连任何数据源。
enum WeatherService {

    /// 拉取天气。成功时返回解码结果和原始 JSON（原始 JSON 存共享缓存给小组件兜底）。
    static func fetch(
        baseURL: String,
        token: String,
        latitude: Double,
        longitude: Double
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
        guard let url = components.url else {
            throw WeatherServiceError.invalidBaseURL(normalized)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 20
        request.setValue(trimmedToken, forHTTPHeaderField: "X-Api-Token")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, urlResponse) = try await URLSession.shared.data(for: request)
        if let http = urlResponse as? HTTPURLResponse, http.statusCode != 200 {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw WeatherServiceError.httpStatus(http.statusCode, String(body.prefix(200)))
        }
        do {
            let decoded = try JSONDecoder().decode(WeatherResponse.self, from: data)
            return (decoded, data)
        } catch {
            throw WeatherServiceError.decodingFailed(error.localizedDescription)
        }
    }

    /// 历史月均温（服务端 30 天长缓存，点开卡片才拉，不占日常额度）。
    static func fetchHistory(latitude: Double, longitude: Double) async throws -> [HistoryMonth] {
        let normalized = SharedStore.normalizedBaseURL(SharedStore.baseURL)
        guard !normalized.isEmpty, !SharedStore.token.isEmpty,
              var components = URLComponents(string: normalized + "/history") else {
            throw WeatherServiceError.notConfigured
        }
        components.queryItems = [
            URLQueryItem(name: "lat", value: String(format: "%.5f", latitude)),
            URLQueryItem(name: "lon", value: String(format: "%.5f", longitude)),
        ]
        guard let url = components.url else { throw WeatherServiceError.invalidBaseURL(normalized) }
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.setValue(SharedStore.token, forHTTPHeaderField: "X-Api-Token")
        let (data, urlResponse) = try await URLSession.shared.data(for: request)
        if let http = urlResponse as? HTTPURLResponse, http.statusCode != 200 {
            throw WeatherServiceError.httpStatus(http.statusCode, "")
        }
        return try JSONDecoder().decode(HistoryResponse.self, from: data).months
    }

    /// 用共享存储里的配置拉取（小组件用）。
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
