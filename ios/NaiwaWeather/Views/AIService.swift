import Foundation
import Security

// MARK: - AI 接口（用户自备，App 不内置任何 AI 密钥）
//
// 两种格式覆盖市面绝大多数服务：
// - OpenAI 兼容：POST {地址}/v1/chat/completions，Bearer 令牌。
//   OpenAI / DeepSeek / 通义 / Kimi / 智谱 / 硅基流动 / OpenRouter /
//   Ollama / LM Studio / 各类中转站都是这个格式。
// - Anthropic Messages：POST {地址}/v1/messages，x-api-key 头。
// 地址可填根地址、带 /v1、或完整端点，自动补全。
// API Key 只存 Keychain，不进仓库、不进 App Group。

enum AIFormat: String, CaseIterable, Identifiable {
    case openAI = "openai"
    case anthropic = "anthropic"
    var id: String { rawValue }
    var label: String {
        switch self {
        case .openAI: return "OpenAI 兼容"
        case .anthropic: return "Anthropic"
        }
    }
}

struct AIConfig: Equatable {
    var baseURL: String
    var apiKey: String
    var model: String
    var format: AIFormat

    var isUsable: Bool {
        !baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static var current: AIConfig {
        AIConfig(baseURL: SharedStore.aiBaseURL,
                 apiKey: AIKeychain.load(),
                 model: SharedStore.aiModel,
                 format: AIFormat(rawValue: SharedStore.aiFormatRaw) ?? .openAI)
    }

    /// 聊天端点：根地址 / 带 /v1 / 完整端点都能识别。
    var chatURL: URL? {
        var base = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        guard !base.isEmpty else { return nil }
        let suffix = format == .openAI ? "/chat/completions" : "/messages"
        if base.hasSuffix(suffix) { return URL(string: base) }
        if base.hasSuffix("/v1") { return URL(string: base + suffix) }
        return URL(string: base + "/v1" + suffix)
    }

    /// 模型列表端点 GET /v1/models。
    var modelsURL: URL? {
        var base = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        for tail in ["/chat/completions", "/messages"] where base.hasSuffix(tail) {
            base.removeLast(tail.count)
        }
        guard !base.isEmpty else { return nil }
        if base.hasSuffix("/v1") { return URL(string: base + "/models") }
        return URL(string: base + "/v1/models")
    }
}

// MARK: - 服务商预设（选了不用填地址，只填令牌选模型）
//
// 地址按各家官方文档（2026-12 核实），存完整聊天端点，
// 避免各家路径差异（DeepSeek 无 /v1、智谱 /api/paas/v4、
// 通义 /compatible-mode/v1、方舟 /api/v3）拼错。
// 预设模型只是常用兜底，优先用「拉取模型列表」的实时结果。

struct AIProviderPreset: Identifiable, Equatable {
    var id: String
    var name: String
    var baseURL: String // 完整聊天端点；自定义为空
    var format: AIFormat
    var models: [String]
    var note: String
}

enum AIProviders {
    static let all: [AIProviderPreset] = [
        AIProviderPreset(id: "deepseek", name: "DeepSeek 官方",
                         baseURL: "https://api.deepseek.com/chat/completions",
                         format: .openAI,
                         models: ["deepseek-flash", "deepseek-v4-pro", "deepseek-chat"],
                         note: "platform.deepseek.com 创建 Key"),
        AIProviderPreset(id: "openai", name: "GPT（OpenAI）",
                         baseURL: "https://api.openai.com/v1/chat/completions",
                         format: .openAI,
                         models: ["gpt-4o-mini", "gpt-4o", "gpt-4.1-mini"],
                         note: "platform.openai.com 创建 Key"),
        AIProviderPreset(id: "claude", name: "Claude（Anthropic）",
                         baseURL: "https://api.anthropic.com/v1/messages",
                         format: .anthropic,
                         models: ["claude-sonnet-4-5", "claude-haiku-4-5", "claude-opus-4-5"],
                         note: "console.anthropic.com 创建 Key，Messages 格式"),
        AIProviderPreset(id: "qwen", name: "通义千问（百炼）",
                         baseURL: "https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions",
                         format: .openAI,
                         models: ["qwen-plus", "qwen-turbo", "qwen-max"],
                         note: "阿里云百炼控制台创建 Key（北京区）"),
        AIProviderPreset(id: "zhipu", name: "智谱 GLM",
                         baseURL: "https://open.bigmodel.cn/api/paas/v4/chat/completions",
                         format: .openAI,
                         models: ["glm-4-flash", "glm-4-air", "glm-4-plus"],
                         note: "open.bigmodel.cn 创建 Key"),
        AIProviderPreset(id: "kimi", name: "Kimi（Moonshot）",
                         baseURL: "https://api.moonshot.cn/v1/chat/completions",
                         format: .openAI,
                         models: ["kimi-k3.1-pro"],
                         note: "platform.kimi.com 创建 Key"),
        AIProviderPreset(id: "doubao", name: "豆包（火山方舟）",
                         baseURL: "https://ark.cn-beijing.volces.com/api/v3/chat/completions",
                         format: .openAI,
                         models: ["doubao-1-5-pro-32k-250115", "doubao-1-5-lite-32k-250115"],
                         note: "火山方舟控制台创建 Key 并开通模型"),
        AIProviderPreset(id: "siliconflow", name: "硅基流动",
                         baseURL: "https://api.siliconflow.cn/v1/chat/completions",
                         format: .openAI,
                         models: ["deepseek-ai/DeepSeek-V3", "Qwen/Qwen2.5-7B-Instruct"],
                         note: "cloud.siliconflow.cn 创建 Key"),
        AIProviderPreset(id: "openrouter", name: "OpenRouter",
                         baseURL: "https://openrouter.ai/api/v1/chat/completions",
                         format: .openAI,
                         models: ["openai/gpt-4o-mini", "anthropic/claude-sonnet-4",
                                  "deepseek/deepseek-chat"],
                         note: "openrouter.ai 创建 Key"),
        AIProviderPreset(id: "custom", name: "自定义",
                         baseURL: "", format: .openAI, models: [],
                         note: "自己填地址和格式，中转站/本地 Ollama 等"),
    ]

    static func preset(forBaseURL baseURL: String) -> AIProviderPreset {
        let normalized = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        return all.first { $0.baseURL == normalized }
            ?? all.first { $0.id == "custom" }!
    }
}

// MARK: - Keychain（只存 AI API Key）

enum AIKeychain {
    private static let service = "com.suxiami.naiwaweather.ai"
    private static let account = "apiKey"

    static func save(_ key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        delete()
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]
        SecItemAdd(query as CFDictionary, nil)
    }

    static func load() -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let key = String(data: data, encoding: .utf8) else { return "" }
        return key
    }

    static func delete() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}

// MARK: - 请求

struct AIMessage: Equatable {
    var role: String // system / user / assistant
    var content: String
}

enum AIError: LocalizedError {
    case notConfigured
    case badURL
    case http(Int, String)
    case emptyReply
    case network(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured: return "还没配置 AI，先去设置里填地址、令牌和模型"
        case .badURL: return "AI 接口地址不对，检查一下"
        case .http(let code, let msg): return "AI 接口返回 \(code)：\(msg)"
        case .emptyReply: return "AI 没有返回内容，换个模型试试"
        case .network(let msg): return "连不上 AI 接口：\(msg)"
        }
    }
}

enum AIService {
    private static func makeRequest(config: AIConfig, url: URL) -> URLRequest {
        var req = URLRequest(url: url)
        req.timeoutInterval = 60
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let key = config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        switch config.format {
        case .openAI:
            if !key.isEmpty {
                req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            }
        case .anthropic:
            if !key.isEmpty {
                req.setValue(key, forHTTPHeaderField: "x-api-key")
            }
            req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        }
        return req
    }

    private static func bodyData(config: AIConfig, messages: [AIMessage],
                                 stream: Bool) throws -> Data {
        let model = config.model.trimmingCharacters(in: .whitespacesAndNewlines)
        var body: [String: Any]
        switch config.format {
        case .openAI:
            // 不带 temperature/max_tokens：部分模型会因参数不支持直接报错，
            // 省略是最兼容的写法。
            body = [
                "model": model,
                "messages": messages.map { ["role": $0.role, "content": $0.content] },
                "stream": stream,
            ]
        case .anthropic:
            let system = messages.filter { $0.role == "system" }
                .map(\.content).joined(separator: "\n")
            let chat = messages.filter { $0.role != "system" }
            body = [
                "model": model,
                "max_tokens": 1024,
                "messages": chat.map { ["role": $0.role, "content": $0.content] },
                "stream": stream,
            ]
            if !system.isEmpty { body["system"] = system }
        }
        return try JSONSerialization.data(withJSONObject: body)
    }

    /// 流式聊天：逐段吐出增量文本。服务端不支持流式时自动回退整段返回。
    static func streamChat(config: AIConfig, messages: [AIMessage])
        -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    guard config.isUsable else { throw AIError.notConfigured }
                    guard let url = config.chatURL else { throw AIError.badURL }
                    var req = makeRequest(config: config, url: url)
                    req.httpMethod = "POST"
                    req.httpBody = try bodyData(config: config, messages: messages, stream: true)
                    let (bytes, response) = try await URLSession.shared.bytes(for: req)
                    guard let http = response as? HTTPURLResponse else {
                        throw AIError.network("无响应")
                    }
                    if http.statusCode >= 400 {
                        var text = ""
                        for try await line in bytes.lines { text += line }
                        throw AIError.http(http.statusCode, errorMessage(from: text))
                    }
                    var gotAny = false
                    var fallback = ""
                    for try await line in bytes.lines {
                        if Task.isCancelled { break }
                        guard line.hasPrefix("data:") else {
                            fallback += line
                            continue
                        }
                        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                        if payload == "[DONE]" { break }
                        if let delta = parseDelta(format: config.format, payload: payload),
                           !delta.isEmpty {
                            gotAny = true
                            continuation.yield(delta)
                        }
                    }
                    if !gotAny {
                        // 有些服务忽略 stream 直接回整段 JSON。
                        if let whole = parseWhole(format: config.format, text: fallback),
                           !whole.isEmpty {
                            continuation.yield(whole)
                        } else {
                            throw AIError.emptyReply
                        }
                    }
                    continuation.finish()
                } catch let error as AIError {
                    continuation.finish(throwing: error)
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: AIError.network(error.localizedDescription))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// 拉模型列表（GET /v1/models），两种格式返回结构一致：data[].id。
    static func fetchModels(config: AIConfig) async throws -> [String] {
        guard let url = config.modelsURL else { throw AIError.badURL }
        let req = makeRequest(config: config, url: url)
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await URLSession.shared.data(for: req)
        } catch {
            throw AIError.network(error.localizedDescription)
        }
        if let http = response as? HTTPURLResponse, http.statusCode >= 400 {
            throw AIError.http(http.statusCode,
                               errorMessage(from: String(data: data, encoding: .utf8) ?? ""))
        }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = obj["data"] as? [[String: Any]] else {
            throw AIError.emptyReply
        }
        return list.compactMap { $0["id"] as? String }.sorted()
    }

    /// 测试连接：发一句最短的话，能回就算通。
    static func testConnection(config: AIConfig) async throws -> String {
        var reply = ""
        for try await delta in streamChat(
            config: config,
            messages: [AIMessage(role: "user", content: "回复两个字：你好")]) {
            reply += delta
            if reply.count > 40 { break }
        }
        let trimmed = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw AIError.emptyReply }
        return trimmed
    }

    // MARK: - 解析

    private static func parseDelta(format: AIFormat, payload: String) -> String? {
        guard let data = payload.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        switch format {
        case .openAI:
            guard let choices = obj["choices"] as? [[String: Any]],
                  let delta = choices.first?["delta"] as? [String: Any] else { return nil }
            return delta["content"] as? String
        case .anthropic:
            guard obj["type"] as? String == "content_block_delta",
                  let delta = obj["delta"] as? [String: Any] else { return nil }
            return delta["text"] as? String
        }
    }

    private static func parseWhole(format: AIFormat, text: String) -> String? {
        guard let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        switch format {
        case .openAI:
            guard let choices = obj["choices"] as? [[String: Any]],
                  let message = choices.first?["message"] as? [String: Any] else { return nil }
            if let content = message["content"] as? String { return content }
            if let parts = message["content"] as? [[String: Any]] {
                return parts.compactMap { $0["text"] as? String }.joined()
            }
            return nil
        case .anthropic:
            guard let blocks = obj["content"] as? [[String: Any]] else { return nil }
            return blocks.compactMap { $0["text"] as? String }.joined()
        }
    }

    private static func errorMessage(from text: String) -> String {
        if let data = text.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let error = obj["error"] as? [String: Any],
               let message = error["message"] as? String {
                return message
            }
            if let message = obj["message"] as? String { return message }
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "无错误详情" : String(trimmed.prefix(200))
    }
}

// MARK: - 天气上下文（只发城市名和天气数据，不发精确坐标）

enum AIWeatherContext {
    static func describe(response: WeatherResponse, placeName: String) -> String {
        var lines: [String] = ["地点：\(placeName)"]
        if let cur = response.current {
            var s = "现在：\(cur.condition ?? "--")"
            if let t = cur.temp { s += " \(fmt(t))°C" }
            if let f = cur.feelsLike { s += "，体感 \(fmt(f))°C" }
            if let h = cur.humidity { s += "，湿度 \(Int(h.rounded()))%" }
            if let w = cur.windKmh { s += "，风速 \(fmt(w)) km/h" }
            if let v = cur.votes { s += "，多源共识票数 \(v)" }
            lines.append(s)
        }
        if let aqi = response.airQuality?.aqi {
            lines.append("空气质量 AQI \(Int(aqi.rounded()))（\(response.airQuality?.category ?? "")）")
        }
        if let summary = response.minutelySummary, !summary.isEmpty {
            lines.append("分钟降水：\(summary)")
        }
        for warning in response.warnings ?? [] {
            lines.append("预警：\(warning.title ?? "") \(warning.text ?? "")")
        }
        // 未来 24 小时每 3 小时一条，够判断趋势又不撑爆上下文。
        let hourly = Array((response.hourly ?? []).prefix(24))
        if !hourly.isEmpty {
            let sampled = stride(from: 0, to: hourly.count, by: 3).map { hourly[$0] }
            let parts = sampled.map { h -> String in
                let label = WeatherFormat.hourLabel(unixTime: h.time,
                                                    utcOffsetSeconds: response.utcOffsetSeconds)
                var s = "\(label) \(h.condition ?? "--")"
                if let t = h.temp { s += " \(fmt(t))°" }
                if let r = h.rainProb { s += " 降雨\(Int(r.rounded()))%" }
                return s
            }
            lines.append("未来24小时（每3小时）：\n" + parts.joined(separator: "\n"))
        }
        for day in (response.daily ?? []).prefix(7) {
            var s = "\(day.date)：\(day.condition ?? "--")"
            if let lo = day.tmin, let hi = day.tmax { s += " \(fmt(lo))–\(fmt(hi))°C" }
            if let r = day.rainProb { s += "，降雨概率 \(Int(r.rounded()))%" }
            lines.append(s)
        }
        if let clothing = response.indices?.first(where: { $0.name.contains("穿衣") }) {
            lines.append("穿衣指数：\(clothing.category ?? "") \(clothing.text ?? "")")
        }
        return lines.joined(separator: "\n")
    }

    static let systemPrompt = """
    你是奶娃天气里的天气助手。基于用户给的多源共识天气数据回答，简洁口语化，\
    不编造数据里没有的信息；分歧大或置信低时明说不确定。穿衣建议要结合体感温度，\
    冷天不要劝少穿。不要提你是 AI 模型，不要复述全部数据。
    """

    private static func fmt(_ v: Double) -> String {
        v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v)
    }
}
