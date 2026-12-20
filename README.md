# 奶娃天气

多源共识天气:原生 iOS App(SwiftUI + WidgetKit 小组件)+ Cloudflare Worker 接口。
9 个数据源每家一票投票算共识:和风、彩云、GRAPES 中国气象局、心知(国内源显示在前)、
ECMWF、GFS、ICON、GSM 日本、MET 挪威。跟随定位,逐小时/逐日共识,点开看各源明细。

App 里没有任何数据源密钥,只调 Worker 接口;密钥全部存在 Worker 的加密变量里,
接口用访问令牌校验。只给自己一个人用,IPA 未签名,自己用证书签。

## 架构

```
iOS App / 小组件 --(X-Api-Token)--> Cloudflare Worker --+--> 和风 (JWT Ed25519)
                                                        +--> 彩云
                                                        +--> 心知
                                                        +--> Open-Meteo 五模型
                                                        +--> MET 挪威
```

Worker 按各家免费额度保守缓存:彩云 1 小时,其余 30 分钟;刷新失败用
6 小时内旧缓存兜底,失败后 15 分钟退避。

接口:`GET /weather?lat=25.07&lon=117.02`,请求头 `X-Api-Token: <令牌>`。
返回当前/逐小时 48h/逐日 7 天共识与各源明细、预警、分钟降水摘要、数据源状态。

## 部署 Worker

```bash
cd worker
npm install
npx wrangler login
# 逐个设置密钥(值不会进仓库):
npx wrangler secret put API_TOKEN          # 自己定一个长随机串,App 里填同一个
npx wrangler secret put CAIYUN_TOKEN       # 彩云 token
npx wrangler secret put SENIVERSE_KEY      # 心知私钥
npx wrangler secret put QW_PRIVATE_KEY     # 和风 Ed25519 私钥 PEM 全文
npx wrangler secret put QW_HOST            # 和风 API Host
npx wrangler secret put QW_DEVELOPER_ID    # 和风开发者 ID
npx wrangler secret put QW_PROJECT_ID      # 和风项目 ID
npx wrangler secret put QW_CREDENTIAL_ID   # 和风 JWT 凭据 ID
npx wrangler deploy
```

部署后得到 `https://naiwa-weather.<你的子域>.workers.dev`,这就是 App 里填的接口地址。

## 编译 IPA

推代码到 GitHub 后,Actions 用 macOS runner 自动编译未签名 IPA,
在仓库 Actions 页下载 artifact `NaiwaWeather-unsigned-ipa`。
也可以在 Actions 页手动 Run workflow。

本地编译(需要 Mac + Xcode):

```bash
brew install xcodegen
python3 scripts/make_icon.py ios/NaiwaWeather/Assets.xcassets/AppIcon.appiconset/AppIcon.png
cd ios && xcodegen generate && open NaiwaWeather.xcodeproj
```

## 签名安装

IPA 未签名,用自己的证书签:AltStore / SideStore / 爱思助手 / 自签工具均可。
Bundle ID `com.suxiami.naiwaweather`,小组件 `com.suxiami.naiwaweather.widget`,
App Group `group.com.suxiami.naiwaweather`(App 与小组件共享设置和缓存,
签名时描述文件需包含该 App Group;若签名工具不支持,小组件将读不到令牌)。

装好后打开 App,在设置里填接口地址和访问令牌,允许定位即可。
桌面长按添加「奶娃天气」小组件(小/中/大三档)。

## 数据来源

和风天气、彩云天气、心知天气、Open-Meteo(ECMWF/GFS/ICON/GRAPES/GSM)、MET Norway。
