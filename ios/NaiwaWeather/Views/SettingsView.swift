import SwiftUI
import UIKit

struct SettingsView: View {
    @ObservedObject var viewModel: WeatherViewModel
    var onSaved: () -> Void = {}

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
    @State private var showToken = false
    @State private var savedNote: String?
    @State private var lastTestAt: Date?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://weather.suxiami.top", text: $baseURL)
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    HStack {
                        if showToken {
                            TextField("访问令牌", text: $token)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        } else {
                            SecureField("访问令牌", text: $token)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                        Button {
                            showToken.toggle()
                        } label: {
                            Image(systemName: showToken ? "eye.slash" : "eye")
                                .foregroundStyle(.secondary)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(showToken ? "隐藏令牌" : "显示令牌")
                    }
                    if !SharedStore.appGroupAvailable {
                        Label("当前签名未带 App Group，小组件读不到这里的配置。",
                              systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(Color.orange)
                    }
                    if let savedNote {
                        Label(savedNote, systemImage: "checkmark.circle.fill")
                            .font(.footnote)
                            .foregroundStyle(Color.green)
                    }
                } header: {
                    Text("天气接口")
                } footer: {
                    Text("默认地址 https://weather.suxiami.top（自有域名，直连可用）；备用地址 https://naiwa-weather.suxiami7923.workers.dev。App 只调用你自己的 Cloudflare Worker 接口，不保存任何数据源密钥。地址和令牌保存在 App Group 共享存储里，小组件共用同一份。")
                }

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
                        CardOrderEditorView()
                    } label: {
                        Label("首页卡片", systemImage: "rectangle.stack")
                    }
                } footer: {
                    Text("调整首页卡片顺序和显隐。")
                }

                Section {
                    NavigationLink {
                        SourceStatusPageView(viewModel: viewModel)
                    } label: {
                        Label("数据源状态", systemImage: "antenna.radiowaves.left.and.right")
                    }
                    NavigationLink {
                        if let response = viewModel.response {
                            CurrentDetailView(response: response)
                        } else {
                            Text("暂无数据，回天气页下拉刷新一次。")
                                .foregroundStyle(.secondary)
                        }
                    } label: {
                        Label("投票与置信度", systemImage: "checkmark.seal")
                    }
                    NavigationLink {
                        StationsPageView(viewModel: viewModel)
                    } label: {
                        Label("附近气象站", systemImage: "mappin.and.ellipse")
                    }
                    if let attributions = viewModel.response?.attributions,
                       !attributions.isEmpty {
                        ForEach(attributions, id: \.self) { line in
                            Label(line, systemImage: "doc.text")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("数据与来源")
                } footer: {
                    Text("各数据源本次参与情况、投票拆分与附近气象站都在这里。历史天气已移到天气页卡片。")
                }

                Section {
                    NavigationLink {
                        DebugLogView(viewModel: viewModel)
                    } label: {
                        Label("日志与额度", systemImage: "list.bullet.rectangle")
                    }
                } footer: {
                    Text("最近一次请求各数据源每一路的状态、耗时与错误，及云端额度记数，可复制导出。")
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
            .onChange(of: baseURL) { _, _ in testResult = nil; testSucceeded = nil; savedNote = nil }
            .onChange(of: token) { _, _ in testResult = nil; testSucceeded = nil; savedNote = nil }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("设置")
            .wListStyle()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .disabled(!canSave || !isDirty)
                }
            }
        }
    }

    private var appVersion: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "\(v) (\(b))"
    }

    private var canSave: Bool {
        let normalized = SharedStore.normalizedBaseURL(baseURL)
        guard let components = URLComponents(string: normalized),
              components.scheme?.lowercased() == "https"
                || components.scheme?.lowercased() == "http",
              components.host != nil else { return false }
        return !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var isDirty: Bool {
        SharedStore.normalizedBaseURL(baseURL) != SharedStore.baseURL
            || token.trimmingCharacters(in: .whitespacesAndNewlines) != SharedStore.token
    }

    private func save() {
        guard canSave, isDirty else { return }
        SharedStore.saveConfiguration(baseURL: baseURL, token: token)
        savedNote = "已保存，正在重新拉取"
        Haptics.success()
        SharedStore.useFahrenheit = useFahrenheit
        SharedStore.useMph = useMph
        SharedStore.refreshMinutes = refreshMinutes
        SharedStore.hapticsEnabled = hapticsEnabled
        SharedStore.effectsEnabled = effectsEnabled
        onSaved()
    }

    private func testConnection() async {
        if let lastTestAt, Date().timeIntervalSince(lastTestAt) < 10 {
            testSucceeded = false
            testResult = "刚测过，稍等几秒再测。"
            return
        }
        lastTestAt = Date()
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
            testResult = ErrorText.chinese(for: error)
                .map { "连接失败：\($0)" } ?? "连接失败，下拉刷新再试。"
        }
    }
}

struct DebugLogView: View {
    @ObservedObject var viewModel: WeatherViewModel
    @State private var copied = false
    @State private var isRefreshing = false
    @State private var refreshingSource: String?
    @State private var coolingSources: Set<String> = []
    @State private var snapshot: DebugInfo?

    private func refreshKey(for source: String) -> String? {
        ["和风": "qweather", "彩云": "caiyun", "心知": "seniverse",
         "模型": "openmeteo", "MET": "met", "福建气象": "fjqx",
         "中央气象台": "nmc"][source]
    }

    private var liveDebug: DebugInfo? {
        if let response = viewModel.response { return response.debug }
        return SharedStore.cachedResponse()?.debug
    }
    private var debug: DebugInfo? { snapshot ?? liveDebug }
    private var entries: [DebugEntry] { debug?.entries ?? [] }
    private var sources: [String] {
        let order = ["和风", "彩云", "心知", "福建气象", "中央气象台", "模型", "MET"]
        var seen: [String] = []
        for e in entries where !seen.contains(e.source) { seen.append(e.source) }
        return seen.sorted {
            (order.firstIndex(of: $0) ?? order.count)
                < (order.firstIndex(of: $1) ?? order.count)
        }
    }
    private func rows(for source: String) -> [(id: String, entry: DebugEntry)] {
        var counts: [String: Int] = [:]
        return entries.filter { $0.source == source }.map { e in
            let n = counts[e.label, default: 0]
            counts[e.label] = n + 1
            return (id: e.source + "|" + e.label + "|" + String(n), entry: e)
        }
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
                        ProgressView()
                            .opacity(isRefreshing || viewModel.isLoading ? 1 : 0)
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
                Text("单独拉取只绕过该源缓存，其他源走缓存；全部重新拉取绕过全部源缓存。手动拉取会等该源拉完再记日志，慢源可能要十几秒。每源 60 秒内只能强制拉取一次，防连点刷额度。")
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
                        ForEach(rows(for: source), id: \.id) { row in
                            DebugRowView(entry: row.entry)
                        }
                    } header: {
                        HStack {
                            Text(source)
                            Spacer()
                            if let key = refreshKey(for: source) {
                                Button {
                                    Task { await refresh(source: key) }
                                } label: {
                                    ZStack {
                                        Label("单独拉取", systemImage: "arrow.clockwise")
                                            .font(.footnote)
                                            .opacity(refreshingSource == key ? 0 : 1)
                                        if refreshingSource == key {
                                            ProgressView().controlSize(.small)
                                        }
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
        .wListStyle()
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if snapshot == nil { snapshot = liveDebug } }
        .transaction { $0.animation = nil }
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
        await viewModel.refresh(force: true, refreshSource: source,
                                queueIfLoading: false)
        snapshot = liveDebug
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

struct SourceStatusPageView: View {
    @ObservedObject var viewModel: WeatherViewModel
    @State private var selectedSource: SourceStatus?
    @State private var showSourceInfo = false

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                if let response = viewModel.response {
                    statusCard(response: response)
                } else {
                    GlassCard {
                        VStack(spacing: 10) {
                            Image(systemName: "chart.bar")
                                .font(.system(size: 30))
                                .foregroundStyle(WTheme.green)
                            Text("暂无数据").font(.headline)
                            Text("回天气页下拉刷新一次，这里会显示各源状态和投票明细。")
                                .font(.subheadline)
                                .foregroundStyle(Color.primary.opacity(0.7))
                                .multilineTextAlignment(.center)
                        }
                        .padding(24)
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 32)
        }
        .background(PageBackground())
        .navigationTitle("数据源状态")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            if await viewModel.refresh(force: true) { Haptics.success() }
        }
        .sheet(item: $selectedSource) { status in
            if let response = viewModel.response {
                SourceDetailView(status: status, response: response)
            }
        }
    }

    private func statusCard(response: WeatherResponse) -> some View {
        let statuses = response.sourceStatus ?? []
        return GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    CardTitle(text: "数据源状态",
                              systemImage: "antenna.radiowaves.left.and.right")
                    Spacer()
                    Button {
                        Haptics.tap()
                        showSourceInfo = true
                    } label: {
                        Image(systemName: "info.circle")
                            .foregroundStyle(Color.primary.opacity(0.7))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("数据源说明")
                    .popover(isPresented: $showSourceInfo) {
                        Text("这里列的是本次实际参与共识的数据源，福建气象（知天气）只在龙岩本地范围内参与；某家异常时其余源照常出结果。")
                            .font(.subheadline)
                            .padding(16)
                            .frame(width: 260)
                            .fixedSize(horizontal: false, vertical: true)
                            .presentationCompactAdaptation(.popover)
                    }
                }
                if statuses.isEmpty {
                    Text("暂无数据源状态")
                        .font(.subheadline)
                        .foregroundStyle(Color.primary.opacity(0.8))
                } else {
                    ForEach(statuses) { status in
                        let note = ErrorText.chineseSourceNote(status.error)
                        Button {
                            Haptics.tap()
                            selectedSource = status
                        } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Circle()
                                    .fill(status.ok ? Color.green : Color.red)
                                    .frame(width: 9, height: 9)
                                Text(SourceLabel.displayName(status.source))
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(Color.primary)
                                    .layoutPriority(1)
                                Spacer(minLength: 12)
                                Text(status.ok ? (note ?? "正常") : (note ?? "异常"))
                                    .font(.footnote)
                                    .foregroundStyle(Color.primary.opacity(0.8))
                                    .multilineTextAlignment(.trailing)
                                    .fixedSize(horizontal: false, vertical: true)
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(Color.primary.opacity(0.5))
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(SourceLabel.displayName(status.source))，\(status.ok ? (note ?? "正常") : (note ?? "异常"))，查看详情")
                    }
                }
                ForEach(response.attributions ?? [], id: \.self) { line in
                    Text(line)
                        .font(.footnote)
                        .foregroundStyle(Color.primary.opacity(0.7))
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct StationsPageView: View {
    @ObservedObject var viewModel: WeatherViewModel

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                if let stations = viewModel.response?.nearbyStations,
                   !stations.isEmpty {
                    NearbyStationsCard(stations: stations)
                } else if let area = viewModel.response?.fjArea,
                          let name = area.name {
                    GlassCard {
                        HStack(spacing: 10) {
                            CardTitle(text: "附近气象站",
                                      systemImage: "antenna.radiowaves.left.and.right",
                                      badge: "福建气象")
                            Spacer()
                            Text(name)
                                .font(.subheadline)
                                .foregroundStyle(Color.primary.opacity(0.75))
                        }
                        .padding(16)
                    }
                } else {
                    GlassCard {
                        Text("暂无附近气象站数据，回天气页下拉刷新一次。")
                            .font(.subheadline)
                            .foregroundStyle(Color.primary.opacity(0.8))
                            .padding(20)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 32)
        }
        .background(PageBackground())
        .navigationTitle("附近气象站")
        .navigationBarTitleDisplayMode(.inline)
    }
}
