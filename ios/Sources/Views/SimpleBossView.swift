import SwiftUI

// MARK: - Default Mode: 极简老板模式 (Simple / Boss Mode)
// Zero-clutter living digital twin + Control Center 2x2 Liquid Glass grid.

struct SimpleBossView: View {
    @Bindable var store: F50Store
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private var gridColumns: [GridItem] {
        let count = (horizontalSizeClass == .regular || verticalSizeClass == .compact) ? 4 : 2
        return Array(repeating: GridItem(.flexible(), spacing: 10), count: count)
    }

    private var activeNodeName: String {
        guard let g = store.proxyGroups.first(where: { $0.name == store.selectedProxyGroupName }) ?? store.proxyGroups.first else {
            return store.snapshot.subscriptions.isEmpty ? "待导入订阅" : "点此选节点"
        }
        return g.now
    }

    private var isLiveOrDemo: Bool {
        store.connectionState.isLiveOrDemo
    }

    private var heroHeadline: String {
        switch store.connectionState {
        case .connected, .demoMode:
            return store.snapshot.statusHeadline
        case .reconnecting:
            return "设备已断开 · 正在等待重连"
        case .connecting:
            return "正在连接 F50 Pro..."
        case .failed:
            return "未连上 F50 Pro"
        case .idle:
            return "等待连接 F50 Pro"
        }
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 18) {
                // Hero Device Stage (F50 Pro Digital Twin vs Adaptive OpenWrt / ZTE Router Card)
                VStack(spacing: 14) {
                    if store.snapshot.deviceProfile == .f50Pro {
                        F50DeviceTwinView(
                            wifiLED: isLiveOrDemo ? store.snapshot.wifiLED : .off,
                            wifiEffect: isLiveOrDemo ? store.snapshot.wifiLEDEffect : .solid,
                            netLED: isLiveOrDemo ? store.snapshot.netLED : .off,
                            netEffect: isLiveOrDemo ? store.snapshot.netLEDEffect : .solid,
                            isOnline: isLiveOrDemo && (store.snapshot.cellularOnline || store.snapshot.repeaterConnected),
                            compact: verticalSizeClass == .compact
                        ) {
                            // Tapping the red button on the twin triggers OpenClash toggle just like double-press
                            Task { await store.toggleOpenClash() }
                        }
                        .padding(.top, 8)
                    } else {
                        adaptiveRouterHeroCard
                            .padding(.top, 8)
                    }

                    // Live LED + Network Summary Pill
                    VStack(spacing: 6) {
                        Text(heroHeadline)
                            .font(.headline.weight(.bold))
                            .multilineTextAlignment(.center)
                            .contentTransition(.numericText())

                        if isLiveOrDemo {
                            if store.snapshot.capabilities.supportsF50ProKeys {
                                HStack(spacing: 12) {
                                    HStack(spacing: 5) {
                                        LiveLEDDot(color: store.snapshot.wifiLED, effect: store.snapshot.wifiLEDEffect)
                                        Text("Wi-Fi \(store.snapshot.wifiLED.label(effect: store.snapshot.wifiLEDEffect))")
                                    }
                                    Text("·").foregroundStyle(.tertiary)
                                    HStack(spacing: 5) {
                                        LiveLEDDot(color: store.snapshot.netLED, effect: store.snapshot.netLEDEffect)
                                        Text("信号 \(store.snapshot.netLED.label(effect: store.snapshot.netLEDEffect))")
                                    }
                                }
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                            } else {
                                Text("\(store.snapshot.deviceProfile.shortName) · \(store.snapshot.openwrtRelease) · 优雅降级兼容")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.secondary)
                            }
                        } else {
                            Text(store.connectionState == .reconnecting
                                 ? "拔电或重启开机约 25 秒（先白灯→闪灯→就绪），恢复后自动同步"
                                 : (store.connectionState == .connecting
                                    ? "正在探测路由器能力与实时状态..."
                                    : "请确认手机已连上路由器 Wi-Fi，支持 F50 Pro 与通用 OpenWrt"))
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                    }

                    // Compact 3-Metric Liquid Glass Strip (Adapts to Cellular vs Generic OpenWrt)
                    HStack(spacing: 0) {
                        if store.snapshot.capabilities.supportsMu300Dash {
                            metricCell(
                                label: "实时下行",
                                value: isLiveOrDemo ? DeviceSnapshot.formatSpeed(store.snapshot.downBps) : "—",
                                tint: isLiveOrDemo ? .primary : .secondary
                            )
                            Divider().frame(height: 24)
                            metricCell(
                                label: "5G 信号",
                                value: (isLiveOrDemo && store.snapshot.cellularOnline)
                                    ? String(format: "%.0f dBm", store.snapshot.rsrp)
                                    : "离线",
                                tint: isLiveOrDemo ? store.snapshot.signalQualityColor : .secondary
                            )
                            Divider().frame(height: 24)
                            metricCell(
                                label: "已连设备",
                                value: isLiveOrDemo ? "\(store.snapshot.apClients.count) 台" : "—",
                                tint: isLiveOrDemo ? .primary : .secondary
                            )
                        } else {
                            metricCell(
                                label: "代理内核",
                                value: isLiveOrDemo ? (store.snapshot.openClashRunning ? store.snapshot.mihomoVersion : "已停用") : "—",
                                tint: (isLiveOrDemo && store.snapshot.openClashRunning) ? .purple : .secondary
                            )
                            Divider().frame(height: 24)
                            metricCell(
                                label: "可用内存",
                                value: isLiveOrDemo ? "\(store.snapshot.memAvailMB) MB" : "—",
                                tint: isLiveOrDemo ? .primary : .secondary
                            )
                            Divider().frame(height: 24)
                            metricCell(
                                label: "已运行",
                                value: isLiveOrDemo ? DeviceSnapshot.formatUptime(store.snapshot.uptimeSeconds) : "—",
                                tint: isLiveOrDemo ? .primary : .secondary
                            )
                        }
                    }
                    .padding(.vertical, 11)
                    .padding(.horizontal, 8)
                    .liquidGlassRounded(20)
                }

                // Reconnecting / First-time Disconnected Action Strip
                if store.connectionState == .reconnecting {
                    Button {
                        Task { await store.retryReconnectNow() }
                    } label: {
                        HStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color.orange)
                                    .frame(width: 38, height: 38)
                                ProgressView()
                                    .tint(.white)
                                    .controlSize(.small)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text("已与 F50 Pro 断开 · 正在自动重连")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text("重新插电开机约 25 秒，手机连回热点后自动恢复（点此立即重试）")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                            Spacer(minLength: 4)
                            Image(systemName: "arrow.clockwise")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.orange)
                        }
                        .padding(12)
                        .liquidGlassRounded(20, interactive: true, tint: Color.orange.opacity(0.14))
                    }
                    .buttonStyle(.plain)
                } else if store.connectionState != .connected && store.connectionState != .connecting {
                    Button {
                        store.hapticSelectionTrigger += 1
                        store.showConnectSheet = true
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "qrcode.viewfinder")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(width: 38, height: 38)
                                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.accentColor))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(store.connectionState == .demoMode ? "当前为离线演示 · 点此扫码直连真机" : "尚未连上 F50 Pro · 点此重连或扫码")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text("支持相机扫码、相册选整张交付卡片，免输复杂 root 密码")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.secondary)
                        }
                        .padding(12)
                        .liquidGlassRounded(20, interactive: true, tint: Color.accentColor.opacity(0.14))
                    }
                    .buttonStyle(.plain)
                }

                // External SIM 1 Priority Alert Banner (Pitfall #1 Auto-Prompt)
                if isLiveOrDemo && store.snapshot.shouldSuggestExternalSim1 {
                    HStack(spacing: 10) {
                        Image(systemName: "simcard.2.fill")
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(Color.orange))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("当前使用内置 SIM（卡 \(store.snapshot.activeCard)）")
                                .font(.caption.weight(.bold))
                                .lineLimit(1)
                            Text("插了实体 5G 流量卡请一键切至「外置 SIM 1（卡 4）」")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        Spacer(minLength: 4)
                        Button("切卡 4") {
                            Task { await store.switchToExternalSim1() }
                        }
                        .nativeGlassButton(prominent: true)
                        .disabled(store.isRunningAction)
                    }
                    .padding(12)
                    .liquidGlassRounded(18, tint: Color.orange.opacity(0.16))
                }

                // Control Center 2x2 (or 4-col on iPad/Landscape) Core Tiles
                LiquidGlassContainer(spacing: 10) {
                    LazyVGrid(columns: gridColumns, spacing: 10) {
                        FeatureToggleTile(
                            icon: "shield.lefthalf.filled",
                            tint: .purple,
                            title: "一键代理",
                            subtitle: isLiveOrDemo ? (store.snapshot.openClashRunning ? "已开启" : "已关闭") : "等待重连",
                            isOn: isLiveOrDemo && store.snapshot.openClashRunning,
                            isBusy: store.isTogglingProxy
                        ) {
                            Task { await store.toggleOpenClash() }
                        }

                        FeatureActionTile(
                            icon: "globe.asia.australia.fill",
                            tint: .blue,
                            title: "地区节点",
                            subtitle: store.activeNodeLiveSubtitle
                        ) {
                            store.hapticSelectionTrigger += 1
                            store.showProxySheet = true
                            Task { await store.refreshProxies() }
                        }

                        if store.snapshot.capabilities.supportsRepeater {
                            FeatureActionTile(
                                icon: "wifi",
                                tint: .cyan,
                                title: "Wi-Fi 中继",
                                subtitle: store.snapshot.repeaterConnected
                                    ? store.snapshot.repeaterSSID
                                    : "酒店 / 公司省流"
                            ) {
                                store.hapticSelectionTrigger += 1
                                store.showRepeaterSheet = true
                            }
                        } else {
                            FeatureActionTile(
                                icon: "stethoscope",
                                tint: .green,
                                title: "网络只读体检",
                                subtitle: store.snapshot.networkAudit.available
                                    ? (store.snapshot.networkAudit.issueCount == 0 ? "5 项全优" : "\(store.snapshot.networkAudit.issueCount) 项可优化")
                                    : "查 IPv6 / 提速"
                            ) {
                                store.hapticSelectionTrigger += 1
                                store.showDiagnosticsSheet = true
                            }
                        }

                        FeatureActionTile(
                            icon: "qrcode",
                            tint: .orange,
                            title: "热点分享",
                            subtitle: "亮码连 Wi-Fi"
                        ) {
                            store.hapticSelectionTrigger += 1
                            store.showQuickToolsSheet = true
                        }
                    }
                }

                // Staged Offline Config Banner (when user pulled subscription on phone 5G!)
                if let staged = store.stagedConfig {
                    HStack(spacing: 10) {
                        Image(systemName: "tray.and.arrow.up.fill")
                            .foregroundStyle(.white)
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(Color.accentColor))
                        VStack(alignment: .leading, spacing: 1) {
                            Text("有暂存配置待写入：\(staged.name)")
                                .font(.caption.weight(.bold))
                                .lineLimit(1)
                            Text(staged.summary)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Button("一键推送") {
                            Task { await store.pushStagedConfigNow() }
                        }
                        .nativeGlassButton(prominent: true)
                        .disabled(store.isImportingConfig)
                    }
                    .padding(12)
                    .liquidGlassRounded(18, tint: Color.accentColor.opacity(0.16))
                }

                // One-Tap Auto-Login Web Admin Console Bar (OpenWrt LuCI 192.168.77.1 + OpenClash)
                Button {
                    store.hapticSelectionTrigger += 1
                    store.showWebAdminSheet = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "safari.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.blue)
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(Color.blue.opacity(0.16)))

                        VStack(alignment: .leading, spacing: 2) {
                            Text("一键进入网页端后台管理")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.primary)
                            Text("\(store.routerHost) · 免密直进 OpenWrt / OpenClash")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(13)
                    .liquidGlassRounded(18, interactive: true)
                }
                .buttonStyle(.plain)

                // One-Tap Diagnostics & Quota Status Bar
                Button {
                    store.hapticSelectionTrigger += 1
                    store.showDiagnosticsSheet = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: store.quotaWarningLevel >= 1 ? "exclamationmark.triangle.fill" : "stethoscope")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(store.quotaWarningLevel >= 2 ? .red : (store.quotaWarningLevel == 1 ? .orange : .green))
                            .frame(width: 34, height: 34)
                            .background(Circle().fill((store.quotaWarningLevel >= 1 ? Color.orange : Color.green).opacity(0.16)))

                        VStack(alignment: .leading, spacing: 2) {
                            Text(store.quotaWarningLevel >= 1 ? "本月流量预警 · 点此一键网络体检" : "遇到连不上网？点此一键体检自愈")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.primary)
                            Text("本月已用 \(DeviceSnapshot.formatBytes(store.snapshot.monthUsedBytes)) / \(Int(store.monthlyQuotaGB)) GB · 一键排查修复")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(13)
                    .liquidGlassRounded(18, interactive: true)
                }
                .buttonStyle(.plain)

                // Space for floating bottom thumb bar
                Spacer().frame(height: 82)
            }
            .frame(maxWidth: horizontalSizeClass == .regular ? 760 : .infinity)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16)
            .padding(.top, 4)
        }
    }

    private var adaptiveRouterHeroCard: some View {
        let isProxyOn = isLiveOrDemo && store.snapshot.openClashRunning
        return HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill((isProxyOn ? Color.purple : Color.cyan).opacity(0.18))
                    .frame(width: 62, height: 62)
                Image(systemName: store.snapshot.deviceProfile == .zteMu300 ? "antenna.radiowaves.left.and.right" : "wifi.router.fill")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(isProxyOn ? .purple : .cyan)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(store.snapshot.model)
                        .font(.subheadline.weight(.bold))
                        .lineLimit(1)
                    Text(store.snapshot.deviceProfile.shortName)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(isProxyOn ? .purple : .cyan)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill((isProxyOn ? Color.purple : Color.cyan).opacity(0.14)))
                }
                Text("管理地址 \(store.routerHost) · 仅启用当前机型支持的模块，绝不盲改未知固件")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .liquidGlassRounded(24, tint: (isProxyOn ? Color.purple : Color.cyan).opacity(0.10))
    }

    private func metricCell(label: String, value: String, tint: Color) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(tint)
                .contentTransition(.numericText())
                .lineLimit(1)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}
