import SwiftUI

/// 设置：接口地址 + 访问令牌，存 App Group 共享 UserDefaults（小组件共用）。
struct SettingsView: View {
    /// 保存成功后回调（首屏重新拉取）。
    var onSaved: () -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @State private var baseURL: String = SharedStore.baseURL
    @State private var token: String = SharedStore.token
    @State private var isTesting = false
    @State private var testResult: String?
    @State private var testSucceeded: Bool?
    @State private var useFahrenheit = SharedStore.useFahrenheit
    @State private var useMph = SharedStore.useMph
    @State private var refreshMinutes = SharedStore.refreshMinutes
    @State private var hapticsEnabled = SharedStore.hapticsEnabled
    @State private var effectsEnabled = SharedStore.effectsEnabled
    @State private var aiBaseURL: String = SharedStore.aiBaseURL
    @State private var aiKey: String = AIKeychain.load()
    @State private var aiModel: String = SharedStore.aiModel
    @State private var aiFormat: AIFormat =
        AIFormat(rawValue: SharedStore.aiFormatRaw) ?? .openAI
    @State private var aiModels: [String] = []
    @State private var isLoadingModels = false
    @State private var isTestingAI = false
    @State private var aiTestResult: String?
    @State private var aiTestSucceeded: Bool?
    @State private var aiProviderID: String =
        AIProviders.preset(forBaseURL: SharedStore.aiBaseURL).id

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://weather.example.com", text: $baseURL)
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("访问令牌", text: $token)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("天气接口")
                } footer: {
                    Text("App 只调用你自己的 Cloudflare Worker 接口，不保存任何数据源密钥。地址和令牌保存在 App Group 共享存储里，小组件共用同一份。")
                }

                aiSection

                Section("显示") {
                    Picker("温度单位", selection: $useFahrenheit) {
                        Text("摄氏 °C").tag(false)
                        Text("华氏 °F").tag(true)
                    }
                    Picker("风速单位", selection: $useMph) {
                        Text("km/h").tag(false)
                        Text("mph").tag(true)
                    }
                    Toggle("动态天气背景", isOn: $effectsEnabled)
                    Toggle("触感反馈", isOn: $hapticsEnabled)
                }

                Section {
                    Picker("回前台刷新间隔", selection: $refreshMinutes) {
                        Text("10 分钟").tag(10)
                        Text("15 分钟").tag(15)
                        Text("30 分钟").tag(30)
                        Text("60 分钟").tag(60)
                    }
                } header: {
                    Text("刷新")
                } footer: {
                    Text("接口在服务端有缓存（彩云 1 小时、其余 30 分钟），刷太勤也不会更新得更快，还费额度。")
                }

                Section {
                    Button {
                        Task { await testConnection() }
                    } label: {
                        HStack {
                            Text("测试连接")
                            Spacer()
                            if isTesting {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(isTesting || !canSave)

                    if let testResult {
                        Label(
                            testResult,
                            systemImage: testSucceeded == true
                                ? "checkmark.circle.fill"
                                : "exclamationmark.triangle.fill"
                        )
                        .font(.subheadline)
                        .foregroundStyle(testSucceeded == true ? Color.green : Color.orange)
                    }
                } footer: {
                    Text("测试会用当前填写的地址和令牌（未保存也可以测），按最后坐标或龙岩新罗请求一次 /weather。")
                }

                Section {
                    HStack {
                        Text("版本")
                        Spacer()
                        Text(appVersion).foregroundStyle(.secondary)
                    }
                }
            }
            .onChange(of: useFahrenheit) { _, v in SharedStore.useFahrenheit = v }
            .onChange(of: useMph) { _, v in SharedStore.useMph = v }
            .onChange(of: refreshMinutes) { _, v in SharedStore.refreshMinutes = v }
            .onChange(of: hapticsEnabled) { _, v in SharedStore.hapticsEnabled = v }
            .onChange(of: effectsEnabled) { _, v in SharedStore.effectsEnabled = v }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .disabled(!canSave)
                }
            }
        }
    }

    // MARK: - AI 设置（自备接口，Key 只存 Keychain）

    private var aiConfigDraft: AIConfig {
        AIConfig(baseURL: aiBaseURL, apiKey: aiKey, model: aiModel, format: aiFormat)
    }

    @ViewBuilder
    private var aiSection: some View {
        Section {
            Picker("服务商", selection: $aiProviderID) {
                ForEach(AIProviders.all) { preset in
                    Text(preset.name).tag(preset.id)
                }
            }
            .onChange(of: aiProviderID) { _, id in applyProvider(id) }
            if let preset = AIProviders.all.first(where: { $0.id == aiProviderID }),
               !preset.note.isEmpty {
                Text(preset.note)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Picker("接口格式", selection: $aiFormat) {
                ForEach(AIFormat.allCases) { format in
                    Text(format.label).tag(format)
                }
            }
            TextField(aiFormat == .openAI
                      ? "https://api.openai.com" : "https://api.anthropic.com",
                      text: $aiBaseURL)
                .keyboardType(.URL)
                .textContentType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            SecureField("API Key / 令牌（本地服务可留空）", text: $aiKey)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            TextField("模型名，如 gpt-4o-mini / deepseek-chat", text: $aiModel)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !aiModels.isEmpty {
                Picker("选择模型", selection: $aiModel) {
                    if !aiModels.contains(aiModel) {
                        Text(aiModel.isEmpty ? "未选择" : aiModel).tag(aiModel)
                    }
                    ForEach(aiModels, id: \.self) { model in
                        Text(model).tag(model)
                    }
                }
            } else if let preset = AIProviders.all.first(where: { $0.id == aiProviderID }),
                      !preset.models.isEmpty {
                Picker("常用模型", selection: $aiModel) {
                    if !preset.models.contains(aiModel) {
                        Text(aiModel.isEmpty ? "未选择" : aiModel).tag(aiModel)
                    }
                    ForEach(preset.models, id: \.self) { model in
                        Text(model).tag(model)
                    }
                }
            }
            Button {
                Task { await loadModels() }
            } label: {
                HStack {
                    Text("拉取模型列表")
                    Spacer()
                    if isLoadingModels { ProgressView() }
                }
            }
            .disabled(isLoadingModels
                      || aiBaseURL.trimmingCharacters(in: .whitespaces).isEmpty)
            Button {
                Task { await testAI() }
            } label: {
                HStack {
                    Text("测试 AI 连接")
                    Spacer()
                    if isTestingAI { ProgressView() }
                }
            }
            .disabled(isTestingAI || !aiConfigDraft.isUsable)
            if let aiTestResult {
                Label(aiTestResult,
                      systemImage: aiTestSucceeded == true
                        ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.subheadline)
                    .foregroundStyle(aiTestSucceeded == true ? Color.green : Color.orange)
            }
        } header: {
            Text("AI（可选）")
        } footer: {
            Text("兼容 OpenAI 格式的服务都能接（OpenAI、DeepSeek、通义、Kimi、智谱、硅基流动、OpenRouter、Ollama 等），Anthropic 选对应格式。地址可填根地址或带 /v1。Key 只存本机 Keychain。AI 功能只发送城市名和天气数据，不发精确坐标。不填不影响天气功能。")
        }
    }

    private func applyProvider(_ id: String) {
        guard let preset = AIProviders.all.first(where: { $0.id == id }),
              preset.id != "custom" else { return }
        aiBaseURL = preset.baseURL
        aiFormat = preset.format
        aiModels = []
        aiTestResult = nil
        if !preset.models.contains(aiModel), let first = preset.models.first {
            aiModel = first
        }
    }

    private func loadModels() async {
        isLoadingModels = true
        aiTestResult = nil
        defer { isLoadingModels = false }
        do {
            aiModels = try await AIService.fetchModels(config: aiConfigDraft)
            if aiModel.isEmpty, let first = aiModels.first {
                aiModel = first
            }
            aiTestSucceeded = true
            aiTestResult = "拉到 \(aiModels.count) 个模型"
        } catch {
            aiTestSucceeded = false
            aiTestResult = error.localizedDescription
        }
    }

    private func testAI() async {
        isTestingAI = true
        aiTestResult = nil
        defer { isTestingAI = false }
        do {
            let reply = try await AIService.testConnection(config: aiConfigDraft)
            aiTestSucceeded = true
            aiTestResult = "AI 连接成功，回复：\(reply)"
        } catch {
            aiTestSucceeded = false
            aiTestResult = error.localizedDescription
        }
    }

    private var appVersion: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "\(v) (\(b))"
    }

    private var canSave: Bool {
        !baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func save() {
        SharedStore.saveConfiguration(baseURL: baseURL, token: token)
        SharedStore.useFahrenheit = useFahrenheit
        SharedStore.useMph = useMph
        SharedStore.refreshMinutes = refreshMinutes
        SharedStore.hapticsEnabled = hapticsEnabled
        SharedStore.effectsEnabled = effectsEnabled
        SharedStore.aiBaseURL = SharedStore.normalizedBaseURL(aiBaseURL)
        SharedStore.aiModel = aiModel.trimmingCharacters(in: .whitespacesAndNewlines)
        SharedStore.aiFormatRaw = aiFormat.rawValue
        AIKeychain.save(aiKey)
        onSaved()
        dismiss()
    }

    private func testConnection() async {
        isTesting = true
        testResult = nil
        testSucceeded = nil
        defer { isTesting = false }

        let coordinate = SharedStore.coordinateForWidget
        do {
            let result = try await WeatherService.fetch(
                baseURL: baseURL,
                token: token,
                latitude: coordinate.latitude,
                longitude: coordinate.longitude
            )
            let condition = result.response.current?.condition ?? "--"
            let temp = WeatherFormat.temp(result.response.current?.temp)
            testSucceeded = true
            testResult = "连接成功：当前\(condition) \(temp)"
        } catch {
            testSucceeded = false
            testResult = "连接失败：\(error.localizedDescription)"
        }
    }
}
