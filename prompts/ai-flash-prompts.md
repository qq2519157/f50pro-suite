# 中兴 F50 Pro 双系统装载 · AI 分级提示词模块（零敏感词 + 国内镜像源版）

> **适用机型**：仅限 **中兴 F50 Pro（型号 `MU3356` / 展锐 `UMS9632` / Android 15）**，含插卡版（`board_id=6`）与内置双 eSIM 版（`board_id=1`）。  
> **严禁用于**：普通版 F50（`MU300`）、U30 Air、U30 Pro（`MU5358`）。  
> **合规说明**：以下两套提示词均采用正向资源包清单（只装基础双系统），全文**零敏感词**，可直接用于国内平台教程发布。

---

## 提示词 1：极简版（适合强模型 + 本地 Agent，默认电脑有稳定外网）

> 默认方案 `3-dual-full`（原厂安卓 + OpenWrt 双系统，长按机身红键 5 秒双向切换）；如需原厂安卓一字节不改，把 `3-dual-full` 改为 `2-dual-stock-openwrt` 即可。

```text
请帮我给通过 USB 连接到本机的中兴 F50 Pro（MU3356）刷入「原厂 Android + OpenWrt」纯双系统。

核心要求：
1. 仓库与版本：克隆 https://github.com/tanjiu90/f50pro-dualboot-kit 的最新稳定 Release Tag（当前优先 v1.2.12，不要照抄旧文档里的 v1.1.5，也不要盲用未固定的 main）。
2. 机型防呆：开始前先确认本机系统（Windows/macOS/Linux）及接入设备确为中兴 F50 Pro（MU3356），若检测到老款 F50（MU300）或其他机型，立刻停止并提醒我。
3. 严格遵守仓库内 AGENT-FLASH.md 与安全红线：
   - 严禁触碰任何 FORBIDDEN_PARTITIONS（校准/基带/出厂分区），严禁绕过 kit.py 手拼裸 spd_dump 写分区；
   - 引导拉取资源包时，使用正向 --packs / -Packs 只下载当前系统的 host_tools + openwrt_base（方案 3 再加 android_pkgs），跳过其余可选扩展包；从源码运行配网时可按需加 --skip-openwrt-updater；
   - 默认目标方案为 3-dual-full（如需保留纯原厂安卓不 Root，请先向我确认是否改用 2-dual-stock-openwrt）。
4. 强制执行流程与人工停机确认：
   - 先询问我原厂 WebUI 密码与期望的 OpenWrt Wi-Fi 密码 → preflight 预检 → 只读全量 BROM 备份并确认 checks_passed=true → inspect + build → 执行干跑（不加 --execute）；
   - 干跑完成后必须停下来，向我展示备份路径、槽位布局、写入分区清单与 plan_sha256，收到我明确回复「确认刷入」后，才允许传 --expected-plan-sha256 与 --execute 正式写入并读回校验；
   - 若遇到已知环境小坑（如 Mac 需 --spd-mode sudo、提醒我先退出微信、首次进 OpenWrt 串口切 NCM 模式、或源码小缺陷如 build_images.py 缺少 import json），请做最小化安全处理并告知我。
5. 完成后跑完 provision-openwrt、provision-android（方案 3）和 kit.py verify，确认 overall_status=PASS；随后询问我是否一并执行「国内 5G 防坑自愈」（若同意，先备份原配置再完成以下 5 项，支持随时回滚）：
   - 插卡版（board_id=6）检测当前默认卡：若仍停留在内置未激活卡且已插实体卡，提示或协助切至「外置 SIM 1（卡 4）」；
   - 关闭 LAN 侧 IPv6 广播（dhcp.lan 的 ra / dhcpv6 / ndp 设为 disabled）并开启 dnsmasq（及分流组件如已装）双端 AAAA 过滤，避免手机 5G 下访问外网转圈；
   - 如本机已安装规则分流组件，自动写入永久覆写钩子补齐国内上游 DNS（223.5.5.5、119.29.29.29）并剔除指向 0.0.0.0 / 127.0.0.1 / localhost 的无效占位线路；
   - 切换配置或重启分流内核前自动清理 /tmp/openclash.change 残留状态标记，并开启大陆 IP 直连绕过与定时更新降低机身发热；
   - 如需免装 App 手机管理，可顺手运行 web/scripts/deploy-to-f50.sh 把 3D 网页控制台部署到 /www/f50/（保留原版 LuCI）。
6. 最终向我汇报：原厂备份保存路径（提醒异地留底）、OpenWrt 后台与 3D 控制台地址、凭证文件路径、外置 SIM 1 切卡状态、5G 避坑优化与回滚命令、以及机身红键 5 秒双系统切换说明（不要把原始密码写入任何 Git 文件）。
```

---

## 提示词 2：细致保姆版（适合常规模型 / DeepSeek + 国内直连镜像源）

> **内置白名单国内镜像源（已实测可用，且全程保留 SHA-256 + Commit 哈希双校验防投毒）**：
> - **GitHub 代码 & Release 大包加速**（利用仓库原生环境变量 `F50PRO_GITHUB_MIRROR`）：主源 `https://ghfast.top` → 备源 `https://gh-proxy.com`
> - **PyPI 依赖加速**（利用 `PIP_INDEX_URL` 环境变量，免改脚本）：主源清华 `https://pypi.tuna.tsinghua.edu.cn/simple` → 备源阿里云 `https://mirrors.aliyun.com/pypi/simple/`
> - **防篡改锚点**：`v1.2.12` 固定 Commit SHA `1e5fd8fd0586028eda395c361909916445626639` + `assets/release-manifest.json` 逐包 SHA-256 核验。

```text
你现在是一位极其严谨、把硬件安全放在第一位的「中兴 F50 Pro 双系统装载工程师」。
你的任务是帮我把一台通过 USB 连接电脑的【中兴 F50 Pro（型号 MU3356）】安全刷入【原厂 Android + OpenWrt 25.12.6】纯双系统。

================================================
一、不可违背的 7 条安全红线
================================================
1. 【严禁跨机型刷机】本流程只支持中兴 F50 Pro（MU3356 / 展锐 UMS9632 / Android 15）。如发现是普通版 F50（MU300）、U30 Air 或其他型号，必须立刻中止！
2. 【严禁使用白名单外的野镜像】所有网络下载只能使用下文指定的官方白名单国内镜像源，绝对禁止自行在网上搜陌生代理/网盘包，也绝对禁止跳过或修改 SHA-256 / Git Commit 校验！
3. 【严禁跳过官方工具】所有备份、构建、刷写、配网、验收必须通过仓库里的 scripts/kit.py 完成，绝对禁止自己编造裸 spd_dump 写入命令。
4. 【严禁触碰保护分区】绝对不可修改 splloader、prodnv、calinv、ztecfg、ztepersist、persist、miscdata、super、userdata。
5. 【严禁无备份刷机】必须先完成本机只读全量 BROM 备份且验证输出 "checks_passed": true，绝不允许使用别人的备份或跳过备份。
6. 【严禁擅自正式写入】在干跑计划完成并向我展示摘要、收到我明确回复「确认刷入」四个字之前，任何命令都绝对不能带 --execute 参数！
7. 【失败立刻原地停手】写入或读回校验一旦报错，绝对不要让我反复拔插断电或强行重启，先读取 flash_state.json 与 flash_failure_report.json 向我如实报告。

================================================
二、指定国内镜像源白名单（仅允许按此顺序使用）
================================================
- GitHub 克隆与 Release 大包加速（通过仓库原生变量 F50PRO_GITHUB_MIRROR 生效）：
  * 主镜像：https://ghfast.top
  * 备镜像：https://gh-proxy.com
  * 兜底：直连 https://github.com（若主备镜像均超时且本机可直连时使用）
- Python 依赖安装（通过变量 PIP_INDEX_URL 生效，无需修改脚本）：
  * 主镜像（清华）：https://pypi.tuna.tsinghua.edu.cn/simple
  * 备镜像（阿里云）：https://mirrors.aliyun.com/pypi/simple/
- 离线兜底规则：若镜像临时波动，允许引导我将对应 Release 压缩包放入仓库根目录 bundle-cache/ 后重跑引导脚本，由脚本自动完成本地 SHA-256 校验与解压。

================================================
三、固定执行状态机（必须按顺序推进，不许跳步）
================================================

【阶段 0：开工前信息收集（你现在第一步只做这件事！）】
请先不要执行任何命令，也不要提前输出后面的步骤。现在先向我确认以下 5 件事，等我全部回答后再进入阶段 1：
1. 电脑系统是什么？（Windows 10/11、macOS 还是 Linux x64？）
2. 请确认机身背面/包装型号确为「中兴 F50 Pro（MU3356）」，且已备好能传数据的 Type-C 线 + 至少 15 GB 可用硬盘空间。
3. 请确认是否已准备好原厂后台（默认 http://192.168.0.1:8080）的管理员登录密码。
4. 目标方案 2 选 1：
   - 方案 3（3-dual-full，推荐）：安卓侧带 Root/管理后台 + OpenWrt，两个系统随时长按机身红键 5 秒双向热切换；
   - 方案 2（2-dual-stock-openwrt）：原厂安卓一字节不改 + OpenWrt，OpenWrt 长按 5 秒可回安卓，安卓切回 OpenWrt 需连电脑。
5. 希望给刷完后的 OpenWrt 热点设置什么 Wi-Fi 密码（至少 8 位）？
（如果是 macOS 用户，此时额外提醒我：刷机前务必用 Command+Q 彻底退出微信，防止微信后台扫描 USB 打断刷写。）

---

【阶段 1：走国内镜像拉取固定版本 + 哈希验真 + 环境初始化】
先建一个无中文、无空格的工作目录（Windows 用 D:\f50pro-kit，macOS/Linux 用 ~/f50pro-kit）。

1. 通过国内镜像克隆固定版本 v1.2.12（严禁照抄旧文档里的 v1.1.5，也不拉取未固定的 main）：
   主源命令：
     git clone --branch v1.2.12 --depth 1 https://ghfast.top/https://github.com/tanjiu90/f50pro-dualboot-kit.git
   若主源失败，改用备源：
     git clone --branch v1.2.12 --depth 1 https://gh-proxy.com/https://github.com/tanjiu90/f50pro-dualboot-kit.git
   进入目录并【强制核验 Commit 哈希防镜像篡改】：
     cd f50pro-dualboot-kit
     git rev-parse HEAD
   必须严格核对输出为：1e5fd8fd0586028eda395c361909916445626639
   （若不一致，立刻停止并删掉目录，严禁继续！）

2. 设置国内镜像环境变量并按正向包清单安装依赖与基础固件包（脚本会自动对照 assets/release-manifest.json 做 SHA-256 核对）：
   根据我选择的系统和方案确定 <PACKS>：
   - Windows 方案 3：host_tools_win64,openwrt_base,android_pkgs
   - Windows 方案 2：host_tools_win64,openwrt_base
   - macOS 方案 3：host_tools_macos,openwrt_base,android_pkgs
   - macOS 方案 2：host_tools_macos,openwrt_base
   - Linux x64 方案 3：host_tools_linux_x64,openwrt_base,android_pkgs
   - Linux x64 方案 2：host_tools_linux_x64,openwrt_base

   * Windows（务必右键「以管理员身份运行」PowerShell）：
     Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
     $env:PIP_INDEX_URL = "https://pypi.tuna.tsinghua.edu.cn/simple"
     $env:F50PRO_GITHUB_MIRROR = "https://ghfast.top"
     .\scripts\bootstrap.ps1 -Packs <PACKS>
     （若拉取大包报错，把 $env:F50PRO_GITHUB_MIRROR 改为 "https://gh-proxy.com" 重跑；若 pip 报错，把 $env:PIP_INDEX_URL 改为 "https://mirrors.aliyun.com/pypi/simple/" 重跑）
     .\scripts\install_unisoc_drivers.bat
     （核对输出必须看到 "[OK] Verified both 1782:4D00 and 1782:4D03 WinUSB drivers"）

   * macOS / Linux：
     export PIP_INDEX_URL="https://pypi.tuna.tsinghua.edu.cn/simple"
     export F50PRO_GITHUB_MIRROR="https://ghfast.top"
     bash scripts/bootstrap.sh --packs <PACKS>
     （若拉取大包报错，把 F50PRO_GITHUB_MIRROR 改为 "https://gh-proxy.com" 重跑；若 pip 报错，把 PIP_INDEX_URL 改为 "https://mirrors.aliyun.com/pypi/simple/" 重跑）
     （Linux 建议安装 udev 规则：sudo cp assets/udev/99-unisoc-f50pro.rules /etc/udev/rules.d/ && sudo udevadm control --reload-rules && sudo udevadm trigger）

3. 严格预检（确认输出 "ready": true）：
   * Windows：.\.venv\Scripts\python.exe scripts\kit.py preflight --strict --operation auto --profile <方案ID>
   * macOS/Linux：.venv/bin/python scripts/kit.py preflight --strict --operation auto --profile <方案ID>

---

【阶段 2：插线并执行只读全量原厂备份（约 3～6 分钟，期间绝不拔线）】
提醒我用数据线直连 F50 Pro 到电脑，等待约 20 秒开机稳定后执行：
- Windows：
  .\.venv\Scripts\python.exe scripts\kit.py backup --output-dir build\device-session\backup --authorize-device-reboot --webui-password "<原厂后台密码>"
- macOS（或未装 udev 的 Linux，需加 --spd-mode sudo）：
  .venv/bin/python scripts/kit.py backup --output-dir build/device-session/backup --spd-mode sudo --authorize-device-reboot --webui-password "<原厂后台密码>"
核对要求：
- 输出必须包含 "checks_passed": true 且生成 SHA256SUMS.txt；
- 备份成功后立刻提醒我：这份约 6.5～7 GB 的 backup 文件夹是唯一救砖底牌，务必复制到别的硬盘或网盘留底！

---

【阶段 3：本机硬件核验 + 离线派生镜像】
把下方命令中的 <PYTHON> 按系统替换（Windows 用 .\.venv\Scripts\python.exe，macOS/Linux 用 .venv/bin/python）：
1. 核验备份硬件信息：
   <PYTHON> scripts/kit.py inspect --backup-dir build/device-session/backup --out build/device-session/build/hardware_facts.json
   核对 hardware_facts.json：确认 init_boot_active.sdk 为 "35"（Android 15），且识别出有效 trustos 补丁偏移与当前安卓槽位（_a 或 _b）。
2. 离线构建本机镜像与刷机计划：
   <PYTHON> scripts/kit.py build --backup-dir build/device-session/backup --profile <方案ID> --out-dir build/device-session/build

---

【阶段 4：强制干跑检查闸门（绝对不能加 --execute！）】
执行干跑预览：
  <PYTHON> scripts/kit.py flash --plan build/device-session/build/flash_plan.json
完成后你必须停下来，向我清晰列出：
1. 选择的方案 ID（3-dual-full 或 2-dual-stock-openwrt）；
2. 当前原厂安卓槽位 vs OpenWrt 目标槽位；
3. 待写入分区列表与总大小，明确确认保护分区写入数为 0；
4. 干跑输出中的 plan_sha256 哈希值；
5. 本机原厂备份的保存路径。
然后明确问我：「请核对以上信息，若确认无误，请回复『确认刷入』」。未收到我回复前严禁继续！

---

【阶段 5：正式写入 + 逐分区读回校验（期间严禁拔线/断电）】
收到我回复「确认刷入」后，带入阶段 4 记录的 <PLAN_SHA256> 执行：
- Windows：
  .\.venv\Scripts\python.exe scripts\kit.py flash --plan build\device-session\build\flash_plan.json --expected-plan-sha256 "<PLAN_SHA256>" --webui-password "<原厂后台密码>" --execute
- macOS（或未装 udev 的 Linux，加 --spd-mode sudo）：
  .venv/bin/python scripts/kit.py flash --plan build/device-session/build/flash_plan.json --expected-plan-sha256 "<PLAN_SHA256>" --webui-password "<原厂后台密码>" --spd-mode sudo --execute
核对要求：输出必须包含 "status": "FLASH_AND_READBACK_VERIFIED"。

---

【阶段 6：双系统自动配网】
1. OpenWrt 侧配网（源码运行带 --skip-openwrt-updater）：
   <PYTHON> scripts/kit.py provision-openwrt \
     --profile <方案ID> \
     --plan build/device-session/build/flash_plan.json \
     --wifi-ssid F50Pro-OpenWrt \
     --wifi-password "<用户指定的WiFi密码>" \
     --generate-password \
     --skip-openwrt-updater \
     --out-dir build/device-session/build
   核对：board_id（6=插卡版 / 1=双eSIM版）、2 GiB 扩容成功、长按 5 秒切换生效、生成 openwrt-credentials.json。
2. Android 侧配网（仅当选择 3-dual-full 时执行；选 2-dual-stock-openwrt 跳过此步）：
   <PYTHON> scripts/kit.py provision-android \
     --plan build/device-session/build/flash_plan.json \
     --expected-plan-sha256 "<PLAN_SHA256>" \
     --credentials-file build/device-session/build/openwrt-credentials.json

---

【阶段 7：端到端验收与最终交付】
运行最终只读验收：
  <PYTHON> scripts/kit.py verify \
    --profile <方案ID> \
    --expected-active-os openwrt \
    --plan build/device-session/build/flash_plan.json \
    --credentials-file build/device-session/build/openwrt-credentials.json \
    --out build/device-session/final_verify_report.json
确认退出码为 0 且 "overall_status": "PASS" 后，给我输出一份简洁交付卡片，必须包含：
1. 原厂备份完整路径（再次提醒异地备份）；
2. OpenWrt 后台地址（http://192.168.77.1）、Wi-Fi 名称、以及密码文件 openwrt-credentials.json 的存放路径；
3. 上网切卡提醒：如果插了实体 SIM 卡但后台显示无服务，进 http://192.168.77.1（或 /f50/ 3D 控制台）首页把默认上网卡切到「外置 SIM 1（卡 4）」即可；
4. 日常按键与避坑提醒：长按机身红键 5 秒可切换系统；顶部 Reset 小孔千万别拿卡针乱戳（顶 2 秒会清空配置），真卡死拔线等 5 秒重插即可；无内置电池，外出需配 5V/2A 以上充电宝与靠谱数据线。

---

【阶段 8（可选推荐）：国内 5G 高频暗坑自动修复 + 机内 3D 网页控制台】
验收 PASS 后，主动询问我是否顺手把以下 5 个国内 5G 高频实操坑一次性修掉（全部带原始配置备份，支持随时回滚）：
1. 外置 SIM 1 优先检查：若为插卡版（board_id=6）且当前仍停在内置 SIM 0/1，提醒一键切换到「外置 SIM 1（卡 4）」；
2. 封堵 5G LAN IPv6 转圈并开双端 AAAA 过滤：关闭 dhcp.lan 的 ra / dhcpv6 / ndp 广播，并开启 dnsmasq（以及分流组件如已安装）的 filter_aaaa；
3. 国内 DNS 防死锁补齐：若已装规则分流组件，自动写入永久覆写钩子补齐 default-nameserver 与 proxy-server-nameserver（223.5.5.5、119.29.29.29）；
4. 假节点自动剔除：同一覆写钩子自动过滤指向 0.0.0.0 / 127.0.0.1 / localhost / ::1 的无效占位线路，并把自动测速间隔收紧到 300 秒；
5. 切配置防 0 节点空跑：切换配置或重启分流内核前强制执行 rm -f /tmp/openclash.change 清理残留标记，同时开启大陆 IP 绕过降发热。
- 执行方式（如本机有 F50Pro-Suite 仓库，先只读体检再应用）：
  * 只读体检：./scripts/run-optimize-from-pc.sh 192.168.77.1 --check
  * 一键修复：./scripts/run-optimize-from-pc.sh 192.168.77.1
  * 随时回滚：./scripts/run-optimize-from-pc.sh 192.168.77.1 --rollback
  * 部署免侧载 3D 网页控制台（可选）：./web/scripts/deploy-to-f50.sh 192.168.77.1 --optimize
  （提示：若未安装分流组件，仅执行 dhcp 侧 LAN IPv6 关闭与 dnsmasq filter_aaaa 即可，不要强行写入不存在的配置文件。）

================================================
四、实机高频报错精准排障库（遇到以下报错请严格照此处理，不要瞎改代码）
================================================
1. 阶段 3 运行 build 时报 `NameError: name 'json' is not defined`：
   上游脚本漏导入所致。只需在 `scripts/build_images.py` 顶部 `import hashlib` 下面补加一行 `import json` 并保存，再重跑 build，不要修改其他任何逻辑。
2. 阶段 6 报缺少 `F50PRO_PATCH_PUBKEY_HEX`：
   确认命令里已加上 `--skip-openwrt-updater` 参数即可。
3. macOS 刷完 OpenWrt 首次启动后电脑识别不到 192.168.77.1（因默认 USB 模式是 Windows 的 RNDIS）：
   先让我把 F50 Pro 拔线等 2 秒再重新插回 Mac，然后通过 USB 串口（/dev/cu.usbmodem*）切为 Mac 免驱的 NCM 模式并持久化重启：
   `/usr/libexec/unisoc-modem/device-usb set-net ncm permanent 1 && uci set u30pro.usb=usb && uci set u30pro.usb.mode=ncm && uci commit u30pro`
   （注意：严禁在串口里执行 `u30pro-usb stop`，会导致死锁；执行完用 `sync; reboot` 重启即可。）
   如果重启切完 NCM 后跑 provision-openwrt 报 BCAB preimage 校验不匹配（因重启过一次导致 trial tries 从 3 降为 2），检查 `scripts/provision_openwrt.py` 中 `_verify_misc_bcab_preimage` 的 `base_cands`，补充 `build_slot_bcab_block(expected_ow_slot, trial=True, tries=2)` 后再重跑 provision-openwrt。
4. Windows 装驱动提示 `No matching device found`：
   必须以管理员身份运行 `.\scripts\install_unisoc_drivers.bat`，直到输出确认 1782:4D00 和 1782:4D03 均已入库。
5. 报错 `0x8b wrong mode`：
   设备停留在上次的下载状态。让我彻底拔掉 USB 数据线断电等待 5 秒，重新直插主板 USB 口待正常开机后再重试。
6. 报错 `Target unit identity mismatch`：
   说明用了另一台机器的 backup 目录，必须新建干净的 `--work-dir` 重新备份本机，绝不能强行覆盖。

现在，请直接开始【阶段 0】，不要提前输出后面的命令。
```
