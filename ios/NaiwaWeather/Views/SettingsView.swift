import SwiftUI
import UIKit

struct SettingsView: View {
    @ObservedObject var viewModel: WeatherViewModel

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
                    TextField("https://weather.suxiami.top", text: $baseURL)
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
                    Text("默认地址 https://weather.suxiami.top（自有域名，直连可用）；备用地址 https://naiwa-weather.suxiami7923.workers.dev。App 只调用你自己的 Cloudflare Worker 接口，不保存任何数据源密钥。地址和令牌保存在 App Group 共享存储里，小组件共用同一份。")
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
                    NavigationLink {
                        DebugLogView(viewModel: viewModel)
                    } label: {
                        Label("日志", systemImage: "list.bullet.rectangle")
                    }
                } footer: {
                    Text("最近一次请求各数据源每一路的状态、耗时与错误，可复制导出。")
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

private func tokenText(_ value: Int) -> String {
    let formatter = NumberFormatter()
    formatter.numberStyle = .decimal
    return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
}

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

struct DebugLogView: View {
    @ObservedObject var viewModel: WeatherViewModel
    @State private var copied = false
    @State private var isRefreshing = false
    @State private var refreshingSource: String?
    @State private var coolingSources: Set<String> = []

    private func refreshKey(for source: String) -> String? {
        ["和风": "qweather", "彩云": "caiyun", "心知": "seniverse",
         "模型": "openmeteo", "MET": "met", "福建气象": "fjqx",
         "中央气象台": "nmc"][source]
    }

    private var debug: DebugInfo? {
        if let response = viewModel.response { return response.debug }
        return SharedStore.cachedResponse()?.debug
    }
    private var entries: [DebugEntry] { debug?.entries ?? [] }
    private var sources: [String] {
        var seen: [String] = []
        for e in entries where !seen.contains(e.source) { seen.append(e.source) }
        return seen
    }

    var body: some View {
        List {
            Section {
                Button {
                    Task { await refresh(source: "all") }
                } label: {
                    HStack {
                        Label(isRefreshing || viewModel.isLoading
                              ? "正在拉取" : "全部重新拉取",
                              systemImage: "arrow.clockwise")
                        Spacer()
                        if isRefreshing || viewModel.isLoading {
                            ProgressView()
                        }
                    }
                }
                .disabled(isRefreshing || viewModel.isLoading
                          || coolingSources.contains("all")
                          || !viewModel.isConfigured)

                if !viewModel.isConfigured {
                    Text("还没填写接口地址和访问令牌，先回设置保存。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else if let errorMessage = viewModel.errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }

                if !entries.isEmpty {
                    HStack {
                        Text("总耗时")
                        Spacer()
                        Text(debug?.totalMs.map { "\($0) ms" } ?? "--")
                            .foregroundStyle(.secondary).monospacedDigit()
                    }
                    if let at = debug?.generatedAt {
                        HStack {
                            Text("生成时间")
                            Spacer()
                            Text(at).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    Button {
                        UIPasteboard.general.string = exportText
                        copied = true
                    } label: {
                        Label(copied ? "已复制" : "复制全部日志",
                              systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                    ShareLink(item: exportText) {
                        Label("分享导出", systemImage: "square.and.arrow.up")
                    }
                }
            } footer: {
                Text("单独拉取只绕过该源缓存，其他源走缓存；全部重新拉取绕过全部源缓存。每源 60 秒内只能强制拉取一次，防连点刷额度。")
            }

            Section {
                ForEach(quotaRows) { row in
                    QuotaRowView(row: row)
                }
            } header: {
                Label("额度预警", systemImage: "gauge.with.dots.needle.33percent")
                    .textCase(nil)
            } footer: {
                Text(debug?.quota?.isEmpty == false ? "云端真实记数：后端每次真上游调用记一笔，缓存命中不算，自记数启用起累计。绿低于 70%，橙 70% 起降频（拉长缓存、少手动强刷），红 90% 起只用缓存。彩云按官网免费 1000 次/天保守算（本账号控制台记录 10000 次/天）；心知免费版确切额度以控制台为准，按 400 次/小时旧口径估。" : "按缓存锁后上限估算（整月每 30 分钟都刷新才达到），不是各家控制台实际用量。绿低于 70%，橙 70% 起降频（拉长缓存、少手动强刷），红 90% 起只用缓存。彩云按官网免费 1000 次/天保守算（本账号控制台记录 10000 次/天）；心知免费版确切额度以控制台为准，按 400 次/小时旧口径估。")
            }

            if entries.isEmpty {
                Section {
                    Text("暂无日志。点上方重新拉取，或回主页刷新一次天气后再来看（后端需为 debug 版）。")
                        .foregroundStyle(.secondary)
                }
            } else {
                ForEach(sources, id: \.self) { source in
                    Section {
                        ForEach(Array(entries.filter { $0.source == source }.enumerated()),
                                id: \.offset) { pair in
                            DebugRowView(entry: pair.element)
                        }
                    } header: {
                        HStack {
                            Text(source)
                            Spacer()
                            if let key = refreshKey(for: source) {
                                Button {
                                    Task { await refresh(source: key) }
                                } label: {
                                    if refreshingSource == key {
                                        ProgressView().controlSize(.small)
                                    } else {
                                        Label("单独拉取", systemImage: "arrow.clockwise")
                                            .font(.footnote)
                                    }
                                }
                                .disabled(isRefreshing || viewModel.isLoading
                                          || coolingSources.contains(key)
                                          || coolingSources.contains("all")
                                          || !viewModel.isConfigured)
                                .textCase(nil)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("日志")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: debug?.generatedAt) { _, _ in copied = false }
    }

    private func refresh(source: String) async {
        guard !isRefreshing, !viewModel.isLoading,
              !coolingSources.contains(source),
              viewModel.isConfigured else { return }
        isRefreshing = true
        refreshingSource = source
        coolingSources.insert(source)
        Task {
            try? await Task.sleep(nanoseconds: 60_000_000_000)
            coolingSources.remove(source)
        }
        copied = false
        defer { isRefreshing = false; refreshingSource = nil }
        Haptics.tap()
        await viewModel.refresh(force: true, refreshSource: source)
        if viewModel.isConfigured, viewModel.errorMessage == nil {
            Haptics.success()
        }
    }

    private var quotaRows: [QuotaRow] {
        if let quota = debug?.quota, !quota.isEmpty {
            return quota.map {
                QuotaRow(name: $0.name, used: $0.used, limit: $0.limit,
                         note: ($0.note ?? "") + ($0.window.map { " · 窗口 \($0)" } ?? ""))
            }
        }
        return [
            QuotaRow(name: "和风", used: 11 * 48 * 31, limit: 50_000,
                     note: "次/月免费线，缺路重试上限约 32736"),
            QuotaRow(name: "彩云", used: 48, limit: 1_000,
                     note: "次/天，官网免费口径保守算"),
            QuotaRow(name: "心知", used: 4, limit: 400,
                     note: "次/小时，免费版以控制台为准"),
            QuotaRow(name: "福建中继", used: 24 * 48 * 31, limit: 3_000_000,
                     note: "次/月，EdgeOne 免费函数执行量"),
            QuotaRow(name: "后端 Worker", used: 100, limit: 100_000,
                     note: "次/天，按每天打开 100 次估"),
        ]
    }

    private var exportText: String {
        var lines = ["W debug 日志",
                     "生成: \(debug?.generatedAt ?? "-")  总耗时: \(debug?.totalMs.map(String.init) ?? "-") ms"]
        for row in quotaRows {
            lines.append("[额度] \(row.name) \(debug?.quota?.isEmpty == false ? "云端记数" : "估算上限") \(row.used)/\(row.limit)（\(row.percentText)）\(row.note)")
        }
        for e in entries {
            var line = "[\(e.source)] \(e.label) \(e.status)"
            if let h = e.httpStatus { line += " HTTP \(h)" }
            if let ms = e.ms { line += " \(ms)ms" }
            if let age = e.ageSec { line += " 缓存龄 \(age)s" }
            if let err = e.error { line += " — \(err)" }
            lines.append(line)
            for a in e.attempts ?? [] {
                lines.append("  \(a.host) \(a.result) \(a.ms.map { "\($0)ms" } ?? "")")
            }
        }
        return lines.joined(separator: "\n")
    }
}

private struct QuotaRow: Identifiable {
    let name: String
    let used: Int
    let limit: Int
    let note: String
    var id: String { name }
    var ratio: Double { limit > 0 ? Double(used) / Double(limit) : 0 }
    var percentText: String {
        ratio < 0.01 ? "<1%" : "\(Int((ratio * 100).rounded()))%"
    }
    var color: Color {
        if ratio >= 0.9 { return .red }
        if ratio >= 0.7 { return .orange }
        return .green
    }
    var levelText: String {
        if ratio >= 0.9 { return "预警" }
        if ratio >= 0.7 { return "降频" }
        return "安全"
    }
}

private struct QuotaRowView: View {
    let row: QuotaRow

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Circle().fill(row.color).frame(width: 8, height: 8)
                Text(row.name).font(.subheadline.weight(.medium))
                Spacer()
                Text("\(row.used)/\(row.limit)")
                    .font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                Text(row.percentText)
                    .font(.footnote.weight(.semibold)).foregroundStyle(row.color)
                    .monospacedDigit()
                Text(row.levelText)
                    .font(.footnote).foregroundStyle(row.color)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.18))
                    Capsule().fill(row.color)
                        .frame(width: max(4, geo.size.width * min(row.ratio, 1)))
                }
            }
            .frame(height: 5)
            Text(row.note).font(.footnote).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

private struct DebugRowView: View {
    let entry: DebugEntry

    private var color: Color {
        switch entry.status {
        case "ok": return .green
        case "cache": return .blue
        case "stale", "backoff": return .orange
        default: return .red
        }
    }
    private var statusText: String {
        switch entry.status {
        case "ok": return "正常"
        case "cache": return "缓存"
        case "stale": return "旧缓存"
        case "backoff": return "退避"
        default: return "失败"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Circle().fill(color).frame(width: 8, height: 8)
                Text(entry.label).font(.subheadline.weight(.medium))
                Spacer()
                Text(statusText).font(.footnote).foregroundStyle(color)
                if let ms = entry.ms {
                    Text("\(ms) ms").font(.footnote).foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            if let h = entry.httpStatus {
                Text("HTTP \(h)").font(.footnote).foregroundStyle(.secondary)
            }
            if let age = entry.ageSec {
                Text("缓存龄 \(age) 秒").font(.footnote).foregroundStyle(.secondary)
            }
            if let err = entry.error {
                Text(err).font(.footnote).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(entry.attempts ?? [], id: \.host) { a in
                Text("\(a.host)：\(a.result)\(a.ms.map { "，\($0) ms" } ?? "")")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}
