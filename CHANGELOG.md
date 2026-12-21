# Changelog

本文件由 `github-change-journal` 维护，按时间倒序记录关键版本更新、修改内容、踩坑原因与验证方式。

<!-- journal:entries -->

## [2026-12-21 20:20] 安卓端同步：WebView 处理 confirm()/alert()，版本升到 v1.7.1 (`fix` · `v1.7.1`)

- **更新内容**：安卓 App 内置的 3D 控制台同步到最新（已记忆 Wi-Fi 档案、切换 / 出口模式二次确认、修改管理密码、Tailscale 卡片），并补上 WebView 的 JS 对话框处理：此前 `WebChromeClient` 只实现了文件选择器，`window.confirm()` 在安卓里**默认返回 false**、「忘记档案」「切换到不在范围的 Wi-Fi」「切到仅 Wi-Fi 中继 / 纯 5G」都静默无效；现在 `onJsConfirm` / `onJsAlert` 弹原生对话框。`versionName` 1.7.0 → 1.7.1，`versionCode` 170 → 171
- **修改内容**：`MainActivity.kt` 增加 `onJsConfirm` / `onJsAlert`（`android.app.AlertDialog`），`app/build.gradle.kts` 版本号，`assets/web/index.html` 同步
- **原因与踩坑**：用户要求把当天的改动同步到 Web / 安卓端时发现：Web 控制台当天新增的确认框全部依赖 `confirm()`，而安卓 WebView 没有 `onJsConfirm` 时一律取消，等于安卓上这些功能从来没生效过。`assembleRelease` 在离线模式下因 `lint-gradle:31.7.2` 未缓存而失败，需 `-x lintVitalRelease`
- **涉及文件**：`android/app/src/main/java/ing/yushu/f50pro/MainActivity.kt`, `android/app/build.gradle.kts`, `android/app/src/main/assets/web/index.html`
- **验证方式**：`assembleDebug` 与 `assembleRelease -x lintVitalRelease` 构建通过；`aapt` 核对 `versionCode=171 / versionName=1.7.1`；`apksigner verify` 通过；产物内 `assets/web/index.html` 与源码字节一致；DEX 中含 `onJsConfirm` 符号。设备上的 Web 控制台与 LuCI 视图 md5 已与仓库一致（当天早些时候部署）

## [2026-12-21 19:35] 3D 控制台与 iOS 新增「修改管理密码（root）」 (`feat` · `unreleased`)

- **更新内容**：3D 控制台「设置 → 修改管理密码」（Android 同步）与 iOS「系统」页底部新增同款卡片：输入当前密码 + 两遍新密码，先验证当前密码，再调用 LuCI 自己页面用的 `luci.setPassword`，成功后自动更新控制台 / App 记住的密码，当前会话不中断、不用重新登录。此前 root 密码只能在 LuCI「系统 → 管理权」改
- **修改内容**：Web 新增 `modal-admin-pass` 与 `changeAdminPassword()`（用一次性 `session.login` 校验当前密码并销毁该会话，再 `luci.setPassword`，成功后更新 `app.password` 并 `savePrefs`）；iOS `F50ProAPIClient.changeRouterPassword(current:newPassword:)`、`F50Store.changeRouterPassword`（写入 Keychain `openwrt_root_password`）、`ProSystemTab` 新增密码卡片；README 新增 §7，`web/README.md` 补一条
- **原因与踩坑**：用户问「管理密码在哪改」时发现三端都没有入口（只有 LuCI 有）；root 密码同时也是 SSH 密码，改完后刷机 kit 的 `openwrt-credentials.json` 不会自动更新，需要在文档里明确提醒
- **涉及文件**：`web/www/index.html`, `ios/Sources/Services/F50ProAPIClient.swift`, `ios/Sources/State/F50Store.swift`, `ios/Sources/Views/ProTabsView.swift`, `android/app/src/main/assets/web/index.html`, `README.md`, `web/README.md`, `CHANGELOG.md`
- **验证方式**：真机浏览器往返实测：当前密码错误 / 两次不一致被拦截；改为临时密码后 `session.login` 新密码通过、旧密码返回 6、控制台当前会话继续可用且记住的密码已更新；再改回原密码成功。iOS 真机构建通过并覆盖安装到 iPhone Air；Android `assembleDebug` 产物内 `index.html` 与源码一致

## [2026-12-21 18:45] Wi-Fi 档案：切换前确认、手动误切快速自愈、LuCI 编辑/改密码、出口模式二次确认 (`fix` · `unreleased`)

- **更新内容**：手动「切换」改为**先扫描确认目标在范围**，不在范围时三端都弹确认（LuCI「仍要切换」/ 3D 控制台与 iOS 确认框），`force` 才真正切换；手动切到不在范围的网络后，守护不再等满 120 秒冷却，25 秒防失联回落纯热点后立即修复（真机实测 50 秒切回）；LuCI 档案行新增「编辑」（补上改密码入口，此前只能靠扫描列表或手敲同名 SSID），扫描列表按钮改为「编辑 / 更新密码」；iOS 自动选网从文字按钮改为真正的 `Toggle`（与行内「切换」分开，避免误触）；3D 控制台与 iOS 切到「仅 Wi-Fi 中继 / 纯 5G 流量」时二次确认
- **修改内容**：ucode 插件抽出 `raw_scan` / `profile_visible`，`select` 增加 `force` 参数与 `code:'not_visible'` 返回，`auto_select` 对手动切换引入 25 秒后的可见性预检；LuCI 视图重写切换/删除确认框（`ui.showModal(title, children, ...classes)`，按钮必须放进 children）、修复「切换」按钮 `disabled: false` 被写成 `disabled="false"` 导致一直不可点的问题；Web `wpSelect` 处理 `not_visible` 二次确认，`setRouteMode` 对单链路模式加 `confirm`；iOS `ubusCall`/`postJSON` 增加单次 `timeout` 透传（带扫描的 select 可达 30 秒），`selectWifiProfile(ssid:force:)` 返回 `WifiProfileSelectOutcome`，Store 增加 `wifiProfilesConfirmSwitch`，`WifiProfilesStatus.agentLabel` 只表达守护状态；Android 内置控制台同步
- **原因与踩坑**：真机上用户在 iOS 点「自动选网」时误触了同一卡片的行内「切换」，切到不在范围的网络后等了 2 分钟才自愈；同日 14:02 误点「仅 Wi-Fi 中继」磁贴导致蜂窝被封；改密码在 LuCI 上没有入口。ucode 按声明顺序解析自由变量，`do_select` 里引用定义在后面的 `raw_scan` 会报 "access to undeclared variable"，需把 helper 放在首次使用之前；LuCI 的 `E()` 不会把 `disabled: false` 当作假值（原样写成 `disabled="false"`）；LuCI 25.12 的 `ui.showModal` 第三个参数起是 CSS class，按钮要作为 children 放进 `div.button-row`
- **涉及文件**：`scripts/wifi-profiles/files/usr/libexec/rpcd/f50pro-wifi-profiles`, `scripts/wifi-profiles/files/www/luci-static/resources/view/network/wifi-profiles.js`, `scripts/wifi-profiles/README.md`, `web/www/index.html`, `ios/Sources/Models/F50Models.swift`, `ios/Sources/Services/F50ProAPIClient.swift`, `ios/Sources/State/F50Store.swift`, `ios/Sources/Views/ProTabsView.swift`, `android/app/src/main/assets/web/index.html`, `README.md`, `CHANGELOG.md`
- **验证方式**：设备（家里，经 Tailscale）`select` 不可见的公司 Wi-Fi 档案 2 秒返回 `not_visible` 且 STA 不动，可见的家里档案正常；强切到不在范围的公司 Wi-Fi → 25 秒回落纯热点 → 50 秒后守护自动切回家里的 Wi-Fi；带设备回家开机，守护在开机后自动从公司档案切到家里的 Wi-Fi（`source=auto`，−28 dBm）；LuCI 浏览器实测切换确认框 / 忘记确认框 / 编辑回填（占位符「留空保持已保存的密码」、按钮变「保存修改」）；3D 控制台浏览器实测切换与出口模式两条取消路径；iOS `xcodebuild` 模拟器与真机构建通过并覆盖安装到 iPhone Air，用户在真机上确认开关控件、切换确认框、出口模式确认框三项正常；Android `assembleDebug` 产物内 `index.html` 与源码一致

## [2026-12-21 16:05] fork 新增多组上级 Wi-Fi 档案自动选网、Tailscale 组网与 Apple 直连修复 (`feat` · `unreleased`)

- **更新内容**：新增 **多组上级 Wi-Fi 档案 + 自动选网**（家里 / 公司各记一组，当前 Wi-Fi 消失后约 20～60 秒自动切到信号最好的已记忆网络，都没有走 5G）：路由器侧 ubus 对象 `f50pro-wifi-profiles`（ucode）+ 5 秒巡检守护 + LuCI「Wi-Fi 与中继 → 已记忆 Wi-Fi」页面，3D 控制台「Wi-Fi 中继」卡片与 iOS「网络」页同款界面（记住当前 / 手动添加 / 切换 / 编辑 / 忘记 / 自动选网开关，扫描连接可勾选「同时记住」）；3D 控制台新增 **Tailscale 组网卡片**，iOS 新增 **「组网」页签**（状态 / 子网路由 / 节点列表 / 登录授权 / 退出）；修复 iOS 短信列表与当前 `mu300dash` 固件字段不匹配及全文读取；新增 **Apple / iCloud 直连修复脚本** 解决 iPhone 连热点提示「无互联网连接」并自动掉回 5G、推送收不到
- **修改内容**：新增 [scripts/wifi-profiles/](scripts/wifi-profiles/)（rpcd ucode 插件、守护、init、ACL/menu、LuCI 视图、主题菜单登记脚本、install/uninstall、README）与 [scripts/openclash-apple-direct.sh](scripts/openclash-apple-direct.sh)（`--check` / `--rollback`）；[web/www/index.html](web/www/index.html) 增加 Wi-Fi 档案区块、Tailscale 卡片与外链桥接；iOS 新增 `WifiProfile*` / `Tailscale*` 模型与 API（[F50Models.swift](ios/Sources/Models/F50Models.swift)、[F50ProAPIClient.swift](ios/Sources/Services/F50ProAPIClient.swift)）、Store 状态与动作（[F50Store.swift](ios/Sources/State/F50Store.swift)）、`ProNetworkTab` 档案卡片 / `ProTailscaleTab` / 编辑弹窗（[ProTabsView.swift](ios/Sources/Views/ProTabsView.swift)）、中继连接弹窗「同时记住」（[InteractiveSheets.swift](ios/Sources/Views/InteractiveSheets.swift)）；Android 内置 3D 控制台同步并补齐 Gradle wrapper；更新 `README.md`、`web/README.md`
- **原因与踩坑**：上游 Wi-Fi 中继只记一组上级，出门/回家需手动重连；守护刻意只在上游 25 秒防失联守护判定 `fallback_ap/ssid_absent|sta_timeout` 后动作，并经上游 `connect` 切换，避免两套守护互相打断。F50V3 主题导航只认 `menu-f50v3.js` 显式登记的路径，且 `/etc/rc.local` 每次开机 `f50pro-addon sync --boot` 会重放主题文件抹掉登记——改为 init 开机 90 秒后 + 守护每 ~10 分钟自愈补登记，并用 flock 防止两次登记并发把补丁版当原版备份。「无互联网连接」根因是订阅把 `*.apple.com` 推到到不了 Apple 的节点，而 mihomo v1.19 fake-ip 模式对非国内域名 DIRECT 解析会拨 `198.18.x.x` 超时，故必须由 dnsmasq 直接给真实 IP + 自定义规则直连（推送 5223 端口嗅探不到域名，按 Apple 整段 `17.0.0.0/8` 放行）
- **涉及文件**：`README.md`, `CHANGELOG.md`, `web/README.md`, `web/www/index.html`, `ios/Sources/*`, `android/app/src/main/assets/web/index.html`, `android/gradle/wrapper/gradle-wrapper.jar`, `scripts/wifi-profiles/*`, `scripts/openclash-apple-direct.sh`
- **验证方式**：真机（F50 Pro `MU3356`，OpenWrt 25.12.6 + mihomo v1.19.34）自动选网闭环：手动切到不可见的档案 → 25 秒回落纯热点 → 冷却后守护自动切回（`source=auto`，`ssid_absent`，best_rssi −31）；LuCI / 3D 控制台浏览器实测增删改查、开关、扫描打标无 JS 报错；iOS 以个人团队覆盖安装到 iPhone Air，路由器侧 `ubus monitor` 核对 `status` / `select` / `set_auto` 调用与参数；`node --check` 与 `xcodebuild` 模拟器构建通过，Android `assembleDebug` 产物内 `index.html` 与源码字节一致；Apple 直连：修复后 `captive.apple.com` 200 / 50 ms，手机 11 条 Apple 连接全部 DIRECT 零报错，脚本在沙箱中 apply / rollback 字节级一致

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
