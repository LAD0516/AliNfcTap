# AliNfcTap 碰一碰优化

![iOS 16+](https://img.shields.io/badge/iOS-16%2B-blue)
![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)

支付宝碰一碰后自动打开链接。

越狱插件：iPhone 读到支付宝 NFC 标签并弹出「“支付宝”NFC标签」通知时，自动执行该通知的默认动作打开支付宝，无需手点横幅；冷却时间内重复读卡直接忽略，不弹窗也不重复打开。

> 只执行“打开链接”这一步：**不注入支付宝、不模拟触摸、不碰支付确认**。

## 功能

- 碰一碰自动打开支付宝，原生横幅不出现
- 冷却 5～30 秒可调（默认 8 秒），滑块 + 点数字手动输入
- 冷却期内重复读卡直接丢弃（不弹窗、不打开）
- 自动清理历史遗留的支付宝 NFC 通知
- 设置页：`设置 → AliNfcTap`（开关、冷却、日志查看/删除）

## 兼容性

- **iOS 16.0.3 实测通过**（iPhone 14,7 / Dopamine roothide）；16.x 大概率可用，15 及 17+ 未验证
- 支持 roothide / rootless，arm64 + arm64e
- 仅作用于支付宝的 NFC 标签通知，不影响其他 App / 通知

## 原理

碰卡后 SpringBoard 的 `NCNotificationDispatcher` 投递通知（`com.apple.barcodesupport.nfc`，标题含 `NFC` + 支付宝）。`postNotificationWithRequest:` 识别后：冷却外用缓存的 `SBNotificationBannerDestination` 执行通知的默认动作（构造归档 `UNNotificationResponse` 调 `executeAction:`，等同点击通知）并撤下通知；冷却内不调 `%orig` 直接丢弃。不 hook `UNUserNotificationCenter`。

## 构建

需要 macOS、[Theos](https://theos.dev) 与 iOS 15.6 SDK、`ldid`。

```sh
export THEOS=/path/to/theos
sh tools/build-vm.sh
```

一次产出 rootless（`..._iphoneos-arm64.deb`，包内 `var/jb/...`）与 roothide（`..._iphoneos-arm64e.deb`，包内 `Library/...`）；脚本会自动处理 `Architecture`、双架构校验与权限。也可 `sh tools/build-vm.sh rootless` 或 `roothide` 单编。

## 使用

安装对应越狱类型的 deb 后 **respring** 一次（改设置无需注销）。`设置 → AliNfcTap` 可开关、调冷却；碰一下支付宝碰一碰标签即可直接进入。日志在 `/var/mobile/Documents/AliNfcTap.log`。

## 已知限制

- 仅实测 iOS 16.0.3；其他版本私有接口变化时退化为系统默认（需手点通知），不会崩
- 冷却期内再次碰卡不会打开，也不会弹窗
- 长时间贴着卡片触发 iOS NFC 过热保护期间无反应，属系统行为
- 锁屏/未解锁场景未做绕过

## 许可

[MIT](LICENSE) © 2026 GnA1J · <https://LAD0516.github.io/repo/>
