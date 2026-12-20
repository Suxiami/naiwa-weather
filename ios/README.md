# 奶娃天气 iOS

原生 SwiftUI 天气 App + WidgetKit 小组件，iOS 17+，无第三方库。
App 不保存任何数据源密钥，只调用一个 Cloudflare Worker 接口；
接口地址和访问令牌在 App 设置里填写，存 App Group 共享 UserDefaults
（`group.com.suxiami.naiwaweather`），小组件共用。

- App Bundle ID：`com.suxiami.naiwaweather`
- 小组件 Bundle ID：`com.suxiami.naiwaweather.widget`

## 生成工程

工程用 [XcodeGen](https://github.com/yonaskolb/XcodeGen) 管理：

```bash
cd ios
xcodegen generate
open NaiwaWeather.xcodeproj
```

`project.yml` 里已定义两个 target、App Group entitlements、
定位权限说明（`NSLocationWhenInUseUsageDescription`）和 URL Scheme
（`naiwaweather://`，小组件点击打开 App）。仓库里的 `Info.plist` /
`.entitlements` 与 `project.yml` 内容一致，`xcodegen generate` 时会重新生成。

## 签名

1. 在 Xcode 里给 `NaiwaWeather` 和 `NaiwaWeatherWidget` 两个 target
   选好自己的 Team（或把 `project.yml` 里的 `DEVELOPMENT_TEAM` 填上）。
2. 确认两个 target 的 App Groups capability 都包含
   `group.com.suxiami.naiwaweather`，且 provisioning profile 允许该 App Group。

## App 图标

图标文件由 CI 脚本生成，放到：

```
NaiwaWeather/Assets.xcassets/AppIcon.appiconset/AppIcon.png
```

1024×1024 PNG，`Contents.json` 已引用该文件名。

## 目录

```
project.yml                  XcodeGen 工程定义
Shared/                      两个 target 共用：模型、网络、共享存储、渐变/图标
NaiwaWeather/                App：首屏、设置、详情、定位
NaiwaWeatherWidget/          WidgetKit 小组件（small / medium / large）
```

## 接口

```
GET {baseURL}/weather?lat=25.07&lon=117.02
Header: X-Api-Token: {token}
```

响应结构见 `Shared/Models.swift`。`sources` 已按国内源在前排序，界面不重排。
小组件用共享存储里的地址/令牌/最后坐标直接调接口，失败时用 App 缓存的
最后一份响应 JSON，timeline 每 30 分钟刷新。
