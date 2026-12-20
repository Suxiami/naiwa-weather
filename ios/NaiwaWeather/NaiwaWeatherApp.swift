import SwiftUI

@main
struct NaiwaWeatherApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                // 天气界面是全幅天空渐变 + 白字，固定深色外观保证玻璃卡片可读性。
                .preferredColorScheme(.dark)
        }
    }
}
