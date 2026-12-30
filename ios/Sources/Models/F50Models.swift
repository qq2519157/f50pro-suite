import Foundation
import SwiftUI

// MARK: - Navigation & Mode Enums

enum ProTab: String, GlassTabMode, Hashable {
    case overview
    case proxy
    case network
    case tailscale
    case sms
    case system

    var id: String { rawValue }

    var sfSymbol: String {
        switch self {
        case .overview: return "antenna.radiowaves.left.and.right"
        case .proxy:    return "shield.lefthalf.filled"
        case .network:  return "wifi"
        case .tailscale: return "point.3.connected.trianglepath.dotted"
        case .sms:      return "message.fill"
        case .system:   return "switch.2"
        }
    }

    var shortTitle: String {
        switch self {
        case .overview: return "总览"
        case .proxy:    return "代理"
        case .network:  return "网络"
        case .tailscale: return "组网"
        case .sms:      return "短信"
        case .system:   return "系统"
        }
    }
}

// MARK: - Tailscale (luci-app-tailscale-community ubus object `tailscale`)

struct TailscalePeer: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let ips: String
    let online: Bool
    /// Direct endpoint when connected directly, otherwise the DERP relay region.
    let link: String
    let os: String
    let isExitNode: Bool
    let canBeExitNode: Bool
    let lastSeen: String
    let rxBytes: Int
    let txBytes: Int
}

struct TailscaleStatus: Equatable, Sendable {
    var checked: Bool = false
    /// `false` when the `tailscale` ubus object is absent (package not installed on the router).
    var available: Bool = false
    /// Raw luci-app status: "running" | "logout" | "stopped" | "".
    var backendState: String = ""
    var version: String = ""
    var tun: Bool = true
    var ipv4: String = ""
    var ipv6: String = ""
    var tailnet: String = ""
    var peers: [TailscalePeer] = []
    var health: [String] = []
    var advertisedRoutes: [String] = []
    var exitNode: String = ""
    var error: String = ""

    var isLoggedIn: Bool { backendState == "running" }
    var needsLogin: Bool { backendState == "logout" }
    var statusLabel: String {
        if !checked { return "检测中" }
        if !available { return "未安装" }
        switch backendState {
        case "running": return "已接入 Tailnet"
        case "logout": return "待授权登录"
        default: return "未运行 / 已停止"
        }
    }
}

// MARK: - Remembered uplink Wi-Fi profiles (ubus object `f50pro-wifi-profiles`, scripts/wifi-profiles module)

struct WifiProfile: Identifiable, Equatable, Sendable {
    let ssid: String
    var name: String = ""
    /// psk2 | sae-mixed | sae | psk | psk-mixed | none
    var encryption: String = "psk2"
    /// 2g | 5g | any
    var band: String = "any"
    /// Lower is tried first; equal priority → strongest signal wins.
    var priority: Int = 100
    var enabled: Bool = true
    /// The stored key is never returned by the router; this only tells whether one exists.
    var hasKey: Bool = false

    var id: String { ssid }

    var encryptionLabel: String {
        switch encryption {
        case "none": return "开放"
        case "psk": return "WPA"
        case "psk2": return "WPA2"
        case "psk-mixed": return "WPA/WPA2"
        case "sae": return "WPA3"
        case "sae-mixed": return "WPA2/WPA3"
        default: return encryption
        }
    }

    var bandLabel: String {
        switch band {
        case "2g": return "2.4 GHz"
        case "5g": return "5 GHz"
        default: return "自动频段"
        }
    }
}

struct WifiProfileSwitchRecord: Equatable, Sendable {
    var ts: Int = 0
    /// "auto" (watchdog) or "manual"
    var source: String = ""
    var from: String = ""
    var to: String = ""
    var result: String = ""
    var error: String = ""
    var failed: Bool { result == "error" }
}

struct WifiProfilesStatus: Equatable, Sendable {
    var checked: Bool = false
    /// `false` when the `f50pro-wifi-profiles` ubus object is absent (module not installed on the router).
    var available: Bool = false
    var autoSelect: Bool = true
    var agentRunning: Bool = false
    var routeMode: String = ""
    var staSSID: String = ""
    var staConnected: Bool = false
    var activeProfile: String = ""
    var profiles: [WifiProfile] = []
    var lastSwitch: WifiProfileSwitchRecord?
    /// ssid → backoff deadline (unix seconds); the agent skips these until then.
    var backoffUntil: [String: Int] = [:]
    var now: Int = 0
    var error: String = ""

    var isCellOnly: Bool { routeMode == "cell_only" }
    /// Agent state only; auto-select itself is a Toggle in the UI.
    var agentLabel: String {
        if !checked { return "检测中" }
        if !available { return "未安装" }
        if !agentRunning { return "守护未运行" }
        return "守护运行中"
    }

    func isBackingOff(_ ssid: String) -> Bool {
        (backoffUntil[ssid] ?? 0) > now
    }
}

/// Result of a manual `select`: the router checks visibility first unless forced.
enum WifiProfileSelectOutcome: Equatable, Sendable {
    case switching(to: String)
    case notVisible(message: String)
}

/// Pending "switch anyway?" confirmation for a profile that is currently not in range.
struct WifiProfileSwitchPrompt: Equatable, Sendable {
    let ssid: String
    let message: String
}

enum RouteMode: String, CaseIterable, Identifiable, Sendable {
    case cellFirst = "cell_first"
    case wifiFirst = "wifi_first"
    case wifiOnly  = "wifi_only"
    case cellOnly  = "cell_only"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cellFirst: return "流量卡优先"
        case .wifiFirst: return "Wi-Fi 优先"
        case .wifiOnly:  return "仅 Wi-Fi 中继"
        case .cellOnly:  return "纯 5G 流量"
        }
    }

    var subtitle: String {
        switch self {
        case .cellFirst: return "双网热备 · 断卡切中继"
        case .wifiFirst: return "先走酒店 Wi-Fi 省流"
        case .wifiOnly:  return "阻断蜂窝 · 零流量"
        case .cellOnly:  return "独享 5G 高速热点"
        }
    }

    var sfSymbol: String {
        switch self {
        case .cellFirst: return "antenna.radiowaves.left.and.right"
        case .wifiFirst: return "wifi"
        case .wifiOnly:  return "wifi.router"
        case .cellOnly:  return "bolt.fill"
        }
    }
}

enum ProxyMode: String, CaseIterable, Identifiable, Sendable {
    case rule   = "rule"
    case global = "global"
    case direct = "direct"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rule:   return "规则分流"
        case .global: return "全局代理"
        case .direct: return "全部直连"
        }
    }
}

enum LEDEffect: String, CaseIterable, Identifiable, Sendable {
    case solid
    case slow
    case fast
    case double

    var id: String { rawValue }

    init(apiValue: String?) {
        switch (apiValue ?? "").lowercased() {
        case "slow": self = .slow
        case "fast": self = .fast
        case "double": self = .double
        default: self = .solid
        }
    }

    var label: String {
        switch self {
        case .solid: return "常亮"
        case .slow: return "慢闪"
        case .fast: return "快闪"
        case .double: return "双闪"
        }
    }

    /// Mirrors /usr/sbin/f50pro-leds `effect_on(effect, tick)` (250ms tick cadence).
    func isLit(atTick tick: Int) -> Bool {
        switch self {
        case .solid:
            return true
        case .slow:
            return ((tick >> 2) & 1) == 0 // 1000ms on / 1000ms off
        case .fast:
            return (tick & 1) == 0        // 250ms on / 250ms off
        case .double:
            let phase = tick % 10         // 2.5s cycle: on-off-on-off*7
            return phase == 0 || phase == 2
        }
    }
}

enum LEDColor: String, CaseIterable, Identifiable, Sendable {
    case yellow, purple, white, green, cyan, blue, red, off

    var id: String { rawValue }

    init(apiValue: String?) {
        switch (apiValue ?? "").lowercased() {
        case "yellow": self = .yellow
        case "purple", "magenta": self = .purple
        case "white": self = .white
        case "green": self = .green
        case "cyan": self = .cyan
        case "blue": self = .blue
        case "red": self = .red
        default: self = .off
        }
    }

    var swiftUIColor: Color {
        switch self {
        case .yellow: return Color(red: 0.98, green: 0.80, blue: 0.08)
        case .purple: return Color(red: 0.66, green: 0.33, blue: 0.97)
        case .white:  return Color(red: 0.97, green: 0.98, blue: 1.0)
        case .green:  return Color(red: 0.13, green: 0.77, blue: 0.37)
        case .cyan:   return Color(red: 0.02, green: 0.71, blue: 0.83)
        case .blue:   return Color(red: 0.23, green: 0.51, blue: 0.96)
        case .red:    return Color(red: 0.94, green: 0.27, blue: 0.27)
        case .off:    return Color.gray.opacity(0.35)
        }
    }

    var colorName: String {
        switch self {
        case .yellow: return "黄色"
        case .purple: return "紫色"
        case .white:  return "白色"
        case .green:  return "绿色"
        case .cyan:   return "青色"
        case .blue:   return "蓝色"
        case .red:    return "红色"
        case .off:    return "熄灭"
        }
    }

    func label(effect: LEDEffect) -> String {
        guard self != .off else { return "熄灭" }
        return "\(colorName)\(effect.label)"
    }

    var label: String {
        label(effect: .solid)
    }
}

// MARK: - Domain Snapshots

struct SimCardInfo: Identifiable, Equatable, Sendable {
    let cardId: Int       // 0=内置1, 1=内置2, 3=外置2, 4=外置1
    let channel: String   // "A" or "B"
    let label: String
    let isExternal: Bool
    let isValid: Bool
    let isActive: Bool
    let operatorName: String

    var id: Int { cardId }

    static func operatorLabel(from plmn: String?) -> String {
        switch plmn ?? "" {
        case "46001", "46006", "46009": return "中国联通"
        case "46000", "46002", "46004", "46007", "46008": return "中国移动"
        case "46003", "46005", "46011": return "中国电信"
        case "46015": return "中国广电"
        default: return plmn?.isEmpty == false ? plmn! : "未识别"
        }
    }
}

struct ConnectedClient: Identifiable, Equatable, Sendable {
    let host: String
    let ip: String
    let mac: String
    var id: String { mac.isEmpty ? ip : mac }
}

struct ScannedWiFi: Identifiable, Equatable, Sendable {
    let ssid: String
    let bssid: String
    let signal: Int
    let channel: Int
    let band: String
    let encryption: String

    var id: String { "\(ssid)-\(bssid)-\(channel)" }

    var signalBars: Int {
        if signal >= -58 { return 3 }
        if signal >= -72 { return 2 }
        return 1
    }
}

struct ProxyNode: Identifiable, Equatable, Sendable {
    let name: String
    let type: String
    var delayMs: Int?   // nil = untested, 0 or <0 = timeout

    var id: String { name }

    var delayText: String {
        guard let delayMs else { return "—" }
        if delayMs <= 0 { return "超时" }
        return "\(delayMs) ms"
    }

    var delayColor: Color {
        guard let delayMs else { return .secondary }
        if delayMs <= 0 { return .red }
        if delayMs < 400 { return .green }
        if delayMs < 1100 { return .orange }
        return .red
    }
}

enum SpeedTestTarget: String, CaseIterable, Identifiable, Sendable {
    case general
    case youtube
    case xTwitter
    case chatgpt
    case google
    case netflix
    case github

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "综合"
        case .youtube: return "YouTube"
        case .xTwitter: return "X (推特)"
        case .chatgpt: return "ChatGPT"
        case .google: return "Google"
        case .netflix: return "Netflix"
        case .github: return "GitHub"
        }
    }

    var shortTitle: String {
        switch self {
        case .xTwitter: return "X"
        default: return title
        }
    }

    var testURL: String {
        switch self {
        case .general: return "http://www.gstatic.com/generate_204"
        case .youtube: return "https://www.youtube.com/generate_204"
        case .xTwitter: return "https://x.com/favicon.ico"
        case .chatgpt: return "https://chatgpt.com/cdn-cgi/trace"
        case .google: return "https://www.google.com/generate_204"
        case .netflix: return "https://www.netflix.com/title/81280792"
        case .github: return "https://github.com/favicon.ico"
        }
    }

    var icon: String {
        switch self {
        case .general: return "bolt.horizontal.fill"
        case .youtube: return "play.rectangle.fill"
        case .xTwitter: return "xmark.app.fill"
        case .chatgpt: return "sparkles"
        case .google: return "globe"
        case .netflix: return "film.fill"
        case .github: return "chevron.left.forwardslash.chevron.right"
        }
    }

    var tint: Color {
        switch self {
        case .general: return .blue
        case .youtube: return .red
        case .xTwitter: return .primary
        case .chatgpt: return .mint
        case .google: return .indigo
        case .netflix: return .orange
        case .github: return .purple
        }
    }

    static var siteProbeTargets: [SpeedTestTarget] {
        [.youtube, .xTwitter, .chatgpt, .google, .netflix, .github]
    }
}

struct SiteProbeResult: Identifiable, Equatable, Sendable {
    let target: SpeedTestTarget
    var delayMs: Int? // nil = untested, <=0 = timeout/error, >0 = ok ms
    var isTesting: Bool = false

    var id: String { target.id }

    var statusText: String {
        if isTesting { return "测速中" }
        guard let delayMs else { return "待测" }
        return delayMs > 0 ? "\(delayMs) ms" : "不通"
    }

    var statusColor: Color {
        if isTesting { return .secondary }
        guard let delayMs else { return .secondary }
        if delayMs <= 0 { return .red }
        if delayMs < 400 { return .green }
        if delayMs < 1100 { return .orange }
        return .red
    }
}

struct ProxyGroup: Identifiable, Equatable, Sendable {
    let name: String
    let type: String
    var now: String
    var all: [String]
    var id: String { name }
}

struct SubscriptionItem: Identifiable, Equatable, Sendable {
    let sectionId: String
    let name: String
    let address: String
    let enabled: Bool
    var id: String { sectionId }
}

struct SubscriptionQuota: Equatable, Sendable {
    let usedBytes: Int64
    let totalBytes: Int64
    let expireTimestamp: Int64?

    var remainingBytes: Int64 { max(0, totalBytes - usedBytes) }
    var usedFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1.0, max(0.0, Double(usedBytes) / Double(totalBytes)))
    }
    var expireDateText: String? {
        guard let ts = expireTimestamp, ts > 0 else { return nil }
        let d = Date(timeIntervalSince1970: TimeInterval(ts))
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }

    static func parse(header: String) -> SubscriptionQuota? {
        var vals: [String: Int64] = [:]
        for part in header.split(separator: ";") {
            let kv = part.split(separator: "=", maxSplits: 1)
            if kv.count == 2 {
                let k = kv[0].trimmingCharacters(in: .whitespaces).lowercased()
                let v = Int64(kv[1].trimmingCharacters(in: .whitespaces)) ?? 0
                vals[k] = v
            }
        }
        guard let total = vals["total"], total > 0 else { return nil }
        let used = (vals["upload"] ?? 0) + (vals["download"] ?? 0)
        return SubscriptionQuota(usedBytes: used, totalBytes: total, expireTimestamp: vals["expire"])
    }
}

struct SMSMessage: Identifiable, Equatable, Sendable {
    let id: String
    let sender: String
    /// Text returned by `mu300dash.sms_list`. The device only returns a ~44-byte `preview`
    /// per row, so this is a snippet until the full body is loaded via `mu300dash.sms_show`.
    let body: String
    let dateText: String
    let unread: Bool
    /// `true` when `body` came from the list `preview` field (not the full text).
    var isPreview: Bool = false
    /// Lazily populated full text from `mu300dash.sms_show`.
    var fullBody: String?
    /// Device direction field: `mt` = received, `mo` = sent.
    var direction: String?

    /// Full text once loaded; otherwise the list preview.
    var displayBody: String { fullBody ?? body }

    /// Extracts common 4-8 digit Chinese/international verification codes for 1-tap copy.
    var verificationCode: String? {
        let text = displayBody
        let patterns = [
            "(?:验证码|校验码|动态码|确认码|code|CODE)[^0-9A-Za-z]{0,8}([0-9]{4,8})",
            "\\b([0-9]{6})\\b"
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern),
               let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
               match.numberOfRanges > 1,
               let range = Range(match.range(at: 1), in: text) {
                return String(text[range])
            }
        }
        return nil
    }
}

struct LEDRuleInfo: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let wifiColor: LEDColor
    let wifiEffect: LEDEffect
    let netColor: LEDColor
    let netEffect: LEDEffect
    let isMatched: Bool

    init(
        id: String,
        name: String,
        wifiColor: LEDColor,
        wifiEffect: LEDEffect = .solid,
        netColor: LEDColor,
        netEffect: LEDEffect = .solid,
        isMatched: Bool
    ) {
        self.id = id
        self.name = name
        self.wifiColor = wifiColor
        self.wifiEffect = wifiEffect
        self.netColor = netColor
        self.netEffect = netEffect
        self.isMatched = isMatched
    }
}

struct AddonItem: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let version: String
    let description: String
    let category: String
    let enabled: Bool
    let protectedUI: Bool
}

struct FirmwareInfo: Equatable, Sendable {
    var openwrtVersion: String = "25.12.6"
    var imageVersion: String = "f50pro-openwrt-25.12.6-modular1"
    var kernel: String = "6.12.94-u30pro-p1"
    var diskFreeMB: Int = 1711
    var latestReleaseVersion: String? = nil
    var hasUpdate: Bool = false
}

struct StagedConfig: Codable, Equatable, Sendable {
    let name: String
    let yaml: String
    let summary: String
    let savedAt: Date
}

enum DiagnosticStatus: Equatable, Sendable {
    case pending
    case running
    case pass(String)
    case warn(String)
    case fail(String)
}

struct DiagnosticStep: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let icon: String
    var status: DiagnosticStatus
    var fixTitle: String? = nil
    var fixActionId: String? = nil
}

// MARK: - Device Profile, Capability Auto-Detection & Read-Only Network Audit

enum DeviceProfile: String, CaseIterable, Identifiable, Sendable {
    case f50Pro         // ZTE F50 Pro (MU3356) flagship full experience
    case zteMu300       // ZTE F50 / U30 Air / U30 Pro (mu300dash without f50pro-keys)
    case genericOpenWrt // Any standard OpenWrt + OpenClash / Mihomo router

    var id: String { rawValue }

    var shortName: String {
        switch self {
        case .f50Pro: return "F50 Pro 专精"
        case .zteMu300: return "中兴 5G 系列"
        case .genericOpenWrt: return "通用 OpenWrt"
        }
    }

    var badgeText: String {
        switch self {
        case .f50Pro: return "已连 F50 Pro"
        case .zteMu300: return "已连中兴 5G"
        case .genericOpenWrt: return "已连 OpenWrt"
        }
    }

    var subtitle: String {
        switch self {
        case .f50Pro: return "旗舰全功能 · 双灯数字孪生 + 红键 + 双系统"
        case .zteMu300: return "中兴 mu300 兼容 · 5G 信号 + 短信 + 代理测速"
        case .genericOpenWrt: return "通用 OpenWrt 降级兼容 · 代理导入 + 分平台测速 + 只读体检"
        }
    }
}

struct DeviceCapabilities: Equatable, Sendable {
    var supportsF50ProKeys: Bool = true
    var supportsMu300Dash: Bool = true
    var supportsRepeater: Bool = true
    var supportsDualBoot: Bool = true
    var supportsAddons: Bool = true
    var supportsOpenClash: Bool = true

    static let f50ProFull = DeviceCapabilities()
    static let zteMu300 = DeviceCapabilities(
        supportsF50ProKeys: false,
        supportsMu300Dash: true,
        supportsRepeater: false,
        supportsDualBoot: false,
        supportsAddons: false,
        supportsOpenClash: true
    )
    static let genericOpenWrt = DeviceCapabilities(
        supportsF50ProKeys: false,
        supportsMu300Dash: false,
        supportsRepeater: false,
        supportsDualBoot: false,
        supportsAddons: false,
        supportsOpenClash: true
    )
}

struct NetworkAuditItem: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let detail: String
    let passed: Bool
}

struct NetworkOptimizationBackup: Codable, Equatable, Sendable {
    let savedAt: Date
    let dnsmasqSection: String
    let dhcpLanRA: String
    let dhcpLanDHCPv6: String
    let dhcpLanNDP: String
    let dnsmasqFilterAAAA: String
    let ocFilterAAAA: String
    let ocChinaIP: String
    let ocSniffer: String
    let ocSnifferPureIP: String
    let ocTcpConcurrent: String
    let ocUnifiedDelay: String
    let ocAutoUpdate: String
    let ocAutoUpdateTime: String
}

struct NetworkOptimizationApplyReport: Equatable, Sendable {
    let backup: NetworkOptimizationBackup?
    let hookWritten: Bool
    let changeMarkerCleared: Bool
}

struct NetworkOptimizationAudit: Equatable, Sendable {
    var available: Bool = false
    var lanIPv6Disabled: Bool = false
    var aaaaFiltered: Bool = false
    var chinaIPRouteEnabled: Bool = false
    var snifferAndSpeedEnabled: Bool = false
    var autoUpdateEnabled: Bool = false
    var overwriteHookInstalled: Bool = false
    var changeMarkerClear: Bool = true
    var dnsmasqSection: String = ""

    var items: [NetworkAuditItem] {
        [
            NetworkAuditItem(
                id: "ipv6",
                title: "封堵 5G LAN IPv6 泄露",
                detail: lanIPv6Disabled ? "已关闭 RA / DHCPv6 / NDP 广播，避免手机刷外网转圈" : "LAN 侧仍在下发 IPv6，5G 下刷 YouTube / X 易转圈 5～10 秒",
                passed: lanIPv6Disabled
            ),
            NetworkAuditItem(
                id: "aaaa",
                title: "双端过滤 AAAA 解析",
                detail: aaaaFiltered ? "OpenClash 与 dnsmasq 已开启 AAAA 过滤" : "未完整开启 filter_aaaa，部分 App 可能优先尝试 IPv6 超时",
                passed: aaaaFiltered
            ),
            NetworkAuditItem(
                id: "cnip",
                title: "绕过大陆 IP（降发热提速）",
                detail: chinaIPRouteEnabled ? "国内 App 流量直连绕过内核，机身更凉快" : "未开启 china_ip_route，刷国内软件易导致机身升温",
                passed: chinaIPRouteEnabled
            ),
            NetworkAuditItem(
                id: "speed",
                title: "域名嗅探 + TCP 并发 + 统一延迟",
                detail: snifferAndSpeedEnabled ? "Sniffer、Pure-IP、TCP 并发与统一真延迟已全开" : "部分高级网络提速选项未开启",
                passed: snifferAndSpeedEnabled
            ),
            NetworkAuditItem(
                id: "autoupdate",
                title: "订阅定时自动更新",
                detail: autoUpdateEnabled ? "已开启定时自动更新，配合自动测速无感自愈" : "未开启自动更新，节点变动时需手动更新",
                passed: autoUpdateEnabled
            ),
            NetworkAuditItem(
                id: "hook",
                title: "国内 DNS（223.5.5.5/119.29.29.29）与 0.0.0.0 假节点覆写钩子",
                detail: overwriteHookInstalled ? "永久覆写钩子已就位，防 5G DNS 死锁并自动剔除 0.0.0.0/127.0.0.1 假节点" : "未安装永久覆写钩子，更新订阅易遇 DNS 死锁或选中 14ms 假节点",
                passed: overwriteHookInstalled
            ),
            NetworkAuditItem(
                id: "marker",
                title: "切配置状态标记（/tmp/openclash.change）",
                detail: changeMarkerClear ? "无残留标记，切订阅或重启可正常生成配置" : "检测到残留 /tmp/openclash.change，切换配置可能 0 节点空跑",
                passed: changeMarkerClear
            )
        ]
    }

    var passedCount: Int { items.filter(\.passed).count }
    var issueCount: Int { items.count - passedCount }

    static let f50ProOptimized = NetworkOptimizationAudit(
        available: true,
        lanIPv6Disabled: true,
        aaaaFiltered: true,
        chinaIPRouteEnabled: true,
        snifferAndSpeedEnabled: true,
        autoUpdateEnabled: true,
        overwriteHookInstalled: true,
        changeMarkerClear: true,
        dnsmasqSection: "cfg01411c"
    )

    static let sampleNeedsTuning = NetworkOptimizationAudit(
        available: true,
        lanIPv6Disabled: false,
        aaaaFiltered: false,
        chinaIPRouteEnabled: false,
        snifferAndSpeedEnabled: false,
        autoUpdateEnabled: true,
        overwriteHookInstalled: false,
        changeMarkerClear: true,
        dnsmasqSection: "cfg01411c"
    )
}

struct DeviceSnapshot: Equatable, Sendable {
    // Profile & Capabilities (Auto-detected on live connect)
    var deviceProfile: DeviceProfile = .f50Pro
    var capabilities: DeviceCapabilities = .f50ProFull
    var networkAudit: NetworkOptimizationAudit = NetworkOptimizationAudit()

    // System
    var model: String = "ZTE F50 Pro"
    var openwrtRelease: String = "OpenWrt 25.12.6"
    var kernel: String = "OpenWrt 25.12.6"
    var uptimeSeconds: Int = 0
    var activeSlot: String = "_b"
    var socTempC: Double = 37.2
    var modemTempC: Double = 38.4
    var memTotalMB: Int = 1504
    var memAvailMB: Int = 1260
    var storageUsedMB: Int = 200
    var storageTotalMB: Int = 2014

    // Cellular & 5G
    var cellularOnline: Bool = false
    var networkType: String = "5G SA"
    var operatorName: String = "中国联通"
    var band: String = "n5"
    var bandwidthMHz: Int = 15
    var pci: Int = 301
    var arfcn: Int = 176190
    var rsrp: Double = -68.2
    var rsrq: Double = -5.8
    var sinr: Double = 24.1
    var wanIPv4: String = ""
    var wanIPv6: String = ""
    var qosDownMbps: Int = 1000
    var qosUpMbps: Int = 100
    var todayUsedBytes: Int64 = 0
    var monthUsedBytes: Int64 = 0

    // Realtime Throughput (bytes/sec)
    var downBps: Double = 0
    var upBps: Double = 0

    // Wi-Fi AP & Repeater
    var apSSID: String = "F50Pro-OpenWrt"
    var apPassword: String = ""
    var apBand: String = "5GHz"

    var wifiQRString: String {
        let escSsid = apSSID.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: ";", with: "\\;")
        if apPassword.isEmpty {
            return "WIFI:T:nopass;S:\(escSsid);;"
        }
        let escPw = apPassword.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: ";", with: "\\;")
        return "WIFI:T:WPA;S:\(escSsid);P:\(escPw);;"
    }
    var apChannel: String = "36"
    var apClients: [ConnectedClient] = []
    var repeaterConnected: Bool = false
    var repeaterSSID: String = ""
    var repeaterIP: String = ""
    var routeMode: RouteMode = .cellFirst

    // OpenClash & LED Live State
    var openClashRunning: Bool = true
    var dataMode: String = "cell_only"
    var wifiLED: LEDColor = .yellow
    var wifiLEDEffect: LEDEffect = .solid
    var netLED: LEDColor = .purple
    var netLEDEffect: LEDEffect = .solid
    var matchedLEDName: String = "纯 SIM 流量 + OpenClash 开"
    var ledRules: [LEDRuleInfo] = []

    // SIM Matrix
    var activeCard: Int = 4
    var simCards: [SimCardInfo] = []

    // OpenClash / Mihomo Meta
    var mihomoVersion: String = "v1.19.34"
    var mihomoPort: Int = 9090
    var mihomoSecret: String = ""
    var proxyMode: ProxyMode = .rule
    var configPath: String = "/etc/openclash/config/template.yaml"
    var subscriptions: [SubscriptionItem] = []

    var signalQualityText: String {
        if !cellularOnline { return "未连接" }
        if rsrp >= -80 { return "优秀" }
        if rsrp >= -95 { return "良好" }
        if rsrp >= -108 { return "一般" }
        return "偏弱"
    }

    var signalQualityColor: Color {
        if !cellularOnline { return .secondary }
        if rsrp >= -80 { return .green }
        if rsrp >= -95 { return .blue }
        if rsrp >= -108 { return .orange }
        return .red
    }

    /// True when plugged into a cellular F50 Pro / mu300 device that is stuck on built-in SIM 0/1
    /// while offline or while external physical SIM 1 (card 4) is detected ready.
    var shouldSuggestExternalSim1: Bool {
        guard capabilities.supportsF50ProKeys || capabilities.supportsMu300Dash else { return false }
        guard activeCard == 0 || activeCard == 1 else { return false }
        if !cellularOnline { return true }
        if let ext1 = simCards.first(where: { $0.cardId == 4 }), ext1.isValid { return true }
        return false
    }

    var statusHeadline: String {
        if deviceProfile == .genericOpenWrt {
            let proxy = openClashRunning ? "OpenClash 运行中" : "原生直连"
            return "\(model) · \(proxy)"
        }
        let source = (dataMode == "wifi_only" || repeaterConnected && routeMode == .wifiOnly)
            ? "Wi-Fi 中继"
            : "\(networkType) · \(operatorName)"
        let proxy = openClashRunning ? "一键代理已开" : "原生直连"
        return "\(source) · \(proxy)"
    }

    static func formatUptime(_ seconds: Int) -> String {
        guard seconds > 0 else { return "—" }
        let d = seconds / 86400
        let h = (seconds % 86400) / 3600
        let m = (seconds % 3600) / 60
        if d > 0 { return "\(d)天\(h)小时" }
        if h > 0 { return "\(h)小时\(m)分" }
        return "\(max(1, m)) 分钟"
    }

    static func formatBytes(_ bytes: Int64) -> String {
        let gb = Double(bytes) / 1_073_741_824
        if gb >= 1 { return String(format: "%.2f GB", gb) }
        let mb = Double(bytes) / 1_048_576
        if mb >= 1 { return String(format: "%.1f MB", mb) }
        let kb = Double(bytes) / 1024
        return String(format: "%.0f KB", max(0, kb))
    }

    static func formatSpeed(_ bps: Double) -> String {
        let mbps = bps / 1_048_576
        if mbps >= 1 { return String(format: "%.1f MB/s", mbps) }
        let kbps = bps / 1024
        if kbps >= 1 { return String(format: "%.0f KB/s", kbps) }
        return String(format: "%.0f B/s", max(0, bps))
    }

    static var disconnectedPlaceholder: DeviceSnapshot {
        var s = DeviceSnapshot()
        s.cellularOnline = false
        s.repeaterConnected = false
        s.openClashRunning = false
        s.downBps = 0
        s.upBps = 0
        s.apClients = []
        s.wifiLED = .off
        s.wifiLEDEffect = .solid
        s.netLED = .off
        s.netLEDEffect = .solid
        s.matchedLEDName = "等待设备响应"
        return s
    }

    static var demoPreview: DeviceSnapshot {
        demoPreview(for: .f50Pro)
    }

    static func demoPreview(for profile: DeviceProfile) -> DeviceSnapshot {
        var s = DeviceSnapshot()
        s.deviceProfile = profile
        switch profile {
        case .f50Pro:
            s.capabilities = .f50ProFull
            s.networkAudit = .f50ProOptimized
            s.model = "ZTE F50 Pro"
            s.apSSID = "F50Pro-OpenWrt"
        case .zteMu300:
            s.capabilities = .zteMu300
            s.networkAudit = .sampleNeedsTuning
            s.model = "ZTE F50 / U30 Air"
            s.apSSID = "ZTE-5G-OpenWrt"
        case .genericOpenWrt:
            s.capabilities = .genericOpenWrt
            s.networkAudit = .sampleNeedsTuning
            s.model = "OpenWrt 通用软路由"
            s.apSSID = "OpenWrt-5G"
            s.cellularOnline = false
            s.wanIPv4 = "192.168.1.1"
            s.uptimeSeconds = 86420
            s.memTotalMB = 2048
            s.memAvailMB = 1480
            s.openClashRunning = true
            s.wifiLED = .cyan
            s.netLED = .purple
            return s
        }
        s.cellularOnline = true
        s.wanIPv4 = "10.170.158.189"
        s.uptimeSeconds = 4920
        s.downBps = 2_450_000
        s.upBps = 380_000
        s.todayUsedBytes = 642_000_000
        s.monthUsedBytes = 14_820_000_000
        s.apClients = [
            ConnectedClient(host: "iPhone 17 Pro", ip: "192.168.77.118", mac: "AA:BB:CC:11:22:33"),
            ConnectedClient(host: "MacBook Pro", ip: "192.168.77.142", mac: "AA:BB:CC:44:55:66")
        ]
        s.simCards = [
            SimCardInfo(cardId: 4, channel: "B", label: "外置 SIM 1", isExternal: true, isValid: true, isActive: true, operatorName: "中国联通"),
            SimCardInfo(cardId: 1, channel: "B", label: "内置 SIM 2", isExternal: false, isValid: false, isActive: false, operatorName: "待激活"),
            SimCardInfo(cardId: 0, channel: "A", label: "内置 SIM 1", isExternal: false, isValid: false, isActive: false, operatorName: "待激活"),
            SimCardInfo(cardId: 3, channel: "A", label: "外置 SIM 2", isExternal: true, isValid: false, isActive: false, operatorName: "未插卡")
        ]
        s.ledRules = [
            LEDRuleInfo(id: "led_cell_clash", name: "纯 SIM 流量 + OpenClash 开", wifiColor: .yellow, netColor: .purple, isMatched: true),
            LEDRuleInfo(id: "led_cell_direct", name: "纯 SIM 流量 + OpenClash 关", wifiColor: .white, netColor: .green, isMatched: false),
            LEDRuleInfo(id: "led_wifi_clash", name: "Wi-Fi 中继 + OpenClash 开", wifiColor: .cyan, netColor: .purple, isMatched: false),
            LEDRuleInfo(id: "led_wifi_direct", name: "Wi-Fi 中继 + OpenClash 关", wifiColor: .blue, netColor: .green, isMatched: false)
        ]
        return s
    }
}
