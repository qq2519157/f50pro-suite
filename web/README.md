# 中兴 F50 Pro 机内 3D 网页控制台（`web/`）

> **免装 App · 免 iPhone 侧载续签 · 3 秒嵌进 `/www/f50/` · 绝不覆盖原版 LuCI**

将单文件零依赖的 **3D 实机网页控制台** 直接部署到中兴 F50 Pro（OpenWrt）机内 `uhttpd` 服务中。iPhone、Android、平板或电脑连上热点后，打开 `http://192.168.77.1/f50/` 即可同源直连管理整台便携软路由；在 Safari 点击「分享 → 添加到主屏幕」即可获得接近原生 App 的全屏桌面图标体验。

---

## 核心特性

- **1:1 3D 俯仰机身模型 & 双灯实时同步**：纯代码建模方正竖纹白壳、钢琴黑视窗、红标 `5G+`、居中 `N` 与侧边可点小红键，实时同步机身 Wi-Fi / 信号双灯颜色与闪烁模式，拔电断连 2～3 秒自动熄灯并静默重连。
- **4 路 SIM 卡槽矩阵 & 5G 射频监控**：内置双卡 + 外置双卡一键切换、卡槽重新探测与基带重置；实时查看 RSRP / SINR / 频段 / 带宽 / 温控 / 内存 / 2 GiB 扩容空间与 7 日流量柱状图。
- **酒店 / 公司并发 Wi-Fi 中继（25 秒防失联守护）**：扫描并中继 2.4G / 5G 热点，支持「流量卡优先 / Wi-Fi 中继优先 / 仅 Wi-Fi 中继 / 纯 5G 流量」热切；离开酒店或密码输错约 25 秒自动拉回纯热点。
- **已记忆上级 Wi-Fi + 自动选网**（需安装 `scripts/wifi-profiles`）：家里 / 公司各记一组，「记住当前 / 手动添加 / 切换 / 编辑 / 忘记」，扫描连接时可勾选「同时记住」；掉线后路由器守护自动切到信号最好的已记忆网络，卡片显示守护状态、退避倒计时与最近一次切换。
- **Tailscale 组网卡片**（需安装 `luci-app-tailscale-community`）：本机 Tailscale IP / MagicDNS / 子网路由、Tailnet 节点在线状态与直连或中继路径、登录授权链接与二维码、退出登录；未安装时自动隐藏。
- **SIM 卡短信收发 & 验证码一键复制**：直接在网页收发和删除 SIM 卡短信，自动识别 4～8 位数字验证码并一键复制。
- **智能分流与多线路策略管理**：完整对接机内 Mihomo / OpenClash（REST `:9090`），支持一键启停（联动机身紫/绿灯）、规则 / 全局 / 直连模式切换、策略组选节点与分平台延迟测速、远程规则源更新，以及本地 `.yaml` / 标准协议配置链接的纯浏览器本地解析推送（不经任何第三方转换服务）。
- **100% 离线热点扫码 & 双系统热切**：内置纯 JS 二维码引擎，无外网也能亮码分享 Wi-Fi；独立部署于 `/www/f50/`，完整保留原版 LuCI（`http://192.168.77.1/`）。
- **修改管理密码（root）**：「设置 → 修改管理密码」，先验证当前密码再调用 `luci.setPassword`，成功后自动更新本控制台记住的密码；注意它同时是 SSH 密码，刷机 kit 的凭据文件需手动同步。

---

## 3 秒一键部署到 F50 Pro

先将电脑通过 Wi-Fi 或 USB 连接到已刷好 OpenWrt 的 F50 Pro（默认管理地址 `192.168.77.1`）：

### macOS / Linux / Git Bash

```bash
# 在仓库根目录执行：
chmod +x web/scripts/deploy-to-f50.sh web/scripts/uninstall-from-f50.sh
./web/scripts/deploy-to-f50.sh 192.168.77.1

# 或在解压后的独立压缩包 / web 目录内执行：
./scripts/deploy-to-f50.sh 192.168.77.1
```

### Windows PowerShell（使用系统自带 OpenSSH）

```powershell
# 在仓库根目录执行：
.\web\scripts\deploy-to-f50.ps1 -RouterHost 192.168.77.1

# 或在解压后的独立压缩包 / web 目录内执行：
.\scripts\deploy-to-f50.ps1 -RouterHost 192.168.77.1
```

### 访问与添加到手机主屏幕

1. 手机连接 `F50Pro-OpenWrt` 热点，浏览器打开 **`http://192.168.77.1/f50/`**（原版 LuCI 仍保留在 `http://192.168.77.1/`）；
2. 输入刷机生成的 OpenWrt `root` 密码登录；
3. **iPhone 设为全屏图标**：在 Safari 点底部「分享」→「添加到主屏幕」，即可从桌面直接全屏打开，告别侧载与 7 天续签。

### 无损卸载

```bash
./web/scripts/uninstall-from-f50.sh 192.168.77.1
```

---

## 文件清单

| 路径 | 说明 |
| :--- | :--- |
| `www/index.html` | 单文件零依赖 3D 网页控制台（~169 KB，含双灯联动、5G/中继/短信、分流管理与离线二维码） |
| `www/manifest.json` | PWA 主屏幕清单 |
| `www/icon.svg` / `www/apple-touch-icon.png` | 矢量图标与 180×180 iOS 桌面主屏幕图标 |
| `scripts/deploy-to-f50.sh` / `.ps1` | macOS / Linux / Windows 一键部署到 `/www/f50/` |
| `scripts/uninstall-from-f50.sh` | 一键无损移除 `/www/f50/` |

---

## 开源协议

本模块随主仓库采用 **GNU General Public License v3.0（GPL-3.0）** 开源，详见根目录 [`LICENSE`](../LICENSE)。
