import SwiftUI

// MARK: - Pro Mode 5-Tab Suite (Unlocked via 1-Tap 「高级功能」 Button)

struct ProWorkspaceView: View {
    @Bindable var store: F50Store
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        Group {
            switch store.activeProTab {
            case .overview:
                ProOverviewTab(store: store)
            case .proxy:
                ProProxyTab(store: store)
            case .network:
                ProNetworkTab(store: store)
            case .sms:
                ProSMSTab(store: store)
            case .system:
                ProSystemTab(store: store)
            }
        }
        .frame(maxWidth: horizontalSizeClass == .regular ? 760 : .infinity)
        .frame(maxWidth: .infinity)
        .transition(.opacity.combined(with: .scale(scale: 0.985)))
        .animation(.snappy(duration: 0.24), value: store.activeProTab)
    }
}

// MARK: - Tab 1: 总览 (Live RF Telemetry, Sparkline, Temps, Clients, LED Test)

struct ProOverviewTab: View {
    @Bindable var store: F50Store

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 14) {
                // Compact Twin + Live Speed Header Card (or Generic OpenWrt Header)
                if store.snapshot.deviceProfile == .f50Pro {
                    HStack(spacing: 14) {
                        let liveOrDemo = store.connectionState.isLiveOrDemo
                        F50DeviceTwinView(
                            wifiLED: liveOrDemo ? store.snapshot.wifiLED : .off,
                            wifiEffect: liveOrDemo ? store.snapshot.wifiLEDEffect : .solid,
                            netLED: liveOrDemo ? store.snapshot.netLED : .off,
                            netEffect: liveOrDemo ? store.snapshot.netLEDEffect : .solid,
                            isOnline: liveOrDemo && store.snapshot.cellularOnline,
                            compact: true
                        ) {
                            Task { await store.toggleOpenClash() }
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Text(liveOrDemo ? (store.snapshot.networkType + " · " + store.snapshot.operatorName) : store.connectionState.badgeText)
                                .font(.headline.weight(.bold))
                            Text(liveOrDemo ? store.snapshot.matchedLEDName : "设备离线或正在重连，恢复后自动同步")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)

                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("下行").font(.caption2).foregroundStyle(.secondary)
                                    Text(liveOrDemo ? DeviceSnapshot.formatSpeed(store.snapshot.downBps) : "—")
                                        .font(.caption.weight(.bold).monospacedDigit())
                                }
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("上行").font(.caption2).foregroundStyle(.secondary)
                                    Text(liveOrDemo ? DeviceSnapshot.formatSpeed(store.snapshot.upBps) : "—")
                                        .font(.caption.weight(.bold).monospacedDigit())
                                }
                            }

                            SpeedSparkline(values: store.downSpeedHistory, tint: liveOrDemo ? store.snapshot.netLED.swiftUIColor : .gray)
                                .frame(height: 28)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(14)
                    .liquidGlassRounded(22)
                } else {
                    HStack(spacing: 12) {
                        Image(systemName: store.snapshot.capabilities.supportsMu300Dash ? "antenna.radiowaves.left.and.right" : "wifi.router.fill")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(.cyan)
                            .frame(width: 44, height: 44)
                            .background(Circle().fill(Color.cyan.opacity(0.16)))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(store.snapshot.model)
                                .font(.headline.weight(.bold))
                            Text("\(store.snapshot.deviceProfile.shortName) · \(store.snapshot.openwrtRelease)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(14)
                    .liquidGlassRounded(22)
                }

                // 5G RF Telemetry Grid (only when mu300dash is present)
                if store.snapshot.capabilities.supportsMu300Dash {
                    VStack(alignment: .leading, spacing: 10) {
                        sectionHeader("5G 射频与基站遥测", trailing: "\(store.snapshot.band) · \(store.snapshot.bandwidthMHz) MHz")

                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                            rfMetric("RSRP", String(format: "%.1f dBm", store.snapshot.rsrp), store.snapshot.signalQualityColor)
                            rfMetric("SINR", String(format: "%.1f dB", store.snapshot.sinr), .blue)
                            rfMetric("RSRQ", String(format: "%.1f dB", store.snapshot.rsrq), .primary)
                            rfMetric("PCI", "\(store.snapshot.pci)", .primary)
                            rfMetric("ARFCN", "\(store.snapshot.arfcn)", .primary)
                            rfMetric("协商速率", "\(store.snapshot.qosDownMbps)/\(store.snapshot.qosUpMbps)M", .green)
                        }
                    }
                    .padding(14)
                    .liquidGlassRounded(22)
                }

                // Thermal, Storage & Data Quota Ring
                VStack(alignment: .leading, spacing: 10) {
                    sectionHeader("温度、存储与月流量限额", trailing: store.snapshot.kernel)
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        rfMetric("SoC / 基带温度", String(format: "%.1f℃ / %.1f℃", store.snapshot.socTempC, store.snapshot.modemTempC), store.snapshot.socTempC > 65 ? .orange : .green)
                        rfMetric("2 GiB 扩容存储", "\(store.snapshot.storageUsedMB) / \(store.snapshot.storageTotalMB) MB", .primary)
                        rfMetric("今日 / 本月流量", "\(DeviceSnapshot.formatBytes(store.snapshot.todayUsedBytes)) / \(DeviceSnapshot.formatBytes(store.snapshot.monthUsedBytes))", store.quotaWarningLevel >= 2 ? .red : (store.quotaWarningLevel == 1 ? .orange : .primary))
                        rfMetric("内存可用", "\(store.snapshot.memAvailMB) / \(store.snapshot.memTotalMB) MB", .primary)
                    }

                    // Monthly Quota Bar + Quick Preset Chips
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("月流量告警上限：\(Int(store.monthlyQuotaGB)) GB")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(String(format: "已用 %.0f%%", min(100, store.quotaUsageFraction * 100)))
                                .font(.caption2.weight(.bold).monospacedDigit())
                                .foregroundStyle(store.quotaWarningLevel >= 2 ? .red : (store.quotaWarningLevel == 1 ? .orange : .green))
                        }
                        ProgressView(value: min(1.0, store.quotaUsageFraction))
                            .tint(store.quotaWarningLevel >= 2 ? .red : (store.quotaWarningLevel == 1 ? .orange : .accentColor))
                        HStack(spacing: 6) {
                            ForEach([30.0, 50.0, 100.0, 200.0, 500.0], id: \.self) { cap in
                                Button("\(Int(cap))G") {
                                    store.updateMonthlyQuotaGB(cap)
                                }
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(Int(store.monthlyQuotaGB) == Int(cap) ? Color.accentColor : Color.primary.opacity(0.08)))
                                .foregroundStyle(Int(store.monthlyQuotaGB) == Int(cap) ? .white : .primary)
                                .buttonStyle(.plain)
                            }
                            Spacer()
                        }
                    }
                    .padding(.top, 2)
                }
                .padding(14)
                .liquidGlassRounded(22)

                // Live Physical LED Preview Test (F50 Pro only)
                if store.snapshot.capabilities.supportsF50ProKeys && !store.snapshot.ledRules.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        sectionHeader("实机双灯规则与 4 秒点亮预览", trailing: "点按即亮")
                        ForEach(store.snapshot.ledRules) { rule in
                            Button {
                                Task {
                                    await store.previewLEDOnHardware(
                                        wifi: rule.wifiColor,
                                        wifiEffect: rule.wifiEffect,
                                        net: rule.netColor,
                                        netEffect: rule.netEffect,
                                        name: rule.name
                                    )
                                }
                            } label: {
                                HStack(spacing: 10) {
                                    HStack(spacing: 4) {
                                        LiveLEDDot(color: rule.wifiColor, effect: rule.wifiEffect, size: 10)
                                        LiveLEDDot(color: rule.netColor, effect: rule.netEffect, size: 10)
                                    }
                                    Text(rule.name)
                                        .font(.subheadline.weight(rule.isMatched ? .bold : .medium))
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    if rule.isMatched {
                                        Text("生效中")
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2)
                                            .background(Capsule().fill(Color.accentColor))
                                    } else {
                                        Text("预览")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .background(GlassWell(cornerRadius: 13) { Color.clear })
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(14)
                    .liquidGlassRounded(22)
                }

                // Connected LAN Clients
                VStack(alignment: .leading, spacing: 10) {
                    sectionHeader("已连热点设备", trailing: "\(store.snapshot.apClients.count) 台")
                    if store.snapshot.apClients.isEmpty {
                        Text("当前暂无无线客户端接入")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(store.snapshot.apClients) { client in
                            HStack {
                                Image(systemName: "iphone")
                                    .foregroundStyle(.secondary)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(client.host).font(.subheadline.weight(.semibold))
                                    Text("\(client.ip) · \(client.mac)")
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                            .padding(10)
                            .background(GlassWell(cornerRadius: 12) { Color.clear })
                        }
                    }
                }
                .padding(14)
                .liquidGlassRounded(22)

                Spacer().frame(height: 86)
            }
            .padding(.horizontal, 16)
        }
    }

    private func rfMetric(_ label: String, _ value: String, _ tint: Color) -> some View {
        GlassWell(cornerRadius: 13) {
            VStack(alignment: .leading, spacing: 3) {
                Text(label)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(value)
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(tint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
        }
    }
}

// MARK: - Tab 2: 代理 (OpenClash Toggle, Mode, Subscriptions, Speedtest & Nodes)

struct ProProxyTab: View {
    @Bindable var store: F50Store

    private var selectedGroup: ProxyGroup? {
        store.proxyGroups.first(where: { $0.name == store.selectedProxyGroupName }) ?? store.proxyGroups.first
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 14) {
                // Master Switch + Mode Segmented Bar
                VStack(spacing: 12) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("OpenClash · \(store.snapshot.mihomoVersion)")
                                .font(.headline.weight(.bold))
                            Text(store.snapshot.openClashRunning ? "运行中 · 局域网全设备自动代理" : "已停止 · 当前原生直连")
                                .font(.caption)
                                .foregroundStyle(store.snapshot.openClashRunning ? .purple : .secondary)
                        }
                        Spacer()
                        Button {
                            Task { await store.toggleOpenClash() }
                        } label: {
                            Label(store.snapshot.openClashRunning ? "关闭" : "开启", systemImage: "power")
                                .font(.subheadline.weight(.semibold))
                        }
                        .nativeGlassButton(prominent: !store.snapshot.openClashRunning)
                        .disabled(store.isTogglingProxy)
                    }

                    Picker("代理模式", selection: Binding(
                        get: { store.snapshot.proxyMode },
                        set: { mode in Task { await store.setProxyMode(mode) } }
                    )) {
                        ForEach(ProxyMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                .padding(14)
                .liquidGlassRounded(22)

                // Subscription Manager
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("机场订阅管理")
                            .font(.subheadline.weight(.bold))
                        Spacer()
                        Button {
                            Task { await store.updateSubscriptionsNow() }
                        } label: {
                            Label("更新配置", systemImage: "arrow.triangle.2.circlepath")
                                .font(.caption.weight(.semibold))
                        }
                        .nativeGlassButton()

                        Button {
                            store.hapticSelectionTrigger += 1
                            store.showSmartImportSheet = true
                        } label: {
                            Label("导入代理网络配置", systemImage: "square.and.arrow.down.on.square")
                                .font(.caption.weight(.semibold))
                        }
                        .nativeGlassButton(prominent: true)
                    }

                    if store.snapshot.subscriptions.isEmpty {
                        GlassWell(cornerRadius: 14) {
                            HStack(spacing: 10) {
                                Image(systemName: "link.badge.plus")
                                    .foregroundStyle(.blue)
                                Text("尚未添加订阅链接，点右上角「添加」粘贴 Clash / Mihomo 订阅即可启用免小火箭。")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    } else {
                        ForEach(store.snapshot.subscriptions) { sub in
                            GlassWell(cornerRadius: 14) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(sub.name).font(.subheadline.weight(.semibold))
                                        Text(sub.address)
                                            .font(.caption2.monospaced())
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }
                                    Spacer()
                                    Button(role: .destructive) {
                                        Task { await store.deleteSubscription(sub) }
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.caption)
                                    }
                                }
                                .padding(11)
                            }
                        }
                    }
                }
                .padding(14)
                .liquidGlassRounded(22)

                // Proxy Groups & Nodes with Speedtest
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("节点与延迟测速")
                            .font(.subheadline.weight(.bold))
                        Spacer()
                        Button {
                            Task { await store.testDelayForSelectedGroup() }
                        } label: {
                            if store.isTestingDelay {
                                ProgressView().controlSize(.small)
                            } else {
                                Label("一键测速", systemImage: "bolt.horizontal.fill")
                                    .font(.caption.weight(.semibold))
                            }
                        }
                        .nativeGlassButton()
                        .disabled(store.isTestingDelay || selectedGroup == nil)
                    }

                    if store.proxyGroups.isEmpty {
                        Text("当前模板暂无可用节点，请先在上方导入订阅并等待配置更新完成后下拉刷新。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 6)
                    } else {
                        if let quota = store.subscriptionQuota {
                            SubscriptionQuotaBar(quota: quota)
                        }

                        // YouTube / X / ChatGPT / Google / Netflix / GitHub Site Speedtest & Benchmark Panel
                        SiteSpeedTestPanel(store: store, compact: true)

                        // Group Selector Pills
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(store.proxyGroups) { group in
                                    let active = group.name == (selectedGroup?.name ?? "")
                                    Button {
                                        store.hapticSelectionTrigger += 1
                                        store.selectedProxyGroupName = group.name
                                    } label: {
                                        Text(group.name)
                                            .font(.caption.weight(.semibold))
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 7)
                                            .background(Capsule().fill(active ? Color.accentColor : Color.primary.opacity(0.08)))
                                            .foregroundStyle(active ? .white : .primary)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        if let group = selectedGroup {
                            let cleanNodes = group.all.filter { !F50Store.isInfoBannerNode($0) }
                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                                ForEach(cleanNodes, id: \.self) { nodeName in
                                    let isSelected = group.now == nodeName
                                    let node = store.proxyNodes[nodeName]
                                    Button {
                                        Task { await store.selectNode(group: group.name, node: nodeName) }
                                    } label: {
                                        VStack(alignment: .leading, spacing: 6) {
                                            Text(nodeName)
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                            HStack {
                                                Text(node?.type ?? "Node")
                                                    .font(.system(size: 10))
                                                    .foregroundStyle(.secondary)
                                                Spacer()
                                                Text(node?.delayText ?? "—")
                                                    .font(.caption2.weight(.bold).monospacedDigit())
                                                    .foregroundStyle(node?.delayColor ?? .secondary)
                                            }
                                        }
                                        .padding(10)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(
                                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                                .fill(isSelected ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.05))
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                                .strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.07), lineWidth: isSelected ? 1.4 : 0.6)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
                .padding(14)
                .liquidGlassRounded(22)

                Spacer().frame(height: 86)
            }
            .padding(.horizontal, 16)
        }
        .refreshable {
            await store.refreshSnapshotSilently()
            await store.refreshProxies()
        }
    }
}

// MARK: - Tab 3: 网络 (4-SIM Matrix, WAN Route Mode, Wi-Fi Repeater, Hotspot)

struct ProNetworkTab: View {
    @Bindable var store: F50Store
    @State private var apSSID: String = ""
    @State private var apPassword: String = ""
    @State private var revealApPassword: Bool = false

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 14) {
                if !store.snapshot.capabilities.supportsF50ProKeys && !store.snapshot.capabilities.supportsMu300Dash && !store.snapshot.capabilities.supportsRepeater {
                    VStack(spacing: 10) {
                        Image(systemName: "wifi.router.fill")
                            .font(.largeTitle)
                            .foregroundStyle(.cyan)
                        Text("通用 OpenWrt 网络兼容模式")
                            .font(.headline.weight(.bold))
                        Text("当前识别为「\(store.snapshot.deviceProfile.shortName)」，已自动隐藏 F50 Pro 专属 4 路 SIM 卡槽与并发中继控件；可直接点击下方进入 5G/OpenClash 避坑体检或打开 LuCI 网页后台。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        HStack(spacing: 10) {
                            Button("5G 避坑体检") { store.showDiagnosticsSheet = true }
                                .nativeGlassButton(prominent: true)
                            Button("LuCI 后台") { store.openWebAdmin(.luci) }
                                .nativeGlassButton()
                        }
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity)
                    .liquidGlassRounded(22)
                }

                // 4-Way SIM Slot Matrix (F50 Pro / mu300 only)
                if store.snapshot.capabilities.supportsF50ProKeys || store.snapshot.capabilities.supportsMu300Dash {
                    if store.snapshot.shouldSuggestExternalSim1 {
                        HStack(spacing: 10) {
                            Image(systemName: "simcard.2.fill")
                                .foregroundStyle(.orange)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("检测到当前为内置 SIM（卡 \(store.snapshot.activeCard)）")
                                    .font(.caption.weight(.bold))
                                Text("插了实体流量卡请点右侧一键切「外置 SIM 1（卡 4）」")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("切卡 4") {
                                Task { await store.switchToExternalSim1() }
                            }
                            .nativeGlassButton(prominent: true)
                            .disabled(store.isRunningAction)
                        }
                        .padding(12)
                        .liquidGlassRounded(18, tint: Color.orange.opacity(0.14))
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("4 路 SIM 卡槽矩阵")
                                    .font(.subheadline.weight(.bold))
                                Text("双基带 A/B 通道互斥 · 当前卡 \(store.snapshot.activeCard)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if store.snapshot.capabilities.supportsRepeater {
                                Button {
                                    Task { await store.probeSims() }
                                } label: {
                                    Label("检测有效卡", systemImage: "magnifyingglass")
                                        .font(.caption.weight(.semibold))
                                }
                                .nativeGlassButton()
                            }
                        }

                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                            ForEach(store.snapshot.simCards) { card in
                                Button {
                                    guard !card.isActive else { return }
                                    Task { await store.switchSimCard(card) }
                                } label: {
                                    VStack(alignment: .leading, spacing: 5) {
                                        HStack {
                                            Text(card.label)
                                                .font(.caption.weight(.bold))
                                                .foregroundStyle(.primary)
                                            Spacer()
                                            Text(card.cardId == 4 && !card.isActive ? "实体首选" : "通道 \(card.channel)")
                                                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                                .foregroundStyle(card.cardId == 4 && !card.isActive ? Color.accentColor : .secondary)
                                        }
                                        Text(card.operatorName)
                                            .font(.caption2.weight(.medium))
                                            .foregroundStyle(card.isActive ? Color.accentColor : .secondary)
                                        HStack {
                                            Text(card.isActive ? "使用中 · 主卡" : (card.isValid ? "点击启用" : "待机 / 尝试切换"))
                                                .font(.system(size: 10.5, weight: .semibold))
                                                .foregroundStyle(card.isActive ? .green : .secondary)
                                            Spacer()
                                            Circle()
                                                .fill(card.isActive ? Color.green : (card.isValid ? Color.blue : Color.gray.opacity(0.3)))
                                                .frame(width: 8, height: 8)
                                        }
                                    }
                                    .padding(10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .fill(card.isActive ? Color.green.opacity(0.12) : Color.primary.opacity(0.05))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .strokeBorder(card.isActive ? Color.green.opacity(0.6) : Color.primary.opacity(0.08), lineWidth: card.isActive ? 1.4 : 0.6)
                                    )
                                }
                                .buttonStyle(.plain)
                                .disabled(store.isRunningAction)
                            }
                        }
                    }
                    .padding(14)
                    .liquidGlassRounded(22)
                }

                // Route Priority Control Center 2x2 & Wi-Fi Repeater & Hotspot (Repeater capable only)
                if store.snapshot.capabilities.supportsRepeater {
                    VStack(alignment: .leading, spacing: 10) {
                        sectionHeader("上网出口优先级（无极热切）", trailing: store.snapshot.routeMode.title)
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                            ForEach(RouteMode.allCases) { mode in
                                SheetToggleTile(
                                    icon: mode.sfSymbol,
                                    tint: mode == .wifiOnly || mode == .wifiFirst ? .cyan : .blue,
                                    title: mode.title,
                                    subtitle: mode.subtitle,
                                    isOn: store.snapshot.routeMode == mode
                                ) {
                                    Task { await store.setRouteMode(mode) }
                                }
                            }
                        }
                    }
                    .padding(14)
                    .liquidGlassRounded(22)

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Wi-Fi 中继（25 秒防失联）")
                                    .font(.subheadline.weight(.bold))
                                Text(store.snapshot.repeaterConnected ? "已连接：\(store.snapshot.repeaterSSID) (\(store.snapshot.repeaterIP))" : "未连接上级 Wi-Fi")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("扫描连接") {
                                store.showRepeaterSheet = true
                            }
                            .nativeGlassButton(prominent: true)
                        }
                        if store.snapshot.repeaterConnected {
                            Button(role: .destructive) {
                                Task { await store.disconnectRepeater() }
                            } label: {
                                Label("断开中继，恢复 5GHz 纯热点", systemImage: "wifi.slash")
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                            }
                            .nativeGlassButton()
                        }
                    }
                    .padding(14)
                    .liquidGlassRounded(22)

                    VStack(alignment: .leading, spacing: 10) {
                        sectionHeader("本机 Wi-Fi 热点配置", trailing: "\(store.snapshot.apBand) · CH \(store.snapshot.apChannel)")
                        GlassWell(cornerRadius: 12) {
                            TextField("热点名称（如 F50Pro-OpenWrt）", text: $apSSID)
                                .padding(11)
                                .font(.subheadline)
                        }
                        GlassWell(cornerRadius: 12) {
                            HStack(spacing: 8) {
                                if revealApPassword {
                                    TextField("新 Wi-Fi 密码（至少 8 位）", text: $apPassword)
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                        .font(.subheadline.monospaced())
                                } else {
                                    SecureField("新 Wi-Fi 密码（至少 8 位）", text: $apPassword)
                                        .font(.subheadline)
                                }
                                Button {
                                    revealApPassword.toggle()
                                } label: {
                                    Image(systemName: revealApPassword ? "eye.slash" : "eye")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(11)
                        }
                        Button {
                            Task { await store.updateHotspot(ssid: apSSID, password: apPassword) }
                        } label: {
                            Text("保存热点名称与密码")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .nativeGlassButton(prominent: true)
                        .disabled(apSSID.trimmingCharacters(in: .whitespaces).isEmpty || apPassword.count < 8)
                    }
                    .padding(14)
                    .liquidGlassRounded(22)
                    .onAppear {
                        if apSSID.isEmpty { apSSID = store.snapshot.apSSID }
                    }
                }

                Spacer().frame(height: 86)
            }
            .padding(.horizontal, 16)
        }
    }
}

// MARK: - Tab 4: 短信 (SIM SMS Inbox + 1-Tap OTP Copy + Compose)

struct ProSMSTab: View {
    @Bindable var store: F50Store
    @State private var showCompose = false
    @State private var toNumber = ""
    @State private var smsText = ""

    var body: some View {
        ScrollView(showsIndicators: false) {
            if !store.snapshot.capabilities.supportsMu300Dash {
                VStack(spacing: 12) {
                    Image(systemName: "message.badge.waveform.fill")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("当前设备不支持中兴 5G 短信接口")
                        .font(.headline.weight(.bold))
                    Text("当前识别为「\(store.snapshot.deviceProfile.shortName)」。短信收发与验证码提取仅在配备 mu300dash 驱动的中兴 5G 随身软路由（如 F50 Pro / F50 / U30 Air）上可用。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(24)
                .frame(maxWidth: .infinity)
                .liquidGlassRounded(22)
                .padding(.horizontal, 16)
                .padding(.top, 20)
            } else {
            VStack(spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("5G 卡槽短信中心")
                            .font(.headline.weight(.bold))
                        Text("支持一键提取手机卡验证码，免拔卡查短信")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        Task { await store.refreshSMS() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .nativeGlassButton()

                    Button {
                        store.hapticSelectionTrigger += 1
                        withAnimation(.snappy(duration: 0.24)) { showCompose.toggle() }
                    } label: {
                        Image(systemName: "square.and.pencil")
                    }
                    .nativeGlassButton(prominent: true)
                }
                .padding(14)
                .liquidGlassRounded(20)

                if showCompose {
                    VStack(spacing: 10) {
                        GlassWell(cornerRadius: 12) {
                            TextField("收件号码（如 10010）", text: $toNumber)
                                .keyboardType(.phonePad)
                                .padding(10)
                        }
                        GlassWell(cornerRadius: 12) {
                            TextField("短信内容（如 CXLL 查流量）", text: $smsText)
                                .padding(10)
                        }
                        Button {
                            let n = toNumber; let t = smsText
                            toNumber = ""; smsText = ""; showCompose = false
                            Task { await store.sendSMS(to: n, text: t) }
                        } label: {
                            Label("发送短信", systemImage: "paperplane.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .nativeGlassButton(prominent: true)
                        .disabled(toNumber.isEmpty || smsText.isEmpty)
                    }
                    .padding(14)
                    .liquidGlassRounded(20)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }

                if store.isLoadingSMS {
                    ProgressView("正在同步卡内短信...").padding(24)
                } else if store.smsList.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "tray")
                            .font(.system(size: 30))
                            .foregroundStyle(.secondary)
                        Text("收件箱为空")
                            .font(.subheadline.weight(.semibold))
                        Text("收到 5G 流量卡短信后下拉或点刷新按钮同步")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(32)
                    .liquidGlassRounded(20)
                } else {
                    ForEach(store.smsList) { msg in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(msg.sender)
                                    .font(.subheadline.weight(.bold))
                                if msg.unread {
                                    Circle().fill(Color.blue).frame(width: 7, height: 7)
                                }
                                Spacer()
                                Text(msg.dateText)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Text(msg.body)
                                .font(.subheadline)
                                .foregroundStyle(.primary.opacity(0.9))

                            HStack {
                                if let code = msg.verificationCode {
                                    Button {
                                        UIPasteboard.general.string = code
                                        store.hapticSuccessTrigger += 1
                                        store.showToast("验证码 \(code) 已复制")
                                    } label: {
                                        Label("复制验证码 \(code)", systemImage: "doc.on.doc.fill")
                                            .font(.caption.weight(.semibold))
                                    }
                                    .nativeGlassButton(prominent: true)
                                }
                                Spacer()
                                Button(role: .destructive) {
                                    Task { await store.deleteSMS(msg) }
                                } label: {
                                    Image(systemName: "trash").font(.caption)
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(.secondary)
                            }
                        }
                        .padding(14)
                        .liquidGlassRounded(18)
                    }
                }

                Spacer().frame(height: 86)
            }
            .padding(.horizontal, 16)
            }
        }
        .refreshable {
            if store.snapshot.capabilities.supportsMu300Dash {
                await store.refreshSMS()
            }
        }
    }
}

// MARK: - Tab 5: 系统 (Dual-Boot Switch, Reboot, Hardware Keys, Built-In Manual)

struct ProSystemTab: View {
    @Bindable var store: F50Store
    @State private var confirmAndroidSwitch = false
    @State private var confirmReboot = false

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 14) {
                // Dual-Boot Architecture Card (F50 Pro only)
                if store.snapshot.capabilities.supportsDualBoot {
                VStack(alignment: .leading, spacing: 12) {
                    sectionHeader("A / B 双系统热切换", trailing: "当前槽 \(store.snapshot.activeSlot)")

                    HStack(spacing: 10) {
                        GlassWell(cornerRadius: 14) {
                            VStack(alignment: .leading, spacing: 4) {
                                Label("槽 _b · 主用", systemImage: "checkmark.seal.fill")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.green)
                                Text("OpenWrt 25.12.6")
                                    .font(.subheadline.weight(.bold))
                                Text("OpenClash + 2 GiB")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(11)
                        }
                        GlassWell(cornerRadius: 14) {
                            VStack(alignment: .leading, spacing: 4) {
                                Label("槽 _a · 兜底", systemImage: "shield.fill")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.orange)
                                Text("Android 15")
                                    .font(.subheadline.weight(.bold))
                                Text("Magisk + UFI :2333")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(11)
                        }
                    }

                    Button {
                        confirmAndroidSwitch = true
                    } label: {
                        Label("一键重启切换至原厂 Android（槽 _a）", systemImage: "arrow.triangle.swap")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .nativeGlassButton(prominent: true)

                    Text("切至安卓后连原厂 Wi-Fi 访问 192.168.0.1:2333；任意系统长按右侧红键 5 秒均可双向互切。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(14)
                .liquidGlassRounded(22)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        sectionHeader("通用 OpenWrt 兼容模式", trailing: store.snapshot.deviceProfile.shortName)
                        Text("当前设备（\(store.snapshot.model) · \(store.snapshot.openwrtRelease)）未检测到 F50 Pro 专属双系统与红键模块，已自动隐藏不适用的硬件操作，保留通用代理管理、分平台测速与只读网络体检。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(14)
                    .liquidGlassRounded(22)
                }

                // Hardware Actions 2x3 (includes Diagnostics & Addons/Firmware!)
                LiquidGlassContainer(spacing: 10) {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        FeatureActionTile(icon: "safari.fill", tint: .blue, title: "OpenWrt 后台", subtitle: "\(store.routerHost) 免密直进") {
                            store.openWebAdmin(.luci)
                        }
                        FeatureActionTile(icon: "network.badge.shield.half.filled", tint: .mint, title: "OpenClash 面板", subtitle: ":\(store.snapshot.mihomoPort) 网页控制台") {
                            store.openWebAdmin(.metacubexd)
                        }
                        FeatureActionTile(icon: "stethoscope", tint: .green, title: "一键网络体检", subtitle: "排查与自动修复") {
                            store.showDiagnosticsSheet = true
                        }
                        if store.snapshot.capabilities.supportsAddons {
                            FeatureActionTile(icon: "puzzlepiece.extension.fill", tint: .purple, title: "扩展与固件", subtitle: "热拔插 · 在线检查") {
                                store.showAddonsSheet = true
                            }
                        }
                        FeatureActionTile(icon: "arrow.counterclockwise", tint: .orange, title: "重启路由器", subtitle: "约 25 秒恢复") {
                            confirmReboot = true
                        }
                        if store.snapshot.capabilities.supportsMu300Dash {
                            FeatureActionTile(icon: "antenna.radiowaves.left.and.right", tint: .cyan, title: "软重启 5G 基带", subtitle: "重搜信号不重启") {
                                Task { await store.resetModem() }
                            }
                        }
                        FeatureActionTile(icon: "book.closed.fill", tint: .indigo, title: "随身说明书", subtitle: "外观·灯色·官方对照") {
                            store.showManualSheet = true
                        }
                        FeatureActionTile(icon: "key.fill", tint: .teal, title: "连接与凭据", subtitle: store.routerHost) {
                            store.showConnectSheet = true
                        }
                    }
                }

                // Magpie-Style Suite Auto-Update & Mirror Acceleration Card
                SuiteUpdateCardView(store: store, inSheet: false)

                // Hardware Key Cheat Card (F50 Pro only)
                if store.snapshot.capabilities.supportsF50ProKeys {
                    VStack(alignment: .leading, spacing: 8) {
                        sectionHeader("右侧红色功能键盲操映射", trailing: "硬件直控")
                        keyRow("1× 短按", "在有效 SIM 卡间循环切换")
                        keyRow("2× 连按", "一键开关 OpenClash（紫/绿灯联动）")
                        keyRow("3× 连按", "切换 纯 5G 流量 / Wi-Fi 中继")
                        keyRow("5s 长按", "OpenWrt ↔ Android 双系统热切换")
                    }
                    .padding(14)
                    .liquidGlassRounded(22)
                }

                Spacer().frame(height: 86)
            }
            .padding(.horizontal, 16)
        }
        .alert("切换至原厂 Android 15？", isPresented: $confirmAndroidSwitch) {
            Button("取消", role: .cancel) {}
            Button("确认切换并重启", role: .destructive) {
                Task { await store.switchToAndroidSystem() }
            }
        } message: {
            Text("F50 Pro 将重启进入槽 _a 原厂安卓系统（热点会切换为机身背面原厂 Wi-Fi）。需要返回软路由时，长按右侧红色功能键 5 秒即可。")
        }
        .alert("重启 F50 Pro？", isPresented: $confirmReboot) {
            Button("取消", role: .cancel) {}
            Button("确认重启", role: .destructive) {
                Task { await store.rebootRouter() }
            }
        } message: {
            Text("重启期间 Wi-Fi 会短暂断开，约 20–30 秒后自动恢复。")
        }
    }

    private func keyRow(_ gesture: String, _ desc: String) -> some View {
        HStack {
            Text(gesture)
                .font(.caption.weight(.bold).monospaced())
                .frame(width: 68, alignment: .leading)
                .foregroundStyle(.red)
            Text(desc)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Shared Magpie-Style Suite Update & Mirror Card (ProSystemTab + AddonsFirmwareSheet)

struct SuiteUpdateCardView: View {
    @Bindable var store: F50Store
    var inSheet: Bool = false
    @Environment(\.openURL) private var openURL

    private var normalizedMirrorPrefix: String? {
        let v = F50SuiteUpdater.validateAndNormalizeMirror(store.updateMirror)
        return v.error == nil ? v.prefix : nil
    }

    var body: some View {
        let cardContent = VStack(alignment: .leading, spacing: 11) {
            HStack {
                Label("套件更新与加速镜像", systemImage: "arrow.down.circle.fill")
                    .font(.subheadline.weight(.bold))
                Spacer()
                Text("v\(store.currentAppVersion)")
                    .font(.caption2.weight(.bold).monospaced())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.primary.opacity(0.08)))
            }

            if store.hasNewSuiteUpdate, let latest = store.latestSuiteTag {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(Color.green)
                            .frame(width: 8, height: 8)
                        Text("发现新版本 \(latest)")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.green)
                        Spacer()
                    }
                    Text("支持镜像打开 Release / IPA，或通过 TestFlight 覆盖升级（原路由器凭据与偏好自动保留）。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        Button {
                            if let url = store.preferredSuiteDownloadURL {
                                store.hapticSelectionTrigger += 1
                                openURL(url)
                            }
                        } label: {
                            Label("镜像打开 Release / IPA", systemImage: "safari.fill")
                                .font(.caption.weight(.bold))
                                .frame(maxWidth: .infinity)
                        }
                        .nativeGlassButton(prominent: true)

                        Button {
                            if let urlStr = store.preferredSuiteDownloadURL?.absoluteString {
                                UIPasteboard.general.string = urlStr
                                store.hapticSuccessTrigger += 1
                                store.showToast("已复制加速下载链接")
                            }
                        } label: {
                            Label("复制链接", systemImage: "doc.on.doc")
                                .font(.caption.weight(.semibold))
                        }
                        .nativeGlassButton()
                    }
                }
                .padding(11)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.green.opacity(0.11))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(Color.green.opacity(0.32), lineWidth: 0.7)
                        )
                )
                .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("GitHub 加速镜像前缀（留空直连，自动清理粘贴后缀）")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                TextField("留空直连 GitHub，国内推荐 https://ghfast.top/", text: $store.updateMirror)
                    .font(.caption.monospaced())
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .submitLabel(.done)
                    .onSubmit {
                        _ = store.applyUpdateMirror(store.updateMirror)
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 9)
                    .background(GlassWell(cornerRadius: 12) { Color.clear })

                HStack(spacing: 8) {
                    mirrorPresetChip(title: "直连 GitHub", prefix: "")
                    mirrorPresetChip(title: "国内加速 ghfast.top", prefix: F50SuiteUpdater.presetMirror)
                    Spacer()
                }
            }

            HStack(spacing: 8) {
                Button {
                    Task { await store.checkSuiteUpdates(silent: false) }
                } label: {
                    HStack(spacing: 6) {
                        if store.isCheckingSuiteUpdate {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "arrow.triangle.2.circlepath")
                        }
                        Text(store.isCheckingSuiteUpdate ? "检查中..." : "检查更新")
                            .font(.caption.weight(.bold))
                    }
                    .frame(maxWidth: .infinity)
                }
                .nativeGlassButton(prominent: !store.hasNewSuiteUpdate)
                .disabled(store.isCheckingSuiteUpdate)

                Button {
                    store.copyRouterUpgradeCommand()
                } label: {
                    Label("复制升级命令", systemImage: "terminal.fill")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .nativeGlassButton()
            }

            Text(store.suiteUpdateStatusText)
                .font(.caption2)
                .foregroundStyle(store.suiteUpdateStatusIsError ? Color.red : Color.secondary)
        }
        .padding(14)

        if inSheet {
            cardContent
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(uiColor: .secondarySystemGroupedBackground)))
        } else {
            cardContent
                .liquidGlassRounded(22)
        }
    }

    private func mirrorPresetChip(title: String, prefix: String) -> some View {
        let isActive = normalizedMirrorPrefix == prefix
        return Button {
            _ = store.applyUpdateMirror(prefix)
        } label: {
            Text(title)
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(isActive ? Color.accentColor : Color.primary.opacity(0.08)))
                .foregroundStyle(isActive ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Shared Section Header Helper

private func sectionHeader(_ title: String, trailing: String) -> some View {
    HStack {
        Text(title)
            .font(.subheadline.weight(.bold))
        Spacer()
        Text(trailing)
            .font(.caption2.weight(.medium).monospaced())
            .foregroundStyle(.secondary)
    }
}
