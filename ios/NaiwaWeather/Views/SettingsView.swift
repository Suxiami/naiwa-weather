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
