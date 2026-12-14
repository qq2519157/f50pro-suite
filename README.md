# 中兴 F50 Pro 双系统软路由全套工具箱（F50Pro-Suite）

[![License: GPL v3](https://img.shields.io/badge/License-GPLv3-blue.svg)](./LICENSE)
[![Platform](https://img.shields.io/badge/Platform-OpenWrt%20Web%20%7C%20iOS%20%7C%20Android-111827.svg)](#项目组成)
[![Version](https://img.shields.io/badge/Release-v1.7.0-16a34a.svg)](https://github.com/yushu-ing/f50pro-suite/releases)

> **把中兴 F50 Pro（`MU3356` · OpenWrt + Android 双系统）打磨成随身 5G 软路由的完整伴侣套件**：
> 一套仓库同时包含 **免装 App 的机内 3D HTML 网页控制台（`/www/f50/`）**、**iOS / Android 双端原生液态玻璃 App**、**国内 5G + OpenClash 一键网络避坑脚本**、**离线双码说明书卡片生成器** 与 **AI 分级双系统刷机提示词**。

<p align="center">
  <img src="docs/images/app-web-showcase.png" alt="中兴 F50 Pro 原生 App 与机内 3D HTML 网页控制台" width="820" />
</p>

---

## 两种使用方式，按需任选

| 方式 | 推荐人群 | 亮点 |
| :--- | :--- | :--- |
| **方式 A：机内 3D HTML 网页控制台（`web/`）** | **绝大多数用户首选**（尤其 iPhone 免侧载） | 单文件零依赖（~169 KB），3 秒推入路由器 `/www/f50/`；Safari「添加到主屏幕」即得全屏桌面体验，告别 7 天续签；完整保留原版 LuCI |
| **方式 B：iOS / Android 原生液态玻璃 App（`ios/` & `android/`）** | 偏好原生手感、扫码配对、离线暂存订阅的用户 | iOS SwiftUI Liquid Glass + Android Compose / AGSL 液态玻璃；支持相机扫码直连、一键体检自愈、多机型 `ubus` 自动降级兼容 |

---

## 项目组成

| 模块 | 路径 | 说明 |
| :--- | :--- | :--- |
| **机内 3D 网页控制台（HTML）** | [`web/`](./web/README.md) | 零依赖单文件 `www/index.html` + PWA 图标清单 + macOS/Linux/Windows 3 秒一键部署与无损卸载脚本 |
| **iOS 原生液态玻璃 App** | [`ios/`](./ios) | SwiftUI 原生 Liquid Glass 客户端（`v1.6.0`，零第三方依赖，公开版不含个人描述文件） |
| **Android 3D 原生伴侣 App** | [`android/`](./android) | 与机内 3D 控制台视觉同步的新版 Android 客户端（`v1.7.0`，约 877 KB 免 GMS，内置零跨域本地代理、相机/相册扫码配对、手机 5G 离线暂存订阅与离线 3D 演示） |
| **5G + OpenClash 网络避坑脚本** | [`scripts/`](./scripts) | 实机验证 5 项调优：封堵 LAN IPv6 泄露、双端 AAAA 过滤、大陆 IP 绕过降发热、国内 DNS 防死锁与过滤 `0.0.0.0` 假节点、自动备份与 `--rollback` 回滚 |
| **离线双码说明书生成器** | [`tools/f50pro-card-generator.html`](./tools/f50pro-card-generator.html) | 100% 本地离线单文件 HTML：拖入 `openwrt-credentials.json` 或手动填密码，电脑屏直出 Wi-Fi + App 配对双码，并可导出高清 PNG（支持私密双码版 / 脱敏公开版） |
| **AI 分级双系统刷机提示词** | [`prompts/ai-flash-prompts.md`](./prompts/ai-flash-prompts.md) | 强模型极简版 + 常规模型/国内白名单镜像源保姆版（带 Commit SHA 与 SHA-256 防篡改核验） |
| **机型防砖与兼容对照表** | [`docs/device-compatibility.md`](./docs/device-compatibility.md) | 明确区分 `MU3356`（F50 Pro）与 `MU300`（普通 F50 / U30 Air），避免跨机型刷砖 |

---

## 快速上手

> **前置条件**：请先使用上游开源项目 [`tanjiu90/f50pro-dualboot-kit`](https://github.com/tanjiu90/f50pro-dualboot-kit) 完成 F50 Pro（`MU3356`）的 Android + OpenWrt 双系统刷机（可直接使用 [`prompts/ai-flash-prompts.md`](./prompts/ai-flash-prompts.md) 中的分级提示词并做好全量原厂备份）。

### 1. 3 秒部署机内 3D HTML 网页控制台（免装 App）

电脑连接 `F50Pro-OpenWrt` Wi-Fi 或 USB 后执行（默认管理地址 `192.168.77.1`）：

**macOS / Linux / Git Bash：**

```bash
chmod +x web/scripts/deploy-to-f50.sh web/scripts/uninstall-from-f50.sh
./web/scripts/deploy-to-f50.sh 192.168.77.1
```

**Windows PowerShell：**

```powershell
.\web\scripts\deploy-to-f50.ps1 -RouterHost 192.168.77.1
```

部署完成后：
- 手机连上热点，浏览器访问 **`http://192.168.77.1/f50/`**（原版 LuCI 仍保留在 `http://192.168.77.1/`）；
- iPhone 用 Safari 点底部「分享 → 添加到主屏幕」即可全屏使用；
- 如需移除，运行 `./web/scripts/uninstall-from-f50.sh 192.168.77.1` 即可无损卸载。

<p align="center">
  <img src="docs/images/web-dark-and-settings.png" alt="机内 3D 网页深色模式与热点双灯设置页" width="820" />
</p>

---

### 2. 一键修复国内 5G + OpenClash 常见暗坑

解决国内 5G 卡常见的 **IPv6 转圈超时、国内 DNS 死锁、自动测速误选 `0.0.0.0` 假节点、机身发热偏高** 等问题：

```bash
# 先做只读体检（不改动任何配置）
./scripts/run-optimize-from-pc.sh 192.168.77.1 --check

# 一键应用全部 5 项优化（自动备份原配置到 /root/f50pro-optimize-backup）
./scripts/run-optimize-from-pc.sh 192.168.77.1

# 如遇异常，随时一键完整回滚
./scripts/run-optimize-from-pc.sh 192.168.77.1 --rollback
```

> 仅推荐在已验证的 F50 Pro（OpenWrt + OpenClash）固件上写入；其他机型请先执行 `--check` 查看只读体检报告。

---

### 3. 安装或自行编译 iOS / Android 原生 App

可直接前往 [**Releases**](https://github.com/yushu-ing/f50pro-suite/releases) 下载预编译公开包，或基于本仓库源码自行编译：

- **Android**：
  - 直接安装 Latest Release 中的 `F50Pro-Android-v1.7.0-release.apk`（仅 ~877 KB、免 GMS，已同步新版 3D 控制台界面，可直接覆盖升级 `v1.6.0`）；
  - 源码编译：在 `android/` 目录执行 `gradle assembleRelease`（或用 Android Studio 打开 `android/`，JDK 17 + Android SDK 35，构建前自动同步 `../web/www/` 资源）。
- **iOS**：
  - 使用自己的 Xcode 开发者证书、SideStore、LiveContainer、AltStore 或 TrollStore 签名安装 Release 中的 `F50Pro-iOS-v1.6.0-public.ipa`（不含任何个人 `embedded.mobileprovision`）；
  - 源码编译：用 Xcode 打开 `ios/F50Pro.xcodeproj`，在 Signing & Capabilities 中选择自己的 Team 与 Bundle ID 即可真机运行。

---

### 4. 离线生成你的专属双码说明书卡片

1. 浏览器直接打开本地文件 [`tools/f50pro-card-generator.html`](./tools/f50pro-card-generator.html)（零外链、断网可用，凭据永不离开本机）；
2. 拖入刷机生成的 `openwrt-credentials.json` 或手动填写 Wi-Fi 与 `root` 密码；
3. 手机直接对着电脑屏扫「Wi-Fi 连接码」与「App 配对码」即可 0 打字首连，也支持导出高清 PNG 留存或切换「脱敏公开版」。

<p align="center">
  <img src="docs/images/user-manual-public.png" alt="中兴 F50 Pro 双系统软路由脱敏公开版说明书" width="680" />
</p>

---

## 多机型兼容边界（诚实声明）

本套件（Web 控制台与原生 App）连接路由器时会自动探测 `ubus` 能力并动态裁剪界面，**绝不对未知固件盲写配置**：

| 机型档位 | 自动识别依据 | 支持范围 |
| :--- | :--- | :--- |
| **中兴 F50 Pro（`MU3356` 专精完全体）** | 存在 `f50pro-keys` / `f50pro-repeater` | 1:1 实机双灯数字孪生、红键动作、4 路 SIM 切换、双系统热切、Wi-Fi 中继（25 秒防失联）、5G 射频与短信验证码、分流与测速 |
| **中兴 5G 同源系列（`MU300`：F50 / U30 Air 等）** | 存在 `mu300dash` | 5G 信号/基站、短信验证码、温控、分流导入与延迟测速、离线热点扫码（自动隐藏 F50 Pro 专属双灯/双系统卡片） |
| **通用 OpenWrt + OpenClash / Mihomo 软路由** | 标准 `system.board` / `uci` / `:9090` | 仪表盘、分流启停与节点测速、规则导入、亮码分享 Wi-Fi、只读网络体检 |

---

## 扫码配对开放格式

使用任意离线二维码生成器编码以下纯文本，均可被手机相机与本 App 原生识别：

- **Wi-Fi 连接码**：`WIFI:T:WPA;S:<Wi-Fi名称>;P:<Wi-Fi密码>;;`
- **App 免密配对码**：`f50pro://connect?host=<路由器IP>&password=<root密码>`（或直接编码 `openwrt-credentials.json` 原文）

---

## 开源协议（GNU GPL v3.0）

本项目以 [**GNU General Public License v3.0（GPL-3.0）**](./LICENSE) 开源发布，与 OpenWrt / OpenClash / Mihomo 社区生态保持一致：

- 你可以自由使用、学习、修改和分发本项目的全部源码（Web 控制台、iOS/Android App、脚本与工具）；
- 若你对本项目进行修改并向外分发（包括集成在预刷设备或二次打包分发 HTML / APK / IPA），**必须保留原始版权声明并以相同的 GPL-3.0 协议完整开源你的修改源码**；
- 版权归属 **宇数工作室（yushu-ing）**，如需要非 GPL 的商业授权或 OEM 定制合作，请联系 `hi@yushu.ing`。

---

## 安全、隐私与免责声明

- 本项目为 **第三方开源伴侣工具套件，与中兴通讯（ZTE）官方无任何关联**；
- 仓库内与发行包中 **零硬编码任何设备密码、Wi-Fi 密钥、IMEI、订阅链接、Token 或个人签名描述文件**；所有规则源解析与配置转换均在本地局域网/设备端完成，不经第三方转换服务；
- 请遵守当地法律法规使用网络配置功能，仓库不包含任何预设节点或订阅源；
- 请务必离线妥善保管你的 `81 分区原厂全量救砖备份` 与 `openwrt-credentials.json`，切勿提交至任何公开仓库；
- 底层双系统刷机工具由原作者开源维护，请前往 [`tanjiu90/f50pro-dualboot-kit`](https://github.com/tanjiu90/f50pro-dualboot-kit) 获取并严格遵守其非商用协议（禁止闲鱼/淘宝收费代刷或倒卖预刷机）。
