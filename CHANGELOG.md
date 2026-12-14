# Changelog

本文件由 `github-change-journal` 维护，按时间倒序记录关键版本更新、修改内容、踩坑原因与验证方式。

<!-- journal:entries -->

## [2026-12-14 01:08] 合并机内 3D HTML 网页控制台与双端原生 App 并以 GPL-3.0 正式开源 (`feat` · `v1.6.0`)

- **更新内容**：整合中兴 F50 Pro 机内 3D 网页控制台（`web/`，含 PWA 清单与 macOS/Linux/Windows 3 秒一键部署及无损卸载脚本）、iOS/Android 双端原生液态玻璃 App（`ios/`、`android/`）、5G + OpenClash 网络避坑脚本（`scripts/`）、离线双码说明书生成器（`tools/`）、AI 分级双系统刷机提示词（`prompts/`）及机型防砖兼容文档与脱敏示例图（`docs/`）；统一采用 GNU GPL v3.0 开源协议发布至 `yushu-ing/f50pro-suite`
- **修改内容**：完善根目录 `README.md` 与 `web/README.md` 快速上手说明；规范公开仓库 `.gitignore` 规则，剔除本地构建配置、私钥与个人凭据，并采用无本机主机名泄露的 GitHub noreply 作者信息
- **原因与踩坑**：将 HTML 网页控制台与双端原生 App 收归统一仓库便于文章与社区一键分享；选用 GPL-3.0 可与 OpenWrt/OpenClash/Mihomo 生态保持一致并防止第三方闭源套壳倒卖，同时不限制版权方 `yushu-ing` 后续自主上架应用商店或商业双授权；发布前已对全部源码及 Release 的 `.apk`/`.ipa` 做完敏感凭据与个人描述文件全量扫描
- **涉及文件**：`LICENSE`, `README.md`, `web/`, `ios/`, `android/`, `scripts/`, `tools/`, `prompts/`, `docs/`
- **验证方式**：全量敏感凭据/私钥/个人描述文件扫描通过（0 泄露）；4 个 Shell 脚本 `sh -n`/`bash -n` 语法校验通过；`F50Pro-iOS-v1.6.0-public.ipa` 解包核验不含 `embedded.mobileprovision`
