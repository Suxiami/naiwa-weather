# 奶娃天气

自己写着玩的天气 App，主要是受不了一家预报一个说法，干脆把几家都拉过来投票。

现在接了 9 个源：和风、彩云、心知、GRAPES、ECMWF、GFS、ICON、GSM、MET。
逐小时和逐日都按多数意见算，点开也能看每一家到底报了什么，分歧大的时候心里有数。

## 怎么跑的

App 本身不存任何密钥，只请求我自己的 Cloudflare Worker，密钥都在 Worker 那边。
接口带个令牌校验，免得被别人白嫖额度。缓存按各家免费额度来的，彩云一小时刷一次，
其他的半小时，挂了就先拿旧数据顶着。

接口就一个：`GET /weather?lat=..&lon=..`，请求头带 `X-Api-Token`。
返回当前、未来 48 小时、未来 7 天，还有预警和分钟级降水。

## 部署

```bash
cd worker
npm install
npx wrangler login
npx wrangler secret put API_TOKEN
npx wrangler secret put CAIYUN_TOKEN
npx wrangler secret put SENIVERSE_KEY
npx wrangler secret put QW_PRIVATE_KEY
npx wrangler secret put QW_HOST
npx wrangler secret put QW_DEVELOPER_ID
npx wrangler secret put QW_PROJECT_ID
npx wrangler secret put QW_CREDENTIAL_ID
npx wrangler deploy
```

部完把 workers.dev 地址和令牌填进 App 设置里就行。

## 编译

推到 GitHub 后 Actions 会自动用 macOS 机器编一个未签名的 IPA，
在 Actions 页面下载 artifact。本地有 Mac 的话：

```bash
brew install xcodegen
cd ios && xcodegen generate && open NaiwaWeather.xcodeproj
```

## 安装

IPA 没签名，自己拿证书签一下。Bundle ID 是 `com.suxiami.naiwaweather`，
小组件和主 App 靠 App Group `group.com.suxiami.naiwaweather` 共享设置，
签名的时候记得带上，不然小组件读不到令牌，就是个摆设。

装好允许定位，桌面长按加小组件，完事。

数据来源：和风天气、彩云天气、心知天气、Open-Meteo、MET Norway。
