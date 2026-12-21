# 已记忆上级 Wi-Fi 档案 + 自动选网（F50 Pro OpenWrt）

让 F50 Pro 的 Wi-Fi 中继像手机一样**记住多组上级 Wi-Fi，到哪自动连哪**：在家自动连家里路由、在公司自动连公司 Wi-Fi、都不在范围就走 5G 蜂窝兜底。上游 `f50pro-dualboot-kit` 的中继模块只保存**一组**上级 Wi-Fi，换地方必须重新扫描、重新输密码；本模块补上这一块。

## 工作方式（刻意保守，不和上游守护打架）

- 中继守护（`f50pro-wifi-repeater.sh`，每 5 s）本来就会在 STA 掉线后扫描：**保存的 SSID 不在空中**时写入状态 `fallback_ap / ssid_absent`，或 `sta_timeout` / 连续失败。
- 本模块的代理（`/usr/libexec/f50pro-wifi-profiles-agent`，procd 自启）看到这些状态后，调用 ubus `f50pro-wifi-profiles auto_select`：
  1. 扫描周围 Wi-Fi（复用上游 `f50pro-repeater scan`）；
  2. 匹配**已记忆档案**（SSID 精确匹配，频段按档案限制，信号 ≥ `min_signal`）；
  3. 按**优先级**（小者优先）→ 同优先级取**信号最强**；
  4. 调用上游 `f50pro-repeater connect` 切换（频段/信道/wwan metric/25 秒防失联全部沿用上游逻辑）。
- 保护：`cell_only`（仅蜂窝）模式下**不动作**；切换后 `cooldown_sec`（默认 120 s）内不再自动切换；切换失败的档案按 2→4→8…分钟退避（上限 30 min），连上即清零。
- 真实连接始终由上游完成，所以热点名、频段、25 秒防失联回退等行为与 kit 原生 UI 完全一致。

## 安装

```bash
chmod +x scripts/wifi-profiles/*.sh
./scripts/wifi-profiles/install.sh root@192.168.77.1     # 默认 root@192.168.77.1
```

安装后：LuCI → **Wi-Fi 与中继 → 已记忆 Wi-Fi**（列表 / 增删 / 立即切换 / 自动选网开关 / 扫描一键填表），3D 控制台「Wi-Fi 中继」卡片的「已记忆网络」，iOS「网络」页签同款区块。Android App 内置同一套 3D 控制台。

F50V3 主题的导航只认 `menu-f50v3.js` 里登记过的页面，而 `/etc/rc.local` 每次开机都会跑 `f50pro-addon sync --boot` 按校验和重放主题文件（在线更新主题时也会）。所以登记做成**自愈式**：`install.sh` 立即登记一次；init 脚本开机 90 秒后再登记一次（避开 rc.local 的重放）；守护进程每 ~10 分钟检查、缺了就补（原文件备份为 `menu-f50v3.js.f50p-wifi-profiles.orig`，`uninstall.sh` 只删掉那一行）。没有该主题时页面出现在 LuCI 默认「网络」菜单。

卸载：`./scripts/wifi-profiles/uninstall.sh [host] [--purge]`（默认保留档案配置）。

## 使用

1. **记住当前**：连上某个上级 Wi-Fi 后点「把当前上级 Wi-Fi 记住」，或直接在表单里填写家/公司两组（可加备注、优先级）。
2. **自动选网**默认开启；两个都在范围时按优先级选。
3. 到新地方后不用管：当前 Wi-Fi 消失 → 约 20～60 秒内自动切到另一个已记忆网络；都没有就走蜂窝。
4. 手动「切换」会**先扫描确认目标在范围**：不在范围时提示「切换后约 25 秒会回落纯热点」，可选「仍要切换」；仍走上游 connect，绕过自动选网的冷却。
5. 万一切到了不在范围的网络：路由器自带的 25 秒防失联先回落纯热点，守护随后立即修复（实测约 50 秒切回可见的已记忆网络），不用等满 2 分钟冷却。
6. **改密码**：三端档案行里都有「编辑」（LuCI / 3D 控制台 / iOS），填新密码保存即可，留空表示保持原密码；或者重新扫描连接并勾选「同时记住」，会用新密码覆盖档案。LuCI 的扫描列表里点该 Wi-Fi 旁的「编辑 / 更新密码」也可以。
7. 3D 控制台和 iOS 把出口模式切到「仅 Wi-Fi 中继 / 纯 5G 流量」时会二次确认——这两种模式没有另一条链路兜底，误触一下就全屋断网。

## 文件

| 路径（设备） | 作用 |
|---|---|
| `/etc/config/f50pro-wifi-profiles` | 档案（UCI：globals + profile 段，密码同 wireless.wwan_sta.key 一样存于本机） |
| `/usr/libexec/rpcd/f50pro-wifi-profiles` | ubus 对象（ucode）：status/list/save/remove/capture_current/select/set_auto/scan/auto_select |
| `/usr/libexec/f50pro-wifi-profiles-agent` + `/etc/init.d/f50pro-wifi-profiles` | 5 s 巡检代理（procd 自启） |
| `/usr/share/rpcd/acl.d/`, `/usr/share/luci/menu.d/`, `/www/.../view/network/wifi-profiles.js` | LuCI 页面与权限 |
| `/tmp/run/f50pro-wifi-profiles.state` | 运行态（最近切换 / 退避） |

日志：`logread | grep f50pro-wifi-profiles`。
