# 中兴 F50 Pro 双系统软路由全套工具箱（F50Pro-Suite）

[![License: GPL v3](https://img.shields.io/badge/License-GPLv3-blue.svg)](./LICENSE)
[![Platform](https://img.shields.io/badge/Platform-OpenWrt%20Web%20%7C%20iOS%20%7C%20Android-111827.svg)](#项目组成)
[![Version](https://img.shields.io/badge/Release-v1.9.0-16a34a.svg)](https://github.com/qq2519157/f50pro-suite/releases)

> **把中兴 F50 Pro（`MU3356` · OpenWrt + Android 双系统）打磨成随身 5G 软路由的完整伴侣套件**：
> 一套仓库同时包含 **免装 App 的机内 3D HTML 网页控制台（`/www/f50/`）**、**iOS / Android 双端原生液态玻璃 App**、**国内 5G + OpenClash 一键网络避坑脚本**、**离线双码说明书卡片生成器** 与 **AI 分级双系统刷机提示词**。

> **本仓库是 [`yushu-ing/f50pro-suite`](https://github.com/yushu-ing/f50pro-suite) 的社区 fork**，在上游基础上新增（详见 [CHANGELOG](./CHANGELOG.md)）：
> **多组上级 Wi-Fi 档案 + 自动选网**（路由器守护 · LuCI 页面 · 3D 控制台 / iOS 同款界面，家里 / 公司各记一组，掉线自动切换）、
> **Tailscale 组网卡片与 iOS「组网」页签**、**iOS 短信列表修复**、**Apple / iCloud 直连修复脚本**（解决 iPhone 连热点提示「无互联网连接」并自动掉回 5G），以及 **Surge 去广告模块移植到 OpenClash**（番茄小说 / 头条系广告域名在路由器层拦截，连热点的所有设备一起生效）。
> 上游版权与 GPL-3.0 协议保持不变。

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
| **机内 3D 网页控制台（HTML）** | [`web/`](./web/README.md) | 零依赖单文件 `www/index.html` + PWA 图标清单 + macOS/Linux/Windows 3 秒一键部署与无损卸载脚本（fork 新增：Tailscale 组网卡片、「已记忆上级 Wi-Fi」区块、连接弹窗「同时记住」） |
| **iOS 原生液态玻璃 App** | [`ios/`](./ios) | SwiftUI 原生 Liquid Glass 客户端（`v1.9.0`，已合并上游 v1.8.0 / v1.9.0，零第三方依赖，公开版不含个人描述文件；fork 新增：「组网」Tailscale 页签、「网络」页已记忆 Wi-Fi 卡片，短信列表按当前固件字段修复） |
| **Android 3D 原生伴侣 App** | [`android/`](./android) | 与机内 3D 控制台视觉同步的新版 Android 客户端（fork `v1.9.0`，约 950 KB 免 GMS，含三端统一的「软件更新与加速镜像」，更新源指向本 fork，内置零跨域本地代理、相机/相册扫码配对、手机 5G 离线暂存订阅与离线 3D 演示；fork 补上 WebView 的 `confirm()/alert()` 处理，否则二次确认类操作在安卓上静默无效） |
| **5G + OpenClash 网络避坑脚本** | [`scripts/`](./scripts) | 实机验证 5 项调优：封堵 LAN IPv6 泄露、双端 AAAA 过滤、大陆 IP 绕过降发热、国内 DNS 防死锁与过滤 `0.0.0.0` 假节点、自动备份与 `--rollback` 回滚 |
| **多组上级 Wi-Fi 档案 + 自动选网** | [`scripts/wifi-profiles/`](./scripts/wifi-profiles/README.md) | 家里 / 公司各记一组上级 Wi-Fi，当前 Wi-Fi 消失后约 20～60 秒自动切到信号最好的已记忆网络，都没有就走 5G；路由器守护 + LuCI「Wi-Fi 与中继 → 已记忆 Wi-Fi」页面，ubus 对象 `f50pro-wifi-profiles`，3D 控制台 / iOS / Android 内置同款卡片；刻意只在上游守护判定掉线后动作、120 秒冷却、失败退避，不打架 |
| **Apple / iCloud 直连修复** | [`scripts/openclash-apple-direct.sh`](./scripts/openclash-apple-direct.sh) | iPhone 连热点提示「无互联网连接」并自动掉回 5G、推送收不到？一键让 Apple 域名绕过 fake-ip 并直连（`--check` 只读体检 / `--rollback` 回滚） |
| **Surge 去广告模块 → OpenClash 规则集** | [`scripts/openclash-blockads/`](./scripts/openclash-blockads/) | 把手机 Surge 的 `blockAds.module`（番茄小说 / 抖音 / 头条系广告域名）转换成 mihomo classical 规则集，挂在 OpenClash 自定义规则最前面，连热点的所有设备共享；电脑一键 `deploy.sh`（临时 mihomo 实例预校验 → 备份 → 安装 → 接线 → 重启 → 实测），`--check` 只读体检 / `--rollback` 回滚；需要 MITM 的路径级规则无法移植，诚实声明 |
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

可直接前往本 fork 的 [**Releases**](https://github.com/qq2519157/f50pro-suite/releases) 下载预编译包（上游 Release 在 [yushu-ing/f50pro-suite](https://github.com/yushu-ing/f50pro-suite/releases)），或基于本仓库源码自行编译：

- **Android**：
  - 直接安装 Latest Release 中的 `F50Pro-Android-v1.9.0-release.apk`（约 950 KB、免 GMS，内置与 Web 字节一致的 3D 控制台，可直接覆盖升级旧版）；
  - 源码编译：在 `android/` 目录执行 `gradle assembleRelease`（或用 Android Studio 打开 `android/`，JDK 17 + Android SDK 35，构建前自动同步 `../web/www/` 资源）。
- **iOS**：
  - 本 fork 的 Release 不附带 IPA（个人团队签名无法公开分发）；上游的 `F50Pro-iOS-v1.6.0-public.ipa` 不含 fork 功能。请按下一行用 Xcode 自行编译安装；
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

### 5. 多组上级 Wi-Fi 档案 + 自动选网（家里 / 公司 / 蜂窝兜底）

家里路由、公司 Wi-Fi 各记一组，到哪都自动连上当前可见的那个，都不在范围就走 5G 卡。只在路由器自带的 25 秒防失联守护判定「当前上级 Wi-Fi 消失」后才动作，切换后 2 分钟冷却、失败的档案按 2→4→8…分钟退避，「纯 5G 流量」模式下不动作，不和上游守护打架。

```bash
# 安装到路由器（保留已保存的档案；F50V3 主题下页面自动归到「Wi-Fi 与中继」）
chmod +x scripts/wifi-profiles/*.sh
./scripts/wifi-profiles/install.sh root@192.168.77.1

# 卸载（默认保留 /etc/config/f50pro-wifi-profiles，加 --purge 一并删除）
./scripts/wifi-profiles/uninstall.sh root@192.168.77.1
```

安装后三处都能管理：LuCI「Wi-Fi 与中继 → 已记忆 Wi-Fi」、3D 控制台「Wi-Fi 中继」卡片里的「已记忆上级 Wi-Fi」（记住当前 / 手动添加 / 自动选网开关 / 切换 / 编辑 / 忘记，扫描连接时可勾选「同时记住」）、iOS「网络」页同款卡片。「切换」会先扫描确认目标在范围，不在范围时提示可选「仍要切换」；改密码走行内「编辑」（留空保持原密码）。真机验证过的闭环：手动切到不在范围的那组 → 25 秒回落纯热点 → 约 50 秒后守护自动切回可见网络；带设备回家开机，守护在开机后约 1 分钟自动连上家里的 Wi-Fi。机制与文件说明见 [`scripts/wifi-profiles/README.md`](./scripts/wifi-profiles/README.md)。

---

### 6. iPhone 连热点提示「无互联网连接」、自动掉回 5G、推送收不到？

根因（F50 Pro + OpenClash / Mihomo fake-ip 模式实测）：订阅规则把 `*.apple.com` 推到一个根本到不了 Apple 的代理节点，而 mihomo 自己对非国内域名做 DIRECT 解析又会拨到 fake-ip `198.18.x.x` 超时。iOS 用 `captive.apple.com` 判断「有无互联网」，探测失败就标「无互联网连接」并弃用该 Wi-Fi；Apple 推送（5223 端口）同样断掉。Apple 在国内有 CDN，直连 10～50 ms 即可：

```bash
# 先只读体检：直接告诉你 captive.apple.com 现在是真实 IP 还是 fake-ip、返回 200 还是超时
ssh root@192.168.77.1 'sh -s -- --check' < scripts/openclash-apple-direct.sh

# 应用：/etc/dnsmasq.conf 用国内 DNS 解析 Apple/iCloud 域名 + OpenClash 自定义直连规则
#      （含 Apple 整段 17.0.0.0/8，覆盖嗅探不到域名的 5223 推送端口）
#      自动备份原文件到 /root/f50pro-apple-direct-backup，重启 dnsmasq 与 OpenClash（代理中断约 10～30 秒）
ssh root@192.168.77.1 'sh -s' < scripts/openclash-apple-direct.sh

# 回滚
ssh root@192.168.77.1 'sh -s -- --rollback' < scripts/openclash-apple-direct.sh
```

> 副作用：`AppleTV+`、`AppleMusic` 等 Apple 域名也会被顶部规则截走直连（它们经原本那个节点同样不通）。确有需要走代理的 Apple 服务，请在 OpenClash「覆写设置 → 自定义规则」里自行放行。

---

### 7. 修改管理后台（root）密码

三种方式任选：**3D 控制台「设置 → 修改管理密码」**（Android App 同）、**iOS「系统」页底部「修改管理密码」**、LuCI「系统 → 管理权 → 路由器密码」。App 里改会先验证当前密码，成功后自动更新 App 记住的密码，不用重新登录。

> root 密码同时也是 SSH 密码。改完后：其他设备上的 App / 控制台要重新登录一次；刷机 kit 的 `openwrt-credentials.json` **不会自动更新**，kit 的脚本（重新 provision、`install.sh`、`deploy-to-f50.sh` 这类走 SSH 的）要手动把里面的 `password` 改掉。

### 8. 把手机 Surge 的去广告模块搬到路由器上（番茄小说 / 抖音 / 头条系广告）

手机 Surge 里装的 [`fmz200/wool_scripts`](https://github.com/fmz200/wool_scripts) `blockAds.module`（主要为了屏蔽番茄小说广告）只对**开着 Surge 的那台手机**生效；连 F50 热点的其它设备（另一台手机、iPad、电脑）享受不到。本仓库把它 `[Rule]` 段里**网络层拦得住的部分**——域名 / IP 规则和可表达的 `AND` 逻辑规则，约 2800 条——转换成 OpenClash / mihomo 的 classical 规则集，挂在 OpenClash 自定义规则最前面 `RULE-SET,blockAds,REJECT`，连热点的所有设备一起生效，手机不用再开 Surge：

```bash
# 电脑上一键部署：下载模块（GitHub 直连不通时走 BLOCKADS_PROXY）→ 转换 → 推送到 F50
#   → 临时 mihomo 实例预校验（真加载一遍核对条数）→ 备份 → 安装 → 接线 → 重启 OpenClash → 实测
BLOCKADS_PROXY=http://127.0.0.1:6152 scripts/openclash-blockads/deploy.sh root@192.168.77.1
# 经 Tailscale 时把 root@192.168.77.1 换成 F50 的 tailnet 地址；已有模块文件加 --module=blockAds.module 免下载

# 只读体检 / 回滚（核对运行时条数与首条规则，并经代理端口实测 ad.toutiao.com 是否被 502 拒绝）
scripts/openclash-blockads/deploy.sh root@192.168.77.1 --check
scripts/openclash-blockads/deploy.sh root@192.168.77.1 --rollback
```

- **诚实边界**：模块里 `[URL Rewrite]` / `[Script]` / `[MITM]` 的路径级规则（如 `/api/ad/`、`get_ads` 这类）需要 MITM 解密 HTTPS，路由器无法执行——这部分请在手机上继续用 Surge 模块，两者不冲突（路由器先拦域名，Surge 再拦路径）。`URL-REGEX` / `USER-AGENT` 规则同样无法移植。
- **刻意放行的 5 个域名**：模块拒绝的 `launch.apple.com`、`icloud-amap.com`、`*.safebrowsing.apple` 是 Apple 的升级 / 地图 / 安全浏览功能域名而不是广告，路由器级 REJECT 会把 iPhone 搞坏（刚修好「无互联网连接」别再折腾），转换器默认剔除（`--no-safe-skip` 关掉，`--keep HOST` 可再放行别的）。
- **和 Apple 直连修复的关系**：`RULE-SET,blockAds,REJECT` 排在 Apple 直连规则**前面**，但规则集里只有 Apple 的广告 / 埋点域名（`iad.*`、`metrics.apple.com`、`banners.itunes.apple.com` 等），`apple.com` / `icloud.com` 整段直连不受影响；部署后 `openclash-apple-direct.sh --check` 复核仍全部 OK。
- 幂等：规则集内容没变且已接线时直接跳过重启；模块更新后重跑 `deploy.sh` 只换规则文件并重启。OpenClash 重启后 120 秒内没加载到规则集会自动回滚到应用前状态，备份在 `/root/f50pro-blockads-backup`。

---

## 多机型兼容边界（诚实声明）

本套件（Web 控制台与原生 App）连接路由器时会自动探测 `ubus` 能力并动态裁剪界面，**绝不对未知固件盲写配置**：

| 机型档位 | 自动识别依据 | 支持范围 |
| :--- | :--- | :--- |
| **中兴 F50 Pro（`MU3356` 专精完全体）** | 存在 `f50pro-keys` / `f50pro-repeater` | 1:1 实机双灯数字孪生、红键动作、4 路 SIM 切换、双系统热切、Wi-Fi 中继（25 秒防失联）与已记忆 Wi-Fi 档案自动选网（存在 `f50pro-wifi-profiles` 时）、5G 射频与短信验证码、分流与测速 |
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
