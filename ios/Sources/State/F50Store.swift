import Foundation
import SwiftUI
import Observation
import Network

enum ConnectionState: Equatable {
    case idle
    case connecting
    case connected
    case reconnecting
    case demoMode
    case failed(String)

    var badgeText: String {
        switch self {
        case .idle: return "未连接"
        case .connecting: return "连接中"
        case .connected: return "已连 F50 Pro"
        case .reconnecting: return "断开·重连中"
        case .demoMode: return "离线演示"
        case .failed: return "未连上"
        }
    }

    var dotColor: Color {
        switch self {
        case .connected: return .green
        case .connecting, .reconnecting: return .orange
        case .demoMode: return .cyan
        case .idle, .failed: return .red
        }
    }

    var isLiveOrDemo: Bool {
        self == .connected || self == .demoMode
    }
}

@MainActor
@Observable
final class F50Store {
    // MARK: - Mode State (Default: 极简老板模式; 1-Tap Switch to 高级功能模式)
    var isAdvancedMode: Bool = false
    var activeProTab: ProTab = .overview

    // MARK: - Connection & Credentials
    var routerHost: String
    var routerPassword: String
    var connectionState: ConnectionState = .idle
    var snapshot: DeviceSnapshot = .demoPreview
    var demoProfile: DeviceProfile = .f50Pro

    var connectedBadgeText: String {
        switch connectionState {
        case .connected: return snapshot.deviceProfile.badgeText
        case .demoMode: return "演示·\(snapshot.deviceProfile.shortName)"
        default: return connectionState.badgeText
        }
    }

    var sshOptimizeCommand: String {
        "ssh root@\(routerHost) 'sh -s' < scripts/f50pro-net-optimize.sh"
    }

    var sshAuditCommand: String {
        "ssh root@\(routerHost) 'sh -s -- --check' < scripts/f50pro-net-optimize.sh"
    }

    // MARK: - Sub-Feature Data
    var proxyGroups: [ProxyGroup] = []
    var proxyNodes: [String: ProxyNode] = [:]
    var selectedProxyGroupName: String = ""
    var isTestingDelay: Bool = false
    var selectedSpeedTestTarget: SpeedTestTarget = .youtube
    var siteProbeResults: [SiteProbeResult] = SpeedTestTarget.siteProbeTargets.map { SiteProbeResult(target: $0) }
    var isProbingSites: Bool = false
    var subscriptionQuota: SubscriptionQuota? = nil

    var scannedWiFi: [ScannedWiFi] = []
    var isScanningWiFi: Bool = false

    var smsList: [SMSMessage] = []
    var isLoadingSMS: Bool = false
    /// Pagination reported by `mu300dash.sms_list` (10 rows per page on device).
    var smsPage: Int = 1
    var smsPages: Int = 1
    var smsTotal: Int = 0
    var isLoadingMoreSMS: Bool = false
    /// Message ids whose full body is currently being fetched via `mu300dash.sms_show`.
    var smsBodyLoading: Set<String> = []

    // MARK: - Tailscale
    var tailscale = TailscaleStatus()
    var isLoadingTailscale: Bool = false
    var isTailscaleBusy: Bool = false
    /// Authorization URL returned by `tailscale.do_login` while the node is logged out.
    var tailscaleLoginURL: String = ""

    // MARK: - Remembered uplink Wi-Fi profiles
    var wifiProfiles = WifiProfilesStatus()
    var isLoadingWifiProfiles: Bool = false
    var isWifiProfilesBusy: Bool = false
    /// Set when a manual switch targets a profile that is not in range; the UI asks before forcing it.
    var wifiProfilesConfirmSwitch: WifiProfileSwitchPrompt?
    var isChangingPassword: Bool = false

    // MARK: - Busy & Feedback State
    var isTogglingProxy: Bool = false
    var isRunningAction: Bool = false
    var toastMessage: String?
    var toastIsError: Bool = false

    // MARK: - Active Non-Interrupting Sheets
    var showConnectSheet: Bool = false
    var showProxySheet: Bool = false
    var showRepeaterSheet: Bool = false
    var showQuickToolsSheet: Bool = false
    var showManualSheet: Bool = false
    var showSubscriptionSheet: Bool = false
    var showSmartImportSheet: Bool = false
    var showDiagnosticsSheet: Bool = false
    var showAddonsSheet: Bool = false
    var showWebAdminSheet: Bool = false
    var webAdminPortal: WebAdminPortal = .luci
    var incomingImportText: String = ""
    var isImportingConfig: Bool = false

    // MARK: - Staged Offline Import Queue, Quota, Addons, Optimization Backup & Diagnostics
    var stagedConfig: StagedConfig?
    var networkOptimizationBackup: NetworkOptimizationBackup?
    var isApplyingNetworkOptimization: Bool = false
    var monthlyQuotaGB: Double
    var addons: [AddonItem] = []
    var firmwareInfo: FirmwareInfo = FirmwareInfo()
    var isCheckingFirmware: Bool = false
    var diagnosticSteps: [DiagnosticStep] = []
    var isRunningDiagnostics: Bool = false

    // MARK: - Magpie-Style Suite Auto-Updater (Mirror Prefix + 3-Way Release Probe)
    var updateMirror: String
    var latestSuiteTag: String? = nil
    var latestSuiteDownloadURL: String? = nil
    var latestSuiteReleaseURL: String? = nil
    var isCheckingSuiteUpdate: Bool = false
    var hasNewSuiteUpdate: Bool = false
    var suiteUpdateStatusText: String = "支持 3 路容错探测；纯局域网连入 F50 Pro 时静默跳过不打扰。"
    var suiteUpdateStatusIsError: Bool = false
    private var hasScheduledStartupUpdateCheck: Bool = false
    private var lastSuiteUpdateCheckAt: Double = 0
    private let suiteSilentUpdateInterval: Double = 6 * 60 * 60

    var currentAppVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String)
            .flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
            ?? F50SuiteUpdater.defaultFallbackVersion
    }

    var routerUpgradeCommand: String {
        F50SuiteUpdater.buildUpgradeCommand(mirrorRaw: updateMirror, routerHost: routerHost)
    }

    var preferredSuiteDownloadURL: URL? {
        let v = F50SuiteUpdater.validateAndNormalizeMirror(updateMirror)
        let prefix = v.error == nil ? v.prefix : ""
        let fallback: String
        if let tag = latestSuiteTag, !tag.isEmpty {
            fallback = F50SuiteUpdater.wrapGitHubURL("https://github.com/\(F50SuiteUpdater.githubRepo)/releases/tag/\(tag)", mirrorPrefix: prefix)
        } else {
            fallback = F50SuiteUpdater.wrapGitHubURL("https://github.com/\(F50SuiteUpdater.githubRepo)/releases/latest", mirrorPrefix: prefix)
        }
        return URL(string: latestSuiteDownloadURL ?? latestSuiteReleaseURL ?? fallback)
    }

    // MARK: - 3-Channel Native Haptics
    var hapticSelectionTrigger: Int = 0
    var hapticImpactTrigger: Int = 0
    var hapticSuccessTrigger: Int = 0

    // MARK: - Speed History for Living Sparkline
    var downSpeedHistory: [Double] = [180_000, 420_000, 960_000, 1_400_000, 2_100_000, 1_850_000, 2_450_000]

    private let api = F50ProAPIClient()
    private var pollTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var pathMonitor: NWPathMonitor?
    private let pathQueue = DispatchQueue(label: "ing.yushu.f50pro.netmonitor", qos: .utility)
    private var hasReceivedInitialPath = false
    private var consecutivePollFailures: Int = 0
    private var isPollInFlight: Bool = false

    init() {
        let savedHost = UserDefaults.standard.string(forKey: "f50pro.host") ?? "192.168.77.1"
        let savedPass = KeychainStore.load(account: "openwrt_root_password") ?? ""
        self.routerHost = savedHost
        self.routerPassword = savedPass
        let savedQuota = UserDefaults.standard.double(forKey: "f50pro.monthlyQuotaGB")
        self.monthlyQuotaGB = savedQuota > 0 ? savedQuota : 100.0
        self.updateMirror = UserDefaults.standard.string(forKey: "f50pro.updateMirror") ?? ""
        self.lastSuiteUpdateCheckAt = UserDefaults.standard.double(forKey: "f50pro.lastSuiteUpdateCheckAt")
        if let data = UserDefaults.standard.data(forKey: "f50pro.stagedConfig"),
           let decoded = try? JSONDecoder().decode(StagedConfig.self, from: data) {
            self.stagedConfig = decoded
        }
        if let bkData = UserDefaults.standard.data(forKey: "f50pro.netOptBackup"),
           let bk = try? JSONDecoder().decode(NetworkOptimizationBackup.self, from: bkData) {
            self.networkOptimizationBackup = bk
        }
        if savedPass.isEmpty {
            self.snapshot = .demoPreview
            loadDemoAuxiliaryData()
        } else {
            self.snapshot = .disconnectedPlaceholder
            self.downSpeedHistory = []
        }
    }

    var quotaUsageFraction: Double {
        guard monthlyQuotaGB > 0 else { return 0 }
        let usedGB = Double(snapshot.monthUsedBytes) / 1_073_741_824.0
        return min(1.5, usedGB / monthlyQuotaGB)
    }

    var quotaWarningLevel: Int { // 0 = ok, 1 = >80%, 2 = >95%
        if quotaUsageFraction >= 0.95 { return 2 }
        if quotaUsageFraction >= 0.80 { return 1 }
        return 0
    }

    func updateMonthlyQuotaGB(_ gb: Double) {
        monthlyQuotaGB = max(0, gb)
        UserDefaults.standard.set(monthlyQuotaGB, forKey: "f50pro.monthlyQuotaGB")
        hapticSelectionTrigger += 1
    }

    // MARK: - Lifecycle

    func start() {
        startNetworkMonitor()
        scheduleSilentSuiteUpdateCheckIfNeeded()
        if routerPassword.isEmpty {
            connectionState = .demoMode
            return
        }
        Task {
            await connectAndPoll()
        }
    }

    func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
        stopNetworkMonitor()
    }

    func handleEnteredBackground() {
        pollTask?.cancel()
        pollTask = nil
    }

    func handleBecameActive() {
        guard !routerPassword.isEmpty, connectionState != .demoMode else { return }
        startNetworkMonitor()
        if pollTask == nil {
            startPollingLoop()
        }
        Task {
            await probeRouterNow(announceRecovery: connectionState != .connected)
        }
    }

    func retryReconnectNow() async {
        guard !routerPassword.isEmpty else {
            showConnectSheet = true
            return
        }
        hapticSelectionTrigger += 1
        showToast("正在尝试重新连接 \(routerHost)...")
        await probeRouterNow(announceRecovery: true)
    }

    func openWebAdmin(_ portal: WebAdminPortal = .luci) {
        hapticSelectionTrigger += 1
        webAdminPortal = portal
        showWebAdminSheet = true
    }

    func fetchLuCIWebCookies() async -> [HTTPCookie] {
        guard !routerPassword.isEmpty else { return [] }
        await api.configure(host: routerHost, username: "root", password: routerPassword)
        return (try? await api.fetchLuCISessionCookies()) ?? []
    }

    private func startNetworkMonitor() {
        guard pathMonitor == nil else { return }
        hasReceivedInitialPath = false
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let isSatisfied = (path.status == .satisfied)
            let usesWiFi = path.usesInterfaceType(.wifi)
            Task { @MainActor [weak self] in
                self?.handleNetworkPathChange(isSatisfied: isSatisfied, usesWiFi: usesWiFi)
            }
        }
        monitor.start(queue: pathQueue)
        pathMonitor = monitor
    }

    private func stopNetworkMonitor() {
        pathMonitor?.cancel()
        pathMonitor = nil
        hasReceivedInitialPath = false
    }

    private func handleNetworkPathChange(isSatisfied: Bool, usesWiFi: Bool) {
        if !hasReceivedInitialPath {
            hasReceivedInitialPath = true
            return
        }
        guard !routerPassword.isEmpty, connectionState != .demoMode else { return }
        if !isSatisfied && connectionState == .connected {
            Task { await transitionToReconnecting(reason: "网络已断开，正在等待 F50 Pro 重连") }
            return
        }
        // Network interface changed (e.g. Wi-Fi dropped or rejoined F50Pro-OpenWrt): probe immediately!
        if usesWiFi || connectionState == .connected {
            Task { await probeRouterNow(announceRecovery: connectionState != .connected) }
        }
    }

    func toggleAdvancedMode() {
        hapticSelectionTrigger += 1
        withAnimation(.snappy(duration: 0.28)) {
            isAdvancedMode.toggle()
        }
        if isAdvancedMode {
            showToast("已切换至高级功能模式")
            if connectionState == .connected {
                Task { await refreshProxies() }
            }
        } else {
            showToast("已返回极简模式")
        }
    }

    func selectProTab(_ tab: ProTab) {
        guard tab != activeProTab else { return }
        hapticSelectionTrigger += 1
        withAnimation(.snappy(duration: 0.26)) {
            activeProTab = tab
        }
        if connectionState == .connected {
            if tab == .proxy { Task { await refreshProxies() } }
            if tab == .sms { Task { await refreshSMS() } }
            if tab == .tailscale { Task { await refreshTailscale() } }
            if tab == .network { Task { await refreshWifiProfiles() } }
        }
    }

    // MARK: - Tailscale

    func refreshTailscale() async {
        guard connectionState == .connected, !isLoadingTailscale else { return }
        isLoadingTailscale = true
        defer { isLoadingTailscale = false }
        do {
            tailscale = try await api.fetchTailscaleStatus()
            if tailscale.isLoggedIn { tailscaleLoginURL = "" }
        } catch {
            let msg = error.localizedDescription
            if msg.localizedCaseInsensitiveContains("not found") || msg.localizedCaseInsensitiveContains("method")
                || msg.localizedCaseInsensitiveContains("no object") {
                tailscale = TailscaleStatus(checked: true, available: false)
            } else {
                tailscale.error = msg
            }
        }
    }

    /// Asks the router to start `tailscale login`; the returned URL must be opened in Safari.
    func startTailscaleLogin() async {
        guard connectionState == .connected, !isTailscaleBusy else { return }
        isTailscaleBusy = true
        defer { isTailscaleBusy = false }
        hapticImpactTrigger += 1
        do {
            let url = try await api.startTailscaleLogin()
            tailscaleLoginURL = url
            tailscale.backendState = "logout"
            showToast("已获取授权链接，请在 Safari 打开完成登录", isError: false)
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func logoutTailscale() async {
        guard connectionState == .connected, !isTailscaleBusy else { return }
        isTailscaleBusy = true
        defer { isTailscaleBusy = false }
        do {
            try await api.logoutTailscale()
            tailscaleLoginURL = ""
            hapticSuccessTrigger += 1
            showToast("已退出 Tailscale 登录")
            await refreshTailscale()
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    // MARK: - Remembered uplink Wi-Fi profiles

    func refreshWifiProfiles() async {
        guard connectionState == .connected, !isLoadingWifiProfiles else { return }
        isLoadingWifiProfiles = true
        defer { isLoadingWifiProfiles = false }
        do {
            wifiProfiles = try await api.fetchWifiProfilesStatus()
        } catch {
            let msg = error.localizedDescription
            if msg.localizedCaseInsensitiveContains("not found") || msg.localizedCaseInsensitiveContains("method")
                || msg.localizedCaseInsensitiveContains("no object") {
                wifiProfiles = WifiProfilesStatus(checked: true, available: false)
            } else {
                wifiProfiles.error = msg
            }
        }
    }

    func setWifiProfilesAutoSelect(_ enabled: Bool) async {
        guard connectionState == .connected, !isWifiProfilesBusy else { return }
        isWifiProfilesBusy = true
        defer { isWifiProfilesBusy = false }
        do {
            wifiProfiles.autoSelect = try await api.setWifiProfilesAutoSelect(enabled)
            hapticSuccessTrigger += 1
            showToast(enabled ? "自动选网已开启" : "自动选网已关闭：掉线后只尝试当前上级 Wi-Fi")
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    /// Remembers the uplink the repeater is configured with right now (key + encryption come from the router).
    func captureCurrentWifiProfile() async {
        guard connectionState == .connected, !isWifiProfilesBusy else { return }
        isWifiProfilesBusy = true
        defer { isWifiProfilesBusy = false }
        let ssid = wifiProfiles.staSSID
        let known = wifiProfiles.profiles.contains { $0.ssid == ssid }
        do {
            try await api.captureCurrentWifiProfile()
            hapticSuccessTrigger += 1
            showToast(known ? "已更新「\(ssid)」的档案" : "已记住「\(ssid)」，下次到这里会自动连接")
            await refreshWifiProfiles()
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    /// `key` is `nil` when editing (the router keeps the stored password). Returns `false` when the router rejected it.
    @discardableResult
    func saveWifiProfile(_ profile: WifiProfile, key: String?, isNew: Bool) async -> Bool {
        guard connectionState == .connected, !isWifiProfilesBusy else { return false }
        isWifiProfilesBusy = true
        defer { isWifiProfilesBusy = false }
        do {
            try await api.saveWifiProfile(ssid: profile.ssid, key: key, encryption: profile.encryption, band: profile.band,
                                          priority: profile.priority, enabled: profile.enabled, name: profile.name)
            hapticSuccessTrigger += 1
            showToast(isNew ? "已记住「\(profile.ssid)」" : "档案「\(profile.ssid)」已更新")
            await refreshWifiProfiles()
            return true
        } catch {
            showToast(error.localizedDescription, isError: true)
            return false
        }
    }

    func removeWifiProfile(_ ssid: String) async {
        guard connectionState == .connected, !isWifiProfilesBusy else { return }
        isWifiProfilesBusy = true
        defer { isWifiProfilesBusy = false }
        do {
            try await api.removeWifiProfile(ssid: ssid)
            hapticSuccessTrigger += 1
            showToast("已忘记「\(ssid)」")
            await refreshWifiProfiles()
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    /// Manual switch. Without `force` the router checks visibility first and we ask the user when the
    /// profile is not in range (a switch to an absent network costs the 25 s fail-safe AP + recovery).
    func selectWifiProfile(_ ssid: String, force: Bool = false) async {
        guard connectionState == .connected, !isWifiProfilesBusy else { return }
        isWifiProfilesBusy = true
        defer { isWifiProfilesBusy = false }
        hapticImpactTrigger += 1
        do {
            switch try await api.selectWifiProfile(ssid: ssid, force: force) {
            case .notVisible(let message):
                wifiProfilesConfirmSwitch = WifiProfileSwitchPrompt(ssid: ssid, message: message)
                hapticSelectionTrigger += 1
            case .switching(let target):
                wifiProfilesConfirmSwitch = nil
                showToast("正在切换到「\(target)」（25 秒防失联保护生效）")
                try? await Task.sleep(for: .seconds(3))
                await refreshSnapshotSilently()
                await refreshWifiProfiles()
            }
        } catch {
            showToast("切换失败：\(error.localizedDescription)", isError: true)
        }
    }

    /// Called right after a successful repeater join so the auto-select agent can come back to that network later.
    func rememberRepeaterJoin(wifi: ScannedWiFi, password: String, name: String) async {
        guard connectionState == .connected else { return }
        let nextPriority = min((wifiProfiles.profiles.map(\.priority).max() ?? 90) + 10, 9999)
        do {
            try await api.saveWifiProfile(ssid: wifi.ssid, key: password, encryption: wifi.encryption, band: wifi.band,
                                          priority: nextPriority, enabled: true, name: name)
            showToast("中继已连接，并记住「\(wifi.ssid)」（掉线会自动回到它）")
            await refreshWifiProfiles()
        } catch {
            showToast("中继已连接，但档案模块未响应（未记住）")
        }
    }

    // MARK: - Admin (root) password

    /// Last result of changeRouterPassword, shown inline in the 系统 tab card (toasts are easy to miss).
    var adminPasswordStatus: String = ""
    var adminPasswordStatusIsError: Bool = false

    /// Changes the OpenWrt root password and updates the Keychain copy so the next launch keeps working.
    /// Returns false (and keeps the inline fields) when the router rejected it.
    @discardableResult
    func changeRouterPassword(current: String, newPassword: String) async -> Bool {
        guard connectionState == .connected, !isChangingPassword else { return false }
        isChangingPassword = true
        adminPasswordStatus = ""
        defer { isChangingPassword = false }
        do {
            try await api.changeRouterPassword(current: current, newPassword: newPassword)
            routerPassword = newPassword
            KeychainStore.save(newPassword, account: "openwrt_root_password")
            hapticSuccessTrigger += 1
            adminPasswordStatus = "管理密码已修改，本机保存的密码已同步更新"
            adminPasswordStatusIsError = false
            showToast(adminPasswordStatus)
            return true
        } catch {
            adminPasswordStatus = error.localizedDescription
            adminPasswordStatusIsError = true
            showToast(adminPasswordStatus, isError: true)
            return false
        }
    }

    func stepProTab(_ delta: Int) {
        let all = ProTab.allCases
        guard let idx = all.firstIndex(of: activeProTab) else { return }
        let nextIdx = max(0, min(all.count - 1, idx + delta))
        selectProTab(all[nextIdx])
    }

    // MARK: - Connect & Poll

    func saveCredentialsAndConnect(host: String, password: String) async {
        let cleanHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        routerHost = cleanHost.isEmpty ? "192.168.77.1" : cleanHost
        routerPassword = password
        UserDefaults.standard.set(routerHost, forKey: "f50pro.host")
        KeychainStore.save(password, account: "openwrt_root_password")
        await connectAndPoll()
    }

    func enableDemoMode(profile: DeviceProfile? = nil) {
        let target = profile ?? demoProfile
        demoProfile = target
        stopPolling()
        connectionState = .demoMode
        withAnimation(.snappy(duration: 0.24)) {
            snapshot = .demoPreview(for: target)
        }
        loadDemoAuxiliaryData()
        hapticSelectionTrigger += 1
        showToast("已切换演示：\(target.shortName)")
    }

    func connectAndPoll() async {
        startNetworkMonitor()
        pollTask?.cancel()
        pollTask = nil
        consecutivePollFailures = 0
        connectionState = .connecting
        await api.configure(host: routerHost, username: "root", password: routerPassword)

        do {
            let base = (connectionState == .connected) ? self.snapshot : nil
            let snap = try await api.fetchSnapshot(previous: base, fast: false)
            withAnimation(.snappy(duration: 0.24)) {
                self.snapshot = snap
                self.connectionState = .connected
            }
            pushSpeedSample(snap.downBps)
            hapticSuccessTrigger += 1
            showToast("已连接至 \(routerHost)")
            await refreshProxies()
            Task { await refreshSubscriptionQuota() }
            startPollingLoop()
        } catch {
            await api.invalidateSessions()
            withAnimation(.snappy(duration: 0.24)) {
                self.snapshot = .disconnectedPlaceholder
                self.downSpeedHistory = []
                self.connectionState = .failed(error.localizedDescription)
            }
            showToast(error.localizedDescription, isError: true)
            // Keep background auto-reconnect watching in case F50 Pro is still booting (~25s)
            if !routerPassword.isEmpty {
                startPollingLoop()
            }
        }
    }

    private func startPollingLoop() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                let interval: Duration = (self?.connectionState == .connected) ? .seconds(2.5) : .seconds(2.0)
                try? await Task.sleep(for: interval)
                guard let self, !Task.isCancelled else { break }
                switch self.connectionState {
                case .connected:
                    await self.refreshSnapshotSilently()
                case .reconnecting, .failed:
                    if !self.routerPassword.isEmpty {
                        await self.probeRouterNow(announceRecovery: true)
                    }
                default:
                    break
                }
            }
        }
    }

    private func isDefinitiveOfflineError(_ error: Error) -> Bool {
        if let urlErr = error as? URLError {
            switch urlErr.code {
            case .notConnectedToInternet, .networkConnectionLost, .cannotConnectToHost,
                 .cannotFindHost, .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff:
                return true
            default:
                return false
            }
        }
        return false
    }

    private func transitionToReconnecting(reason: String? = nil) async {
        let wasConnected = (connectionState == .connected)
        await api.invalidateSessions()
        withAnimation(.snappy(duration: 0.26)) {
            connectionState = .reconnecting
            snapshot.cellularOnline = false
            snapshot.repeaterConnected = false
            snapshot.downBps = 0
            snapshot.upBps = 0
            snapshot.apClients = []
            snapshot.wifiLED = .off
            snapshot.wifiLEDEffect = .solid
            snapshot.netLED = .off
            snapshot.netLEDEffect = .solid
            snapshot.matchedLEDName = "连接已断开 · 等待设备恢复"
            downSpeedHistory = []
        }
        if wasConnected {
            hapticImpactTrigger += 1
            showToast(reason ?? "F50 Pro 已断电或失联，正在等待自动重连...", isError: true)
        }
    }

    func probeRouterNow(announceRecovery: Bool = false) async {
        guard !routerPassword.isEmpty, connectionState != .demoMode else { return }
        guard !isPollInFlight else { return }
        isPollInFlight = true
        defer { isPollInFlight = false }

        let wasOffline = (connectionState != .connected)
        await api.configure(host: routerHost, username: "root", password: routerPassword)

        do {
            let base = (connectionState == .connected) ? self.snapshot : nil
            let snap = try await api.fetchSnapshot(previous: base, fast: true)
            consecutivePollFailures = 0
            if wasOffline {
                withAnimation(.snappy(duration: 0.24)) {
                    self.snapshot = snap
                    self.connectionState = .connected
                }
            } else {
                // Routine poll: update state directly without re-animating GlassEffectContainer layout
                self.snapshot = snap
            }
            pushSpeedSample(snap.downBps)
            if wasOffline {
                if announceRecovery {
                    hapticSuccessTrigger += 1
                    showToast("已重新连接 F50 Pro")
                }
                Task {
                    await self.refreshProxies()
                    await self.refreshSubscriptionQuota()
                }
            }
        } catch {
            if case F50APIError.unauthorized = error {
                await api.invalidateSessions()
                withAnimation(.snappy(duration: 0.24)) {
                    self.snapshot = .disconnectedPlaceholder
                    self.connectionState = .failed(error.localizedDescription)
                }
                if !wasOffline {
                    showToast(error.localizedDescription, isError: true)
                }
                return
            }
            consecutivePollFailures += 1
            if connectionState == .connected {
                // Drop to .reconnecting immediately on definitive socket/Wi-Fi loss,
                // or after 2 consecutive timeouts (~5s) to avoid false drops on brief modem load.
                if isDefinitiveOfflineError(error) || consecutivePollFailures >= 2 {
                    await transitionToReconnecting()
                }
            }
        }
    }

    func refreshSnapshotSilently() async {
        guard connectionState == .connected else { return }
        await probeRouterNow(announceRecovery: false)
    }

    // MARK: - Core Control Actions

    func toggleOpenClash() async {
        hapticImpactTrigger += 1
        isTogglingProxy = true
        defer { isTogglingProxy = false }

        if connectionState == .demoMode {
            withAnimation(.snappy(duration: 0.26)) {
                snapshot.openClashRunning.toggle()
                updateDemoLEDs()
            }
            showToast(snapshot.openClashRunning ? "演示：OpenClash 已开启（信号灯变紫）" : "演示：OpenClash 已关闭（信号灯变绿）")
            return
        }
        guard connectionState == .connected else {
            showToast("F50 Pro 未连接，等待重连后再操作", isError: true)
            return
        }

        do {
            let nextEnable = !snapshot.openClashRunning
            if nextEnable { _ = await api.clearOpenClashChangeMarker() }
            if snapshot.capabilities.supportsF50ProKeys {
                let action = nextEnable ? "openclash_on" : "openclash_off"
                try await api.runKeyAction(action)
            } else {
                try await api.toggleOpenClashViaLuCI(enable: nextEnable)
            }
            try? await Task.sleep(for: .milliseconds(900))
            await refreshSnapshotSilently()
            hapticSuccessTrigger += 1
            if snapshot.capabilities.supportsF50ProKeys {
                showToast(snapshot.openClashRunning ? "OpenClash 已开启 · 信号灯紫色" : "OpenClash 已关闭 · 信号灯绿色")
            } else {
                showToast(snapshot.openClashRunning ? "OpenClash 已开启" : "OpenClash 已关闭")
            }
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func setProxyMode(_ mode: ProxyMode) async {
        hapticSelectionTrigger += 1
        if connectionState != .connected {
            snapshot.proxyMode = mode
            showToast("演示：代理模式已切为 \(mode.title)")
            return
        }
        do {
            try await api.setMihomoMode(mode, port: snapshot.mihomoPort, secret: snapshot.mihomoSecret)
            snapshot.proxyMode = mode
            hapticSuccessTrigger += 1
            showToast("已切换至 \(mode.title)")
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func refreshProxies() async {
        guard connectionState == .connected else { return }
        do {
            let res = try await api.fetchMihomoProxies(port: snapshot.mihomoPort, secret: snapshot.mihomoSecret)
            self.proxyGroups = res.groups
            self.proxyNodes = res.nodes
            self.snapshot.proxyMode = res.mode
            self.snapshot.mihomoVersion = res.version
            if selectedProxyGroupName.isEmpty || !res.groups.contains(where: { $0.name == selectedProxyGroupName }) {
                selectedProxyGroupName = res.groups.first?.name ?? ""
            }
        } catch {
            // Template config may have empty proxies before subscription import
        }
    }

    func selectNode(group: String, node: String) async {
        hapticSelectionTrigger += 1
        if connectionState != .connected {
            if let idx = proxyGroups.firstIndex(where: { $0.name == group }) {
                proxyGroups[idx].now = node
            }
            showToast("演示：已切换节点为 \(node)")
            return
        }
        do {
            try await api.selectProxy(group: group, node: node, port: snapshot.mihomoPort, secret: snapshot.mihomoSecret)
            if let idx = proxyGroups.firstIndex(where: { $0.name == group }) {
                proxyGroups[idx].now = node
            }
            hapticSuccessTrigger += 1
            showToast("已切换至 \(node)")
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    var activeResolvedNodeName: String {
        guard let group = proxyGroups.first(where: { $0.name == selectedProxyGroupName }) ?? proxyGroups.first else { return "" }
        var cur = group.now
        for _ in 0..<3 {
            if let next = proxyGroups.first(where: { $0.name == cur })?.now, !next.isEmpty, next != cur {
                cur = next
            } else {
                break
            }
        }
        return cur
    }

    func testDelayForSelectedGroup(target: SpeedTestTarget? = nil) async {
        if let target { selectedSpeedTestTarget = target }
        let testTarget = selectedSpeedTestTarget
        let groupName = selectedProxyGroupName.isEmpty ? (proxyGroups.first?.name ?? "") : selectedProxyGroupName
        guard !groupName.isEmpty else { return }
        hapticImpactTrigger += 1
        isTestingDelay = true
        defer { isTestingDelay = false }

        if connectionState != .connected {
            try? await Task.sleep(for: .milliseconds(450))
            for key in proxyNodes.keys {
                proxyNodes[key]?.delayMs = Int.random(in: 48...380)
            }
            hapticSuccessTrigger += 1
            showToast("演示：\(testTarget.title) 地区测速完成")
            return
        }

        do {
            let delays = try await api.testGroupDelay(
                group: groupName,
                port: snapshot.mihomoPort,
                secret: snapshot.mihomoSecret,
                testURL: testTarget.testURL
            )
            // Mark every node in this group accurately (omitted nodes timed out on this target site)
            let groupNodes = proxyGroups.first(where: { $0.name == groupName })?.all ?? []
            for name in groupNodes {
                let ms = delays[name] ?? 0
                if var node = proxyNodes[name] {
                    node.delayMs = ms
                    proxyNodes[name] = node
                } else {
                    proxyNodes[name] = ProxyNode(name: name, type: "Proxy", delayMs: ms)
                }
            }
            for (name, ms) in delays {
                if var node = proxyNodes[name] {
                    node.delayMs = ms
                    proxyNodes[name] = node
                } else {
                    proxyNodes[name] = ProxyNode(name: name, type: "Proxy", delayMs: ms)
                }
            }
            let alive = delays
                .filter { $0.value > 0 && !Self.isInfoBannerNode($0.key) }
                .sorted { $0.value < $1.value }
            hapticSuccessTrigger += 1
            if let best = alive.first {
                showToast("\(testTarget.title) 测速完成：\(alive.count) 个可用 · 最快 \(best.key) (\(best.value) ms)")
            } else {
                showToast("\(testTarget.title) 测速完成：当前无可用节点", isError: true)
            }
        } catch {
            showToast("\(testTarget.title) 测速失败：\(error.localizedDescription)", isError: true)
        }
    }

    func selectFastestNodeForCurrentGroup() async {
        guard let group = proxyGroups.first(where: { $0.name == selectedProxyGroupName }) ?? proxyGroups.first else { return }
        let candidates = group.all.compactMap { name -> (String, Int)? in
            guard !Self.isInfoBannerNode(name),
                  let ms = proxyNodes[name]?.delayMs,
                  ms > 0 else { return nil }
            // Prefer real leaf nodes over meta groups if available
            let isMeta = ["自动选择", "故障转移", "DIRECT", "REJECT"].contains(name)
            return (name, isMeta ? ms + 10_000 : ms)
        }.sorted { $0.1 < $1.1 }

        guard let best = candidates.first else {
            await testDelayForSelectedGroup()
            return
        }
        await selectNode(group: group.name, node: best.0)
    }

    func probeAllSitesForCurrentNode() async {
        let targetNode = activeResolvedNodeName
        guard !targetNode.isEmpty else {
            showToast("请先导入并选择一个代理节点", isError: true)
            return
        }
        hapticImpactTrigger += 1
        isProbingSites = true
        siteProbeResults = SpeedTestTarget.siteProbeTargets.map { SiteProbeResult(target: $0, delayMs: nil, isTesting: true) }
        defer { isProbingSites = false }

        if connectionState != .connected {
            try? await Task.sleep(for: .milliseconds(500))
            siteProbeResults = SpeedTestTarget.siteProbeTargets.map {
                SiteProbeResult(target: $0, delayMs: Int.random(in: 85...290), isTesting: false)
            }
            hapticSuccessTrigger += 1
            showToast("演示：6 大外站连通测速完成")
            return
        }

        let port = snapshot.mihomoPort
        let secret = snapshot.mihomoSecret
        let apiClient = self.api
        var resultsByTarget: [SpeedTestTarget: Int] = [:]

        await withTaskGroup(of: (SpeedTestTarget, Int).self) { group in
            for target in SpeedTestTarget.siteProbeTargets {
                group.addTask {
                    let ms = (try? await apiClient.testProxyDelay(proxy: targetNode, port: port, secret: secret, testURL: target.testURL)) ?? 0
                    return (target, ms)
                }
            }
            for await (target, ms) in group {
                resultsByTarget[target] = ms
                if let idx = self.siteProbeResults.firstIndex(where: { $0.target == target }) {
                    self.siteProbeResults[idx].delayMs = ms
                    self.siteProbeResults[idx].isTesting = false
                }
            }
        }

        let okCount = resultsByTarget.values.filter { $0 > 0 }.count
        hapticSuccessTrigger += 1
        showToast("[\(targetNode)] 6 大外站连通 \(okCount)/\(SpeedTestTarget.siteProbeTargets.count)")
    }

    var activeNodeLiveSubtitle: String {
        let resolved = activeResolvedNodeName
        guard !resolved.isEmpty else {
            return snapshot.subscriptions.isEmpty ? "待导入订阅" : "点此选节点"
        }
        if let ms = proxyNodes[resolved]?.delayMs, ms > 0 {
            return "\(resolved) · \(ms)ms"
        }
        return resolved
    }

    func refreshSubscriptionQuota() async {
        guard let sub = snapshot.subscriptions.first(where: { $0.enabled && $0.address.hasPrefix("http") }) else {
            return
        }
        if let q = await api.fetchSubscriptionQuota(urlString: sub.address) {
            self.subscriptionQuota = q
        }
    }

    static func isInfoBannerNode(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower.contains("官网") || lower.contains("剩余") || lower.contains("到期") || lower.contains("套餐") || lower.contains("过期") || lower.contains("traffic")
    }

    func addSubscription(name: String, url: String) async {
        hapticImpactTrigger += 1
        if connectionState != .connected {
            snapshot.subscriptions.append(SubscriptionItem(sectionId: UUID().uuidString, name: name.isEmpty ? "公司机场" : name, address: url, enabled: true))
            showToast("演示：已添加订阅并触发更新")
            return
        }
        do {
            try await api.addSubscription(name: name, url: url)
            await refreshSnapshotSilently()
            hapticSuccessTrigger += 1
            showToast("订阅已保存，后台正在拉取节点...")
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func deleteSubscription(_ item: SubscriptionItem) async {
        hapticImpactTrigger += 1
        if connectionState != .connected {
            snapshot.subscriptions.removeAll { $0.id == item.id }
            return
        }
        do {
            try await api.deleteSubscription(sectionId: item.sectionId)
            await refreshSnapshotSilently()
            showToast("已删除订阅 \(item.name)")
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func updateSubscriptionsNow() async {
        hapticImpactTrigger += 1
        guard connectionState == .connected else {
            showToast("演示：已触发配置更新")
            return
        }
        do {
            let firstName = snapshot.subscriptions.first?.name ?? "config"
            try await api.triggerSubscriptionUpdate(filename: firstName)
            hapticSuccessTrigger += 1
            showToast("已更新 OpenClash 订阅，正在刷新节点")
            try? await Task.sleep(for: .seconds(2))
            await refreshProxies()
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    // MARK: - Smart Import From Shadowrocket / Clash / Stash / Surge / Loon / QR / Files

    // MARK: - Pairing QR Payload Parser (f50pro://connect?host=...&password=... or JSON)

    static func parsePairingPayload(_ raw: String) -> (host: String, password: String)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // 1. f50pro://connect?host=192.168.77.1&password=...
        if trimmed.lowercased().hasPrefix("f50pro://"),
           let url = URL(string: trimmed),
           let comps = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            let items = comps.queryItems ?? []
            if let pw = items.first(where: { $0.name == "password" || $0.name == "pw" })?.value, !pw.isEmpty {
                let h = items.first(where: { $0.name == "host" || $0.name == "ip" })?.value ?? "192.168.77.1"
                return (h, pw)
            }
        }

        // 2. JSON format (compatible with openwrt-credentials.json directly!)
        if trimmed.hasPrefix("{"),
           let data = trimmed.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let pw = (obj["password"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                ?? (obj["root_password"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            if let pw, !pw.isEmpty {
                let h = (obj["host"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                    ?? (obj["ip"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                    ?? (obj["router_host"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                    ?? "192.168.77.1"
                return (h, pw)
            }
        }

        return nil
    }

    var pairingQRString: String? {
        guard !routerPassword.isEmpty else { return nil }
        var comps = URLComponents()
        comps.scheme = "f50pro"
        comps.host = "connect"
        comps.queryItems = [
            URLQueryItem(name: "host", value: routerHost),
            URLQueryItem(name: "password", value: routerPassword)
        ]
        return comps.string
    }

    func connectFromPairingPayload(_ raw: String) async -> Bool {
        guard let parsed = Self.parsePairingPayload(raw) else {
            showToast("未识别为 F50 Pro 配对二维码（请扫老板卡片右下角「App 扫码直连」码）", isError: true)
            return false
        }
        await saveCredentialsAndConnect(host: parsed.host, password: parsed.password)
        return connectionState == .connected
    }

    func handleIncomingURL(_ url: URL) {
        if url.isFileURL {
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            if let text = try? String(contentsOf: url, encoding: .utf8), !text.isEmpty {
                if let pair = Self.parsePairingPayload(text) {
                    Task { await saveCredentialsAndConnect(host: pair.host, password: pair.password) }
                    return
                }
                incomingImportText = text
                showSmartImportSheet = true
                hapticSelectionTrigger += 1
                showToast("已接收配置文件 \(url.lastPathComponent)")
            }
        } else {
            let raw = url.absoluteString
            if let pair = Self.parsePairingPayload(raw) {
                hapticSelectionTrigger += 1
                showToast("正在通过配对码直连 \(pair.host)...")
                Task { await saveCredentialsAndConnect(host: pair.host, password: pair.password) }
                return
            }
            if raw.lowercased().hasPrefix("f50pro://import") {
                if let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
                   let dataParam = comps.queryItems?.first(where: { $0.name == "url" || $0.name == "data" })?.value {
                    incomingImportText = dataParam
                }
                showSmartImportSheet = true
            } else {
                incomingImportText = raw
                showSmartImportSheet = true
            }
        }
    }

    func smartImportConfig(rawText: String, configName: String, alsoSaveAsOpenClashSub: Bool = true) async throws -> String {
        hapticImpactTrigger += 1
        isImportingConfig = true
        defer { isImportingConfig = false }

        let kind = try ProxyConfigImporter.inspect(rawText)
        let cleanName = configName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "imported-app"
            : configName.trimmingCharacters(in: .whitespacesAndNewlines)

        switch kind {
        case .clashYAML(let rawYAML, let count):
            let hardened = ProxyConfigImporter.hardenClashYAML(rawYAML)
            let fakeNote = hardened.removedFakeNodes.isEmpty ? "（已补齐国内 DNS）" : "（已剔除 \(hardened.removedFakeNodes.count) 个假节点并补齐国内 DNS）"
            if connectionState != .connected {
                hapticSuccessTrigger += 1
                let msg = "演示：已导入 Clash YAML（约 \(max(1, count)) 个节点）\(fakeNote)并激活"
                showToast(msg)
                return msg
            }
            let savedFile = try await api.uploadAndActivateOpenClashConfig(name: cleanName, yaml: hardened.yaml)
            await refreshAfterConfigImport()
            let msg = "已上传 \(savedFile)\(fakeNote)并重启 OpenClash 生效"
            hapticSuccessTrigger += 1
            showToast(msg)
            return msg

        case .parsedNodes(let nodes, let source):
            let (cleanNodes, removedFake) = ProxyConfigImporter.filterBogusNodes(nodes)
            let yaml = ProxyConfigImporter.buildMihomoYAML(from: cleanNodes, title: source)
            let fakeNote = removedFake > 0 ? "（已剔除 \(removedFake) 个假节点）" : ""
            if connectionState != .connected {
                applyDemoNodes(cleanNodes)
                hapticSuccessTrigger += 1
                let msg = "演示：已将 \(cleanNodes.count) 个\(source)\(fakeNote)转为 Mihomo 配置并启用"
                showToast(msg)
                return msg
            }
            let savedFile = try await api.uploadAndActivateOpenClashConfig(name: cleanName, yaml: yaml)
            await refreshAfterConfigImport()
            let msg = "已本地转换 \(cleanNodes.count) 个节点\(fakeNote) → \(savedFile) 并启用"
            hapticSuccessTrigger += 1
            showToast(msg)
            return msg

        case .subscriptionURL(let url, let app):
            // 1. Fetch on iPhone so BOTH native Clash subscriptions AND Shadowrocket Base64 subscriptions work 100% offline-converted!
            do {
                let fetched = try await ProxyConfigImporter.fetchAndConvertSubscription(urlString: url)
                if connectionState != .connected {
                    hapticSuccessTrigger += 1
                    let msg = "演示（\(app)）：\(fetched.summary)"
                    showToast(msg)
                    return msg
                }
                let savedFile = try await api.uploadAndActivateOpenClashConfig(name: cleanName, yaml: fetched.yaml)
                if alsoSaveAsOpenClashSub && fetched.isNativeClashYAML {
                    try? await api.addSubscription(name: cleanName, url: url)
                }
                await refreshAfterConfigImport()
                let msg = "\(fetched.summary) → 已写入 \(savedFile) 并生效"
                hapticSuccessTrigger += 1
                showToast(msg)
                return msg
            } catch {
                // Fallback: let F50 Pro itself download the subscription URL directly
                if connectionState == .connected {
                    try await api.addSubscription(name: cleanName, url: url)
                    await refreshAfterConfigImport()
                    let msg = "已将\(app)订阅提交至路由器后台拉取更新"
                    hapticSuccessTrigger += 1
                    showToast(msg)
                    return msg
                }
                throw error
            }
        }
    }

    private func refreshAfterConfigImport() async {
        try? await Task.sleep(for: .seconds(2))
        await refreshSnapshotSilently()
        await refreshProxies()
    }

    private func applyDemoNodes(_ nodes: [ConvertedProxyNode]) {
        var map: [String: ProxyNode] = [:]
        for n in nodes {
            map[n.name] = ProxyNode(name: n.name, type: n.type.uppercased(), delayMs: Int.random(in: 35...180))
        }
        self.proxyNodes = map
        let names = nodes.map(\.name)
        self.proxyGroups = [
            ProxyGroup(name: "🚀 节点选择", type: "Selector", now: names.first ?? "DIRECT", all: names + ["DIRECT"])
        ]
        self.selectedProxyGroupName = "🚀 节点选择"
    }

    // MARK: - Wi-Fi Repeater & Hotspot Actions

    func scanWiFi() async {
        hapticSelectionTrigger += 1
        isScanningWiFi = true
        defer { isScanningWiFi = false }

        if connectionState != .connected {
            try? await Task.sleep(for: .milliseconds(500))
            scannedWiFi = [
                ScannedWiFi(ssid: "Hilton_5G_Guest", bssid: "AA:11:22:33:44:01", signal: -52, channel: 149, band: "5g", encryption: "psk2"),
                ScannedWiFi(ssid: "Office_Corp_WiFi", bssid: "AA:11:22:33:44:02", signal: -61, channel: 36, band: "5g", encryption: "psk2"),
                ScannedWiFi(ssid: "Starbucks_Free", bssid: "AA:11:22:33:44:03", signal: -74, channel: 6, band: "2g", encryption: "none")
            ]
            return
        }

        do {
            scannedWiFi = try await api.scanWiFi()
            showToast("扫描到 \(scannedWiFi.count) 个周边 Wi-Fi")
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    /// Returns `true` when the router accepted the join (demo mode always succeeds).
    @discardableResult
    func connectRepeater(wifi: ScannedWiFi, password: String) async -> Bool {
        hapticImpactTrigger += 1
        if connectionState != .connected {
            withAnimation(.snappy(duration: 0.26)) {
                snapshot.repeaterConnected = true
                snapshot.repeaterSSID = wifi.ssid
                snapshot.routeMode = .wifiFirst
                snapshot.dataMode = "wifi_only"
                updateDemoLEDs()
            }
            hapticSuccessTrigger += 1
            showToast("演示：已中继至 \(wifi.ssid)")
            return true
        }
        do {
            try await api.connectRepeater(ssid: wifi.ssid, key: password, encryption: wifi.encryption, band: wifi.band, channel: wifi.channel)
            hapticSuccessTrigger += 1
            showToast("正在中继 \(wifi.ssid)（25 秒防失联保护生效）")
            try? await Task.sleep(for: .seconds(3))
            await refreshSnapshotSilently()
            return true
        } catch {
            showToast(error.localizedDescription, isError: true)
            return false
        }
    }

    func disconnectRepeater() async {
        hapticImpactTrigger += 1
        if connectionState != .connected {
            withAnimation(.snappy(duration: 0.26)) {
                snapshot.repeaterConnected = false
                snapshot.repeaterSSID = ""
                snapshot.dataMode = "cell_only"
                snapshot.routeMode = .cellFirst
                updateDemoLEDs()
            }
            showToast("演示：已关闭 Wi-Fi 中继，恢复纯 5G 热点")
            return
        }
        do {
            try await api.disconnectRepeater(apBand: "5g")
            hapticSuccessTrigger += 1
            showToast("已关闭中继，恢复 5GHz 纯热点")
            await refreshSnapshotSilently()
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func setRouteMode(_ mode: RouteMode) async {
        hapticSelectionTrigger += 1
        if connectionState != .connected {
            withAnimation(.snappy(duration: 0.26)) {
                snapshot.routeMode = mode
                snapshot.dataMode = (mode == .wifiOnly || mode == .wifiFirst) ? "wifi_only" : "cell_only"
                updateDemoLEDs()
            }
            showToast("演示：已切换至 \(mode.title)")
            return
        }
        do {
            try await api.setRouteMode(mode)
            hapticSuccessTrigger += 1
            showToast("出口策略已切为 \(mode.title)")
            await refreshSnapshotSilently()
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func updateHotspot(ssid: String, password: String) async {
        hapticImpactTrigger += 1
        if connectionState != .connected {
            snapshot.apSSID = ssid
            hapticSuccessTrigger += 1
            showToast("演示：热点已修改为 \(ssid)")
            return
        }
        do {
            try await api.updateHotspot(ssid: ssid, password: password)
            snapshot.apSSID = ssid
            hapticSuccessTrigger += 1
            showToast("热点已保存为 \(ssid)，请用新密码重连 Wi-Fi")
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    // MARK: - SIM & SMS Actions

    func probeSims() async {
        hapticImpactTrigger += 1
        guard connectionState == .connected else {
            showToast("演示：4 路卡槽扫描完成（外置 SIM 1 有效）")
            return
        }
        do {
            try await api.probeSims()
            showToast("正在扫描 4 路有效 SIM 卡（约 15 秒）")
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func switchSimCard(_ card: SimCardInfo) async {
        hapticImpactTrigger += 1
        if connectionState != .connected {
            withAnimation(.snappy(duration: 0.26)) {
                snapshot.activeCard = card.cardId
                snapshot.simCards = snapshot.simCards.map {
                    SimCardInfo(cardId: $0.cardId, channel: $0.channel, label: $0.label, isExternal: $0.isExternal, isValid: $0.isValid, isActive: $0.cardId == card.cardId, operatorName: $0.operatorName)
                }
            }
            hapticSuccessTrigger += 1
            showToast("演示：已切换至 \(card.label)")
            return
        }
        isRunningAction = true
        defer { isRunningAction = false }
        do {
            try await api.switchSimCard(card.cardId)
            hapticSuccessTrigger += 1
            showToast("已切换至 \(card.label)，正在重拨 5G...")
            try? await Task.sleep(for: .seconds(4))
            await refreshSnapshotSilently()
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func refreshSMS() async {
        isLoadingSMS = true
        defer { isLoadingSMS = false }
        guard connectionState == .connected else { return }
        do {
            try? await api.syncSMS(slot: "1")
            let page = try await api.fetchSMSPage(slot: "1", page: 1)
            smsList = page.messages
            smsPage = page.page
            smsPages = page.pages
            smsTotal = page.total
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    /// Appends the next `mu300dash.sms_list` page (device returns 10 rows per page).
    func loadMoreSMS() async {
        guard connectionState == .connected, !isLoadingMoreSMS, smsPage < smsPages else { return }
        isLoadingMoreSMS = true
        defer { isLoadingMoreSMS = false }
        do {
            let page = try await api.fetchSMSPage(slot: "1", page: smsPage + 1)
            let known = Set(smsList.map(\.id))
            smsList.append(contentsOf: page.messages.filter { !known.contains($0.id) })
            smsPage = page.page
            smsPages = page.pages
            smsTotal = page.total
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    /// Loads the full text of a list row (which only carries a ~44-byte preview) via `mu300dash.sms_show`.
    func loadSMSBody(for msg: SMSMessage) async {
        guard msg.fullBody == nil, !smsBodyLoading.contains(msg.id) else { return }
        guard connectionState == .connected else { return }
        smsBodyLoading.insert(msg.id)
        defer { smsBodyLoading.remove(msg.id) }
        do {
            let fetched = try await api.fetchSMSBody(id: msg.id)
            if let idx = smsList.firstIndex(where: { $0.id == msg.id }) {
                smsList[idx].fullBody = fetched.body
            }
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func sendSMS(to number: String, text: String) async {
        hapticImpactTrigger += 1
        if connectionState != .connected {
            smsList.insert(SMSMessage(id: UUID().uuidString, sender: "发给 \(number)", body: text, dateText: "刚刚", unread: false), at: 0)
            hapticSuccessTrigger += 1
            showToast("演示：短信已发送")
            return
        }
        do {
            try await api.sendSMS(number: number, text: text, slot: "1")
            hapticSuccessTrigger += 1
            showToast("短信已提交发送")
            await refreshSMS()
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func deleteSMS(_ msg: SMSMessage) async {
        hapticSelectionTrigger += 1
        smsList.removeAll { $0.id == msg.id }
        guard connectionState == .connected else { return }
        try? await api.deleteSMS(id: msg.id, slot: "1")
    }

    // MARK: - Dual-Boot & Hardware Actions

    func switchToAndroidSystem() async {
        hapticImpactTrigger += 1
        if connectionState == .demoMode {
            showToast("演示：已触发切换至原厂 Android 15（槽 _a）")
            return
        }
        guard connectionState == .connected else {
            showToast("F50 Pro 未连接，无法切换系统", isError: true)
            return
        }
        do {
            try await api.runKeyAction("system_switch")
            hapticSuccessTrigger += 1
            await transitionToReconnecting(reason: "设备正在重启进入原厂 Android（槽 _a），长按红键 5 秒可回 OpenWrt")
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func switchToExternalSim1() async {
        let card4 = snapshot.simCards.first(where: { $0.cardId == 4 })
            ?? SimCardInfo(cardId: 4, channel: "B", label: "外置 SIM 1", isExternal: true, isValid: true, isActive: false, operatorName: "实体卡")
        await switchSimCard(card4)
    }

    func applyNetworkOptimizations() async {
        guard !isApplyingNetworkOptimization else { return }
        hapticImpactTrigger += 1
        isApplyingNetworkOptimization = true
        defer { isApplyingNetworkOptimization = false }

        if connectionState == .demoMode {
            withAnimation(.snappy(duration: 0.24)) {
                snapshot.networkAudit = .f50ProOptimized
            }
            hapticSuccessTrigger += 1
            showToast("演示：全部 5G 防坑优化已一键应用")
            return
        }
        guard connectionState == .connected else {
            showToast("请先连接路由器后再执行一键优化", isError: true)
            showConnectSheet = true
            return
        }

        do {
            let report = try await api.applyNetworkOptimizations(
                existingBackup: networkOptimizationBackup,
                openClashRunning: snapshot.openClashRunning
            )
            if let bk = report.backup, networkOptimizationBackup == nil {
                networkOptimizationBackup = bk
                if let data = try? JSONEncoder().encode(bk) {
                    UserDefaults.standard.set(data, forKey: "f50pro.netOptBackup")
                }
            }
            try? await Task.sleep(for: .seconds(1))
            await refreshSnapshotSilently()
            hapticSuccessTrigger += 1
            showToast(report.hookWritten ? "全部 5G 暗坑已修复并生效（含永久覆写钩子）" : "5G 防坑配置已生效（可随时一键回滚）")
        } catch {
            showToast("5G 自愈执行失败：\(error.localizedDescription)", isError: true)
        }
    }

    func rollbackNetworkOptimizations() async {
        guard let backup = networkOptimizationBackup, !isApplyingNetworkOptimization else { return }
        hapticImpactTrigger += 1
        isApplyingNetworkOptimization = true
        defer { isApplyingNetworkOptimization = false }

        guard connectionState == .connected else {
            showToast("请先连接路由器再执行回滚", isError: true)
            return
        }
        do {
            try await api.rollbackNetworkOptimizations(backup, openClashRunning: snapshot.openClashRunning)
            networkOptimizationBackup = nil
            UserDefaults.standard.removeObject(forKey: "f50pro.netOptBackup")
            try? await Task.sleep(for: .seconds(1))
            await refreshSnapshotSilently()
            hapticSuccessTrigger += 1
            showToast("已回滚至优化前的网络配置")
        } catch {
            showToast("回滚失败：\(error.localizedDescription)", isError: true)
        }
    }

    func rebootRouter() async {
        hapticImpactTrigger += 1
        if connectionState == .demoMode {
            showToast("演示：已发送重启指令")
            return
        }
        guard connectionState == .connected else {
            showToast("F50 Pro 未连接，无法发送重启指令", isError: true)
            return
        }
        do {
            if snapshot.capabilities.supportsF50ProKeys {
                try await api.runKeyAction("reboot")
            } else {
                try await api.rebootViaSystem()
            }
            hapticSuccessTrigger += 1
            await transitionToReconnecting(reason: "路由器正在重启（约 25 秒），就绪后自动重连")
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func resetModem() async {
        hapticImpactTrigger += 1
        guard connectionState == .connected else {
            showToast("演示：已重置 5G 基带")
            return
        }
        do {
            try await api.resetModem(slot: "1")
            hapticSuccessTrigger += 1
            showToast("5G 基带正在软重启，请稍候...")
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func previewLEDOnHardware(wifi: LEDColor, wifiEffect: LEDEffect = .solid, net: LEDColor, netEffect: LEDEffect = .solid, name: String) async {
        hapticSelectionTrigger += 1
        if connectionState == .demoMode {
            withAnimation(.snappy(duration: 0.24)) {
                snapshot.wifiLED = wifi
                snapshot.wifiLEDEffect = wifiEffect
                snapshot.netLED = net
                snapshot.netLEDEffect = netEffect
                snapshot.matchedLEDName = name
            }
            showToast("演示灯色：\(name)")
            return
        }
        guard connectionState == .connected else {
            showToast("F50 Pro 未连接，无法预览实机灯效", isError: true)
            return
        }
        withAnimation(.snappy(duration: 0.24)) {
            snapshot.wifiLED = wifi
            snapshot.wifiLEDEffect = wifiEffect
            snapshot.netLED = net
            snapshot.netLEDEffect = netEffect
            snapshot.matchedLEDName = name
        }
        do {
            try await api.previewLED(wifi: wifi, wifiEffect: wifiEffect, net: net, netEffect: netEffect, duration: 4)
            showToast("机身指示灯已预览 4 秒：\(name)")
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    // MARK: - Staged Offline Import Queue (Fetch on Phone 5G -> Push Later on F50Pro Wi-Fi)

    func stageConfigLocally(rawText: String, configName: String) async throws -> StagedConfig {
        hapticImpactTrigger += 1
        isImportingConfig = true
        defer { isImportingConfig = false }

        let kind = try ProxyConfigImporter.inspect(rawText)
        let cleanName = configName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "staged-import"
            : configName.trimmingCharacters(in: .whitespacesAndNewlines)

        let yaml: String
        let summary: String
        switch kind {
        case .clashYAML(let rawYAML, let count):
            let hardened = ProxyConfigImporter.hardenClashYAML(rawYAML)
            let fakeNote = hardened.removedFakeNodes.isEmpty ? " · 已加固国内 DNS" : " · 已剔除 \(hardened.removedFakeNodes.count) 个假节点并加固国内 DNS"
            yaml = hardened.yaml
            summary = "Clash YAML（约 \(max(1, count)) 个节点\(fakeNote)）"
        case .parsedNodes(let nodes, let source):
            let (cleanNodes, removedFake) = ProxyConfigImporter.filterBogusNodes(nodes)
            let fakeNote = removedFake > 0 ? " · 已剔除 \(removedFake) 个假节点" : ""
            yaml = ProxyConfigImporter.buildMihomoYAML(from: cleanNodes, title: source)
            summary = "\(source)（\(cleanNodes.count) 个节点\(fakeNote)）"
        case .subscriptionURL(let url, _):
            let fetched = try await ProxyConfigImporter.fetchAndConvertSubscription(urlString: url)
            yaml = fetched.yaml
            summary = fetched.summary
        }

        let staged = StagedConfig(name: cleanName, yaml: yaml, summary: summary, savedAt: Date())
        self.stagedConfig = staged
        if let data = try? JSONEncoder().encode(staged) {
            UserDefaults.standard.set(data, forKey: "f50pro.stagedConfig")
        }
        hapticSuccessTrigger += 1
        showToast("已暂存到手机！切到 F50Pro Wi-Fi 后一键推送即可")
        return staged
    }

    func pushStagedConfigNow() async {
        guard let staged = stagedConfig else { return }
        hapticImpactTrigger += 1
        isImportingConfig = true
        defer { isImportingConfig = false }

        if connectionState != .connected {
            showToast("请先让手机连上 F50Pro-OpenWrt 并在左上角连接路由器", isError: true)
            showConnectSheet = true
            return
        }

        do {
            let savedFile = try await api.uploadAndActivateOpenClashConfig(name: staged.name, yaml: staged.yaml)
            clearStagedConfig()
            await refreshAfterConfigImport()
            hapticSuccessTrigger += 1
            showToast("暂存配置已写入 \(savedFile) 并自动启用")
        } catch {
            showToast("推送失败：\(error.localizedDescription)", isError: true)
        }
    }

    func clearStagedConfig() {
        stagedConfig = nil
        UserDefaults.standard.removeObject(forKey: "f50pro.stagedConfig")
    }

    // MARK: - One-Tap Network Diagnostics & Auto-Healing

    func runDiagnostics() async {
        hapticImpactTrigger += 1
        isRunningDiagnostics = true
        defer { isRunningDiagnostics = false }

        let isCellularDevice = snapshot.capabilities.supportsMu300Dash
        diagnosticSteps = [
            DiagnosticStep(id: "router", title: "路由器管理通道（\(routerHost)）", icon: "wifi.router.fill", status: .running),
            DiagnosticStep(
                id: "cell",
                title: isCellularDevice ? "5G 基带与外置卡拨号" : "路由器系统与上行链路",
                icon: isCellularDevice ? "antenna.radiowaves.left.and.right" : "network",
                status: .pending
            ),
            DiagnosticStep(id: "clash", title: "OpenClash 引擎运行状态", icon: "shield.lefthalf.filled", status: .pending),
            DiagnosticStep(id: "nodes", title: "代理订阅与可用节点", icon: "globe.asia.australia.fill", status: .pending),
            DiagnosticStep(id: "latency", title: "最快节点延迟与连通测速", icon: "bolt.horizontal.fill", status: .pending),
            DiagnosticStep(id: "opt_5g", title: "5G 避坑调优（IPv6 / AAAA / 国内 DNS / 假节点）", icon: "gauge.with.dots.needle.67percent", status: .pending)
        ]

        // Step 1: Router connectivity
        if connectionState != .connected {
            if !routerPassword.isEmpty {
                await connectAndPoll()
            }
        }
        if connectionState != .connected {
            setDiag("router", .warn(connectionState == .demoMode ? "当前为离线演示（\(snapshot.deviceProfile.shortName)）" : "未连上 \(routerHost)"), fix: "去连接", action: "connect")
            setDiag("cell", isCellularDevice
                    ? .pass("演示：5G SA · \(snapshot.operatorName) (\(String(format: "%.1f", snapshot.rsrp)) dBm)")
                    : .pass("演示：\(snapshot.model) · \(snapshot.openwrtRelease)"))
            setDiag("clash", snapshot.openClashRunning ? .pass("演示：OpenClash 运行中") : .warn("代理当前关闭"), fix: snapshot.openClashRunning ? nil : "开启代理", action: "toggle_clash")
            setDiag("nodes", .pass("演示：\(proxyNodes.count) 个模拟节点"))
            setDiag("latency", .pass("演示：最快节点 42 ms"))
            let issues = snapshot.networkAudit.issueCount
            setDiag("opt_5g", issues == 0 ? .pass("演示：全部 5G 避坑项均已通过") : .warn("演示：发现 \(issues) 项 5G 暗坑可一键修复"), fix: issues == 0 ? nil : "一键修复 5G 暗坑", action: "optimize_5g")
            hapticSuccessTrigger += 1
            return
        }

        await refreshSnapshotSilently()
        setDiag("router", .pass("已直连 \(routerHost) · 识别模式：\(snapshot.deviceProfile.shortName)"))

        // Step 2: 5G Cellular or Generic OpenWrt System WAN (with External SIM 1 priority check!)
        setDiag("cell", .running)
        if !snapshot.capabilities.supportsMu300Dash {
            setDiag("cell", .pass("\(snapshot.model) · \(snapshot.openwrtRelease) · 可用内存 \(snapshot.memAvailMB) MB"))
        } else if snapshot.shouldSuggestExternalSim1 {
            setDiag("cell", .warn("当前使用内置卡（卡 \(snapshot.activeCard)），插了实体卡请切「外置 SIM 1（卡 4）」"), fix: "一键切外置 SIM 1", action: "switch_sim_4")
        } else if snapshot.cellularOnline {
            setDiag("cell", .pass("\(snapshot.networkType) · \(snapshot.operatorName) · \(String(format: "%.1f", snapshot.rsrp)) dBm (\(snapshot.signalQualityText))"))
        } else if snapshot.repeaterConnected {
            setDiag("cell", .pass("Wi-Fi 中继在线：\(snapshot.repeaterSSID)"))
        } else {
            setDiag("cell", .fail("5G 蜂窝与 Wi-Fi 中继均未在线"), fix: "软重启 5G 基带", action: "reset_modem")
        }

        // Step 3: OpenClash Engine
        setDiag("clash", .running)
        if snapshot.openClashRunning {
            let ledSuffix = snapshot.capabilities.supportsF50ProKeys ? "（信号灯紫色）" : ""
            setDiag("clash", .pass("Mihomo \(snapshot.mihomoVersion) 运行中\(ledSuffix)"))
        } else {
            setDiag("clash", .warn("OpenClash 当前处于关闭直连状态"), fix: "一键开启代理", action: "openclash_on")
        }

        // Step 4: Loaded Proxy Nodes
        setDiag("nodes", .running)
        await refreshProxies()
        let realNodes = proxyNodes.values.filter { !["DIRECT", "REJECT", "PASS", "COMPATIBLE"].contains($0.name.uppercased()) && !["Selector", "URLTest", "Fallback", "LoadBalance", "Direct", "Reject", "Compatible", "Pass"].contains($0.type) }
        if realNodes.isEmpty {
            setDiag("nodes", .fail("当前仍为空模板（尚未导入真实节点）"), fix: "一键导入配置", action: "smart_import")
            setDiag("latency", .warn("导入节点后即可自动测速并优选最快线路"))
            hapticSelectionTrigger += 1
            return
        } else {
            setDiag("nodes", .pass("已加载 \(realNodes.count) 个真实节点 · \(proxyGroups.count) 个策略组"))
        }

        // Step 5: Live Group Latency Test & Auto-Fastest Recommendation
        setDiag("latency", .running)
        let targetGroup = proxyGroups.first(where: { $0.type == "Selector" })?.name ?? proxyGroups.first?.name ?? ""
        if !targetGroup.isEmpty {
            do {
                let delays = try await api.testGroupDelay(group: targetGroup, port: snapshot.mihomoPort, secret: snapshot.mihomoSecret)
                let valid = delays.filter { $0.value > 0 }.sorted { $0.value < $1.value }
                if let best = valid.first {
                    for (k, v) in delays { proxyNodes[k]?.delayMs = v }
                    setDiag("latency", .pass("外网连通正常 · 最快节点 \(best.key) (\(best.value) ms)"), fix: "切到最快节点", action: "pick_fastest:\(targetGroup)|\(best.key)")
                } else {
                    setDiag("latency", .fail("全部节点测速超时（可能订阅过期或需重启代理）"), fix: "重启 OpenClash", action: "restart_clash")
                }
            } catch {
                setDiag("latency", .warn("测速接口暂未响应：\(error.localizedDescription)"), fix: "重启 OpenClash", action: "restart_clash")
            }
        }
        // Step 6: 5G Network Optimization Pitfall Audit
        setDiag("opt_5g", .running)
        if snapshot.networkAudit.available {
            let issues = snapshot.networkAudit.issueCount
            if issues == 0 {
                setDiag("opt_5g", .pass("全部 \(snapshot.networkAudit.items.count) 项 5G 避坑优化均已达标"))
            } else {
                setDiag("opt_5g", .warn("发现 \(issues) 项 5G 网络暗坑（IPv6 / AAAA / 国内 DNS / 假节点钩子）"), fix: "一键修复 5G 暗坑", action: "optimize_5g")
            }
        } else {
            setDiag("opt_5g", .warn("未能读取 dhcp/openclash 配置"))
        }
        hapticSuccessTrigger += 1
    }

    func executeDiagnosticFix(_ actionId: String) async {
        hapticImpactTrigger += 1
        if actionId == "connect" {
            showDiagnosticsSheet = false
            showConnectSheet = true
        } else if actionId == "smart_import" {
            showDiagnosticsSheet = false
            showSmartImportSheet = true
        } else if actionId == "switch_sim_4" {
            await switchToExternalSim1()
            await runDiagnostics()
        } else if actionId == "optimize_5g" {
            await applyNetworkOptimizations()
            await runDiagnostics()
        } else if actionId == "reset_modem" {
            await resetModem()
        } else if actionId == "openclash_on" || actionId == "toggle_clash" {
            if !snapshot.openClashRunning { await toggleOpenClash() }
            await runDiagnostics()
        } else if actionId == "restart_clash" {
            if connectionState == .connected {
                do {
                    try await api.restartOpenClashViaLuCI()
                    showToast("OpenClash 已重启，正在复检...")
                    try? await Task.sleep(for: .seconds(3))
                    await runDiagnostics()
                } catch {
                    showToast(error.localizedDescription, isError: true)
                }
            }
        } else if actionId.hasPrefix("pick_fastest:") {
            let parts = actionId.dropFirst("pick_fastest:".count).split(separator: "|", maxSplits: 1)
            if parts.count == 2 {
                await selectNode(group: String(parts[0]), node: String(parts[1]))
            }
        }
    }

    private func setDiag(_ id: String, _ status: DiagnosticStatus, fix: String? = nil, action: String? = nil) {
        if let idx = diagnosticSteps.firstIndex(where: { $0.id == id }) {
            withAnimation(.snappy(duration: 0.22)) {
                diagnosticSteps[idx].status = status
                diagnosticSteps[idx].fixTitle = fix
                diagnosticSteps[idx].fixActionId = action
            }
        }
    }

    // MARK: - Addons & Firmware Actions

    func refreshAddonsAndFirmware() async {
        guard connectionState == .connected else {
            if addons.isEmpty {
                addons = [
                    AddonItem(id: "cellular-core", name: "蜂窝基带拨号与多卡核心", version: "1.0.20", description: "5G/LTE 基带 AT 多路复用与多卡切换", category: "core", enabled: true, protectedUI: true),
                    AddonItem(id: "keys-led", name: "实体按键与双 RGB 灯效引擎", version: "1.0.12", description: "红键盲操与双灯状态联动", category: "core", enabled: true, protectedUI: false),
                    AddonItem(id: "repeater", name: "Wi-Fi 中继与 25 秒防失联守护", version: "1.0.15", description: "并发 AP+STA 与无极热切", category: "net", enabled: true, protectedUI: false),
                    AddonItem(id: "traffic-stats", name: "蜂窝流量统计与限额守护", version: "1.0.8", description: "按日/月周期记录流量使用", category: "net", enabled: true, protectedUI: false)
                ]
            }
            return
        }
        async let a = try? api.fetchAddons()
        async let f = try? api.fetchFirmwareStatus()
        if let list = await a { self.addons = list }
        if let fw = await f { self.firmwareInfo = fw }
    }

    func toggleAddon(_ item: AddonItem) async {
        guard !item.protectedUI else {
            showToast("核心基带模块受保护，防止关闭导致失联", isError: true)
            return
        }
        hapticSelectionTrigger += 1
        if connectionState != .connected {
            if let idx = addons.firstIndex(where: { $0.id == item.id }) {
                let old = addons[idx]
                addons[idx] = AddonItem(id: old.id, name: old.name, version: old.version, description: old.description, category: old.category, enabled: !old.enabled, protectedUI: old.protectedUI)
            }
            return
        }
        do {
            try await api.setAddonEnabled(id: item.id, enabled: !item.enabled)
            await refreshAddonsAndFirmware()
            hapticSuccessTrigger += 1
            showToast("\(item.name) 已\(!item.enabled ? "启用" : "停用")")
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func checkOnlineFirmwareUpdate() async {
        hapticImpactTrigger += 1
        isCheckingFirmware = true
        defer { isCheckingFirmware = false }
        guard connectionState == .connected else {
            showToast("演示：当前 OpenWrt 25.12.6 已是最新稳定版")
            return
        }
        do {
            let res = try await api.checkFirmwareReleases()
            firmwareInfo.latestReleaseVersion = res.latest
            firmwareInfo.hasUpdate = res.hasUpdate
            hapticSuccessTrigger += 1
            showToast(res.hasUpdate ? "发现新版本：\(res.latest ?? "")" : "当前 OpenWrt \(firmwareInfo.openwrtVersion) 已是最新版")
        } catch {
            showToast("在线检查更新失败（需路由器联网）：\(error.localizedDescription)", isError: true)
        }
    }

    // MARK: - Magpie-Style Suite Auto-Updater Actions

    func scheduleSilentSuiteUpdateCheckIfNeeded() {
        guard !hasScheduledStartupUpdateCheck else { return }
        hasScheduledStartupUpdateCheck = true
        let now = Date().timeIntervalSince1970
        guard now - lastSuiteUpdateCheckAt >= suiteSilentUpdateInterval else { return }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.5))
            guard let self, !Task.isCancelled else { return }
            await self.checkSuiteUpdates(silent: true)
        }
    }

    @discardableResult
    func applyUpdateMirror(_ raw: String, quiet: Bool = false) -> String? {
        let validation = F50SuiteUpdater.validateAndNormalizeMirror(raw)
        if let err = validation.error {
            suiteUpdateStatusText = err
            suiteUpdateStatusIsError = true
            if !quiet { showToast(err, isError: true) }
            return nil
        }
        updateMirror = validation.prefix
        UserDefaults.standard.set(validation.prefix, forKey: "f50pro.updateMirror")
        suiteUpdateStatusIsError = false
        if let tag = latestSuiteTag, !tag.isEmpty {
            let page = F50SuiteUpdater.wrapGitHubURL("https://github.com/\(F50SuiteUpdater.githubRepo)/releases/tag/\(tag)", mirrorPrefix: validation.prefix)
            latestSuiteReleaseURL = page
            if let existingDL = latestSuiteDownloadURL, existingDL.lowercased().hasSuffix(".ipa") {
                if let ghIdx = existingDL.range(of: "https://github.com/") {
                    latestSuiteDownloadURL = F50SuiteUpdater.wrapGitHubURL(String(existingDL[ghIdx.lowerBound...]), mirrorPrefix: validation.prefix)
                }
            } else {
                latestSuiteDownloadURL = page
            }
        }
        if !quiet {
            hapticSelectionTrigger += 1
            showToast(validation.prefix.isEmpty ? "已切换为直连 GitHub" : "已保存加速镜像：\(validation.prefix)")
        }
        return validation.prefix
    }

    func checkSuiteUpdates(silent: Bool = false) async {
        guard !isCheckingSuiteUpdate else { return }
        guard let normalized = applyUpdateMirror(updateMirror, quiet: true) else {
            if !silent { showToast(suiteUpdateStatusText, isError: true) }
            return
        }
        if !silent {
            hapticImpactTrigger += 1
            suiteUpdateStatusText = normalized.isEmpty ? "正在直连 GitHub 检查新版..." : "正在通过 \(normalized) 探测新版..."
            suiteUpdateStatusIsError = false
        }
        isCheckingSuiteUpdate = true
        defer { isCheckingSuiteUpdate = false }

        let res = await F50SuiteUpdater.checkForUpdates(currentVersion: currentAppVersion, mirrorRaw: normalized)
        if res.reachedServer {
            lastSuiteUpdateCheckAt = Date().timeIntervalSince1970
            UserDefaults.standard.set(lastSuiteUpdateCheckAt, forKey: "f50pro.lastSuiteUpdateCheckAt")
        }

        if res.hasUpdate, let tag = res.latestTag {
            withAnimation(.snappy(duration: 0.24)) {
                hasNewSuiteUpdate = true
                latestSuiteTag = tag
                latestSuiteDownloadURL = res.downloadURL
                latestSuiteReleaseURL = res.releaseURL
                suiteUpdateStatusText = "发现新版本 \(tag)（当前 v\(currentAppVersion)）"
                suiteUpdateStatusIsError = false
            }
            if !silent {
                hapticSuccessTrigger += 1
                showToast("发现新版本 \(tag)")
            }
        } else if res.ok {
            withAnimation(.snappy(duration: 0.24)) {
                hasNewSuiteUpdate = false
                latestSuiteTag = res.latestTag
                latestSuiteDownloadURL = res.downloadURL
                latestSuiteReleaseURL = res.releaseURL
                let suffix = res.latestTag.map { "（线上 \($0)）" } ?? "（暂未发布新 Release）"
                suiteUpdateStatusText = "当前已是最新版本 v\(currentAppVersion)\(suffix)"
                suiteUpdateStatusIsError = false
            }
            if !silent {
                hapticSuccessTrigger += 1
                showToast("当前已是最新版本")
            }
        } else {
            // Offline / pure LAN F50 Pro Wi-Fi: never alert or toast during silent check
            if !silent {
                suiteUpdateStatusText = (res.error ?? "暂时无法访问更新源") + "。切手机流量或点选 ghfast.top 镜像后重试。"
                suiteUpdateStatusIsError = false
            }
        }
    }

    func copyRouterUpgradeCommand() {
        guard applyUpdateMirror(updateMirror, quiet: true) != nil else {
            showToast(suiteUpdateStatusText, isError: true)
            return
        }
        UIPasteboard.general.string = routerUpgradeCommand
        hapticSuccessTrigger += 1
        showToast("已复制一键升级部署命令")
    }

    // MARK: - Helpers

    func showToast(_ message: String, isError: Bool = false) {
        toastTask?.cancel()
        withAnimation(.snappy(duration: 0.24)) {
            toastMessage = message
            toastIsError = isError
        }
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.8))
            guard let self, !Task.isCancelled else { return }
            withAnimation(.snappy(duration: 0.24)) {
                self.toastMessage = nil
            }
        }
    }

    private func pushSpeedSample(_ bps: Double) {
        downSpeedHistory.append(bps)
        if downSpeedHistory.count > 18 {
            downSpeedHistory.removeFirst()
        }
    }

    private func updateDemoLEDs() {
        let isWifi = (snapshot.dataMode == "wifi_only")
        switch (isWifi, snapshot.openClashRunning) {
        case (false, true):
            snapshot.wifiLED = .yellow; snapshot.netLED = .purple
            snapshot.matchedLEDName = "纯 SIM 流量 + OpenClash 开"
        case (false, false):
            snapshot.wifiLED = .white; snapshot.netLED = .green
            snapshot.matchedLEDName = "纯 SIM 流量 + OpenClash 关"
        case (true, true):
            snapshot.wifiLED = .cyan; snapshot.netLED = .purple
            snapshot.matchedLEDName = "Wi-Fi 中继 + OpenClash 开"
        case (true, false):
            snapshot.wifiLED = .blue; snapshot.netLED = .green
            snapshot.matchedLEDName = "Wi-Fi 中继 + OpenClash 关"
        }
    }

    private func loadDemoAuxiliaryData() {
        let demoNodes = [
            ProxyNode(name: "🇭🇰 香港 IEPL 01", type: "Shadowsocks", delayMs: 42),
            ProxyNode(name: "🇯🇵 日本 东京 02", type: "VMess", delayMs: 68),
            ProxyNode(name: "🇸🇬 新加坡 专线", type: "Trojan", delayMs: 75),
            ProxyNode(name: "🇺🇸 美国 硅谷 01", type: "VLESS", delayMs: 164),
            ProxyNode(name: "DIRECT", type: "Direct", delayMs: 12)
        ]
        self.proxyNodes = Dictionary(uniqueKeysWithValues: demoNodes.map { ($0.name, $0) })
        self.proxyGroups = [
            ProxyGroup(name: "🚀 节点选择", type: "Selector", now: "🇭🇰 香港 IEPL 01", all: demoNodes.map(\.name)),
            ProxyGroup(name: "♻️ 自动测速", type: "URLTest", now: "🇭🇰 香港 IEPL 01", all: demoNodes.dropLast().map(\.name))
        ]
        self.selectedProxyGroupName = "🚀 节点选择"
        self.smsList = [
            SMSMessage(id: "demo-1", sender: "10010", body: "【中国联通】您的 5G 流量卡当前剩余通用流量 85.2GB，本月已用 14.8GB。", dateText: "今天 09:42", unread: false),
            SMSMessage(id: "demo-2", sender: "10690001", body: "【登录提醒】您的动态验证码为 482910，5 分钟内有效，请勿泄露他人。", dateText: "昨天 18:15", unread: true)
        ]
    }
}
