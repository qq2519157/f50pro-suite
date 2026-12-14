package ing.yushu.f50pro.ui

import android.content.Context
import android.net.Uri
import androidx.compose.runtime.*
import ing.yushu.f50pro.data.F50ApiClient
import ing.yushu.f50pro.data.ImportedConfigKind
import ing.yushu.f50pro.data.ProxyConfigImporter
import ing.yushu.f50pro.model.*
import kotlinx.coroutines.*
import org.json.JSONObject

data class PairingPayload(val host: String, val password: String)

enum class ConnStatus { IDLE, CONNECTING, CONNECTED, RECONNECTING, DEMO, FAILED }

enum class ActiveSheet {
    NONE, CONNECT, PROXY, REPEATER, QUICK_TOOLS, SMART_IMPORT, DIAGNOSTICS, ADDONS, MANUAL, WEB_ADMIN
}

class F50State(private val context: Context, private val scope: CoroutineScope) {
    private val prefs = context.getSharedPreferences("f50pro_prefs", Context.MODE_PRIVATE)
    private val api = F50ApiClient()
    private var pollJob: Job? = null
    private var toastJob: Job? = null
    private var consecutiveFailures = 0

    var isAdvancedMode by mutableStateOf(false)
    var activeProTab by mutableStateOf(0) // 0总览 1代理 2网络 3短信 4系统

    var routerHost by mutableStateOf(prefs.getString("host", "192.168.77.1") ?: "192.168.77.1")
    var routerPassword by mutableStateOf(prefs.getString("password", "") ?: "")
    var connStatus by mutableStateOf(if (routerPassword.isEmpty()) ConnStatus.DEMO else ConnStatus.IDLE)
    var connError by mutableStateOf<String?>(null)

    var snapshot by mutableStateOf(if (routerPassword.isEmpty()) DeviceSnapshot.demoPreview(DeviceProfile.F50_PRO) else DeviceSnapshot.disconnectedPlaceholder())
    var demoProfile by mutableStateOf(DeviceProfile.F50_PRO)

    val connectedBadgeText: String
        get() = when (connStatus) {
            ConnStatus.CONNECTED -> snapshot.deviceProfile.badgeText
            ConnStatus.CONNECTING -> "连接中"
            ConnStatus.RECONNECTING -> "断开·重连中"
            ConnStatus.DEMO -> "演示·${snapshot.deviceProfile.shortName}"
            else -> "未连接"
        }

    val sshOptimizeCommand: String
        get() = "ssh root@$routerHost 'sh -s' < scripts/f50pro-net-optimize.sh"

    val sshAuditCommand: String
        get() = "ssh root@$routerHost 'sh -s -- --check' < scripts/f50pro-net-optimize.sh"

    val isLiveOrDemo: Boolean get() = connStatus == ConnStatus.CONNECTED || connStatus == ConnStatus.DEMO
    var monthlyQuotaGb by mutableStateOf(prefs.getFloat("quota_gb", 100f).toDouble())
    var stagedConfig by mutableStateOf<StagedConfig?>(loadStaged())

    var proxyGroups by mutableStateOf<List<ProxyGroup>>(demoGroups())
    var proxyNodes by mutableStateOf<Map<String, ProxyNode>>(demoNodes())
    var selectedGroup by mutableStateOf("🚀 节点选择")
    var isTestingDelay by mutableStateOf(false)
    var selectedSpeedTestTarget by mutableStateOf(SpeedTestTarget.YOUTUBE)
    var siteProbeResults by mutableStateOf(SpeedTestTarget.siteProbeTargets.map { SiteProbeResult(it) })
    var isProbingSites by mutableStateOf(false)
    var subscriptionQuota by mutableStateOf<SubscriptionQuota?>(null)

    var scannedWifi by mutableStateOf<List<ScannedWifi>>(emptyList())
    var isScanningWifi by mutableStateOf(false)

    var smsList by mutableStateOf<List<SmsMessage>>(demoSms())
    var addons by mutableStateOf<List<AddonItem>>(demoAddons())
    var firmware by mutableStateOf(FirmwareInfo())
    var isCheckingFw by mutableStateOf(false)

    var diagSteps by mutableStateOf<List<DiagStep>>(emptyList())
    var isRunningDiag by mutableStateOf(false)

    var activeSheet by mutableStateOf(ActiveSheet.NONE)
    var webAdminStartPortal by mutableStateOf(0) // 0=OpenWrt LuCI, 1=OpenClash MetaCubeXD

    fun openWebAdmin(portal: Int = 0) {
        webAdminStartPortal = portal
        activeSheet = ActiveSheet.WEB_ADMIN
    }

    suspend fun fetchLuciCookieForWeb(): String? {
        if (routerPassword.isBlank()) return null
        api.configure(routerHost, routerPassword)
        return runCatching { api.fetchLuciCookieHeader() }.getOrNull()
    }
    var incomingImportText by mutableStateOf("")
    var isBusy by mutableStateOf(false)
    var toastText by mutableStateOf<String?>(null)
    var toastError by mutableStateOf(false)

    val quotaFraction: Float
        get() = if (monthlyQuotaGb <= 0) 0f else ((snapshot.monthUsedBytes / 1_073_741_824.0) / monthlyQuotaGb).toFloat().coerceIn(0f, 1.5f)

    val quotaWarnLevel: Int
        get() = when {
            quotaFraction >= 0.95f -> 2
            quotaFraction >= 0.80f -> 1
            else -> 0
        }

    fun start() {
        if (routerPassword.isNotBlank()) {
            scope.launch { connectAndPoll() }
        } else {
            connStatus = ConnStatus.DEMO
        }
    }

    fun stop() { pollJob?.cancel() }

    fun toggleAdvancedMode() {
        isAdvancedMode = !isAdvancedMode
        showToast(if (isAdvancedMode) "已切换至高级功能模式" else "已返回极简模式")
        if (isAdvancedMode && connStatus == ConnStatus.CONNECTED) {
            scope.launch { refreshProxies() }
        }
    }

    fun updateQuota(gb: Double) {
        monthlyQuotaGb = gb
        prefs.edit().putFloat("quota_gb", gb.toFloat()).apply()
        showToast("月流量告警上限已设为 ${gb.toInt()} GB")
    }

    fun saveAndConnect(host: String, password: String) {
        routerHost = host.trim().ifBlank { "192.168.77.1" }
        routerPassword = password
        prefs.edit().putString("host", routerHost).putString("password", routerPassword).apply()
        scope.launch { connectAndPoll() }
    }

    val pairingQrString: String?
        get() {
            if (routerPassword.isBlank()) return null
            return Uri.Builder()
                .scheme("f50pro")
                .authority("connect")
                .appendQueryParameter("host", routerHost)
                .appendQueryParameter("password", routerPassword)
                .build()
                .toString()
        }

    fun connectFromPairingPayload(raw: String): Boolean {
        val parsed = parsePairingPayload(raw) ?: return false
        saveAndConnect(parsed.host, parsed.password)
        return true
    }

    companion object {
        fun parsePairingPayload(raw: String): PairingPayload? {
            val trimmed = raw.trim()
            if (trimmed.isEmpty()) return null

            // 1. f50pro://connect?host=192.168.77.1&password=...
            if (trimmed.lowercase().startsWith("f50pro://")) {
                runCatching {
                    val uri = Uri.parse(trimmed)
                    val pw = uri.getQueryParameter("password") ?: uri.getQueryParameter("pw")
                    if (!pw.isNullOrBlank()) {
                        val h = (uri.getQueryParameter("host") ?: uri.getQueryParameter("ip"))
                            ?.takeIf { it.isNotBlank() } ?: "192.168.77.1"
                        return PairingPayload(h, pw)
                    }
                }
            }

            // 2. JSON format (compatible with openwrt-credentials.json directly)
            if (trimmed.startsWith("{")) {
                runCatching {
                    val obj = JSONObject(trimmed)
                    val pw = obj.optString("password", "")
                    if (pw.isNotBlank()) {
                        val h = obj.optString("host", "192.168.77.1").ifBlank { "192.168.77.1" }
                        return PairingPayload(h, pw)
                    }
                }
            }

            return null
        }
    }

    fun enableDemo(profile: DeviceProfile = demoProfile) {
        demoProfile = profile
        pollJob?.cancel()
        connStatus = ConnStatus.DEMO
        connError = null
        snapshot = DeviceSnapshot.demoPreview(profile)
        proxyGroups = demoGroups()
        proxyNodes = demoNodes()
        showToast("已切换演示：${profile.shortName}")
    }

    suspend fun connectAndPoll() {
        pollJob?.cancel()
        consecutiveFailures = 0
        connStatus = ConnStatus.CONNECTING
        connError = null
        api.configure(routerHost, routerPassword)
        runCatching {
            val snap = api.fetchSnapshot(fast = false)
            snapshot = snap
            connStatus = ConnStatus.CONNECTED
            showToast("已直连 $routerHost")
            refreshProxies()
            scope.launch { refreshSubscriptionQuota() }
            startLoop()
        }.onFailure {
            api.invalidateSessions()
            snapshot = DeviceSnapshot.disconnectedPlaceholder()
            connStatus = ConnStatus.FAILED
            connError = it.message ?: "连接失败"
            showToast(connError!!, true)
            if (routerPassword.isNotBlank()) startLoop()
        }
    }

    fun retryReconnectNow() {
        if (routerPassword.isBlank()) {
            activeSheet = ActiveSheet.CONNECT
            return
        }
        showToast("正在尝试重新连接 $routerHost...")
        scope.launch { probeOnce(announceRecovery = true) }
    }

    private fun markReconnecting(reason: String? = null) {
        val wasConnected = connStatus == ConnStatus.CONNECTED
        api.invalidateSessions()
        connStatus = ConnStatus.RECONNECTING
        snapshot = DeviceSnapshot.disconnectedPlaceholder()
        if (wasConnected) {
            showToast(reason ?: "F50 Pro 已断电或失联，正在等待自动重连...", true)
        }
    }

    private suspend fun probeOnce(announceRecovery: Boolean) {
        if (routerPassword.isBlank() || connStatus == ConnStatus.DEMO) return
        val wasOffline = connStatus != ConnStatus.CONNECTED
        api.configure(routerHost, routerPassword)
        runCatching {
            val base = if (connStatus == ConnStatus.CONNECTED) snapshot else null
            val snap = api.fetchSnapshot(previous = base, fast = true)
            consecutiveFailures = 0
            snapshot = snap
            connStatus = ConnStatus.CONNECTED
            if (wasOffline) {
                if (announceRecovery) showToast("已重新连接 F50 Pro")
                refreshProxies()
                scope.launch { refreshSubscriptionQuota() }
            }
        }.onFailure { err ->
            consecutiveFailures += 1
            if (connStatus == ConnStatus.CONNECTED) {
                val isSocketDrop = err is java.net.ConnectException || err is java.net.NoRouteToHostException || err is java.net.UnknownHostException
                if (isSocketDrop || consecutiveFailures >= 2) {
                    markReconnecting()
                }
            }
        }
    }

    private fun startLoop() {
        pollJob?.cancel()
        pollJob = scope.launch {
            while (isActive) {
                delay(if (connStatus == ConnStatus.CONNECTED) 2500 else 2000)
                when (connStatus) {
                    ConnStatus.CONNECTED -> probeOnce(announceRecovery = false)
                    ConnStatus.RECONNECTING, ConnStatus.FAILED -> if (routerPassword.isNotBlank()) probeOnce(announceRecovery = true)
                    else -> {}
                }
            }
        }
    }

    fun toggleOpenClash() {
        scope.launch {
            isBusy = true
            try {
                if (connStatus != ConnStatus.CONNECTED) {
                    val next = !snapshot.openClashRunning
                    val isWifi = snapshot.dataMode == "wifi_only"
                    snapshot = snapshot.copy(
                        openClashRunning = next,
                        wifiLed = if (isWifi) (if (next) LedColor.CYAN else LedColor.BLUE) else (if (next) LedColor.YELLOW else LedColor.WHITE),
                        netLed = if (next) LedColor.PURPLE else LedColor.GREEN,
                        matchedLedName = "${if (isWifi) "Wi-Fi 中继" else "纯 SIM 流量"} + OpenClash ${if (next) "开" else "关"}"
                    )
                    showToast(if (next) "演示：OpenClash 已开启（信号紫灯）" else "演示：OpenClash 已关闭（信号绿灯）")
                    return@launch
                }
                val nextEnable = !snapshot.openClashRunning
                if (snapshot.capabilities.supportsF50ProKeys) {
                    api.runKeyAction(if (nextEnable) "openclash_on" else "openclash_off")
                } else {
                    api.toggleOpenClashViaLuci(nextEnable)
                }
                delay(900)
                runCatching { snapshot = api.fetchSnapshot(previous = snapshot) }
                showToast(
                    if (snapshot.capabilities.supportsF50ProKeys) {
                        if (snapshot.openClashRunning) "OpenClash 已开启 · 信号紫灯" else "OpenClash 已关闭 · 信号绿灯"
                    } else {
                        if (snapshot.openClashRunning) "OpenClash 已开启" else "OpenClash 已关闭"
                    }
                )
            } catch (e: Exception) {
                showToast(e.message ?: "切换失败", true)
            } finally { isBusy = false }
        }
    }

    suspend fun refreshProxies() {
        if (connStatus != ConnStatus.CONNECTED) return
        runCatching {
            val (g, n, mode) = api.fetchMihomoProxies(snapshot.mihomoPort, snapshot.mihomoSecret)
            proxyGroups = g
            proxyNodes = n
            snapshot = snapshot.copy(proxyMode = mode)
            if (selectedGroup.isBlank() || g.none { it.name == selectedGroup }) {
                selectedGroup = g.firstOrNull()?.name.orEmpty()
            }
        }
    }

    fun selectNode(group: String, node: String) {
        scope.launch {
            if (connStatus != ConnStatus.CONNECTED) {
                proxyGroups = proxyGroups.map { if (it.name == group) it.copy(now = node) else it }
                showToast("演示：已切换节点 $node")
                return@launch
            }
            runCatching {
                api.selectProxy(group, node, snapshot.mihomoPort, snapshot.mihomoSecret)
                proxyGroups = proxyGroups.map { if (it.name == group) it.copy(now = node) else it }
                showToast("已切换至 $node")
            }.onFailure { showToast(it.message ?: "切换失败", true) }
        }
    }

    fun setProxyMode(mode: ProxyMode) {
        scope.launch {
            if (connStatus != ConnStatus.CONNECTED) {
                snapshot = snapshot.copy(proxyMode = mode)
                showToast("演示：已切为 ${mode.title}")
                return@launch
            }
            runCatching {
                api.setMihomoMode(mode, snapshot.mihomoPort, snapshot.mihomoSecret)
                snapshot = snapshot.copy(proxyMode = mode)
                showToast("代理模式：${mode.title}")
            }.onFailure { showToast(it.message ?: "切换失败", true) }
        }
    }

    val activeResolvedNodeName: String
        get() {
            val group = proxyGroups.firstOrNull { it.name == selectedGroup } ?: proxyGroups.firstOrNull() ?: return ""
            var cur = group.now
            repeat(3) {
                val next = proxyGroups.firstOrNull { it.name == cur }?.now
                if (!next.isNullOrBlank() && next != cur) cur = next
            }
            return cur
        }

    fun testGroupDelay(target: SpeedTestTarget? = null) {
        if (target != null) selectedSpeedTestTarget = target
        val testTarget = selectedSpeedTestTarget
        val g = selectedGroup.ifBlank { proxyGroups.firstOrNull()?.name.orEmpty() }
        if (g.isBlank()) return
        scope.launch {
            isTestingDelay = true
            try {
                if (connStatus != ConnStatus.CONNECTED) {
                    delay(450)
                    proxyNodes = proxyNodes.mapValues { (_, v) -> v.copy(delayMs = (48..380).random()) }
                    showToast("演示：${testTarget.title} 地区测速完成")
                    return@launch
                }
                val res = api.testGroupDelay(g, snapshot.mihomoPort, snapshot.mihomoSecret, testTarget.testUrl)
                val updated = proxyNodes.toMutableMap()
                val groupNodes = proxyGroups.firstOrNull { it.name == g }?.all.orEmpty()
                groupNodes.forEach { n ->
                    val ms = res[n] ?: 0
                    updated[n] = (updated[n] ?: ProxyNode(n, "Proxy")).copy(delayMs = ms)
                }
                res.forEach { (k, ms) -> updated[k] = (updated[k] ?: ProxyNode(k, "Proxy")).copy(delayMs = ms) }
                proxyNodes = updated
                val alive = res.entries
                    .filter { it.value > 0 && !isInfoBannerNode(it.key) }
                    .sortedBy { it.value }
                if (alive.isNotEmpty()) {
                    val best = alive.first()
                    showToast("${testTarget.title} 测速：${alive.size} 可用 · 最快 ${best.key} (${best.value} ms)")
                } else {
                    showToast("${testTarget.title} 测速完成：当前无可用节点", true)
                }
            } catch (e: Exception) {
                showToast("${testTarget.title} 测速失败：${e.message}", true)
            } finally { isTestingDelay = false }
        }
    }

    fun selectFastestNode() {
        val group = proxyGroups.firstOrNull { it.name == selectedGroup } ?: proxyGroups.firstOrNull() ?: return
        val best = group.all
            .filter { !isInfoBannerNode(it) }
            .mapNotNull { n ->
                val ms = proxyNodes[n]?.delayMs ?: return@mapNotNull null
                if (ms <= 0) return@mapNotNull null
                val score = if (n in listOf("自动选择", "故障转移", "DIRECT", "REJECT")) ms + 10_000 else ms
                n to score
            }
            .minByOrNull { it.second }
            ?.first
        if (best != null) {
            selectNode(group.name, best)
        } else {
            testGroupDelay()
        }
    }

    fun probeAllSitesForCurrentNode() {
        val node = activeResolvedNodeName
        if (node.isBlank()) {
            showToast("请先导入并选择一个代理节点", true)
            return
        }
        scope.launch {
            isProbingSites = true
            siteProbeResults = SpeedTestTarget.siteProbeTargets.map { SiteProbeResult(it, null, true) }
            try {
                if (connStatus != ConnStatus.CONNECTED) {
                    delay(450)
                    siteProbeResults = SpeedTestTarget.siteProbeTargets.map { SiteProbeResult(it, (85..290).random(), false) }
                    showToast("演示：6 大外站连通测速完成")
                    return@launch
                }
                val results = coroutineScope {
                    SpeedTestTarget.siteProbeTargets.map { target ->
                        async {
                            val ms = runCatching {
                                api.testProxyDelay(node, snapshot.mihomoPort, snapshot.mihomoSecret, target.testUrl)
                            }.getOrDefault(0)
                            SiteProbeResult(target, ms, false)
                        }
                    }.awaitAll()
                }
                siteProbeResults = results
                val okCount = results.count { (it.delayMs ?: 0) > 0 }
                showToast("[$node] 6 大外站连通 $okCount/${results.size}")
            } finally {
                isProbingSites = false
            }
        }
    }

    val activeNodeLiveSubtitle: String
        get() {
            val resolved = activeResolvedNodeName
            if (resolved.isBlank()) return if (snapshot.subscriptions.isEmpty()) "待导入订阅" else "点此选节点"
            val ms = proxyNodes[resolved]?.delayMs
            return if (ms != null && ms > 0) "$resolved · ${ms}ms" else resolved
        }

    suspend fun refreshSubscriptionQuota() {
        val sub = snapshot.subscriptions.firstOrNull { it.enabled && it.address.startsWith("http") } ?: return
        api.fetchSubscriptionQuota(sub.address)?.let { subscriptionQuota = it }
    }

    fun isInfoBannerNode(name: String): Boolean {
        val l = name.lowercase()
        return l.contains("官网") || l.contains("剩余") || l.contains("到期") || l.contains("套餐") || l.contains("过期") || l.contains("traffic")
    }

    // Smart Import & Staged Queue
    suspend fun smartImport(rawText: String, name: String, stageOnly: Boolean): String {
        isBusy = true
        try {
            val kind = ProxyConfigImporter.inspect(rawText)
            val cleanName = name.trim().ifBlank { "imported-android" }
            val (yaml, summary) = when (kind) {
                is ImportedConfigKind.ClashYaml -> kind.yaml to kind.summaryTitle
                is ImportedConfigKind.ParsedNodes -> ProxyConfigImporter.buildMihomoYaml(kind.nodes, kind.sourceLabel) to kind.summaryTitle
                is ImportedConfigKind.SubscriptionUrl -> {
                    val (y, s, _) = ProxyConfigImporter.fetchAndConvertSubscription(kind.url)
                    y to s
                }
            }

            if (stageOnly) {
                val st = StagedConfig(cleanName, yaml, summary)
                saveStaged(st)
                showToast("已暂存到手机！连上 F50Pro Wi-Fi 后一键推送")
                return summary
            }

            if (connStatus != ConnStatus.CONNECTED) {
                showToast("演示：$summary 已激活")
                return summary
            }

            val saved = api.uploadAndActivateConfig(cleanName, yaml)
            clearStaged()
            delay(2000)
            runCatching { snapshot = api.fetchSnapshot() }
            refreshProxies()
            showToast("已写入 $saved 并重启 OpenClash 生效")
            return saved
        } finally { isBusy = false }
    }

    fun pushStagedNow() {
        val st = stagedConfig ?: return
        if (connStatus != ConnStatus.CONNECTED) {
            showToast("请先连上 F50Pro-OpenWrt 并在左上角登录", true)
            activeSheet = ActiveSheet.CONNECT
            return
        }
        scope.launch {
            isBusy = true
            try {
                val saved = api.uploadAndActivateConfig(st.name, st.yaml)
                clearStaged()
                delay(2000)
                runCatching { snapshot = api.fetchSnapshot() }
                refreshProxies()
                showToast("暂存配置已写入 $saved 并生效")
            } catch (e: Exception) {
                showToast("推送失败：${e.message}", true)
            } finally { isBusy = false }
        }
    }

    // One-Tap Diagnostics & Auto-Heal
    fun runDiagnostics() {
        scope.launch {
            isRunningDiag = true
            diagSteps = listOf(
                DiagStep("router", "路由器管理通道 (192.168.77.1)", DiagState.RUNNING, "探测中..."),
                DiagStep("cell", "5G 基带与外置 SIM 拨号", DiagState.PENDING, "等待中..."),
                DiagStep("clash", "OpenClash 内核运行状态", DiagState.PENDING, "等待中..."),
                DiagStep("nodes", "代理配置与可用节点", DiagState.PENDING, "等待中..."),
                DiagStep("latency", "最快节点延迟与外网连通", DiagState.PENDING, "等待中...")
            )
            try {
                if (connStatus != ConnStatus.CONNECTED) {
                    setDiag("router", DiagState.WARN, "当前为离线演示模式", "去连接", "connect")
                    setDiag("cell", DiagState.PASS, "演示：5G SA · 中国联通 (-79.4 dBm)")
                    setDiag("clash", DiagState.PASS, "演示：OpenClash 运行中")
                    setDiag("nodes", DiagState.PASS, "演示：已加载 ${proxyNodes.size} 个模拟节点")
                    setDiag("latency", DiagState.PASS, "演示：最快节点 42 ms")
                    return@launch
                }
                runCatching { snapshot = api.fetchSnapshot() }
                setDiag("router", DiagState.PASS, "已直连 $routerHost")
                setDiag("cell", if (snapshot.cellularOnline) DiagState.PASS else DiagState.FAIL,
                    if (snapshot.cellularOnline) "${snapshot.networkType} · ${snapshot.operatorName} (${snapshot.rsrp} dBm)" else "5G 蜂窝未在线",
                    if (snapshot.cellularOnline) null else "软重启 5G 基带", if (snapshot.cellularOnline) null else "reset_modem")
                setDiag("clash", if (snapshot.openClashRunning) DiagState.PASS else DiagState.WARN,
                    if (snapshot.openClashRunning) "Mihomo ${snapshot.mihomoVersion} 运行中" else "代理当前关闭",
                    if (snapshot.openClashRunning) null else "一键开启代理", if (snapshot.openClashRunning) null else "openclash_on")

                refreshProxies()
                val real = proxyNodes.values.filter { it.name.uppercase() !in listOf("DIRECT", "REJECT", "PASS", "COMPATIBLE") && it.type !in listOf("Selector", "URLTest", "Fallback", "Direct", "Reject") }
                if (real.isEmpty()) {
                    setDiag("nodes", DiagState.FAIL, "当前为空模板（尚未导入真实节点）", "一键导入配置", "import")
                    setDiag("latency", DiagState.WARN, "导入节点后即可自动测速优选")
                    return@launch
                }
                setDiag("nodes", DiagState.PASS, "已加载 ${real.size} 个节点 · ${proxyGroups.size} 组")
                val g = proxyGroups.firstOrNull { it.type == "Selector" }?.name ?: proxyGroups.firstOrNull()?.name.orEmpty()
                if (g.isNotBlank()) {
                    val delays = runCatching { api.testGroupDelay(g, snapshot.mihomoPort, snapshot.mihomoSecret) }.getOrDefault(emptyMap())
                    val best = delays.filter { it.value > 0 }.minByOrNull { it.value }
                    if (best != null) {
                        setDiag("latency", DiagState.PASS, "外网连通正常 · 最快 ${best.key} (${best.value} ms)", "切到最快节点", "pick:$g|${best.key}")
                    } else {
                        setDiag("latency", DiagState.FAIL, "节点测速超时（可能需重启代理或换订阅）", "重启 OpenClash", "restart_clash")
                    }
                }
            } finally { isRunningDiag = false }
        }
    }

    fun executeDiagFix(actionId: String) {
        when {
            actionId == "connect" -> activeSheet = ActiveSheet.CONNECT
            actionId == "import" -> activeSheet = ActiveSheet.SMART_IMPORT
            actionId == "reset_modem" -> resetModem()
            actionId == "openclash_on" -> toggleOpenClash()
            actionId == "restart_clash" -> scope.launch {
                runCatching { api.restartOpenClashViaLuci() }
                showToast("正在重启 OpenClash...")
                delay(3000)
                runDiagnostics()
            }
            actionId.startsWith("pick:") -> {
                val p = actionId.removePrefix("pick:").split("|", limit = 2)
                if (p.size == 2) selectNode(p[0], p[1])
            }
        }
    }

    private fun setDiag(id: String, state: DiagState, detail: String, fix: String? = null, action: String? = null) {
        diagSteps = diagSteps.map { if (it.id == id) it.copy(state = state, detail = detail, fixTitle = fix, fixActionId = action) else it }
    }

    // Repeater, SIM, SMS, Addons, Dual-Boot
    fun scanWifi() {
        scope.launch {
            isScanningWifi = true
            try {
                if (connStatus != ConnStatus.CONNECTED) {
                    delay(400)
                    scannedWifi = listOf(
                        ScannedWifi("Hilton_5G_Guest", "AA:11:22:33:44:01", -52, 149, "5g", "psk2"),
                        ScannedWifi("Office_Corp_5G", "AA:11:22:33:44:02", -61, 36, "5g", "psk2")
                    )
                    return@launch
                }
                scannedWifi = api.scanWifi()
                showToast("扫描到 ${scannedWifi.size} 个周边 Wi-Fi")
            } catch (e: Exception) { showToast(e.message ?: "扫描失败", true) }
            finally { isScanningWifi = false }
        }
    }

    fun connectRepeater(wifi: ScannedWifi, key: String) {
        scope.launch {
            if (connStatus != ConnStatus.CONNECTED) {
                snapshot = snapshot.copy(repeaterConnected = true, repeaterSsid = wifi.ssid, dataMode = "wifi_only", wifiLed = LedColor.CYAN)
                showToast("演示：已中继 ${wifi.ssid}")
                return@launch
            }
            runCatching {
                api.connectRepeater(wifi, key)
                showToast("正在中继 ${wifi.ssid}（25 秒防失联）")
            }.onFailure { showToast(it.message ?: "连接失败", true) }
        }
    }

    fun disconnectRepeater() {
        scope.launch {
            if (connStatus != ConnStatus.CONNECTED) {
                snapshot = snapshot.copy(repeaterConnected = false, repeaterSsid = "", dataMode = "cell_only", wifiLed = LedColor.YELLOW)
                showToast("演示：已恢复纯 5G 热点")
                return@launch
            }
            runCatching { api.disconnectRepeater(); showToast("已断开中继，恢复纯热点") }
                .onFailure { showToast(it.message ?: "操作失败", true) }
        }
    }

    fun setRouteMode(mode: RouteMode) {
        scope.launch {
            if (connStatus != ConnStatus.CONNECTED) {
                snapshot = snapshot.copy(routeMode = mode)
                showToast("演示：出口已切为 ${mode.title}")
                return@launch
            }
            runCatching { api.setRouteMode(mode); snapshot = snapshot.copy(routeMode = mode); showToast("出口策略：${mode.title}") }
                .onFailure { showToast(it.message ?: "切换失败", true) }
        }
    }

    fun updateHotspot(ssid: String, password: String) {
        scope.launch {
            if (connStatus != ConnStatus.CONNECTED) {
                snapshot = snapshot.copy(apSsid = ssid)
                showToast("演示：热点已改为 $ssid")
                return@launch
            }
            runCatching { api.updateHotspot(ssid, password); snapshot = snapshot.copy(apSsid = ssid); showToast("热点已保存为 $ssid，请重连 Wi-Fi") }
                .onFailure { showToast(it.message ?: "修改失败", true) }
        }
    }

    fun switchSim(card: SimCardInfo) {
        scope.launch {
            if (connStatus != ConnStatus.CONNECTED) {
                snapshot = snapshot.copy(activeCard = card.cardId, simCards = snapshot.simCards.map { it.copy(isActive = it.cardId == card.cardId) })
                showToast("演示：已切至 ${card.label}")
                return@launch
            }
            runCatching { api.switchSimCard(card.cardId); showToast("已切至 ${card.label}，正在拨号...") }
                .onFailure { showToast(it.message ?: "切卡失败", true) }
        }
    }

    fun probeSims() {
        scope.launch {
            if (connStatus != ConnStatus.CONNECTED) { showToast("演示：4 路有效卡扫描完成"); return@launch }
            runCatching { api.probeSims(); showToast("正在扫描 4 路有效 SIM 卡（约 15 秒）") }
        }
    }

    fun refreshSms() {
        scope.launch {
            if (connStatus != ConnStatus.CONNECTED) return@launch
            runCatching { smsList = api.fetchSms() }.onFailure { showToast(it.message ?: "获取短信失败", true) }
        }
    }

    fun sendSms(number: String, text: String) {
        scope.launch {
            if (connStatus != ConnStatus.CONNECTED) {
                smsList = listOf(SmsMessage("${System.currentTimeMillis()}", "发给 $number", text, "刚刚", false)) + smsList
                showToast("演示：短信已发送"); return@launch
            }
            runCatching { api.sendSms(number, text); showToast("短信已提交发送"); refreshSms() }
                .onFailure { showToast(it.message ?: "发送失败", true) }
        }
    }

    fun previewLed(rule: LedRuleInfo) {
        scope.launch {
            if (connStatus == ConnStatus.DEMO) {
                snapshot = snapshot.copy(
                    wifiLed = rule.wifiColor,
                    wifiLedEffect = rule.wifiEffect,
                    netLed = rule.netColor,
                    netLedEffect = rule.netEffect,
                    matchedLedName = rule.name
                )
                showToast("演示灯色：${rule.name}")
                return@launch
            }
            if (connStatus != ConnStatus.CONNECTED) {
                showToast("F50 Pro 未连接，无法预览实机灯效", true)
                return@launch
            }
            snapshot = snapshot.copy(
                wifiLed = rule.wifiColor,
                wifiLedEffect = rule.wifiEffect,
                netLed = rule.netColor,
                netLedEffect = rule.netEffect,
                matchedLedName = rule.name
            )
            runCatching { api.previewLed(rule.wifiColor, rule.netColor, rule.wifiEffect, rule.netEffect) }
            showToast("实机指示灯已预览 4 秒：${rule.name}")
        }
    }

    fun refreshAddonsAndFw() {
        scope.launch {
            if (connStatus != ConnStatus.CONNECTED) return@launch
            runCatching { addons = api.fetchAddons() }
            runCatching { firmware = api.fetchFirmware() }
        }
    }

    fun toggleAddon(item: AddonItem) {
        if (item.protectedUi) { showToast("核心模块受保护，防止关闭失联", true); return }
        scope.launch {
            if (connStatus != ConnStatus.CONNECTED) {
                addons = addons.map { if (it.id == item.id) it.copy(enabled = !it.enabled) else it }
                return@launch
            }
            runCatching { api.setAddonEnabled(item.id, !item.enabled); refreshAddonsAndFw(); showToast("${item.name} 状态已更新") }
                .onFailure { showToast(it.message ?: "操作失败", true) }
        }
    }

    fun checkFirmwareUpdate() {
        scope.launch {
            isCheckingFw = true
            try {
                if (connStatus != ConnStatus.CONNECTED) { showToast("演示：OpenWrt 25.12.6 已是最新"); return@launch }
                val (latest, hasUp) = api.checkFirmwareReleases()
                firmware = firmware.copy(latestRelease = latest, hasUpdate = hasUp)
                showToast(if (hasUp) "发现新版本：$latest" else "当前固件已是最新")
            } catch (e: Exception) { showToast("检查失败：${e.message}", true) }
            finally { isCheckingFw = false }
        }
    }

    fun switchToAndroid() {
        scope.launch {
            if (connStatus == ConnStatus.DEMO) { showToast("演示：已触发切换至原厂 Android 15"); return@launch }
            if (connStatus != ConnStatus.CONNECTED) { showToast("F50 Pro 未连接，无法切换系统", true); return@launch }
            runCatching { api.runKeyAction("system_switch"); markReconnecting("设备正重启至原厂 Android，长按红键 5 秒可回 OpenWrt") }
                .onFailure { showToast(it.message ?: "切换失败", true) }
        }
    }

    fun rebootRouter() {
        scope.launch {
            if (connStatus == ConnStatus.DEMO) { showToast("演示：已发送重启指令"); return@launch }
            if (connStatus != ConnStatus.CONNECTED) { showToast("F50 Pro 未连接，无法重启", true); return@launch }
            runCatching { api.runKeyAction("reboot"); markReconnecting("设备重启中（约 25 秒），就绪后自动重连") }
                .onFailure { showToast(it.message ?: "重启失败", true) }
        }
    }

    fun resetModem() {
        scope.launch {
            if (connStatus != ConnStatus.CONNECTED) { showToast("演示：已重置 5G 基带"); return@launch }
            runCatching { api.resetModem(); showToast("5G 基带软重启中...") }
        }
    }

    fun showToast(msg: String, isError: Boolean = false) {
        toastJob?.cancel()
        toastText = msg
        toastError = isError
        toastJob = scope.launch { delay(2800); toastText = null }
    }

    private fun saveStaged(st: StagedConfig) {
        stagedConfig = st
        prefs.edit().putString("staged_name", st.name).putString("staged_yaml", st.yaml).putString("staged_summary", st.summary).apply()
    }

    fun clearStaged() {
        stagedConfig = null
        prefs.edit().remove("staged_name").remove("staged_yaml").remove("staged_summary").apply()
    }

    private fun loadStaged(): StagedConfig? {
        val n = prefs.getString("staged_name", null) ?: return null
        val y = prefs.getString("staged_yaml", null) ?: return null
        val s = prefs.getString("staged_summary", "") ?: ""
        return StagedConfig(n, y, s)
    }

    private fun demoNodes() = mapOf(
        "🇭🇰 香港 IEPL 01" to ProxyNode("🇭🇰 香港 IEPL 01", "SS", 42),
        "🇯🇵 日本 东京 02" to ProxyNode("🇯🇵 日本 东京 02", "VMess", 68),
        "🇸🇬 新加坡 专线" to ProxyNode("🇸🇬 新加坡 专线", "Trojan", 75),
        "🇺🇸 美国 硅谷 01" to ProxyNode("🇺🇸 美国 硅谷 01", "VLESS", 164),
        "DIRECT" to ProxyNode("DIRECT", "Direct", 12)
    )

    private fun demoGroups() = listOf(
        ProxyGroup("🚀 节点选择", "Selector", "🇭🇰 香港 IEPL 01", demoNodes().keys.toList()),
        ProxyGroup("♻️ 自动测速", "URLTest", "🇭🇰 香港 IEPL 01", demoNodes().keys.filter { it != "DIRECT" })
    )

    private fun demoSms() = listOf(
        SmsMessage("1", "10010", "【中国联通】您的 5G 流量卡本月已用 14.8GB，剩余通用流量 85.2GB。", "今天 09:42", false),
        SmsMessage("2", "10690001", "【登录提醒】您的动态验证码为 482910，5 分钟内有效。", "昨天 18:15", true)
    )

    private fun demoAddons() = listOf(
        AddonItem("cellular-core", "蜂窝基带拨号与多卡核心", "1.0.20", "5G/LTE 基带 AT 多路复用与多卡切换", true, true),
        AddonItem("keys-led", "实体按键与双 RGB 灯效引擎", "1.0.12", "右侧红键盲操与双灯联动", true, false),
        AddonItem("repeater", "Wi-Fi 中继与 25 秒防失联", "1.0.15", "并发 AP+STA 与无极热切", true, false),
        AddonItem("traffic-stats", "蜂窝流量统计与限额守护", "1.0.8", "按月周期记录流量使用", true, false)
    )
}
