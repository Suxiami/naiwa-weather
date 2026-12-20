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
            }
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

    private var canSave: Bool {
        !baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func save() {
        SharedStore.saveConfiguration(baseURL: baseURL, token: token)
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
