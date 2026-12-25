/* F50 Pro Android Native Enhancement Bridge (runs after index.html boot) */
(function () {
  "use strict";
  const Native = window.F50Native || null;
  window.__f50DemoMode = false;
  window.__f50IsAndroidApp = true;

  // Sync persisted mirror from native SharedPreferences into web preferences
  try {
    if (Native && typeof Native.getUpdateMirror === "function") {
      const nativeMirror = String(Native.getUpdateMirror() || "");
      if (nativeMirror && !app.updateMirror) {
        app.updateMirror = nativeMirror;
        savePrefs();
      } else if (app.updateMirror && !nativeMirror && typeof Native.setUpdateMirror === "function") {
        Native.setUpdateMirror(app.updateMirror);
      }
    }
  } catch (_) {}

  // Native 3-way CORS-free update checker via LocalF50ProxyServer /__check_update__
  window.__f50NativeCheckUpdate = async function (mirrorPrefix, currentVersion) {
    const resp = await fetch("/__check_update__", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        mirror: String(mirrorPrefix || ""),
        currentVersion: String(currentVersion || "1.9.0"),
      }),
    });
    if (!resp.ok) {
      throw new Error(`HTTP ${resp.status}`);
    }
    return await resp.json();
  };

  function haptic(kind) {
    try { if (Native && typeof Native.haptic === "function") Native.haptic(kind || "light"); } catch (_) {}
  }

  // 1. Ensure Android always has a concrete router host (defaults to 192.168.77.1)
  if (!app.host || !String(app.host).trim()) {
    app.host = "192.168.77.1";
    savePrefs();
  }

  // 2. Sync Light/Dark Theme -> Android Status Bar & Navigation Bar icons
  const origApplyTheme = applyTheme;
  applyTheme = function () {
    origApplyTheme();
    try {
      const isDark = document.documentElement.getAttribute("data-theme") === "dark";
      if (Native && typeof Native.setSystemBarTheme === "function") {
        Native.setSystemBarTheme(isDark);
      }
    } catch (_) {}
  };
  applyTheme();

  // 3. Native Clipboard integration (works reliably on Android 10-15 WebViews)
  const origCopyText = copyText;
  copyText = async function (str, okMsg) {
    try {
      if (Native && typeof Native.copyToClipboard === "function" && Native.copyToClipboard(String(str ?? ""))) {
        haptic("light");
        showToast(okMsg || "已复制到剪贴板", "ok");
        return;
      }
    } catch (_) {}
    return origCopyText(str, okMsg);
  };

  // 4. Demo Preview Mode (lets users explore the full 3D interface even when away from F50 Pro)
  let savedRealState = null;

  function makeDemoSnapshot() {
    return {
      profile: "f50Pro",
      caps: { keys: true, dash: true, repeater: true, dualBoot: true, addons: true, openclash: true },
      model: "ZTE F50 Pro",
      openwrtRelease: "OpenWrt 24.10 · 演示",
      kernel: "OpenWrt 6.6",
      uptimeSeconds: 186420,
      socTempC: 39.6,
      modemTempC: 37.1,
      memTotalMB: 3824,
      memAvailMB: 2740,
      storageTotalMB: 2048,
      storageUsedMB: 286,
      cellularOnline: true,
      wanIPv4: "10.168.52.18",
      wanIPv6: "",
      operatorName: "中国联通",
      networkType: "5G SA",
      band: "n78",
      bandwidthMHz: 100,
      pci: 312,
      rsrp: -72.4,
      rsrq: -10.2,
      sinr: 22.8,
      qosDownMbps: 1000,
      qosUpMbps: 100,
      downBps: 18450000,
      upBps: 3120000,
      todayUsedBytes: 1288490188,
      monthUsedBytes: 18683109376,
      weeklyGB: [1.42, 2.86, 1.95, 3.64, 2.18, 4.12, 1.20],
      apSSID: "F50Pro-OpenWrt",
      apPassword: "demo-preview-password",
      apBand: "5GHz",
      apChannel: "149",
      apClients: [
        { host: "My-Android", ip: "192.168.77.108", mac: "A2:31:5C:**:**:18" },
        { host: "MacBook-Pro", ip: "192.168.77.121", mac: "F4:D4:88:**:**:09" },
      ],
      wifiLED: "yellow",
      wifiLEDEffect: "solid",
      netLED: "purple",
      netLEDEffect: "solid",
      openClashRunning: true,
      proxyMode: "rule",
      mihomoPort: 9090,
      mihomoSecret: "",
      mihomoVersion: "v1.19.34",
      subscriptions: [
        { sectionId: "demo_sub_1", name: "主力分流规则（演示）", address: "https://example.invalid/demo-subscription.yaml" },
      ],
      activeCard: 4,
      simCards: [
        { cardId: 0, channel: "A", label: "内置 SIM 1", isExternal: false, isValid: true, isActive: false, operatorName: "内置 eSIM 1" },
        { cardId: 1, channel: "B", label: "内置 SIM 2", isExternal: false, isValid: true, isActive: false, operatorName: "内置 eSIM 2" },
        { cardId: 3, channel: "A", label: "外置 SIM 2", isExternal: true, isValid: false, isActive: false, operatorName: "未插卡" },
        { cardId: 4, channel: "B", label: "外置 SIM 1", isExternal: true, isValid: true, isActive: true, operatorName: "中国联通 5G" },
      ],
      routeMode: "cell_first",
      repeaterConnected: false,
      repeaterSSID: "",
      repeaterIP: "",
      networkAudit: {
        available: true,
        lanIPv6Disabled: true,
        aaaaFiltered: true,
        lowHeatSpeedEnabled: true,
        autoUpdateEnabled: true,
        overwriteHookInstalled: true,
        changeMarkerClear: true,
        dnsmasqSection: "cfg01411c",
        items: [
          { id: "sim", title: "外置实体 SIM 1 优先状态", detail: "当前使用卡 4（外置 SIM 1），5G SA 满格在线", passed: true },
          { id: "ipv6", title: "封堵 5G LAN IPv6 泄露（防手机转圈）", detail: "已关闭 LAN RA / DHCPv6 / NDP 广播", passed: true },
          { id: "aaaa", title: "双端开启 AAAA DNS 过滤", detail: "dnsmasq 与 OpenClash 均已开启 AAAA 过滤", passed: true },
          { id: "speed", title: "大陆 IP 绕过降发热 + 提速与定时更新", detail: "china_ip_route / 嗅探 / TCP 并发 / 统一延迟 / 定时更新已全开", passed: true },
          { id: "hook", title: "国内 DNS（223.5.5.5/119.29.29.29）与 0.0.0.0 假节点覆写钩子", detail: "永久覆写钩子已安装（防 5G DNS 死锁 + 剔除假节点）", passed: true },
          { id: "marker", title: "OpenClash 切配置状态标记（/tmp/openclash.change）", detail: "无残留状态标记，切换配置可正常生效", passed: true },
        ],
        passedCount: 6,
        issueCount: 0,
      },
    };
  }

  function enterDemoMode() {
    if (!window.__f50DemoMode) {
      savedRealState = {
        mode: app.mode,
        snap: JSON.parse(JSON.stringify(app.snap)),
        proxyGroups: app.proxyGroups,
        proxyNodes: app.proxyNodes,
        selectedGroup: app.selectedGroup,
        sms: app.sms,
        addons: app.addons,
      };
    }
    window.__f50DemoMode = true;
    app.mode = "live";
    app.snap = makeDemoSnapshot();
    app.proxyGroups = [
      { name: "出口选择", type: "Selector", now: "日本专线-01", all: ["♻️ 自动测速", "日本专线-01", "新加坡低延迟-02", "香港直连-01", "美国硅谷-03", "DIRECT"] },
      { name: "AI 服务", type: "Selector", now: "美国硅谷-03", all: ["美国硅谷-03", "日本专线-01", "新加坡低延迟-02"] },
    ];
    app.proxyNodes = {
      "♻️ 自动测速": { name: "♻️ 自动测速", type: "URLTest", delayMs: 68 },
      "日本专线-01": { name: "日本专线-01", type: "VLESS", delayMs: 68 },
      "新加坡低延迟-02": { name: "新加坡低延迟-02", type: "Trojan", delayMs: 92 },
      "香港直连-01": { name: "香港直连-01", type: "Shadowsocks", delayMs: 44 },
      "美国硅谷-03": { name: "美国硅谷-03", type: "VLESS", delayMs: 148 },
      "DIRECT": { name: "DIRECT", type: "Direct", delayMs: 12 },
    };
    app.selectedGroup = "出口选择";
    app.sms = [
      { id: "demo-1", sender: "10010", body: "【中国联通】您的 5G 流量卡当前验证码为 839204，5 分钟内有效。", dateText: "刚刚", unread: true },
      { id: "demo-2", sender: "10010", body: "本月 5G 通用流量已用 17.4 GB，剩余 82.6 GB。", dateText: "昨天 18:20", unread: false },
    ];
    app.addons = [
      { id: "cellular-core", name: "蜂窝基带拨号与多卡核心", version: "1.0.20", description: "5G/LTE 基带 AT 多路复用与多卡切换", enabled: true, protectedUI: true },
      { id: "keys-led", name: "实体按键与双 RGB 灯效引擎", version: "1.0.12", description: "右侧红键操作与双灯状态联动", enabled: true, protectedUI: false },
      { id: "repeater", name: "Wi-Fi 中继与 25 秒防失联", version: "1.0.15", description: "并发 AP+STA 与热切换守护", enabled: true, protectedUI: false },
    ];
    closeModal("modal-connect");
    renderAll();
    updateAndroidUiDecor();
    drawWaveFrame(0);
    haptic("medium");
    showToast("已进入离线 3D 演示模式（点击顶部横幅可随时退出）", "ok");
  }

  function exitDemoMode() {
    if (!window.__f50DemoMode) return;
    window.__f50DemoMode = false;
    if (savedRealState) {
      app.mode = savedRealState.mode === "live" ? "reconnecting" : savedRealState.mode;
      app.snap = savedRealState.snap || makeEmptySnapshot();
      app.proxyGroups = savedRealState.proxyGroups || [];
      app.proxyNodes = savedRealState.proxyNodes || {};
      app.selectedGroup = savedRealState.selectedGroup || "";
      app.sms = savedRealState.sms || [];
      app.addons = savedRealState.addons || [];
      savedRealState = null;
    } else {
      app.mode = "reconnecting";
      app.snap = makeEmptySnapshot();
    }
    renderAll();
    updateAndroidUiDecor();
    drawWaveFrame(0);
    haptic("light");
    showToast("已退出离线演示，正在尝试连接真实路由器");
    pollOnce(false);
  }

  // Pause background live polling while demo mode is active
  const origPollOnce = pollOnce;
  pollOnce = async function (fast = true) {
    if (window.__f50DemoMode) return;
    return origPollOnce(fast);
  };

  // Make interactive taps in demo mode feel alive locally
  const origToggleOpenClash = toggleOpenClash;
  function demoToggleOpenClash() {
    app.snap.openClashRunning = !app.snap.openClashRunning;
    app.snap.netLED = app.snap.openClashRunning ? "purple" : "green";
    renderAll();
    updateAndroidUiDecor();
    haptic("medium");
    showToast(app.snap.openClashRunning ? "演示：已开启智能分流（信号紫灯）" : "演示：已切回原生直连（信号绿灯）", "ok");
  }
  toggleOpenClash = async function () {
    if (window.__f50DemoMode) { demoToggleOpenClash(); return; }
    return origToggleOpenClash();
  };
  ["tile-proxy", "sw-oc-main"].forEach((id) => {
    const el = $(id);
    if (el) el.addEventListener("click", (e) => {
      if (window.__f50DemoMode) { e.stopImmediatePropagation(); demoToggleOpenClash(); }
    }, true);
  });

  const origSelectNode = selectNode;
  selectNode = async function (groupName, nodeName) {
    if (window.__f50DemoMode) {
      const g = app.proxyGroups.find((x) => x.name === groupName);
      if (g) g.now = nodeName;
      renderAll();
      updateAndroidUiDecor();
      haptic("light");
      showToast(`演示：已切换至「${nodeName}」`, "ok");
      return;
    }
    return origSelectNode(groupName, nodeName);
  };

  const origSetProxyMode = setProxyMode;
  setProxyMode = async function (pmode) {
    if (window.__f50DemoMode) {
      app.snap.proxyMode = pmode;
      renderAll();
      updateAndroidUiDecor();
      haptic("light");
      showToast(`演示：已切换为「${PMODE_LABEL[pmode] || pmode}」`, "ok");
      return;
    }
    return origSetProxyMode(pmode);
  };

  const origSwitchSim = switchSim;
  switchSim = async function (cardId) {
    if (window.__f50DemoMode) {
      app.snap.activeCard = cardId;
      app.snap.simCards = app.snap.simCards.map((c) => Object.assign({}, c, { isActive: c.cardId === cardId }));
      renderAll();
      updateAndroidUiDecor();
      haptic("medium");
      showToast(`演示：已切换至卡 ${cardId}`, "ok");
      return;
    }
    return origSwitchSim(cardId);
  };

  const origApplyOpt = applyNetworkOptimizations;
  applyNetworkOptimizations = async function () {
    if (window.__f50DemoMode) {
      if (app.snap.networkAudit && Array.isArray(app.snap.networkAudit.items)) {
        app.snap.networkAudit.items.forEach((it) => { it.passed = true; });
        app.snap.networkAudit.passedCount = app.snap.networkAudit.items.length;
        app.snap.networkAudit.issueCount = 0;
      }
      renderAll();
      updateAndroidUiDecor();
      haptic("medium");
      showToast("演示：全部 5G 暗坑已一键加固完成", "ok");
      return;
    }
    return origApplyOpt();
  };

  const origSelectFastest = selectFastestNode;
  selectFastestNode = async function () {
    if (window.__f50DemoMode) {
      await selectNode(app.selectedGroup || "出口选择", "香港直连-01");
      return;
    }
    return origSelectFastest();
  };

  const origTestGroup = testActiveGroupDelay;
  testActiveGroupDelay = async function () {
    if (window.__f50DemoMode) {
      haptic("light");
      showToast("演示：全组测速完成（最快 香港直连-01 · 44 ms）", "ok");
      return;
    }
    return origTestGroup();
  };

  const origPingSingle = pingSingleNode;
  pingSingleNode = async function (nodeName) {
    if (window.__f50DemoMode) {
      const d = (app.proxyNodes[nodeName] && app.proxyNodes[nodeName].delayMs) || 68;
      haptic("light");
      showToast(`演示：${nodeName} 延迟 ${d} ms`, "ok");
      return;
    }
    return origPingSingle(nodeName);
  };

  // 5. Inject Native Android UI Enhancements (QR Pairing, Demo Banner, Staged Config Card, Footer)
  function injectNativeControls() {
    // 5a. Connect modal: native QR camera + gallery buttons & demo toggle
    const connectSheet = document.querySelector("#modal-connect .modal-sheet");
    if (connectSheet && !$("android-qr-bar")) {
      const hostLbl = document.querySelector('label[for="inp-host"]');
      if (hostLbl) hostLbl.textContent = "路由器管理地址（F50 Pro 默认 192.168.77.1）";
      const hostInp = $("inp-host");
      if (hostInp) hostInp.placeholder = "192.168.77.1";
      const remSpan = document.querySelector("#chk-remember + span");
      if (remSpan) remSpan.textContent = "在本机安全记住密码（下次自动无感重连）";

      const qrBar = document.createElement("div");
      qrBar.id = "android-qr-bar";
      qrBar.style.cssText = "display:flex;gap:8px;margin-bottom:14px;";
      qrBar.innerHTML = `
        <button class="btn btn-primary" id="btn-android-scan-cam" type="button" style="flex:1;height:40px;font-size:13px;">📷 相机扫码配对</button>
        <button class="btn" id="btn-android-scan-gal" type="button" style="flex:1;height:40px;font-size:13px;">🖼️ 相册识图卡片</button>
      `;
      const modalHead = connectSheet.querySelector(".modal-head");
      if (modalHead && modalHead.nextSibling) {
        connectSheet.insertBefore(qrBar, modalHead.nextSibling);
      }

      const demoBtn = document.createElement("button");
      demoBtn.id = "btn-android-demo";
      demoBtn.type = "button";
      demoBtn.className = "btn btn-block";
      demoBtn.style.cssText = "margin-top:8px;";
      demoBtn.textContent = "先体验离线 3D 演示界面";
      const loginBtn = $("btn-do-login");
      if (loginBtn && loginBtn.parentNode) {
        loginBtn.parentNode.insertBefore(demoBtn, loginBtn.nextSibling);
      }

      $("btn-android-scan-cam").addEventListener("click", () => {
        haptic("light");
        if (Native && typeof Native.scanQrCamera === "function") Native.scanQrCamera();
        else showToast("当前环境不支持原生相机扫码", "err");
      });
      $("btn-android-scan-gal").addEventListener("click", () => {
        haptic("light");
        if (Native && typeof Native.scanQrGallery === "function") Native.scanQrGallery();
        else showToast("当前环境不支持相册识图", "err");
      });
      demoBtn.addEventListener("click", () => {
        if (window.__f50DemoMode) exitDemoMode();
        else enterDemoMode();
      });

      if (loginBtn) {
        loginBtn.addEventListener("click", () => {
          if (window.__f50DemoMode) {
            window.__f50DemoMode = false;
            savedRealState = null;
          }
          if ($("inp-host") && !$("inp-host").value.trim()) {
            $("inp-host").value = "192.168.77.1";
          }
        }, true);
      }
    }

    // 5b. Import modal: offline 5G fetch & stage button
    const impUrlPanel = $("imp-panel-url");
    if (impUrlPanel && !$("btn-android-stage-sub")) {
      const stageBtn = document.createElement("button");
      stageBtn.id = "btn-android-stage-sub";
      stageBtn.type = "button";
      stageBtn.className = "btn btn-block";
      stageBtn.style.cssText = "margin-top:8px;";
      stageBtn.textContent = "用手机网络离线拉取并暂存（断网/未连热点可用）";
      impUrlPanel.appendChild(stageBtn);
      stageBtn.addEventListener("click", stageSubscriptionOffline);
    }

    const impYamlPanel = $("imp-panel-yaml");
    if (impYamlPanel && !$("btn-android-stage-yaml")) {
      const stageYamlBtn = document.createElement("button");
      stageYamlBtn.id = "btn-android-stage-yaml";
      stageYamlBtn.type = "button";
      stageYamlBtn.className = "btn btn-block";
      stageYamlBtn.style.cssText = "margin-top:8px;";
      stageYamlBtn.textContent = "仅本地编译暂存（连上 F50 后一键推送）";
      const uploadBtn = $("btn-upload-yaml");
      if (uploadBtn && uploadBtn.parentNode) {
        uploadBtn.parentNode.insertBefore(stageYamlBtn, uploadBtn.nextSibling);
      }
      stageYamlBtn.addEventListener("click", stageLocalYamlOffline);
    }

    // 5c. Staged Config Banner container on Overview
    const overview = $("tab-overview");
    if (overview && !$("android-staged-banner")) {
      const stagedBox = document.createElement("div");
      stagedBox.id = "android-staged-banner";
      stagedBox.className = "banner info hidden";
      stagedBox.style.cssText = "margin-bottom:12px;cursor:default;";
      stagedBox.innerHTML = `
        <div style="min-width:0;flex:1;">
          <div class="banner-title" id="staged-title">待推送暂存配置</div>
          <div class="banner-sub" id="staged-sub">连上 F50 Pro 后点击右侧一键推送生效</div>
        </div>
        <div style="display:flex;gap:6px;flex-shrink:0;">
          <button class="btn btn-sm btn-primary" id="btn-staged-push" type="button">推送</button>
          <button class="btn btn-sm" id="btn-staged-clear" type="button">清</button>
        </div>
      `;
      const bento = overview.querySelector(".bento-grid");
      if (bento && bento.parentNode) bento.parentNode.insertBefore(stagedBox, bento);
      $("btn-staged-push").addEventListener("click", pushStagedConfigNow);
      $("btn-staged-clear").addEventListener("click", () => {
        if (Native && typeof Native.clearStagedConfig === "function") Native.clearStagedConfig();
        renderStagedBanner();
        showToast("已清除暂存配置");
      });
    }

    // 5d. Update Settings footer text & Android APK update buttons
    const footers = document.querySelectorAll("#tab-device .muted");
    if (footers.length) {
      const appVer = (Native && typeof Native.getAppVersionName === "function" && Native.getAppVersionName()) || "1.9.0";
      const last = footers[footers.length - 1];
      last.innerHTML = `F50 Pro Android v${appVer} · 3D 控制台原生伴侣版<br/>支持扫码免密配对、Magpie 镜像加速更新、5G 一键防坑自愈与手机 5G 离线暂存订阅 · 与中兴通讯官方无关`;
    }

    // 5d-2. Enhance Magpie Update Banner for Android APK direct download & link copy
    const dlBtn = $("btn-upd-download");
    if (dlBtn) {
      dlBtn.textContent = "镜像下载 APK";
    }
    const bannerRow = dlBtn && dlBtn.parentNode;
    if (bannerRow && !$("btn-upd-copy-apk")) {
      const copyApkBtn = document.createElement("button");
      copyApkBtn.id = "btn-upd-copy-apk";
      copyApkBtn.type = "button";
      copyApkBtn.className = "btn btn-sm";
      copyApkBtn.style.cssText = "flex:1;";
      copyApkBtn.textContent = "复制 APK 链接";
      bannerRow.insertBefore(copyApkBtn, dlBtn.nextSibling);
      copyApkBtn.addEventListener("click", () => {
        const url = (app.updateState && (app.updateState.downloadUrl || app.updateState.releaseUrl)) || "";
        if (!url) { showToast("请先检查更新获取下载地址", "err"); return; }
        copyText(url, "已复制镜像 APK 下载链接");
      });
    }
    if (typeof renderUpdateCard === "function") {
      renderUpdateCard();
    }

    // 5e. Native JSON preference export (replaces WebView blob download)
    const expBtn = $("btn-export-pref");
    if (expBtn && Native && typeof Native.shareJsonExport === "function") {
      expBtn.addEventListener("click", (e) => {
        e.stopImmediatePropagation();
        const payload = JSON.stringify({
          exportedAt: new Date().toISOString(),
          host: app.host || "192.168.77.1",
          username: app.username || "root",
          theme: app.theme || "auto",
          updateMirror: app.updateMirror || "",
          note: "已自动脱敏不含密码与会话令牌",
        }, null, 2);
        Native.shareJsonExport("f50pro-android-prefs.json", payload);
      }, true);
    }
  }

  function renderStagedBanner() {
    const box = $("android-staged-banner");
    if (!box) return;
    let staged = null;
    try {
      if (Native && typeof Native.getStagedConfigJson === "function") {
        const raw = Native.getStagedConfigJson();
        if (raw) staged = JSON.parse(raw);
      }
    } catch (_) {}
    if (!staged || !staged.yaml) {
      box.classList.add("hidden");
      return;
    }
    $("staged-title").textContent = `暂存配置待推送：${staged.name || "imported.yaml"}`;
    $("staged-sub").textContent = staged.summary || "连上 F50 Pro 后点击「推送」一键生效";
    box.classList.remove("hidden");
  }

  async function stageSubscriptionOffline() {
    const rawName = $("inp-sub-name").value.trim() || "f50pro-staged";
    const url = unwrapSubscriptionInput($("inp-sub-url").value);
    if (!/^https?:\/\//i.test(url)) {
      showToast("请输入有效的 http://、https:// 或标准规则源链接", "err");
      return;
    }
    const btn = $("btn-android-stage-sub");
    btn.disabled = true;
    btn.textContent = "正在通过手机网络拉取...";
    try {
      const resp = await fetch("/__remote_fetch__", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ url, ua: "clash.meta" }),
      });
      const data = await resp.json();
      if (!resp.ok || !data.ok) throw new Error(data.error || `HTTP ${resp.status}`);
      const rawBody = String(data.body || "");
      const { yaml, convertedNodes, removedFakeNodes } = convertInputToMihomoYAML(rawBody);
      if (!yaml) throw new Error("拉取到的内容不是有效 YAML 或节点订阅");
      const filename = sanitizeYamlFilename(rawName);
      const fakeSuffix = removedFakeNodes && removedFakeNodes.length ? ` · 已剔除 ${removedFakeNodes.length} 个假节点` : "";
      const summary = convertedNodes
        ? `已离线编译 ${convertedNodes.length} 条节点并补齐国内 DNS${fakeSuffix}（${Math.max(1, Math.round(yaml.length / 1024))} KB）`
        : `已离线拉取并加固国内 DNS${fakeSuffix}（${Math.max(1, Math.round(yaml.length / 1024))} KB）`;
      if (Native && typeof Native.saveStagedConfig === "function") {
        Native.saveStagedConfig(filename, yaml, summary);
      }
      closeModal("modal-import");
      renderStagedBanner();
      haptic("medium");
      showToast(`已离线暂存「${filename}」，连上 F50 后点推送即可`, "ok");
    } catch (e) {
      showToast("离线拉取失败：" + (e.message || e), "err");
    } finally {
      btn.disabled = false;
      btn.textContent = "用手机网络离线拉取并暂存（断网/未连热点可用）";
    }
  }

  function stageLocalYamlOffline() {
    const rawName = $("inp-yaml-name").value.trim() || "f50pro-staged";
    const rawInput = $("inp-yaml-text").value.trim();
    if (!rawInput || rawInput.length < 12) {
      showToast("请先选择文件或粘贴配置文本/节点链接", "err");
      return;
    }
    const { yaml, convertedNodes, removedFakeNodes } = convertInputToMihomoYAML(rawInput);
    if (!yaml) {
      showToast("未识别到有效 YAML 或标准协议配置链接", "err");
      return;
    }
    const filename = sanitizeYamlFilename(rawName);
    const fakeSuffix = removedFakeNodes && removedFakeNodes.length ? ` · 已剔除 ${removedFakeNodes.length} 个假节点` : "";
    const summary = convertedNodes
      ? `本地编译 ${convertedNodes.length} 条节点并补齐国内 DNS${fakeSuffix}（${Math.max(1, Math.round(yaml.length / 1024))} KB）`
      : `本地 YAML 已加固国内 DNS${fakeSuffix}（${Math.max(1, Math.round(yaml.length / 1024))} KB）`;
    if (Native && typeof Native.saveStagedConfig === "function") {
      Native.saveStagedConfig(filename, yaml, summary);
    }
    closeModal("modal-import");
    renderStagedBanner();
    haptic("medium");
    showToast(`已暂存「${filename}」，连上 F50 后可一键推送`, "ok");
  }

  async function pushStagedConfigNow() {
    if (window.__f50DemoMode) {
      showToast("请先退出离线演示并连接真实 F50 Pro", "err");
      return;
    }
    if (!requireLive()) return;
    let staged = null;
    try {
      staged = JSON.parse((Native && Native.getStagedConfigJson()) || "null");
    } catch (_) {}
    if (!staged || !staged.yaml) return;
    const filename = sanitizeYamlFilename(staged.name || "f50pro-staged");
    try {
      showToast(`正在清理状态标记并推送 ${filename} 到 OpenClash...`);
      if (typeof clearOpenClashChangeMarker === "function") await clearOpenClashChangeMarker();
      await ensureLuCISession();
      const fd = new FormData();
      fd.append("file", new Blob([staged.yaml], { type: "application/x-yaml" }), filename);
      const up = await fetch(`${luciOrigin()}/cgi-bin/luci/admin/services/openclash/upload_config`, {
        method: "POST",
        credentials: "include",
        body: fd,
      });
      if (up.status === 403) { app.luciAuthed = false; throw new Error("LuCI 会话失效，请重试"); }
      if (!up.ok) throw new Error(`上传失败 HTTP ${up.status}`);
      try { const j = await up.clone().json(); if (j && j.status === "error") throw new Error(j.message || "保存配置失败"); } catch (je) { if (je && je.message && !je.message.includes("JSON")) throw je; }
      const act = await fetch(`${luciOrigin()}/cgi-bin/luci/admin/services/openclash/action`, {
        method: "POST",
        credentials: "include",
        headers: { "Content-Type": "application/x-www-form-urlencoded" },
        body: new URLSearchParams({ action: "restart", config_file: filename }),
      });
      if (!act.ok) throw new Error(`重启生效失败 HTTP ${act.status}`);
      if (Native && typeof Native.clearStagedConfig === "function") Native.clearStagedConfig();
      renderStagedBanner();
      haptic("medium");
      showToast(`${filename} 已推送并激活，正在刷新策略组...`, "ok");
      setTimeout(() => { pollOnce(false); refreshMihomoProxies(); }, 3000);
    } catch (e) {
      showToast("推送失败：" + (e.message || e), "err");
    }
  }

  function updateAndroidUiDecor() {
    const demoBtn = $("btn-android-demo");
    if (demoBtn) {
      demoBtn.textContent = window.__f50DemoMode ? "退出离线演示 · 切回真实路由器" : "先体验离线 3D 演示界面";
    }
    const banner = $("context-banner");
    if (window.__f50DemoMode && banner) {
      banner.className = "banner info";
      $("conn-state").textContent = "离线演示";
      $("banner-title").textContent = "当前为离线 3D 演示模式";
      $("banner-sub").textContent = "可自由点按 3D 机身、切换主题与分流线路；点击退出或扫码连真机";
      $("banner-cta").textContent = "退出演示";
    }
    renderStagedBanner();
  }

  // Wrap renderAll so Android demo banner & staged banner always stay consistent
  const origRenderAll = renderAll;
  renderAll = function () {
    origRenderAll();
    updateAndroidUiDecor();
  };

  // Override banner click when in demo mode to exit cleanly
  const bannerEl = $("context-banner");
  if (bannerEl) {
    bannerEl.addEventListener("click", (e) => {
      if (window.__f50DemoMode) {
        e.stopImmediatePropagation();
        exitDemoMode();
      }
    }, true);
  }

  // 6. Native Callbacks (called by MainActivity from QR scanner / Intents / Back button)
  window.__f50OnPairingPayload = async function (host, password) {
    if (window.__f50DemoMode) {
      window.__f50DemoMode = false;
      savedRealState = null;
    }
    app.host = (host && String(host).trim()) ? String(host).trim() : "192.168.77.1";
    app.username = "root";
    app.password = String(password || "");
    app.rememberPass = true;
    app.sid = null;
    app.luciAuthed = false;
    savePrefs();
    $("inp-host").value = app.host;
    $("inp-user").value = app.username;
    $("inp-pass").value = app.password;
    $("chk-remember").checked = true;
    haptic("medium");
    showToast(`已识别配对信息（${app.host}），正在自动登录...`);
    try {
      await ubusLogin(5000);
      app.mode = "live";
      app.failStreak = 0;
      await fetchLiveSnapshot(false);
      closeModal("modal-connect");
      renderAll();
      drawWaveFrame(0);
      refreshMihomoProxies();
      loadSMS(false);
      loadAddons();
      showToast("扫码直连成功", "ok");
    } catch (e) {
      openModal("modal-connect");
      showToast("已填入密码，请确认已连入 F50 热点：" + (e.message || "连接超时"), "err");
    }
  };

  window.__f50OnWifiQr = function (ssid, pass) {
    if (pass) copyText(pass, `已识别 Wi-Fi「${ssid}」，密码已复制`);
    else showToast(`已识别开放 Wi-Fi「${ssid}」`, "ok");
  };

  window.__f50OnSharedText = function (rawText) {
    const txt = String(rawText || "").trim();
    if (!txt) return;
    openModal("modal-import");
    const isUrlLike = /^(https?:|sub:|clash:|clashmeta:|shadowrocket:)/i.test(txt) && !txt.includes("\n");
    const sub = isUrlLike ? "url" : "yaml";
    document.querySelectorAll("#import-sub-tabs .sub-tab").forEach((x) => x.classList.toggle("active", x.dataset.impsub === sub));
    $("imp-panel-url").classList.toggle("hidden", sub !== "url");
    $("imp-panel-yaml").classList.toggle("hidden", sub !== "yaml");
    if (isUrlLike) {
      $("inp-sub-url").value = txt;
      if (!$("inp-sub-name").value.trim()) $("inp-sub-name").value = "分享导入规则";
    } else {
      $("inp-yaml-text").value = txt;
      if (!$("inp-yaml-name").value.trim()) $("inp-yaml-name").value = "shared-config";
    }
    showToast("已接收分享的配置内容，可一键推送或离线暂存", "ok");
  };

  window.__f50HandleBack = function () {
    const openModals = document.querySelectorAll(".modal-overlay.open");
    if (openModals.length > 0) {
      openModals.forEach((m) => m.classList.remove("open"));
      if (typeof syncBodyModalLock === "function") syncBodyModalLock();
      return true;
    }
    if (app.activeTab && app.activeTab !== "overview") {
      const homeBtn = document.querySelector('.tab-btn[data-tab="overview"]');
      if (homeBtn) homeBtn.click();
      return true;
    }
    return false;
  };

  // 7. Light Haptic feedback on primary interactive elements
  document.addEventListener("click", (e) => {
    if (e.target && e.target.closest(".bento-tile, .tab-btn, .sys-pill, .icon-btn, .switch, #f50-3d-prism, #btn-3d-red, .sim-card, .node-card")) {
      haptic("light");
    }
  }, true);

  injectNativeControls();
  updateAndroidUiDecor();
})();
