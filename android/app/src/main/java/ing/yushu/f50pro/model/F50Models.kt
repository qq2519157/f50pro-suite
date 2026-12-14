package ing.yushu.f50pro.model

import androidx.compose.ui.graphics.Color
import java.util.Locale

enum class LedEffect(val api: String, val label: String) {
    SOLID("solid", "常亮"),
    SLOW("slow", "慢闪"),
    FAST("fast", "快闪"),
    DOUBLE("double", "双闪");

    fun isLitAtTick(tick: Int): Boolean = when (this) {
        SOLID -> true
        SLOW -> ((tick shr 2) and 1) == 0
        FAST -> (tick and 1) == 0
        DOUBLE -> {
            val phase = tick % 10
            phase == 0 || phase == 2
        }
    }

    companion object {
        fun fromApi(raw: String?): LedEffect = when (raw?.lowercase(Locale.US)) {
            "slow" -> SLOW
            "fast" -> FAST
            "double" -> DOUBLE
            else -> SOLID
        }
    }
}

enum class LedColor(val api: String, val colorName: String, val composeColor: Color) {
    YELLOW("yellow", "黄色", Color(0xFFFACC15)),
    PURPLE("purple", "紫色", Color(0xFFA855F7)),
    WHITE("white", "白色", Color(0xFFF8FAFC)),
    GREEN("green", "绿色", Color(0xFF22C55E)),
    CYAN("cyan", "青色", Color(0xFF06B6D4)),
    BLUE("blue", "蓝色", Color(0xFF3B82F6)),
    RED("red", "红色", Color(0xFFEF4444)),
    OFF("off", "熄灭", Color(0xFF6B7280));

    val label: String get() = labelWith(LedEffect.SOLID)

    fun labelWith(effect: LedEffect): String = if (this == OFF) "熄灭" else "$colorName${effect.label}"

    companion object {
        fun fromApi(raw: String?): LedColor = when (raw?.lowercase(Locale.US)) {
            "yellow" -> YELLOW
            "purple", "magenta" -> PURPLE
            "white" -> WHITE
            "green" -> GREEN
            "cyan" -> CYAN
            "blue" -> BLUE
            "red" -> RED
            else -> OFF
        }
    }
}

enum class RouteMode(val api: String, val title: String, val subtitle: String) {
    CELL_FIRST("cell_first", "流量卡优先", "双网热备 · 断卡切中继"),
    WIFI_FIRST("wifi_first", "Wi-Fi 优先", "先走酒店 Wi-Fi 省流"),
    WIFI_ONLY("wifi_only", "仅 Wi-Fi 中继", "阻断蜂窝 · 零流量"),
    CELL_ONLY("cell_only", "纯 5G 流量", "独享 5G 高速热点");

    companion object {
        fun fromApi(raw: String?): RouteMode = entries.firstOrNull { it.api == raw } ?: CELL_FIRST
    }
}

enum class ProxyMode(val api: String, val title: String) {
    RULE("rule", "规则分流"),
    GLOBAL("global", "全局代理"),
    DIRECT("direct", "全部直连");

    companion object {
        fun fromApi(raw: String?): ProxyMode = entries.firstOrNull { it.api == raw?.lowercase(Locale.US) } ?: RULE
    }
}

data class SimCardInfo(
    val cardId: Int,
    val channel: String,
    val label: String,
    val isExternal: Boolean,
    val isValid: Boolean,
    val isActive: Boolean,
    val operatorName: String
) {
    companion object {
        fun operatorLabel(plmn: String?): String = when (plmn) {
            "46001", "46006", "46009" -> "中国联通"
            "46000", "46002", "46004", "46007", "46008" -> "中国移动"
            "46003", "46005", "46011" -> "中国电信"
            "46015" -> "中国广电"
            else -> if (!plmn.isNullOrBlank()) plmn else "未识别"
        }
    }
}

data class ScannedWifi(
    val ssid: String,
    val bssid: String,
    val signal: Int,
    val channel: Int,
    val band: String,
    val encryption: String
)

data class ProxyNode(
    val name: String,
    val type: String,
    val delayMs: Int? = null
) {
    val delayText: String
        get() = when {
            delayMs == null -> "—"
            delayMs <= 0 -> "超时"
            else -> "$delayMs ms"
        }

    val delayColor: Color
        get() = when {
            delayMs == null -> Color.Gray
            delayMs <= 0 -> Color(0xFFEF4444)
            delayMs < 400 -> Color(0xFF22C55E)
            delayMs < 1100 -> Color(0xFFF59E0B)
            else -> Color(0xFFEF4444)
        }
}

enum class SpeedTestTarget(
    val title: String,
    val shortTitle: String,
    val testUrl: String,
    val tintColor: Color
) {
    GENERAL("综合", "综合", "http://www.gstatic.com/generate_204", Color(0xFF3B82F6)),
    YOUTUBE("YouTube", "YouTube", "https://www.youtube.com/generate_204", Color(0xFFEF4444)),
    X_TWITTER("X (推特)", "X", "https://x.com/favicon.ico", Color(0xFF64748B)),
    CHATGPT("ChatGPT", "ChatGPT", "https://chatgpt.com/cdn-cgi/trace", Color(0xFF10B981)),
    GOOGLE("Google", "Google", "https://www.google.com/generate_204", Color(0xFF6366F1)),
    NETFLIX("Netflix", "Netflix", "https://www.netflix.com/title/81280792", Color(0xFFF97316)),
    GITHUB("GitHub", "GitHub", "https://github.com/favicon.ico", Color(0xFFA855F7));

    companion object {
        val siteProbeTargets = listOf(YOUTUBE, X_TWITTER, CHATGPT, GOOGLE, NETFLIX, GITHUB)
    }
}

data class SiteProbeResult(
    val target: SpeedTestTarget,
    val delayMs: Int? = null,
    val isTesting: Boolean = false
) {
    val statusText: String
        get() = when {
            isTesting -> "测速中"
            delayMs == null -> "待测"
            delayMs > 0 -> "$delayMs ms"
            else -> "不通"
        }

    val statusColor: Color
        get() = when {
            isTesting || delayMs == null -> Color.Gray
            delayMs <= 0 -> Color(0xFFEF4444)
            delayMs < 400 -> Color(0xFF22C55E)
            delayMs < 1100 -> Color(0xFFF59E0B)
            else -> Color(0xFFEF4444)
        }
}

data class ProxyGroup(
    val name: String,
    val type: String,
    val now: String,
    val all: List<String>
)

data class SubscriptionItem(
    val sectionId: String,
    val name: String,
    val address: String,
    val enabled: Boolean
)

data class SubscriptionQuota(
    val usedBytes: Long,
    val totalBytes: Long,
    val expireTimestamp: Long?
) {
    val remainingBytes: Long get() = (totalBytes - usedBytes).coerceAtLeast(0L)
    val usedFraction: Float
        get() = if (totalBytes <= 0L) 0f else (usedBytes.toDouble() / totalBytes.toDouble()).toFloat().coerceIn(0f, 1f)
    val expireDateText: String?
        get() {
            val ts = expireTimestamp ?: return null
            if (ts <= 0L) return null
            return java.text.SimpleDateFormat("yyyy-MM-dd", java.util.Locale.US).format(java.util.Date(ts * 1000L))
        }

    companion object {
        fun parse(header: String): SubscriptionQuota? {
            val map = mutableMapOf<String, Long>()
            header.split(';').forEach { part ->
                val kv = part.split('=', limit = 2)
                if (kv.size == 2) {
                    map[kv[0].trim().lowercase()] = kv[1].trim().toLongOrNull() ?: 0L
                }
            }
            val total = map["total"] ?: return null
            if (total <= 0L) return null
            val used = (map["upload"] ?: 0L) + (map["download"] ?: 0L)
            return SubscriptionQuota(used, total, map["expire"])
        }
    }
}

data class SmsMessage(
    val id: String,
    val sender: String,
    val body: String,
    val dateText: String,
    val unread: Boolean
) {
    val verificationCode: String?
        get() {
            val r1 = Regex("(?:验证码|校验码|动态码|确认码|code|CODE)[^0-9A-Za-z]{0,8}([0-9]{4,8})")
            r1.find(body)?.groupValues?.getOrNull(1)?.let { return it }
            val r2 = Regex("\\b([0-9]{6})\\b")
            return r2.find(body)?.groupValues?.getOrNull(1)
        }
}

data class LedRuleInfo(
    val id: String,
    val name: String,
    val wifiColor: LedColor,
    val netColor: LedColor,
    val isMatched: Boolean,
    val wifiEffect: LedEffect = LedEffect.SOLID,
    val netEffect: LedEffect = LedEffect.SOLID
)

data class AddonItem(
    val id: String,
    val name: String,
    val version: String,
    val description: String,
    val enabled: Boolean,
    val protectedUi: Boolean
)

data class FirmwareInfo(
    val openwrtVersion: String = "25.12.6",
    val imageVersion: String = "f50pro-openwrt-25.12.6-modular1",
    val kernel: String = "6.12.94-u30pro-p1",
    val diskFreeMb: Int = 1711,
    val latestRelease: String? = null,
    val hasUpdate: Boolean = false
)

data class StagedConfig(
    val name: String,
    val yaml: String,
    val summary: String
)

enum class DiagState { PENDING, RUNNING, PASS, WARN, FAIL }

data class DiagStep(
    val id: String,
    val title: String,
    val state: DiagState,
    val detail: String,
    val fixTitle: String? = null,
    val fixActionId: String? = null
)

enum class DeviceProfile(val shortName: String, val badgeText: String) {
    F50_PRO("F50 Pro 专精", "已连 F50 Pro"),
    ZTE_MU300("中兴 5G 系列", "已连中兴 5G"),
    GENERIC_OPENWRT("通用 OpenWrt", "已连 OpenWrt")
}

data class DeviceCapabilities(
    val supportsF50ProKeys: Boolean = true,
    val supportsMu300Dash: Boolean = true,
    val supportsRepeater: Boolean = true,
    val supportsDualBoot: Boolean = true,
    val supportsAddons: Boolean = true,
    val supportsOpenClash: Boolean = true
) {
    companion object {
        val F50_PRO_FULL = DeviceCapabilities()
        val ZTE_MU300 = DeviceCapabilities(
            supportsF50ProKeys = false,
            supportsMu300Dash = true,
            supportsRepeater = false,
            supportsDualBoot = false,
            supportsAddons = false,
            supportsOpenClash = true
        )
        val GENERIC_OPENWRT = DeviceCapabilities(
            supportsF50ProKeys = false,
            supportsMu300Dash = false,
            supportsRepeater = false,
            supportsDualBoot = false,
            supportsAddons = false,
            supportsOpenClash = true
        )
    }
}

data class NetworkAuditItem(
    val id: String,
    val title: String,
    val detail: String,
    val passed: Boolean
)

data class NetworkOptimizationAudit(
    val available: Boolean = false,
    val lanIpv6Disabled: Boolean = false,
    val aaaaFiltered: Boolean = false,
    val chinaIpRouteEnabled: Boolean = false,
    val snifferAndSpeedEnabled: Boolean = false,
    val autoUpdateEnabled: Boolean = false
) {
    val items: List<NetworkAuditItem>
        get() = listOf(
            NetworkAuditItem(
                "ipv6",
                "封堵 LAN IPv6 泄露",
                if (lanIpv6Disabled) "已关闭 RA / DHCPv6 广播，避免手机刷外网转圈" else "LAN 侧仍在下发 IPv6，5G 下刷 YouTube / X 易转圈卡顿",
                lanIpv6Disabled
            ),
            NetworkAuditItem(
                "aaaa",
                "双端过滤 AAAA 解析",
                if (aaaaFiltered) "OpenClash 与 dnsmasq 已开启 AAAA 过滤" else "未完整开启 filter_aaaa，部分 App 可能优先走 IPv6 超时",
                aaaaFiltered
            ),
            NetworkAuditItem(
                "cnip",
                "绕过大陆 IP（降发热提速）",
                if (chinaIpRouteEnabled) "国内 App 流量直连绕过内核，机身更凉快" else "未开启 china_ip_route，刷国内软件易导致机身升温",
                chinaIpRouteEnabled
            ),
            NetworkAuditItem(
                "speed",
                "域名嗅探 + TCP 并发 + 统一延迟",
                if (snifferAndSpeedEnabled) "Sniffer、TCP 并发与统一真延迟已全开" else "部分高级网络提速选项未开启",
                snifferAndSpeedEnabled
            ),
            NetworkAuditItem(
                "autoupdate",
                "订阅定时自动更新",
                if (autoUpdateEnabled) "已开启定时自动更新，配合自动测速无感自愈" else "未开启自动更新，机场节点变动时需手动更新",
                autoUpdateEnabled
            )
        )

    val issueCount: Int get() = items.count { !it.passed }

    companion object {
        val F50_PRO_OPTIMIZED = NetworkOptimizationAudit(true, true, true, true, true, true)
        val SAMPLE_NEEDS_TUNING = NetworkOptimizationAudit(true, false, false, false, false, true)
    }
}

data class DeviceSnapshot(
    val deviceProfile: DeviceProfile = DeviceProfile.F50_PRO,
    val capabilities: DeviceCapabilities = DeviceCapabilities.F50_PRO_FULL,
    val networkAudit: NetworkOptimizationAudit = NetworkOptimizationAudit(),
    val model: String = "ZTE F50 Pro",
    val openwrtRelease: String = "OpenWrt 25.12.6",
    val uptimeSeconds: Int = 4920,
    val kernel: String = "OpenWrt 25.12.6",
    val socTempC: Double = 37.8,
    val modemTempC: Double = 38.4,
    val memTotalMb: Int = 1504,
    val memAvailMb: Int = 1260,
    val storageUsedMb: Int = 195,
    val storageTotalMb: Int = 2014,
    val cellularOnline: Boolean = true,
    val networkType: String = "5G SA",
    val operatorName: String = "中国联通",
    val band: String = "n78",
    val bandwidthMhz: Int = 100,
    val pci: Int = 571,
    val arfcn: Int = 627264,
    val rsrp: Double = -79.4,
    val rsrq: Double = -5.8,
    val sinr: Double = 28.7,
    val qosDownMbps: Int = 1000,
    val qosUpMbps: Int = 100,
    val todayUsedBytes: Long = 642_000_000L,
    val monthUsedBytes: Long = 14_820_000_000L,
    val downBps: Double = 2_450_000.0,
    val upBps: Double = 380_000.0,
    val apSsid: String = "F50Pro-OpenWrt",
    val apPassword: String = "",
    val apBand: String = "5GHz",
    val apChannel: String = "36",
    val clientCount: Int = 2,
    val repeaterConnected: Boolean = false,
    val repeaterSsid: String = "",
    val repeaterIp: String = "",
    val routeMode: RouteMode = RouteMode.CELL_FIRST,
    val openClashRunning: Boolean = true,
    val dataMode: String = "cell_only",
    val wifiLed: LedColor = LedColor.YELLOW,
    val wifiLedEffect: LedEffect = LedEffect.SOLID,
    val netLed: LedColor = LedColor.PURPLE,
    val netLedEffect: LedEffect = LedEffect.SOLID,
    val matchedLedName: String = "纯 SIM 流量 + OpenClash 开",
    val ledRules: List<LedRuleInfo> = defaultLedRules(),
    val activeCard: Int = 4,
    val simCards: List<SimCardInfo> = defaultSims(),
    val mihomoVersion: String = "v1.19.34",
    val mihomoPort: Int = 9090,
    val mihomoSecret: String = "",
    val proxyMode: ProxyMode = ProxyMode.RULE,
    val subscriptions: List<SubscriptionItem> = emptyList()
) {
    val signalQualityText: String
        get() = when {
            !cellularOnline -> "未连接"
            rsrp >= -80 -> "优秀"
            rsrp >= -95 -> "良好"
            rsrp >= -108 -> "一般"
            else -> "偏弱"
        }

    val wifiQrString: String
        get() {
            val s = apSsid.replace("\\", "\\\\").replace(";", "\\;")
            if (apPassword.isBlank()) return "WIFI:T:nopass;S:$s;;"
            val p = apPassword.replace("\\", "\\\\").replace(";", "\\;")
            return "WIFI:T:WPA;S:$s;P:$p;;"
        }

    val statusHeadline: String
        get() {
            if (deviceProfile == DeviceProfile.GENERIC_OPENWRT) {
                val proxy = if (openClashRunning) "OpenClash 运行中" else "原生直连"
                return "$model · $proxy"
            }
            val src = if (dataMode == "wifi_only" || (repeaterConnected && routeMode == RouteMode.WIFI_ONLY))
                "Wi-Fi 中继" else "$networkType · $operatorName"
            val proxy = if (openClashRunning) "一键代理已开" else "原生直连"
            return "$src · $proxy"
        }

    companion object {
        fun formatUptime(seconds: Int): String {
            if (seconds <= 0) return "—"
            val d = seconds / 86400
            val h = (seconds % 86400) / 3600
            val m = (seconds % 3600) / 60
            return when {
                d > 0 -> "${d}天${h}小时"
                h > 0 -> "${h}小时${m}分"
                else -> "${m.coerceAtLeast(1)} 分钟"
            }
        }

        fun demoPreview(profile: DeviceProfile): DeviceSnapshot = when (profile) {
            DeviceProfile.F50_PRO -> DeviceSnapshot(
                deviceProfile = DeviceProfile.F50_PRO,
                capabilities = DeviceCapabilities.F50_PRO_FULL,
                networkAudit = NetworkOptimizationAudit.F50_PRO_OPTIMIZED,
                model = "ZTE F50 Pro",
                apSsid = "F50Pro-OpenWrt"
            )
            DeviceProfile.ZTE_MU300 -> DeviceSnapshot(
                deviceProfile = DeviceProfile.ZTE_MU300,
                capabilities = DeviceCapabilities.ZTE_MU300,
                networkAudit = NetworkOptimizationAudit.SAMPLE_NEEDS_TUNING,
                model = "ZTE F50 / U30 Air",
                apSsid = "ZTE-5G-OpenWrt"
            )
            DeviceProfile.GENERIC_OPENWRT -> DeviceSnapshot(
                deviceProfile = DeviceProfile.GENERIC_OPENWRT,
                capabilities = DeviceCapabilities.GENERIC_OPENWRT,
                networkAudit = NetworkOptimizationAudit.SAMPLE_NEEDS_TUNING,
                model = "OpenWrt 通用软路由",
                apSsid = "OpenWrt-5G",
                cellularOnline = false,
                uptimeSeconds = 86420,
                memTotalMb = 2048,
                memAvailMb = 1480,
                wifiLed = LedColor.CYAN,
                netLed = LedColor.PURPLE
            )
        }
        fun formatBytes(bytes: Long): String {
            val gb = bytes / 1_073_741_824.0
            if (gb >= 1.0) return String.format(Locale.US, "%.2f GB", gb)
            val mb = bytes / 1_048_576.0
            if (mb >= 1.0) return String.format(Locale.US, "%.1f MB", mb)
            return String.format(Locale.US, "%.0f KB", (bytes / 1024.0).coerceAtLeast(0.0))
        }

        fun formatSpeed(bps: Double): String {
            val mb = bps / 1_048_576.0
            if (mb >= 1.0) return String.format(Locale.US, "%.1f MB/s", mb)
            val kb = bps / 1024.0
            if (kb >= 1.0) return String.format(Locale.US, "%.0f KB/s", kb)
            return String.format(Locale.US, "%.0f B/s", bps.coerceAtLeast(0.0))
        }

        fun disconnectedPlaceholder() = DeviceSnapshot(
            cellularOnline = false,
            repeaterConnected = false,
            openClashRunning = false,
            downBps = 0.0,
            upBps = 0.0,
            clientCount = 0,
            wifiLed = LedColor.OFF,
            wifiLedEffect = LedEffect.SOLID,
            netLed = LedColor.OFF,
            netLedEffect = LedEffect.SOLID,
            matchedLedName = "等待设备响应"
        )

        fun defaultSims() = listOf(
            SimCardInfo(4, "B", "外置 SIM 1", true, true, true, "中国联通"),
            SimCardInfo(1, "B", "内置 SIM 2", false, false, false, "内置待激活"),
            SimCardInfo(0, "A", "内置 SIM 1", false, false, false, "内置待激活"),
            SimCardInfo(3, "A", "外置 SIM 2", true, false, false, "未插卡")
        )

        fun defaultLedRules() = listOf(
            LedRuleInfo("led_cell_clash", "纯 SIM 流量 + OpenClash 开", LedColor.YELLOW, LedColor.PURPLE, true),
            LedRuleInfo("led_cell_direct", "纯 SIM 流量 + OpenClash 关", LedColor.WHITE, LedColor.GREEN, false),
            LedRuleInfo("led_wifi_clash", "Wi-Fi 中继 + OpenClash 开", LedColor.CYAN, LedColor.PURPLE, false),
            LedRuleInfo("led_wifi_direct", "Wi-Fi 中继 + OpenClash 关", LedColor.BLUE, LedColor.GREEN, false)
        )
    }
}
