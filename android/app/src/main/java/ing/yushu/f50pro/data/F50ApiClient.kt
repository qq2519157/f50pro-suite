package ing.yushu.f50pro.data

import ing.yushu.f50pro.model.*
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.util.UUID

class F50ApiClient {
    @Volatile private var host: String = "192.168.77.1"
    @Volatile private var password: String = ""
    @Volatile private var sid: String? = null
    @Volatile private var luciCookie: String? = null
    private var rpcId = 1

    private var lastRx: Long? = null
    private var lastTx: Long? = null
    private var lastTs: Double? = null

    fun configure(host: String, password: String) {
        val clean = host.trim().removePrefix("http://").removePrefix("https://").trimEnd('/')
            .ifBlank { "192.168.77.1" }
        if (this.host != clean || this.password != password) {
            this.sid = null
            this.luciCookie = null
            this.lastRx = null; this.lastTx = null; this.lastTs = null
        }
        this.host = clean
        this.password = password
    }

    fun invalidateSessions() {
        this.sid = null
        this.luciCookie = null
        this.lastRx = null
        this.lastTx = null
        this.lastTs = null
    }

    suspend fun login(fast: Boolean = false): String = withContext(Dispatchers.IO) {
        val params = JSONArray().apply {
            put("00000000000000000000000000000000")
            put("session")
            put("login")
            put(JSONObject().put("username", "root").put("password", password))
        }
        val res = postJson("http://$host/ubus", JSONObject().apply {
            put("jsonrpc", "2.0"); put("id", ++rpcId); put("method", "call"); put("params", params)
        }, fast = fast)
        val arr = res.optJSONArray("result") ?: throw IllegalStateException("设备响应异常")
        if (arr.optInt(0, -1) != 0) throw IllegalStateException("密码错误或登录失败")
        val token = arr.optJSONObject(1)?.optString("ubus_rpc_session").orEmpty()
        if (token.isEmpty()) throw IllegalStateException("未获取到会话令牌")
        sid = token
        token
    }

    suspend fun ubus(obj: String, method: String, args: JSONObject = JSONObject(), retry: Boolean = true, fast: Boolean = false): JSONObject =
        withContext(Dispatchers.IO) {
            val token = sid ?: login(fast = fast)
            val params = JSONArray().apply { put(token); put(obj); put(method); put(args) }
            val res = postJson("http://$host/ubus", JSONObject().apply {
                put("jsonrpc", "2.0"); put("id", ++rpcId); put("method", "call"); put("params", params)
            }, fast = fast)
            val err = res.optJSONObject("error")
            if (err != null) {
                val code = err.optInt("code", -1)
                if (code == -32002 && retry) { sid = null; return@withContext ubus(obj, method, args, false, fast) }
                throw IllegalStateException(err.optString("message", "ubus error $code"))
            }
            val arr = res.optJSONArray("result") ?: throw IllegalStateException("格式异常")
            val code = arr.optInt(0, -1)
            if (code == 6 && retry) { sid = null; return@withContext ubus(obj, method, args, false, fast) }
            if (code != 0) throw IllegalStateException("$obj.$method 失败 ($code)")
            arr.optJSONObject(1) ?: JSONObject()
        }

    suspend fun fetchSnapshot(previous: DeviceSnapshot? = null, fast: Boolean = false): DeviceSnapshot = withContext(Dispatchers.IO) {
        if (sid == null) login(fast = fast)
        val keysRes = runCatching { ubus("f50pro-keys", "get_config", fast = fast) }
        val dashRes = runCatching { ubus("mu300dash", "status", JSONObject().put("slot", "1"), fast = fast) }
        val sig = runCatching { ubus("mu300dash", "cells", JSONObject().put("slot", "1"), fast = fast) }.getOrNull()
        val rate = runCatching { ubus("mu300dash", "rates", fast = fast) }.getOrNull()
        val repRes = runCatching { ubus("f50pro-repeater", "status", fast = fast) }
        val oc = runCatching { ubus("uci", "get", JSONObject().put("config", "openclash"), fast = fast) }.getOrNull()
        val wifiUci = runCatching { ubus("uci", "get", JSONObject().put("config", "wireless"), fast = fast) }.getOrNull()
        val dhcpUci = runCatching { ubus("uci", "get", JSONObject().put("config", "dhcp"), fast = fast) }.getOrNull()
        val boardRes = runCatching { ubus("system", "board", fast = fast) }
        val sysInfo = runCatching { ubus("system", "info", fast = fast) }.getOrNull()

        val keys = keysRes.getOrNull()
        val dash = dashRes.getOrNull()
        val rep = repRes.getOrNull()
        val board = boardRes.getOrNull()

        if (keys == null && dash == null && rep == null && board == null && sysInfo == null && oc == null) {
            throw (boardRes.exceptionOrNull() ?: keysRes.exceptionOrNull() ?: dashRes.exceptionOrNull() ?: repRes.exceptionOrNull() ?: IllegalStateException("设备无响应"))
        }

        var snap = previous ?: DeviceSnapshot()

        val hasKeys = keys != null
        val hasDash = dash != null
        val hasRep = rep != null
        val hasOc = oc != null
        val profile = when {
            hasKeys || hasRep -> DeviceProfile.F50_PRO
            hasDash -> DeviceProfile.ZTE_MU300
            else -> DeviceProfile.GENERIC_OPENWRT
        }
        snap = snap.copy(
            deviceProfile = profile,
            capabilities = DeviceCapabilities(
                supportsF50ProKeys = hasKeys,
                supportsMu300Dash = hasDash,
                supportsRepeater = hasRep,
                supportsDualBoot = hasKeys,
                supportsAddons = hasKeys,
                supportsOpenClash = hasOc || hasKeys
            )
        )

        board?.let { b ->
            val m = b.optString("model")
            if (m.isNotBlank()) {
                snap = snap.copy(model = if (profile == DeviceProfile.F50_PRO) "ZTE F50 Pro" else m)
            }
            b.optJSONObject("release")?.let { rel ->
                val dist = rel.optString("distribution", "OpenWrt")
                val ver = rel.optString("version")
                if (ver.isNotBlank()) {
                    snap = snap.copy(openwrtRelease = "$dist $ver")
                    if (!hasDash) snap = snap.copy(kernel = "$dist $ver")
                }
            }
        }
        if (!hasDash) {
            sysInfo?.let { si ->
                val up = si.optInt("uptime", snap.uptimeSeconds)
                val mem = si.optJSONObject("memory")
                val totalB = mem?.optLong("total", 0L) ?: 0L
                val availB = mem?.optLong("available", 0L)?.takeIf { it > 0L } ?: (mem?.optLong("free", 0L) ?: 0L)
                snap = snap.copy(
                    uptimeSeconds = up,
                    memTotalMb = if (totalB > 0L) (totalB / 1_048_576L).toInt() else snap.memTotalMb,
                    memAvailMb = if (availB > 0L) (availB / 1_048_576L).toInt() else snap.memAvailMb
                )
            }
        }

        dash?.optJSONObject("info")?.let { info ->
            val k = info.optString("kernel")
            if (k.isNotBlank()) snap = snap.copy(kernel = "OpenWrt · ${k.substringBefore('-')}")
            info.optJSONObject("temps")?.let { t ->
                snap = snap.copy(
                    socTempC = t.optDouble("soc", snap.socTempC),
                    modemTempC = t.optDouble("modem", snap.modemTempC)
                )
            }
            info.optJSONObject("mem")?.let { m ->
                snap = snap.copy(memTotalMb = m.optInt("total_kb") / 1024, memAvailMb = m.optInt("avail_kb") / 1024)
            }
            info.optJSONObject("storage")?.let { st ->
                snap = snap.copy(storageTotalMb = (st.optInt("total_kb") / 1024).coerceAtLeast(1), storageUsedMb = st.optInt("used_kb") / 1024)
            }
            info.optJSONObject("wan")?.let { w ->
                val wanUp = w.optInt("up", 0) == 1 || w.optBoolean("up", false)
                val ip4 = w.optString("ip4", "")
                val mobileUp = info.optJSONObject("net")?.optJSONObject("mobile")?.let {
                    it.optInt("up", 0) == 1 || it.optBoolean("up", false)
                } ?: false
                snap = snap.copy(cellularOnline = wanUp || mobileUp || ip4.isNotBlank())
            }
            info.optJSONObject("wifi")?.let { wf ->
                snap = snap.copy(
                    apSsid = wf.optString("ssid").ifBlank { snap.apSsid },
                    apChannel = wf.optString("channel").ifBlank { snap.apChannel },
                    apBand = if (wf.optString("band").equals("5g", true)) "5GHz" else "2.4GHz"
                )
            }
            info.optJSONObject("lan")?.optJSONArray("list")?.let { l ->
                snap = snap.copy(clientCount = l.length())
            }
            info.optJSONObject("traffic")?.let { tr ->
                snap = snap.copy(todayUsedBytes = tr.optLong("today_used", 0L), monthUsedBytes = tr.optLong("month_used", 0L))
            }
        }

        val primaryCell = sig?.optJSONObject("cell") ?: dash?.optJSONObject("cell")
        val liveSigWrap = dash?.optJSONObject("sig")
        primaryCell?.let { cell ->
            cell.optJSONObject("operator")?.let { op ->
                val name = op.optString("name").ifBlank { SimCardInfo.operatorLabel(op.optString("plmn")) }
                val act = op.optInt("act", 0)
                snap = snap.copy(
                    operatorName = name,
                    networkType = when { act >= 11 -> "5G SA"; act >= 7 -> "4G LTE"; else -> "蜂窝网络" }
                )
            }
            val regObj = cell.optJSONObject("reg5g") ?: cell.optJSONObject("reg")
            if (regObj != null) {
                val stat = regObj.optInt("stat", 0)
                if (stat == 1 || stat == 5) snap = snap.copy(cellularOnline = true)
            }
            (liveSigWrap?.optJSONObject("sig") ?: cell.optJSONObject("sig"))?.let { s ->
                val src = (liveSigWrap?.optString("sig_src") ?: cell.optString("sig_src", "nr")).ifBlank { "nr" }.lowercase()
                val bandNum = s.optInt("band", 0)
                snap = snap.copy(
                    band = if (bandNum > 0) (if (src == "nr") "n$bandNum" else "B$bandNum") else snap.band,
                    bandwidthMhz = s.optInt("bw_mhz", snap.bandwidthMhz),
                    pci = s.optInt("pci", snap.pci),
                    arfcn = s.optInt("arfcn", snap.arfcn),
                    rsrp = s.optDouble("rsrp", snap.rsrp),
                    rsrq = s.optDouble("rsrq", snap.rsrq),
                    sinr = s.optDouble("sinr", snap.sinr)
                )
            }
            cell.optJSONObject("qos")?.let { q ->
                snap = snap.copy(qosDownMbps = q.optInt("dl", 1000), qosUpMbps = q.optInt("ul", 100))
            }
        }

        rate?.let { r ->
            val rx = r.optLong("rx", 0L)
            val tx = r.optLong("tx", 0L)
            val ts = r.optDouble("ts", System.currentTimeMillis() / 1000.0)
            val pRx = lastRx; val pTx = lastTx; val pTs = lastTs
            if (pRx != null && pTx != null && pTs != null && ts > pTs) {
                val dt = ts - pTs
                snap = snap.copy(
                    downBps = ((rx - pRx) / dt).coerceAtLeast(0.0),
                    upBps = ((tx - pTx) / dt).coerceAtLeast(0.0)
                )
            }
            lastRx = rx; lastTx = tx; lastTs = ts
        }

        keys?.let { k ->
            k.optJSONObject("led_live")?.let { ll ->
                val matchedId = ll.optString("matched_rule_id")
                val rulesArr = k.optJSONArray("led_rules")
                val rules = mutableListOf<LedRuleInfo>()
                if (rulesArr != null) {
                    for (i in 0 until rulesArr.length()) {
                        val ro = rulesArr.getJSONObject(i)
                        val rid = ro.optString("id")
                        rules += LedRuleInfo(
                            id = rid,
                            name = ro.optString("name", rid),
                            wifiColor = LedColor.fromApi(ro.optString("wifi_color")),
                            netColor = LedColor.fromApi(ro.optString("net_color")),
                            isMatched = rid == matchedId,
                            wifiEffect = LedEffect.fromApi(ro.optString("wifi_effect")),
                            netEffect = LedEffect.fromApi(ro.optString("net_effect"))
                        )
                    }
                }
                snap = snap.copy(
                    wifiLed = LedColor.fromApi(ll.optString("wifi_color")),
                    wifiLedEffect = LedEffect.fromApi(ll.optString("wifi_effect")),
                    netLed = LedColor.fromApi(ll.optString("net_color")),
                    netLedEffect = LedEffect.fromApi(ll.optString("net_effect")),
                    matchedLedName = ll.optString("matched_rule_name", snap.matchedLedName),
                    ledRules = rules.ifEmpty { snap.ledRules }
                )
            }
            k.optJSONObject("live")?.let { lv ->
                val activeCard = lv.optInt("active_card", 4)
                val details = lv.optJSONObject("sim_cache")?.optJSONObject("details")
                val order = listOf(
                    Triple(4, "B", "外置 SIM 1" to true),
                    Triple(1, "B", "内置 SIM 2" to false),
                    Triple(0, "A", "内置 SIM 1" to false),
                    Triple(3, "A", "外置 SIM 2" to true)
                )
                val sims = order.map { (cid, ch, pair) ->
                    val d = details?.optJSONObject("$cid")
                    val valid = d?.optBoolean("valid", false) ?: (cid == activeCard && snap.cellularOnline)
                    val opCode = d?.optString("operator").orEmpty()
                    val opText = when {
                        opCode.isNotEmpty() -> SimCardInfo.operatorLabel(opCode)
                        d?.optString("status") == "no_sim" -> "未插卡"
                        !pair.second -> "内置待激活"
                        else -> if (valid) "已就绪" else "无有效卡"
                    }
                    SimCardInfo(cid, ch, pair.first, pair.second, valid, cid == activeCard, opText)
                }
                snap = snap.copy(
                    openClashRunning = lv.optBoolean("openclash_running", lv.optBoolean("openclash_enabled", snap.openClashRunning)),
                    dataMode = lv.optString("data_mode", snap.dataMode),
                    activeCard = activeCard,
                    simCards = sims
                )
            }
        }

        rep?.let { r ->
            val sta = r.optJSONObject("sta")
            val ap = r.optJSONObject("ap")
            snap = snap.copy(
                routeMode = RouteMode.fromApi(r.optString("route_mode")),
                repeaterConnected = sta?.optBoolean("connected", false) ?: false,
                repeaterSsid = sta?.optString("ssid").orEmpty(),
                repeaterIp = sta?.optString("ip").orEmpty(),
                apSsid = ap?.optString("ssid").orEmpty().ifBlank { snap.apSsid }
            )
        }

        wifiUci?.optJSONObject("values")?.let { wv ->
            var chosen = wv.optJSONObject("default_radio0")
            if (chosen == null) {
                val it = wv.keys()
                while (it.hasNext()) {
                    val sec = wv.optJSONObject(it.next()) ?: continue
                    if (sec.optString(".type") == "wifi-iface" &&
                        sec.optString("mode", "ap") == "ap" &&
                        sec.optString("disabled", "0") != "1" &&
                        sec.optString("ssid").isNotBlank()
                    ) {
                        chosen = sec
                        break
                    }
                }
            }
            chosen?.let { ap ->
                snap = snap.copy(
                    apPassword = ap.optString("key", snap.apPassword),
                    apSsid = ap.optString("ssid", "").ifBlank { snap.apSsid }
                )
            }
        }

        var ocCfg: JSONObject? = null
        oc?.optJSONObject("values")?.let { vals ->
            vals.optJSONObject("config")?.let { cfg ->
                ocCfg = cfg
                snap = snap.copy(
                    mihomoPort = cfg.optString("cn_port", "9090").toIntOrNull() ?: 9090,
                    mihomoSecret = cfg.optString("dashboard_password", ""),
                    proxyMode = ProxyMode.fromApi(cfg.optString("proxy_mode", "rule"))
                )
            }
            val subs = mutableListOf<SubscriptionItem>()
            val iter = vals.keys()
            while (iter.hasNext()) {
                val sec = iter.next()
                val obj = vals.optJSONObject(sec) ?: continue
                if (obj.optString(".type") == "config_subscribe") {
                    subs += SubscriptionItem(
                        sectionId = sec,
                        name = obj.optString("name", "未命名订阅"),
                        address = obj.optString("address", ""),
                        enabled = obj.optString("enabled", "1") != "0"
                    )
                }
            }
            snap = snap.copy(subscriptions = subs.sortedBy { it.name })
        }

        if (!hasKeys) {
            val ver = runCatching {
                mihomoReq("http://$host:${snap.mihomoPort}/version", "GET", snap.mihomoSecret)
            }.getOrNull()
            val vStr = ver?.optString("version").orEmpty()
            val ocRunning = vStr.isNotBlank() || ocCfg?.optString("enable") == "1"
            snap = snap.copy(
                openClashRunning = ocRunning,
                mihomoVersion = vStr.ifBlank { snap.mihomoVersion },
                wifiLed = if (hasDash && snap.cellularOnline) LedColor.YELLOW else LedColor.CYAN,
                netLed = if (ocRunning) LedColor.PURPLE else LedColor.GREEN
            )
        }

        if (dhcpUci != null || ocCfg != null) {
            val dhcpVals = dhcpUci?.optJSONObject("values")
            val lanSec = dhcpVals?.optJSONObject("lan")
            val raDisabled = lanSec?.optString("ra") == "disabled"
            val dhcpv6Disabled = lanSec?.optString("dhcpv6") == "disabled"
            val ndpDisabled = lanSec?.optString("ndp") == "disabled"
            var dnsmasqAaaa = false
            dhcpVals?.keys()?.let { ks ->
                while (ks.hasNext()) {
                    val s = dhcpVals.optJSONObject(ks.next()) ?: continue
                    if (s.optString(".type") == "dnsmasq") {
                        dnsmasqAaaa = s.optString("filter_aaaa", "0") == "1"
                        break
                    }
                }
            }
            val ocAaaa = ocCfg?.optString("filter_aaaa_dns", "0") == "1"
            val cnIp = ocCfg?.optString("china_ip_route", "0") == "1"
            val sniffer = ocCfg?.optString("enable_meta_sniffer", "0") == "1"
            val tcpCc = ocCfg?.optString("enable_tcp_concurrent", "0") == "1"
            val uDelay = ocCfg?.optString("enable_unified_delay", "0") == "1"
            val autoUp = ocCfg?.optString("auto_update", "0") == "1"
            snap = snap.copy(
                networkAudit = NetworkOptimizationAudit(
                    available = true,
                    lanIpv6Disabled = raDisabled && dhcpv6Disabled && ndpDisabled,
                    aaaaFiltered = ocAaaa && dnsmasqAaaa,
                    chinaIpRouteEnabled = cnIp,
                    snifferAndSpeedEnabled = sniffer && tcpCc && uDelay,
                    autoUpdateEnabled = autoUp
                )
            )
        }

        snap
    }

    suspend fun runKeyAction(action: String) {
        val res = ubus("f50pro-keys", "run_action", JSONObject().put("action", action))
        if (res.optInt("ok", 1) == 0) throw IllegalStateException(res.optString("error", "操作失败"))
    }

    suspend fun toggleOpenClashViaLuci(enable: Boolean) = withContext(Dispatchers.IO) {
        val cookie = ensureLuciCookie()
        val conn = (URL("http://$host/cgi-bin/luci/admin/services/openclash/action").openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            connectTimeout = 8000
            readTimeout = 20000
            doOutput = true
            setRequestProperty("Content-Type", "application/x-www-form-urlencoded")
            setRequestProperty("Cookie", cookie)
        }
        OutputStreamWriter(conn.outputStream, Charsets.UTF_8).use {
            it.write("action=${if (enable) "start" else "stop"}")
        }
        val code = conn.responseCode
        conn.disconnect()
        if (code !in 200..299) throw IllegalStateException("切换 OpenClash 失败 (HTTP $code)")
    }

    suspend fun previewLed(wifi: LedColor, net: LedColor, wifiEffect: LedEffect = LedEffect.SOLID, netEffect: LedEffect = LedEffect.SOLID) {
        ubus("f50pro-keys", "preview_led", JSONObject()
            .put("wifi_color", wifi.api).put("wifi_effect", wifiEffect.api)
            .put("net_color", net.api).put("net_effect", netEffect.api)
            .put("name", "Android 预览").put("duration", 4))
    }

    suspend fun switchSimCard(cardId: Int) {
        val res = ubus("mu300dash", "data_sim_set", JSONObject().put("target", "f50pro-card-$cardId"))
        if (res.optInt("ok", 1) == 0) throw IllegalStateException(res.optString("error", "切卡失败"))
    }

    suspend fun probeSims() {
        ubus("f50pro-repeater", "probe_sims")
    }

    suspend fun resetModem() {
        ubus("mu300dash", "act", JSONObject().put("op", "modem-reset").put("arg", "").put("slot", "1"))
    }

    suspend fun scanWifi(): List<ScannedWifi> {
        val res = ubus("f50pro-repeater", "scan")
        val arr = res.optJSONArray("list") ?: res.optJSONArray("results") ?: JSONArray()
        val list = mutableListOf<ScannedWifi>()
        for (i in 0 until arr.length()) {
            val o = arr.getJSONObject(i)
            val ssid = o.optString("ssid").trim()
            if (ssid.isEmpty()) continue
            val ch = o.optInt("channel", 6)
            list += ScannedWifi(
                ssid = ssid,
                bssid = o.optString("bssid"),
                signal = o.optInt("signal", -70),
                channel = ch,
                band = o.optString("band").ifBlank { if (ch > 14) "5g" else "2g" },
                encryption = o.optString("encryption", "psk2")
            )
        }
        return list.sortedByDescending { it.signal }
    }

    suspend fun connectRepeater(wifi: ScannedWifi, key: String) {
        val res = ubus("f50pro-repeater", "connect", JSONObject()
            .put("ssid", wifi.ssid).put("key", key)
            .put("encryption", wifi.encryption.ifBlank { "psk2" })
            .put("band", wifi.band).put("channel", "${wifi.channel}"))
        if (res.optInt("ok", 1) == 0) throw IllegalStateException(res.optString("error", "连接中继失败"))
    }

    suspend fun disconnectRepeater() {
        ubus("f50pro-repeater", "disconnect", JSONObject().put("ap_band", "5g"))
    }

    suspend fun setRouteMode(mode: RouteMode) {
        val res = ubus("f50pro-repeater", "route_mode", JSONObject().put("mode", mode.api))
        if (res.optInt("ok", 1) == 0) throw IllegalStateException(res.optString("error", "切换出口模式失败"))
    }

    suspend fun updateHotspot(ssid: String, key: String) {
        val res = ubus("f50pro-repeater", "ap_config", JSONObject()
            .put("ssid", ssid).put("key", key).put("encryption", if (key.isEmpty()) "none" else "psk2"))
        if (res.optInt("ok", 1) == 0) throw IllegalStateException(res.optString("error", "修改热点失败"))
    }

    suspend fun fetchSms(): List<SmsMessage> {
        runCatching { ubus("mu300dash", "sms_sync", JSONObject().put("slot", "1")) }
        val res = ubus("mu300dash", "sms_list", JSONObject().put("page", "1").put("slot", "1"))
        val arr = res.optJSONArray("msgs") ?: JSONArray()
        val list = mutableListOf<SmsMessage>()
        for (i in 0 until arr.length()) {
            val m = arr.getJSONObject(i)
            list += SmsMessage(
                id = m.optString("id", "$i"),
                sender = m.optString("sender").ifBlank { m.optString("num", "未知号码") },
                body = m.optString("text").ifBlank { m.optString("body") },
                dateText = m.optString("date").ifBlank { m.optString("time") },
                unread = m.optBoolean("unread", m.optInt("unread", 0) == 1)
            )
        }
        return list
    }

    suspend fun sendSms(number: String, text: String) {
        val res = ubus("mu300dash", "sms_send", JSONObject()
            .put("num", number).put("text", text).put("channel", "cellular").put("slot", "1"))
        if (res.optInt("ok", 1) == 0) throw IllegalStateException(res.optString("error", "发送失败"))
    }

    suspend fun fetchAddons(): List<AddonItem> {
        val res = ubus("f50pro-addons", "status")
        val enabled = mutableSetOf<String>()
        res.optJSONArray("enabled_list")?.let { a ->
            for (i in 0 until a.length()) enabled += a.optString(i)
        }
        val arr = res.optJSONArray("addons") ?: JSONArray()
        val out = mutableListOf<AddonItem>()
        for (i in 0 until arr.length()) {
            val o = arr.getJSONObject(i)
            val id = o.optString("id")
            out += AddonItem(
                id = id,
                name = o.optString("name", id),
                version = o.optString("version"),
                description = o.optString("description"),
                enabled = enabled.contains(id) || o.optBoolean("enabled", false),
                protectedUi = o.optBoolean("protected_ui", false)
            )
        }
        return out
    }

    suspend fun setAddonEnabled(id: String, enable: Boolean) {
        val res = ubus("f50pro-addons", if (enable) "enable" else "disable", JSONObject().put("id", id))
        if (res.optInt("ok", 1) == 0) throw IllegalStateException(res.optString("error", "操作失败"))
    }

    suspend fun fetchFirmware(): FirmwareInfo {
        val res = ubus("f50pro-sysupgrade", "status")
        val r = res.optJSONObject("running")
        val rf = res.optJSONObject("rootfs")
        return FirmwareInfo(
            openwrtVersion = r?.optString("openwrt_version").orEmpty().ifBlank { "25.12.6" },
            imageVersion = r?.optString("image_version").orEmpty().ifBlank { "modular1" },
            kernel = r?.optString("kernel").orEmpty().ifBlank { "6.12.94" },
            diskFreeMb = (rf?.optInt("disk_free_kb", 1711500) ?: 1711500) / 1024
        )
    }

    suspend fun checkFirmwareReleases(): Pair<String?, Boolean> {
        val res = ubus("f50pro-sysupgrade", "check_releases")
        val latest = res.optString("latest_version").ifBlank { res.optString("latest") }.ifBlank { null }
        val hasUp = res.optBoolean("update_available", res.optBoolean("has_update", false))
        return latest to hasUp
    }

    // MARK: - LuCI Official OpenClash Upload / Restart / Subscribe

    suspend fun fetchLuciCookieHeader(): String = withContext(Dispatchers.IO) {
        ensureLuciCookie()
    }

    private suspend fun ensureLuciCookie(): String = withContext(Dispatchers.IO) {
        luciCookie?.let { return@withContext it }
        val body = "luci_username=root&luci_password=${URLEncoder.encode(password, "UTF-8")}"
        val conn = (URL("http://$host/cgi-bin/luci/").openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            instanceFollowRedirects = false
            doOutput = true
            connectTimeout = 6000
            readTimeout = 8000
            setRequestProperty("Content-Type", "application/x-www-form-urlencoded")
        }
        OutputStreamWriter(conn.outputStream).use { it.write(body) }
        val cookies = conn.headerFields["Set-Cookie"] ?: conn.headerFields["set-cookie"] ?: emptyList()
        conn.disconnect()
        val auth = cookies.map { it.substringBefore(';') }.firstOrNull { it.startsWith("sysauth") }
            ?: throw IllegalStateException("LuCI 登录失败，请检查密码")
        luciCookie = auth
        auth
    }

    suspend fun uploadAndActivateConfig(name: String, yaml: String): String = withContext(Dispatchers.IO) {
        val cookie = ensureLuciCookie()
        val safeBase = name.replace(Regex("[^A-Za-z0-9_-]"), "_").trim('_').ifBlank { "imported-android" }.take(36)
        val filename = "$safeBase.yaml"
        val boundary = "Boundary-F50Pro-${UUID.randomUUID()}"

        val upConn = (URL("http://$host/cgi-bin/luci/admin/services/openclash/upload_config").openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            doOutput = true
            connectTimeout = 10000
            readTimeout = 20000
            setRequestProperty("Cookie", cookie)
            setRequestProperty("Content-Type", "multipart/form-data; boundary=$boundary")
        }
        upConn.outputStream.use { os ->
            os.write("--$boundary\r\n".toByteArray())
            os.write("Content-Disposition: form-data; name=\"file\"; filename=\"$filename\"\r\n".toByteArray())
            os.write("Content-Type: application/x-yaml\r\n\r\n".toByteArray())
            os.write(yaml.toByteArray(Charsets.UTF_8))
            os.write("\r\n--$boundary--\r\n".toByteArray())
        }
        val upCode = upConn.responseCode
        if (upCode == 403) { luciCookie = null; throw IllegalStateException("登录过期，请重试") }
        if (upCode !in 200..299) throw IllegalStateException("上传配置失败 (HTTP $upCode)")
        upConn.disconnect()

        val actConn = (URL("http://$host/cgi-bin/luci/admin/services/openclash/action").openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            doOutput = true
            connectTimeout = 10000
            readTimeout = 25000
            setRequestProperty("Cookie", cookie)
            setRequestProperty("Content-Type", "application/x-www-form-urlencoded")
        }
        OutputStreamWriter(actConn.outputStream).use {
            it.write("action=restart&config_file=${URLEncoder.encode(filename, "UTF-8")}")
        }
        val actCode = actConn.responseCode
        actConn.disconnect()
        if (actCode !in 200..299) throw IllegalStateException("重启 OpenClash 失败 (HTTP $actCode)")
        filename
    }

    suspend fun restartOpenClashViaLuci() = withContext(Dispatchers.IO) {
        val cookie = ensureLuciCookie()
        val conn = (URL("http://$host/cgi-bin/luci/admin/services/openclash/action").openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"; doOutput = true; readTimeout = 25000
            setRequestProperty("Cookie", cookie)
            setRequestProperty("Content-Type", "application/x-www-form-urlencoded")
        }
        OutputStreamWriter(conn.outputStream).use { it.write("action=restart") }
        conn.responseCode
        conn.disconnect()
    }

    // MARK: - Mihomo :9090 REST API

    suspend fun fetchMihomoProxies(port: Int, secret: String): Triple<List<ProxyGroup>, Map<String, ProxyNode>, ProxyMode> =
        withContext(Dispatchers.IO) {
            val base = "http://$host:$port"
            val cfg = runCatching { mihomoReq("$base/configs", "GET", secret) }.getOrNull()
            val mode = ProxyMode.fromApi(cfg?.optString("mode"))
            val res = mihomoReq("$base/proxies", "GET", secret)
            val proxies = res.optJSONObject("proxies") ?: JSONObject()
            val groups = mutableListOf<ProxyGroup>()
            val nodes = mutableMapOf<String, ProxyNode>()

            val keys = proxies.keys()
            while (keys.hasNext()) {
                val name = keys.next()
                val item = proxies.optJSONObject(name) ?: continue
                val type = item.optString("type")
                val hist = item.optJSONArray("history")
                val delay = if (hist != null && hist.length() > 0) hist.getJSONObject(hist.length() - 1).optInt("delay") else null
                nodes[name] = ProxyNode(name, type, delay)
                val allArr = item.optJSONArray("all")
                if (allArr != null && allArr.length() > 0 && name != "GLOBAL" &&
                    type in listOf("Selector", "URLTest", "Fallback", "LoadBalance")
                ) {
                    val all = (0 until allArr.length()).map { allArr.optString(it) }
                    groups += ProxyGroup(name, type, item.optString("now", all.first()), all)
                }
            }
            groups.sortWith(compareByDescending<ProxyGroup> { it.type == "Selector" }.thenBy { it.name })
            Triple(groups, nodes, mode)
        }

    suspend fun selectProxy(group: String, node: String, port: Int, secret: String) = withContext(Dispatchers.IO) {
        val enc = URLEncoder.encode(group, "UTF-8").replace("+", "%20")
        mihomoReq("http://$host:$port/proxies/$enc", "PUT", secret, JSONObject().put("name", node))
    }

    suspend fun setMihomoMode(mode: ProxyMode, port: Int, secret: String) = withContext(Dispatchers.IO) {
        mihomoReq("http://$host:$port/configs", "PATCH", secret, JSONObject().put("mode", mode.api))
    }

    suspend fun testGroupDelay(
        group: String,
        port: Int,
        secret: String,
        testUrl: String = "http://www.gstatic.com/generate_204"
    ): Map<String, Int> = withContext(Dispatchers.IO) {
        val enc = URLEncoder.encode(group, "UTF-8").replace("+", "%20")
        val urlEnc = URLEncoder.encode(testUrl, "UTF-8")
        val res = mihomoReq("http://$host:$port/group/$enc/delay?timeout=5000&url=$urlEnc", "GET", secret)
        val out = mutableMapOf<String, Int>()
        val iter = res.keys()
        while (iter.hasNext()) {
            val k = iter.next()
            out[k] = res.optInt(k, 0)
        }
        out
    }

    suspend fun testProxyDelay(proxy: String, port: Int, secret: String, testUrl: String): Int = withContext(Dispatchers.IO) {
        val enc = URLEncoder.encode(proxy, "UTF-8").replace("+", "%20")
        val urlEnc = URLEncoder.encode(testUrl, "UTF-8")
        val res = mihomoReq("http://$host:$port/proxies/$enc/delay?timeout=5000&url=$urlEnc", "GET", secret)
        res.optInt("delay", 0)
    }

    suspend fun fetchSubscriptionQuota(urlStr: String): SubscriptionQuota? = withContext(Dispatchers.IO) {
        val trimmed = urlStr.trim()
        if (!trimmed.startsWith("http")) return@withContext null
        for (method in listOf("HEAD", "GET")) {
            val result = runCatching {
                val conn = (URL(trimmed).openConnection() as HttpURLConnection).apply {
                    requestMethod = method
                    connectTimeout = 6000
                    readTimeout = 8000
                    setRequestProperty("User-Agent", "clash.meta")
                }
                val header = conn.headerFields.entries
                    .firstOrNull { it.key?.equals("subscription-userinfo", ignoreCase = true) == true }
                    ?.value?.firstOrNull()
                conn.disconnect()
                header?.let { SubscriptionQuota.parse(it) }
            }.getOrNull()
            if (result != null) return@withContext result
        }
        null
    }

    private fun postJson(urlStr: String, body: JSONObject, fast: Boolean = false): JSONObject {
        val conn = (URL(urlStr).openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            doOutput = true
            connectTimeout = if (fast) 2500 else 5000
            readTimeout = if (fast) 3000 else 8000
            setRequestProperty("Content-Type", "application/json")
        }
        OutputStreamWriter(conn.outputStream).use { it.write(body.toString()) }
        val code = conn.responseCode
        val text = (if (code in 200..299) conn.inputStream else conn.errorStream)?.bufferedReader()?.readText().orEmpty()
        conn.disconnect()
        if (code !in 200..299) throw IllegalStateException("HTTP $code")
        return JSONObject(text)
    }

    private fun mihomoReq(urlStr: String, method: String, secret: String, body: JSONObject? = null): JSONObject {
        val conn = (URL(urlStr).openConnection() as HttpURLConnection).apply {
            requestMethod = method
            connectTimeout = 5000
            readTimeout = 10000
            if (secret.isNotBlank()) setRequestProperty("Authorization", "Bearer $secret")
            if (body != null) {
                doOutput = true
                setRequestProperty("Content-Type", "application/json")
            }
        }
        if (body != null) OutputStreamWriter(conn.outputStream).use { it.write(body.toString()) }
        val code = conn.responseCode
        val text = (if (code in 200..299) conn.inputStream else conn.errorStream)?.bufferedReader()?.readText().orEmpty()
        conn.disconnect()
        if (code !in 200..299) throw IllegalStateException("Mihomo HTTP $code")
        return if (text.isBlank()) JSONObject() else JSONObject(text)
    }
}
