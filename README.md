# 撞单 v2 —— iOS 原生版（SwiftUI）

Android 版 `bilibiliordercreated` 的 iOS 移植。核心逻辑（签名 / 设备头 / 下单闸门）按 1:1 移植，
UI 用 SwiftUI 重写。

## 一、先说清楚 iOS 做不到的两件事（不是不想做，是系统不允许）

| Android 版功能 | iOS 能不能做 | 原因 |
|---|---|---|
| 无障碍自动输入支付宝密码 | ❌ **不能** | iOS 没有跨 App 的 AccessibilityService，无法向别的 App 注入点击/按键。支付宝密码必须手动输 |
| 后台长时间跑抢购循环 | ⚠️ **只能前台** | iOS App 退到后台约 30 秒就被挂起（除非申请后台任务，但也会被系统限时）。锁屏/切 App 就停 |
| 下单成功后拉起支付宝 | ✅ 能 | 用 `alipays://platformapi/startapp?appId=20000067&url=<payChannelParam>`（`PayLauncher.swift`） |
| 签名单线程下单 + 412 刹车 | ✅ 能 | `CreateGate.swift` 逐条移植 |
| 设备身份本地生成 | ✅ 能 | `DeviceIdentity.swift`（buvid / fp_local / devicefingerprint / protobuf 头） |

## 二、文件对照（Android → iOS）

| Android | iOS | 说明 |
|---|---|---|
| `bili_local/sign.py` | `Signer.swift` | 签名：`md5(字典序 "k=v" 拼接 + appsec)`，同一算法 |
| `bili_local/device.py` | `DeviceIdentity.swift` | buvid / fp_local / devicefingerprint / locale-bin / network-bin / UA / magent |
| `CreateGate.kt` | `CreateGate.swift` | 单飞 + 30ms 最小间隔 + 412 刹车 16 分钟（UserDefaults 持久化） |
| `OrderFragment` 的发送泵 | `OrderEngine.swift` | 单线程 confirm → 报价>0 → 经闸门 create |
| `PayHelper` 拉起支付宝 | `PayLauncher.swift` | `alipays://` URL scheme（iOS 不需要 SDK 就能调起） |
| `PayHelper` 取支付串 | `PayAPI.swift` | `POST /payplatform/pay/pay`（pay 域 9 个固定参数 + payInfo 原样 + 8 个追加字段）；含 8004010014 渠道自愈（queryChannelList） |
| 三个功能页 | `ContentView.swift` | 下单 / 监控（收藏夹）/ 预售 三个 Tab |

## 三、怎么构建（没有 Mac 也能出 IPA）

### A. GitHub Actions 免费 macOS（推荐，纯网页操作）

仓库里已带 `.github/workflows/ios-build.yml`：push 上去就会自动在 macos-14 上编译并产出
**未签名 IPA** 作为 artifact。

1. GitHub 新建仓库（**公有仓库 Actions 免费且不限时长**；私有仓库 macOS 每分钟按 10 倍扣）
2. 把这个 `biliorder-ios` 文件夹推上去（或用网页 Upload files）
3. Actions → `build-ios-ipa` → 等绿勾
4. 页面底部 **Artifacts** → 下载 `BiliOrder-unsigned-ipa` → 解压得 `BiliOrder-unsigned.ipa`

### B. 把 IPA 装到 iPhone（Windows 就行，不用 Mac）

**Sideloadly**（Windows 版）＋ 一个普通 Apple ID：

1. 装 Sideloadly（sideloadly.io），USB 连 iPhone
2. 把 `BiliOrder-unsigned.ipa` 拖进去，填 Apple ID + 密码
3. Start → 输入验证码 → 装完
4. iPhone：设置 → 通用 → VPN 与设备管理 → 信任你的 Apple ID 证书

> 免费 Apple ID：证书 **7 天**过期，到期重跑一次 Sideloadly 即可；同一 ID 最多 3 个自签 App。
> 有付费开发者账号（$99/年）则 1 年有效。

**TrollStore**（如果系统在支持范围，iOS 14.0–16.6.1 / 17.0 部分）：直接装未签名 IPA，不过期。
这条路不需要 Apple ID，但要先有 TrollStore 本身。

### C. 有 Mac 的话

```bash
brew install xcodegen
cd biliorder-ios && xcodegen generate
open BiliOrder.xcodeproj
```

没有 XcodeGen 也可以：Xcode → New Project → iOS App（SwiftUI、Interface: SwiftUI）→ 把这些 `.swift`
拖进 `BiliOrder` 目录 → Info.plist 用本目录这份（关键是 `LSApplicationQueriesSchemes` 里的 `alipays`）→ 运行。

Bundle ID 已设 `com.example.biliorder.gate`，与 Android 版（`com.example.bilibiliordercreated.gate`）互不干扰。

## 四、iOS 版的参数（与 Android 实测一致）

| 常量 | 值 | 出处 |
|---|---|---|
| `minIntervalMs` | 30 | 单线程真实间隔 = RTT（实测 82–88ms），该值从不生效，仅作保险 |
| `brakeMs` | 16 分钟 | 实测 412 冷却 795–931 秒 |
| `brakedConfirmIntervalMs` | 1000 | 刹车期间 confirm 降频 |
| 报价校验 | `payTotalAmountAll > 0` 才发 create | 实测 0 报价 create 必失败 |

`CreateGate` 是进程级单例：三个 Tab 共用同一份额度（账号 + IP 维度的，只有一份）。

## 五、已知未移植 / 简化

- 监控页只做了收藏夹列表（`favorites`），没有 Android 版的监控循环
- 预售页与下单页共用同一个 `OrderEngine`（同一份 create 闸门 / 同一份额度）
- 未做 `extParams` / 优惠券 / 合单多件 / 自动支付 SDK（iOS 走 URL scheme 直拉支付宝）
- **未编译验证**：本机是 Windows，没有 swiftc / Xcode。Swift 源码是按 Android 版逐条对写的，
  首次在 Mac 上编译可能有个别小修（类型/并发隔离），逻辑与参数与 Android 版一致
