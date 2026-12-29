# Changelog

本文件由 `github-change-journal` 维护，按时间倒序记录关键版本更新、修改内容、踩坑原因与验证方式。

<!-- journal:entries -->

## 2026-12-29 — 统一升级苹果味品牌 Logo（`yushu-apple-logo` 规范）

- **更新内容**：将 iOS（1024×1024 无透明 RGB）、Android 与双份 Web PWA 图标统一升级为欧泊液态玻璃 5G 随身路由鹅卵石图标，替代旧版写实盒体图标。
- **修改内容**：更新 `ios/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png`, `android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png`, `web/www/apple-touch-icon.png`, `web/www/icon.svg`, `android/app/src/main/assets/web/apple-touch-icon.png`, `android/app/src/main/assets/web/icon.svg`。
- **原因与踩坑**：对齐宇数工作室三大旗舰标杆（浅图通透叠层玻璃、Mac解锁助手欧泊微光、投音深邃黑曜石极简），并按平台原生规格分别输出 macOS HIG `.icns`、iOS 1024 无透明 RGB、Android Adaptive Icon 与 Web Retina Favicon。
- **验证方式**：校验所有输出尺寸/色彩通道、`sips` 验证 `.icns`、`bash -n` 校验构建脚本、XML 解析校验 Android 图标清单并通过 156px/24px 双背景目视验收。

## [2026-12-27 17:15] 合并社区 PR #1（适配 `mu300dash` 短信字段与全文拉取）并补充离线回归测试 (`fix`)

- **更新内容**：审核并合并社区 [PR #1](https://github.com/yushu-ing/f50pro-suite/pull/1)（`@xiaopebaka`）至远端 `origin/main` 并同步变基到本地开发分支，修复 OpenWrt `mu300dash` 固件下 iOS / Web / Android 短信中心显示「未知号码」且正文为空的问题，并新增 Web 短信解析离线回归单测。
- **修改内容**：
  - [web/www/index.html](web/www/index.html)、[android/app/src/main/assets/web/index.html](android/app/src/main/assets/web/index.html)、[ios/Sources/Services/F50ProAPIClient.swift](ios/Sources/Services/F50ProAPIClient.swift)：保留原字段优先，新增 `peer` / `preview` / `status` 回退并通过 `mu300dash sms_show` 拉取 `---` 之后的完整正文（兼容旧固件 `ok: 0` 返回在 `error` 字段）。
  - [tests/test_web_and_bridge.mjs](tests/test_web_and_bridge.mjs)：新增 `loadSMS` 离线回归测试，覆盖 `peer`/`preview`/`status`、新旧版 `sms_show` 全文提取、`peer === "?"` 兜底及传统字段兼容。
- **原因与踩坑**：`mu300dash sms_list` 返回 `peer`/`preview`（18 字节截断）/`status` 而非 `sender`/`text`/`unread`；两端 `ubusCall` 仅校验 ubus RPC 层状态码（不因业务层 `ok: 0` 抛异常），因此旧固件 `error` 回退分支可安全生效。
- **验证方式**：`node tests/test_web_and_bridge.mjs`（11/11 通过）、`python3 tests/test_suite_offline.py`（10/10 通过）。

## [2026-12-24 19:05] 接入 Magpie 风格三端统一自动更新系统与镜像加速一键部署脚本 (`feat` · `v1.9.0`)

- **更新内容**：
  1. **三端同口径 Magpie 风格自动更新核心**：统一实现加速镜像配置与本地持久化（直连 GitHub / 国内预设 `https://ghfast.top/` / 自定义镜像）、严格防空格与 Shell 注入校验、自动剥离误粘的 `github.com`/`raw.githubusercontent.com` 后缀、严格 SemVer 对比，以及 3 路容错 `releases/latest` 探测（① 直连 GitHub API；② 镜像兼容 `github.com/<repo>/releases/latest` 重定向 URL 与 64 KB HTML 正文提取；③ 元数据兜底回退直连 API 但仍保留镜像前缀包裹下载链接）；优雅兼容纯局域网直连 F50 Pro 离线环境与私有仓/未发布 Release 的 404 状态，零报错不卡顿。
  2. **三端 UI 与原生更新检测器接入**：
     - **Web 端（逐字节同步至 Android 内置 `assets/web/`）**：设置区新增「软件更新与加速镜像」卡片（显示 `v1.9.0`、镜像输入框与直连/ghfast 预设按钮、检查更新、发现新版绿点与横幅、前往加速下载、复制一键升级部署命令），并在底部「设置」Tab 图标挂微弱绿点提示与启动低频（6 小时节流）静默检查。
     - **Android 端（Kotlin）**：新增原生 [UpdateChecker.kt](android/app/src/main/java/ing/yushu/f50pro/UpdateChecker.kt) 与回环服务 `POST /__check_update__` 接口（彻底绕过 WebView CORS），通过 `F50NativeBridge` 持久化镜像与读取版本，并向网页卡片注入「镜像下载 APK」与「复制 APK 链接」入口；版本号同步升至 `1.9.0` (`versionCode=190`)。
     - **iOS 端（Swift 6 / Liquid Glass）**：在 [ProxyConfigImporter.swift](ios/Sources/Services/ProxyConfigImporter.swift) 新增纯 `Foundation` `Sendable` 的 `F50SuiteUpdater`，在 `F50Store` 接入 `UserDefaults` 持久化与启动低频静默检查，并在「系统」Tab 与「扩展与固件中心」嵌入原生液态玻璃 `SuiteUpdateCardView`（提供镜像打开 Release / IPA、复制下载链接、TestFlight/侧载升级说明与一键复制路由升级命令）以及顶栏/底栏绿点徽标；版本号同步升至 `1.9.0` (`CURRENT_PROJECT_VERSION=9`)。
  3. **部署与一键升级脚本加固（`scripts/` + `web/scripts/`）**：新增跨平台 POSIX [scripts/install.sh](scripts/install.sh) 与纯 ASCII 无 BOM 的 PowerShell 5.1+ [scripts/install.ps1](scripts/install.ps1)，并升级 [web/scripts/deploy-to-f50.sh](web/scripts/deploy-to-f50.sh) 与 [web/scripts/deploy-to-f50.ps1](web/scripts/deploy-to-f50.ps1)（全量转为纯 ASCII 无 BOM + 显式开启 TLS 1.2 + `-Proxy` 透传至 `HttpWebRequest` + `-LiteralPath`），补齐 `--mirror` / `--proxy` / `--version` / `--from-release` 加速拉取最新 Release 能力，上传采用 `/www/f50/.staging` 原子切换并自动备份旧版至 `/tmp/f50-www-prev`，严格保留原版 LuCI (`/www/index.html`) 与 `/root/f50pro-optimize-backup`。
- **修改内容**：
  - Web 与资产同步：[web/www/index.html](web/www/index.html), [android/app/src/main/assets/web/index.html](android/app/src/main/assets/web/index.html)
  - 脚本：[scripts/install.sh](scripts/install.sh), [scripts/install.ps1](scripts/install.ps1), [web/scripts/deploy-to-f50.sh](web/scripts/deploy-to-f50.sh), [web/scripts/deploy-to-f50.ps1](web/scripts/deploy-to-f50.ps1)
  - Android 端：[UpdateChecker.kt](android/app/src/main/java/ing/yushu/f50pro/UpdateChecker.kt), [LocalF50ProxyServer.kt](android/app/src/main/java/ing/yushu/f50pro/LocalF50ProxyServer.kt), [F50NativeBridge.kt](android/app/src/main/java/ing/yushu/f50pro/F50NativeBridge.kt), [android-post.js](android/app/src/main/assets/web/android-post.js), [build.gradle.kts](android/app/build.gradle.kts)
  - iOS 端：[ProxyConfigImporter.swift](ios/Sources/Services/ProxyConfigImporter.swift), [F50Store.swift](ios/Sources/State/F50Store.swift), [LiquidGlassKit.swift](ios/Sources/DesignSystem/LiquidGlassKit.swift), [RootView.swift](ios/Sources/Views/RootView.swift), [ProTabsView.swift](ios/Sources/Views/ProTabsView.swift), [DiagnosticsAndAddonsSheets.swift](ios/Sources/Views/DiagnosticsAndAddonsSheets.swift), [project.pbxproj](ios/F50Pro.xcodeproj/project.pbxproj)
  - 离线测试：[tests/test_web_and_bridge.mjs](tests/test_web_and_bridge.mjs), [tests/test_suite_offline.py](tests/test_suite_offline.py)
- **原因与踩坑**：
  - macOS BSD `sed` 不支持 GNU 的 `I` 忽略大小写标志，`scripts/install.sh` 的镜像后缀剥离改用 POSIX 便携字符类 `[Hh][Tt][Tt][Pp]` 确保 BSD/GNU/BusyBox 三端行为一致。
  - 原有 `web/scripts/deploy-to-f50.ps1` 含 UTF-8 BOM 与中文字符，在中文 Windows PowerShell 5.1（CP936/GBK）环境下易出现编码解析异常，本次统一转为 100% 纯 ASCII 无 BOM 并纳入单测门禁。
  - Swift 6 离线异步单测中，顶层 `main.swift` 默认带 `@MainActor` 隔离，若在顶层直接 `Task { ... sema.signal() }; sema.wait()` 会造成主线程与 `@MainActor` 死锁；改用 `@main struct SuiteUpdaterTestRunner { static func main() async }` + `-parse-as-library` 并为 `run_cmd` 增加 `timeout=30` 防挂死保护后稳定 6.8 秒全绿通过。
- **涉及文件**：`web/`, `scripts/`, `android/`, `ios/`, `tests/`, `CHANGELOG.md`
- **验证方式**：`node --test tests/test_web_and_bridge.mjs`（10/10 通过，覆盖镜像校验/后缀剥离/注入拦截、SemVer、3 路容错回退、404/离线兜底、一键升级命令、Web↔Android 资产一致与 `/__check_update__` 桥接）；`python3 tests/test_suite_offline.py`（10/10 通过，覆盖 `install.sh` 管道 `--help`/注入拦截/模拟 `curl` 3 路探测、`install.ps1` & `deploy-to-f50.ps1` 纯 ASCII 无 BOM 与 TLS 1.2 门禁、`swiftc -parse -swift-version 6` 全部 14 个 Swift 文件、`F50SuiteUpdater` 真实 Swift 6 异步 `MockURLProtocol` 3 路实跑、`ProxyConfigImporter` 实跑、Android Kotlin 契约与 `@JavascriptInterface` 对齐、零凭据泄露扫描）

## [2026-12-24 18:31] 三端功能协议对齐、5G 实战防坑一键自愈与多端响应式全适配 (`feat` · `v1.8.0`)

- **更新内容**：
  1. **五大 5G 高频真坑全栈自动修复落地**：将「外置 SIM 1（卡 4）优先切换提示」「关闭 LAN IPv6 RA/DHCPv6/NDP 与双端 AAAA 过滤一键自愈（带备份与回滚）」「国内 DNS `223.5.5.5`/`119.29.29.29` 覆写补齐与 `doh.dns.sb` 清理」「`0.0.0.0`/`127.0.0.1`/`127.x`/`localhost`/`::1` 假节点自动剔除」「切配置/重启前清理 `/tmp/openclash.change` 防 0 节点空跑」统一落地至 `web/`、`ios/`、`android/`、`scripts/` 与 `prompts/`（零敏感词合规）。
  2. **三端能力与协议深度对齐**：Web 补齐 `dhcp` UCI 体检、TUIC/SOCKS5/`.conf` 解析、`shadowrocket://add/` 拆包、一键选最快与公告占位节点自动屏蔽、LuCI `403` 会话失效重置与 JSON 错误体检查；iOS 升级「一键网络体检」为可写入自愈+一键回滚、修复非 F50 Pro 机型 `system.reboot` 兜底与 `ensureLuCICookie` 免重定向抓 Cookie、补齐 JSON 配对 `root_password`/`ip` 兼容；Android 同步升级 Web 资产至 `v1.8.0` 并完善离线暂存假节点提示、推送前清 `/tmp/openclash.change` 与全量离线 3D 演示交互。
  3. **多端多屏与交互细节精修**：Web 新增 360px 窄屏防溢出、iOS Safari/微信 `dvh` 弹窗与防自动缩放、四向安全区与平板/桌面双栏工作区；Android 补齐 `configChanges` 防旋转/折叠/暗黑切换重载、四向异形屏安全区、WebView 主帧断连恢复与渲染进程崩溃兜底及 IPv6 回环代理防护；iOS 开放横屏与 iPad 自适应布局、修复 375pt 顶栏/底栏 `fixedSize` 溢出、补全 Pro 各 Tab 机型能力守卫、相机拒权降级引导、开放热点扫码、深色模式机身描边与 `WKWebView` 防白闪。
- **修改内容**：
  - Web 与部署脚本：[web/www/index.html](web/www/index.html), [web/www/manifest.json](web/www/manifest.json), [web/scripts/deploy-to-f50.sh](web/scripts/deploy-to-f50.sh)（新增 `--optimize`）, [web/scripts/deploy-to-f50.ps1](web/scripts/deploy-to-f50.ps1)（新增 `-Optimize`）
  - 脚本与提示词：[scripts/f50pro-net-optimize.sh](scripts/f50pro-net-optimize.sh), [scripts/run-optimize-from-pc.sh](scripts/run-optimize-from-pc.sh), [prompts/ai-flash-prompts.md](prompts/ai-flash-prompts.md)
  - Android 端：[android/app/src/main/AndroidManifest.xml](android/app/src/main/AndroidManifest.xml), [android/app/build.gradle.kts](android/app/build.gradle.kts)（`1.8.0`/`180`）, [MainActivity.kt](android/app/src/main/java/ing/yushu/f50pro/MainActivity.kt), [F50NativeBridge.kt](android/app/src/main/java/ing/yushu/f50pro/F50NativeBridge.kt), [LocalF50ProxyServer.kt](android/app/src/main/java/ing/yushu/f50pro/LocalF50ProxyServer.kt), [PairingParser.kt](android/app/src/main/java/ing/yushu/f50pro/PairingParser.kt), [android-pre.js](android/app/src/main/assets/web/android-pre.js), [android-post.js](android/app/src/main/assets/web/android-post.js) 及同步 `assets/web/`
  - iOS 端：[F50Models.swift](ios/Sources/Models/F50Models.swift), [ProxyConfigImporter.swift](ios/Sources/Services/ProxyConfigImporter.swift), [F50ProAPIClient.swift](ios/Sources/Services/F50ProAPIClient.swift), [F50Store.swift](ios/Sources/State/F50Store.swift), [RootView.swift](ios/Sources/Views/RootView.swift), [SimpleBossView.swift](ios/Sources/Views/SimpleBossView.swift), [ProTabsView.swift](ios/Sources/Views/ProTabsView.swift), [F50DeviceTwinView.swift](ios/Sources/Views/F50DeviceTwinView.swift), [DiagnosticsAndAddonsSheets.swift](ios/Sources/Views/DiagnosticsAndAddonsSheets.swift), [InteractiveSheets.swift](ios/Sources/Views/InteractiveSheets.swift), [SmartImportSheet.swift](ios/Sources/Views/SmartImportSheet.swift), [WebAdminSheet.swift](ios/Sources/Views/WebAdminSheet.swift), [Info.plist](ios/Resources/Info.plist), [project.pbxproj](ios/F50Pro.xcodeproj/project.pbxproj)
  - 离线自动化测试套件：[tests/test_web_and_bridge.mjs](tests/test_web_and_bridge.mjs), [tests/test_suite_offline.py](tests/test_suite_offline.py)
- **原因与踩坑**：实机踩坑反馈显示国内 5G 卡插卡默认拨内置 SIM 0、5G 公网 IPv6 广播拖慢手机加载、机场订阅缺国内 `proxy-server-nameserver` 与 `0.0.0.0` 假节点、以及残留 `/tmp/openclash.change` 导致 0 节点空跑是最常复现的体验障碍；此外 `MainActivity` 缺 `configChanges` 会导致旋转/暗黑切换杀掉本地代理，iOS `ensureLuCICookie` 跟随 302 重定向存在丢 Cookie 风险、`ProOverviewTab`/`ProNetworkTab` 在通用 OpenWrt 机型上未裁剪 F50 Pro 专属卡片。本次在不触碰任何硬件与远程仓的前提下全部在源码层闭环修复，并补充跨端一致的离线单测防止回归。
- **涉及文件**：`web/`, `scripts/`, `prompts/`, `android/`, `ios/`, `tests/`, `CHANGELOG.md`
- **验证方式**：`node --test tests/test_web_and_bridge.mjs`（8/8 通过，覆盖 Web 5G 自愈/回滚 Mock ubus、YAML 假节点与国内 DNS 加固、多协议解析、响应式 CSS、Web↔Android 资产一致与 Android 预/后置桥接）；`python3 tests/test_suite_offline.py`（8/8 通过，覆盖 `f50pro-net-optimize.sh` 隔离沙盒 check/apply/Ruby 钩子/rollback、Web+iOS 内嵌 Ruby 钩子实跑、`swiftc -parse -swift-version 6` 全部 14 个 Swift 文件、`ProxyConfigImporter.swift` 真实 Swift 编译执行、`Info.plist` 校验、Android Manifest/Kotlin 契约与 `@JavascriptInterface` 对齐、零敏感词与零凭据泄露扫描）

## [2026-12-14 01:46] Android 客户端全面升级新版 3D 控制台界面并接入原生双桥接 (`feat` · `v1.7.0`)

- **更新内容**：将 Android 端彻底升级为最新 **3D 倾斜机身 + 动态蓝点波浪 + 四格大卡 + 深浅双主题**界面（与机内 3D 网页端视觉 100% 同步），同时完整保留并增强 Android 原生独有能力：相机扫码配对、相册识别双码交付卡片、手机 5G 离线拉取/编译暂存订阅、系统「分享到 F50 Pro」与 `f50pro://` 深链直连、原生触觉反馈、状态栏深浅色联动与离线 3D 演示预览；R8 瘦身后正式包体积从 3.0 MB 降至 **877 KB**，且沿用同签名可直接覆盖升级 `v1.6.0`
- **修改内容**：新增回环零跨域代理服务器 [LocalF50ProxyServer.kt](android/app/src/main/java/ing/yushu/f50pro/LocalF50ProxyServer.kt)（仅监听 `127.0.0.1`、内置 LuCI Cookie 持久化与离线订阅拉取）、原生桥接层 [F50NativeBridge.kt](android/app/src/main/java/ing/yushu/f50pro/F50NativeBridge.kt)、配对码解析器 [PairingParser.kt](android/app/src/main/java/ing/yushu/f50pro/PairingParser.kt) 与双向脚本 [android-pre.js](android/app/src/main/assets/web/android-pre.js) / [android-post.js](android/app/src/main/assets/web/android-post.js)；在 [build.gradle.kts](android/app/build.gradle.kts) 加入 `syncWebConsoleAssets` 构建前自动同步任务并升级版本至 `1.7.0` (`versionCode=170`)；清理旧版 2D Compose 页面代码并补全 `proguard-rules.pro` 的 `@JavascriptInterface` 保留规则；更新根目录 `README.md`
- **原因与踩坑**：`v1.6.0` 发布时 Android/iOS 原生安装包仍停留在 12 月 11 日的第一代 2D 界面，导致与新版 3D 网页控制台观感脱节；通过 `127.0.0.1` 本地回环代理重写 `/ubus`、`/cgi-bin/luci/*` 与 Mihomo `:9090` 请求，彻底规避 WebView 跨域与 LuCI `302` 跳转丢 Cookie 问题；构建中同步修复了 KDoc 注释嵌套 `/*` 与演示模式事件直绑覆盖问题
- **涉及文件**：`android/build.gradle.kts`, `android/app/build.gradle.kts`, `android/app/proguard-rules.pro`, `android/app/src/main/java/ing/yushu/f50pro/*`, `android/app/src/main/assets/web/*`, `README.md`, `CHANGELOG.md`
- **验证方式**：JDK 17 + Gradle 8.11.1 `assembleRelease`（含 R8 压缩与 `lintVitalRelease`）构建通过；`aapt2` 与 `apksigner` 校验通过（`versionCode=170`、`versionName=1.7.0`，签名证书与 `v1.6.0` 一致支持直接覆盖安装）；DEX 扫描确认全部 13 项 `@JavascriptInterface` 桥接符号保留；Chrome 无头 E2E 对打包内 `assets/web/` 实测 0 报错（覆盖代理重写、3D 演示模式切换、暗黑状态栏联动、离线订阅拉取暂存与返回键关闭）；源码与 APK 零敏感凭据泄露扫描通过

## [2026-12-14 01:08] 合并机内 3D HTML 网页控制台与双端原生 App 并以 GPL-3.0 正式开源 (`feat` · `v1.6.0`)

- **更新内容**：整合中兴 F50 Pro 机内 3D 网页控制台（`web/`，含 PWA 清单与 macOS/Linux/Windows 3 秒一键部署及无损卸载脚本）、iOS/Android 双端原生液态玻璃 App（`ios/`、`android/`）、5G + OpenClash 网络避坑脚本（`scripts/`）、离线双码说明书生成器（`tools/`）、AI 分级双系统刷机提示词（`prompts/`）及机型防砖兼容文档与脱敏示例图（`docs/`）；统一采用 GNU GPL v3.0 开源协议发布至 `yushu-ing/f50pro-suite`
- **修改内容**：完善根目录 `README.md` 与 `web/README.md` 快速上手说明；规范公开仓库 `.gitignore` 规则，剔除本地构建配置、私钥与个人凭据，并采用无本机主机名泄露的 GitHub noreply 作者信息
- **原因与踩坑**：将 HTML 网页控制台与双端原生 App 收归统一仓库便于文章与社区一键分享；选用 GPL-3.0 可与 OpenWrt/OpenClash/Mihomo 生态保持一致并防止第三方闭源套壳倒卖，同时不限制版权方 `yushu-ing` 后续自主上架应用商店或商业双授权；发布前已对全部源码及 Release 的 `.apk`/`.ipa` 做完敏感凭据与个人描述文件全量扫描
- **涉及文件**：`LICENSE`, `README.md`, `web/`, `ios/`, `android/`, `scripts/`, `tools/`, `prompts/`, `docs/`
- **验证方式**：全量敏感凭据/私钥/个人描述文件扫描通过（0 泄露）；4 个 Shell 脚本 `sh -n`/`bash -n` 语法校验通过；`F50Pro-iOS-v1.6.0-public.ipa` 解包核验不含 `embedded.mobileprovision`
