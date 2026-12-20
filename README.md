# 奶娃天气

自己写着玩的天气 App，主要是受不了一家预报一个说法，干脆把几家都拉过来投票。

现在接了 9 个源：和风、彩云、心知、GRAPES、ECMWF、GFS、ICON、GSM、MET。
逐小时和逐日都按多数意见算，点开也能看每一家到底报了什么，分歧大的时候心里有数。

## 安装

IPA 没签名，自己拿证书签一下。Bundle ID 是 `com.suxiami.naiwaweather`，
小组件和主 App 靠 App Group `group.com.suxiami.naiwaweather` 共享设置，
签名的时候记得带上，不然小组件读不到令牌，就是个摆设。

装好允许定位，桌面长按加小组件，完事。
