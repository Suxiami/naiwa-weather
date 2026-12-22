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
    @State private var aiUsage = AIUsageStore.summary()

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
            .onAppear { aiUsage = AIUsageStore.summary() }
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
            providerGrid
                .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
            if let preset = AIProviders.all.first(where: { $0.id == aiProviderID }),
               !preset.note.isEmpty {
                Label(preset.note, systemImage: "key.fill")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Picker("接口格式", selection: $aiFormat) {
                ForEach(AIFormat.allCases) { format in
                    Text(format.label).tag(format)
                }
            }
            .pickerStyle(.segmented)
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
                modelChips(title: "选择模型（共 \(aiModels.count) 个）", models: aiModels)
            } else if let preset = AIProviders.all.first(where: { $0.id == aiProviderID }),
                      !preset.models.isEmpty {
                modelChips(title: "常用模型", models: preset.models)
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
            NavigationLink {
                AIUsageView()
            } label: {
                HStack {
                    Label("Token 用量", systemImage: "chart.bar.fill")
                    Spacer()
                    Text("今日 \(tokenText(aiUsage.today.totalTokens)) · 本月 \(tokenText(aiUsage.month.totalTokens))")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
        } header: {
            Text("AI（可选）")
        } footer: {
            Text("兼容 OpenAI 格式的服务都能接（OpenAI、DeepSeek、通义、Kimi、智谱、硅基流动、OpenRouter、Ollama 等），Anthropic 选对应格式。地址可填根地址或带 /v1。Key 只存本机 Keychain。AI 功能只发送城市名和天气数据，不发精确坐标。不填不影响天气功能。")
        }
    }

    /// 服务商卡片网格：两列，选中高亮+对勾，配首页玻璃卡片风格。
    private var providerGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10),
                            GridItem(.flexible(), spacing: 10)],
                  spacing: 10) {
            ForEach(AIProviders.all) { preset in
                let selected = preset.id == aiProviderID
                Button {
                    Haptics.tap()
                    aiProviderID = preset.id
                    applyProvider(preset.id)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: providerIcon(preset.id))
                            .font(.subheadline)
                            .frame(width: 22)
                        Text(preset.name)
                            .font(.subheadline.weight(selected ? .semibold : .regular))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Spacer(minLength: 0)
                        if selected {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.subheadline)
                        }
                    }
                    .foregroundStyle(selected ? Color.white : Color.primary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        selected
                            ? AnyShapeStyle(LinearGradient(
                                colors: [Color.blue.opacity(0.85), Color.cyan.opacity(0.7)],
                                startPoint: .topLeading, endPoint: .bottomTrailing))
                            : AnyShapeStyle(Color.gray.opacity(0.12)),
                        in: RoundedRectangle(cornerRadius: 14))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(Color.white.opacity(selected ? 0.35 : 0.08), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func providerIcon(_ id: String) -> String {
        switch id {
        // SF Symbols 没有 whale（写了会渲染空白），用鱼形近似 DeepSeek 鲸鱼标。
        case "deepseek": return "fish.fill"
        case "openai": return "circle.hexagongrid.fill"
        case "claude": return "sparkle"
        case "qwen": return "cloud.fill"
        case "zhipu": return "brain.head.profile"
        case "kimi": return "moon.fill"
        case "doubao": return "bag.fill"
        case "siliconflow": return "cpu.fill"
        case "openrouter": return "arrow.triangle.branch"
        default: return "slider.horizontal.3"
        }
    }

    /// 模型胶囊选择：点选高亮，也可在上方手填。
    private func modelChips(title: String, models: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 8)],
                      alignment: .leading, spacing: 8) {
                ForEach(models, id: \.self) { model in
                    let selected = model == aiModel
                    Button {
                        Haptics.tap()
                        aiModel = model
                    } label: {
                        HStack(spacing: 5) {
                            if selected {
                                Image(systemName: "checkmark").font(.caption2.weight(.bold))
                            }
                            Text(model)
                                .font(.footnote.weight(selected ? .semibold : .regular))
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        .foregroundStyle(selected ? Color.white : Color.primary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .frame(maxWidth: .infinity)
                        .background(selected ? Color.blue.opacity(0.85)
                                             : Color.gray.opacity(0.12),
                                    in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.vertical, 4)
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
            aiUsage = AIUsageStore.summary()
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

/// Token 数千分位显示，如 12,345。
private func tokenText(_ value: Int) -> String {
    let formatter = NumberFormatter()
    formatter.numberStyle = .decimal
    return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
}

// MARK: - AI Token 用量统计页

/// 只统计服务端在响应里返回的 usage；没返回的调用标「未知」次数，不估算。
struct AIUsageView: View {
    @State private var summary = AIUsageStore.summary()
    @State private var showClearConfirm = false

    var body: some View {
        Form {
            Section {
                headerCard
                    .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                    .listRowBackground(Color.clear)
            }

            Section("明细") {
                detailRow("今日", summary.today)
                detailRow("本月", summary.month)
                detailRow("总计", summary.total)
                if let last = summary.lastCallAt {
                    HStack {
                        Text("最近一次调用")
                        Spacer()
                        Text(last.formatted(date: .abbreviated, time: .shortened))
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if !summary.byModel.isEmpty {
                Section("按服务商 / 模型") {
                    ForEach(summary.byModel, id: \.label) { item in
                        modelRow(item.label, item.bucket)
                    }
                }
            }

            Section {
                Button(role: .destructive) {
                    showClearConfirm = true
                } label: {
                    Label("清零统计", systemImage: "trash")
                }
                .disabled(summary.total.calls == 0)
            } footer: {
                Text("只统计服务端响应里返回的 usage（输入 / 输出 / 总计）。服务端没返回用量的调用只记次数、标为未知，不做估算，所以这里可能比服务商账单少。统计只存本机，清零不影响服务商侧账单。")
            }
        }
        .navigationTitle("Token 用量")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { summary = AIUsageStore.summary() }
        .confirmationDialog("清零 Token 用量统计？", isPresented: $showClearConfirm,
                            titleVisibility: .visible) {
            Button("清零", role: .destructive) {
                AIUsageStore.clear()
                summary = AIUsageStore.summary()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("只清本机记录，服务商账单不受影响。")
        }
    }

    /// 顶部渐变卡：本月总量大字，今日/总计/调用次数一行带过。
    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("本月 Token", systemImage: "chart.bar.fill")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(summary.month.calls) 次调用")
                    .font(.footnote)
                    .monospacedDigit()
            }
            .foregroundStyle(.white.opacity(0.9))
            Text(tokenText(summary.month.totalTokens))
                .font(.system(size: 40, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(.white)
            HStack(spacing: 16) {
                headerStat("今日", summary.today.totalTokens)
                headerStat("总计", summary.total.totalTokens)
                headerStat("输入", summary.month.promptTokens)
                headerStat("输出", summary.month.completionTokens)
            }
            if summary.total.unknownCalls > 0 {
                Label("另有 \(summary.total.unknownCalls) 次调用服务端没返回用量，未计入",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.85))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [Color.blue.opacity(0.85), Color.cyan.opacity(0.7)],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 18))
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(Color.white.opacity(0.35), lineWidth: 1))
    }

    private func headerStat(_ title: String, _ value: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.75))
            Text(tokenText(value))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(.white)
        }
    }

    private func detailRow(_ title: String, _ bucket: AIUsageBucket) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title)
                Spacer()
                Text(tokenText(bucket.totalTokens))
                    .fontWeight(.semibold)
                    .monospacedDigit()
            }
            Text("输入 \(tokenText(bucket.promptTokens)) · 输出 \(tokenText(bucket.completionTokens)) · \(bucket.calls) 次调用"
                 + (bucket.unknownCalls > 0 ? " · 未知 \(bucket.unknownCalls) 次" : ""))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(.vertical, 2)
    }

    private func modelRow(_ label: String, _ bucket: AIUsageBucket) -> some View {
        let fraction = summary.total.totalTokens > 0
            ? Double(bucket.totalTokens) / Double(summary.total.totalTokens) : 0
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(label)
                    .font(.subheadline)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Text(tokenText(bucket.totalTokens))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
            }
            GeometryReader { geo in
                Capsule()
                    .fill(Color.gray.opacity(0.15))
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(LinearGradient(
                                colors: [Color.blue.opacity(0.85), Color.cyan.opacity(0.7)],
                                startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(4, geo.size.width * fraction))
                    }
            }
            .frame(height: 6)
            Text("输入 \(tokenText(bucket.promptTokens)) · 输出 \(tokenText(bucket.completionTokens)) · \(bucket.calls) 次调用"
                 + (bucket.unknownCalls > 0 ? " · 未知 \(bucket.unknownCalls) 次" : ""))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(.vertical, 3)
    }
}
