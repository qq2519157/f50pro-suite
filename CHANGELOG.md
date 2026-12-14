# Changelog

本文件由 `github-change-journal` 维护，按时间倒序记录关键版本更新、修改内容、踩坑原因与验证方式。

<!-- journal:entries -->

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
