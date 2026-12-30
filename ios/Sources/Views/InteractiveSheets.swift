import SwiftUI
import PhotosUI
import CoreImage
import CoreImage.CIFilterBuiltins

// MARK: - Non-Interrupting Liquid Glass Half-Sheets (.medium / .large)

// 1. Router Connection & Keychain Credentials Sheet (with 1-Tap QR Scan & Share Pairing QR!)
struct ConnectionSheet: View {
    @Bindable var store: F50Store
    @Environment(\.dismiss) private var dismiss
    @State private var hostInput: String = ""
    @State private var passInput: String = ""
    @State private var showQRScanner = false
    @State private var showMyPairingQR = false
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var scanError: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    // Hero 1-Tap Scan-to-Connect Strip (Zero manual password typing!)
                    HStack(spacing: 10) {
                        Button {
                            store.hapticSelectionTrigger += 1
                            scanError = nil
                            showQRScanner = true
                        } label: {
                            Label("扫码一键直连", systemImage: "qrcode.viewfinder")
                                .font(.subheadline.weight(.bold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 5)
                        }
                        .nativeGlassButton(prominent: true)

                        PhotosPicker(selection: $selectedPhoto, matching: .images) {
                            Label("相册选配对码", systemImage: "photo.on.rectangle")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(uiColor: .secondarySystemGroupedBackground)))
                        }
                        .buttonStyle(.plain)
                    }

                    if let scanError {
                        Text(scanError)
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    GlassWell(cornerRadius: 16) {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("路由器地址（支持 F50 Pro 与通用 OpenWrt）", systemImage: "network")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            TextField("192.168.77.1", text: $hostInput)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .font(.subheadline.monospaced())
                            HStack(spacing: 6) {
                                ForEach(["192.168.77.1", "192.168.1.1", "192.168.8.1"], id: \.self) { preset in
                                    Button(preset) {
                                        hostInput = preset
                                        store.hapticSelectionTrigger += 1
                                    }
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(hostInput == preset ? Color.accentColor.opacity(0.22) : Color(uiColor: .tertiarySystemFill)))
                                    .foregroundStyle(hostInput == preset ? Color.accentColor : .secondary)
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .padding(13)
                    }

                    GlassWell(cornerRadius: 16) {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("OpenWrt root 密码（加密存入 iPhone 钥匙串）", systemImage: "lock.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            SecureField("扫码自动填入，或手动粘贴 root 密码", text: $passInput)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .font(.subheadline.monospaced())
                        }
                        .padding(13)
                    }

                    if case .failed(let msg) = store.connectionState {
                        Text(msg)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    Button {
                        Task {
                            await store.saveCredentialsAndConnect(host: hostInput, password: passInput)
                            if store.connectionState == .connected { dismiss() }
                        }
                    } label: {
                        HStack {
                            if store.connectionState == .connecting {
                                ProgressView().controlSize(.small)
                            }
                            Text("保存并直连 F50 Pro")
                                .font(.subheadline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                    }
                    .nativeGlassButton(prominent: true)
                    .disabled(passInput.isEmpty || store.connectionState == .connecting)

                    // Shareable Pairing QR for handing off to boss's / second phone
                    if let qrPayload = store.pairingQRString {
                        VStack(spacing: 10) {
                            Button {
                                store.hapticSelectionTrigger += 1
                                withAnimation(.snappy(duration: 0.24)) { showMyPairingQR.toggle() }
                            } label: {
                                Label(showMyPairingQR ? "隐藏配对二维码" : "生成配对码（给另一台手机扫）", systemImage: "qrcode")
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                            }
                            .nativeGlassButton()

                            if showMyPairingQR, let qrImg = generateQRImage(from: qrPayload) {
                                VStack(spacing: 8) {
                                    Image(uiImage: qrImg)
                                        .interpolation(.none)
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 170, height: 170)
                                        .padding(10)
                                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white))
                                    Text("另一台手机在 F50 Pro App 点「扫码一键直连」扫此码即可免输密码")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .multilineTextAlignment(.center)
                                }
                                .padding(12)
                                .frame(maxWidth: .infinity)
                                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(uiColor: .secondarySystemGroupedBackground)))
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("离线演示预览（体验单 App 多机型自动适配）")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        HStack(spacing: 8) {
                            ForEach(DeviceProfile.allCases) { profile in
                                Button {
                                    store.enableDemoMode(profile: profile)
                                    dismiss()
                                } label: {
                                    Text(profile.shortName)
                                        .font(.caption2.weight(.bold))
                                        .lineLimit(1)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 8)
                                        .background(
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .fill(store.connectionState == .demoMode && store.demoProfile == profile
                                                      ? Color.accentColor.opacity(0.22)
                                                      : Color(uiColor: .secondarySystemGroupedBackground))
                                        )
                                        .foregroundStyle(store.connectionState == .demoMode && store.demoProfile == profile ? Color.accentColor : .primary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    Text("提示：先连上 F50 Pro Wi-Fi，再点上方「扫码一键直连」扫交付卡片右下角配对二维码，全程免输 root 密码。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(16)
            }
            .navigationTitle("连接 F50 Pro")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .onAppear {
            hostInput = store.routerHost
            passInput = store.routerPassword
        }
        .onChange(of: selectedPhoto) { _, item in
            guard let item else { return }
            Task { await decodePairingQRFromPhoto(item) }
        }
        .sheet(isPresented: $showQRScanner) {
            QRScannerSheet(promptText: "对准 F50 Pro 说明书或另一台手机的「App 配对二维码」") { code in
                handleScannedPairingCode(code)
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        .presentationCornerRadius(28)
    }

    private func handleScannedPairingCode(_ code: String) {
        if let pair = F50Store.parsePairingPayload(code) {
            scanError = nil
            hostInput = pair.host
            passInput = pair.password
            store.hapticSuccessTrigger += 1
            Task {
                await store.saveCredentialsAndConnect(host: pair.host, password: pair.password)
                if store.connectionState == .connected { dismiss() }
            }
        } else {
            scanError = "该二维码不是 F50 Pro 配对码（请扫描「App 扫码直连」二维码）"
        }
    }

    private func decodePairingQRFromPhoto(_ item: PhotosPickerItem) async {
        selectedPhoto = nil
        guard let data = try? await item.loadTransferable(type: Data.self),
              let ciImage = CIImage(data: data),
              let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]) else {
            scanError = "未能从所选图片中读取二维码"
            return
        }
        let codes = detector.features(in: ciImage).compactMap { ($0 as? CIQRCodeFeature)?.messageString }
        // Support multi-QR image (like our handover card which has both Wi-Fi QR and App Pairing QR!)
        if let pairingCode = codes.first(where: { F50Store.parsePairingPayload($0) != nil }) {
            handleScannedPairingCode(pairingCode)
        } else {
            scanError = "图片中未找到 F50 Pro 配对二维码（支持直接选整张老板交付卡片截图）"
        }
    }

    private func generateQRImage(from text: String) -> UIImage? {
        let context = CIContext()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        guard let cg = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

// Shared CoreImage QR Generator (used by Pairing QR & Share Wi-Fi QR)
func makeQRCodeUIImage(from text: String) -> UIImage? {
    let context = CIContext()
    let filter = CIFilter.qrCodeGenerator()
    filter.message = Data(text.utf8)
    filter.correctionLevel = "M"
    guard let output = filter.outputImage else { return nil }
    let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
    guard let cg = context.createCGImage(scaled, from: scaled.extent) else { return nil }
    return UIImage(cgImage: cg)
}

// Reusable Airport Subscription Quota Bar
struct SubscriptionQuotaBar: View {
    let quota: SubscriptionQuota

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("机场订阅剩余流量", systemImage: "gauge.with.dots.needle.67percent")
                    .font(.caption.weight(.bold))
                Spacer()
                Text("余 \(DeviceSnapshot.formatBytes(quota.remainingBytes)) / \(DeviceSnapshot.formatBytes(quota.totalBytes))")
                    .font(.caption2.weight(.bold).monospacedDigit())
                    .foregroundStyle(quota.usedFraction > 0.85 ? .orange : .green)
            }
            ProgressView(value: quota.usedFraction)
                .tint(quota.usedFraction > 0.85 ? .orange : .accentColor)
            HStack {
                Text("已用 \(DeviceSnapshot.formatBytes(quota.usedBytes))")
                Spacer()
                if let exp = quota.expireDateText {
                    Text("到期：\(exp)")
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Color(uiColor: .secondarySystemGroupedBackground)))
    }
}

// Reusable 6-Site Live Probe + Per-Site Region Speedtest Header (YouTube / X / ChatGPT / Google / Netflix / GitHub)
struct SiteSpeedTestPanel: View {
    @Bindable var store: F50Store
    var compact: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // 1. Current Active Node 6-Site Health Check (YouTube, X, ChatGPT, Google, Netflix, GitHub)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("当前线路外站测速")
                            .font(.caption.weight(.bold))
                        Text(store.activeResolvedNodeName.isEmpty ? "尚未选中节点" : store.activeResolvedNodeName)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button {
                        Task { await store.probeAllSitesForCurrentNode() }
                    } label: {
                        if store.isProbingSites {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("测 6 大外站", systemImage: "waveform.path.ecg")
                                .font(.caption2.weight(.bold))
                        }
                    }
                    .nativeGlassButton(prominent: true)
                    .disabled(store.isProbingSites || store.activeResolvedNodeName.isEmpty)
                }

                LazyVGrid(columns: [
                    GridItem(.flexible(), spacing: 6),
                    GridItem(.flexible(), spacing: 6),
                    GridItem(.flexible(), spacing: 6)
                ], spacing: 6) {
                    ForEach(store.siteProbeResults) { item in
                        HStack(spacing: 5) {
                            Image(systemName: item.target.icon)
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundStyle(item.target.tint)
                            Text(item.target.shortTitle)
                                .font(.system(size: 10.5, weight: .semibold))
                                .lineLimit(1)
                            Spacer(minLength: 2)
                            if item.isTesting {
                                ProgressView().controlSize(.mini)
                            } else {
                                Text(item.statusText)
                                    .font(.system(size: 10, weight: .bold).monospacedDigit())
                                    .foregroundStyle(item.statusColor)
                                    .lineLimit(1)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(compact ? Color.primary.opacity(0.05) : Color(uiColor: .secondarySystemGroupedBackground))
                        )
                    }
                }
            }
            .padding(11)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(compact ? Color.primary.opacity(0.04) : Color(uiColor: .tertiarySystemGroupedBackground))
            )

            // 2. Per-Site Region Benchmark Target Picker (tap YouTube / X / ChatGPT -> benchmarks ALL regions!)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("按网站测全部地区节点：\(store.selectedSpeedTestTarget.title)")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        Task { await store.selectFastestNodeForCurrentGroup() }
                    } label: {
                        Label("一键选最快", systemImage: "hare.fill")
                            .font(.caption2.weight(.bold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.accentColor)
                    .disabled(store.isTestingDelay)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(SpeedTestTarget.allCases) { target in
                            let selected = store.selectedSpeedTestTarget == target
                            Button {
                                store.hapticSelectionTrigger += 1
                                Task { await store.testDelayForSelectedGroup(target: target) }
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: target.icon)
                                        .font(.system(size: 10.5, weight: .bold))
                                    Text(target.title)
                                        .font(.caption2.weight(.bold))
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(selected ? Color.accentColor : Color.primary.opacity(0.08)))
                                .foregroundStyle(selected ? .white : .primary)
                            }
                            .buttonStyle(.plain)
                            .disabled(store.isTestingDelay)
                        }
                    }
                }
            }
        }
    }
}

// 2. Boss-Mode Proxy & Node Quick Sheet
struct ProxyControlSheet: View {
    @Bindable var store: F50Store
    @Environment(\.dismiss) private var dismiss

    private var group: ProxyGroup? {
        store.proxyGroups.first(where: { $0.name == store.selectedProxyGroupName }) ?? store.proxyGroups.first
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    HStack(spacing: 10) {
                        Button {
                            Task { await store.testDelayForSelectedGroup() }
                        } label: {
                            Label(store.isTestingDelay ? "测速中..." : "测 \(store.selectedSpeedTestTarget.shortTitle) 全地区", systemImage: "bolt.horizontal.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .nativeGlassButton(prominent: true)
                        .disabled(store.isTestingDelay || group == nil)

                        Button {
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                                store.showSmartImportSheet = true
                            }
                        } label: {
                            Label("导入代理网络配置", systemImage: "square.and.arrow.down.on.square")
                                .frame(maxWidth: .infinity)
                        }
                        .nativeGlassButton()
                    }

                    // Airport Subscription Quota Bar (if subscription exposes subscription-userinfo)
                    if let quota = store.subscriptionQuota {
                        SubscriptionQuotaBar(quota: quota)
                    }

                    // 6-Site Health Check + YouTube / X / ChatGPT Region Benchmark Switcher
                    if group != nil {
                        SiteSpeedTestPanel(store: store, compact: false)
                    }

                    if !store.proxyGroups.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(store.proxyGroups) { g in
                                    let active = g.name == (group?.name ?? "")
                                    Button {
                                        store.hapticSelectionTrigger += 1
                                        store.selectedProxyGroupName = g.name
                                    } label: {
                                        Text(g.name)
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
                    }

                    if let group {
                        let cleanNodes = group.all.filter { !F50Store.isInfoBannerNode($0) }
                        let hiddenBanners = group.all.filter { F50Store.isInfoBannerNode($0) }
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                            ForEach(cleanNodes, id: \.self) { nodeName in
                                let isCurrent = group.now == nodeName
                                let node = store.proxyNodes[nodeName]
                                Button {
                                    Task { await store.selectNode(group: group.name, node: nodeName) }
                                } label: {
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text(nodeName)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        HStack {
                                            Text(isCurrent ? "当前使用" : "轻点切换")
                                                .font(.caption2)
                                                .foregroundStyle(isCurrent ? Color.accentColor : .secondary)
                                            Spacer()
                                            Text(node?.delayText ?? "—")
                                                .font(.caption2.weight(.bold).monospacedDigit())
                                                .foregroundStyle(node?.delayColor ?? .secondary)
                                        }
                                    }
                                    .padding(12)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .fill(isCurrent ? Color.accentColor.opacity(0.14) : Color(uiColor: .secondarySystemGroupedBackground))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .strokeBorder(isCurrent ? Color.accentColor : Color.primary.opacity(0.06), lineWidth: isCurrent ? 1.4 : 0.75)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        if !hiddenBanners.isEmpty {
                            Text("已自动隐藏 \(hiddenBanners.count) 条机场公告/广告节点，防止误选")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    } else {
                        GlassWell(cornerRadius: 16) {
                            VStack(spacing: 8) {
                                Image(systemName: "tray.and.arrow.down.fill")
                                    .font(.title2)
                                    .foregroundStyle(.blue)
                                Text("尚未导入代理订阅")
                                    .font(.subheadline.weight(.bold))
                                Text("点上方「导入代理网络配置」粘贴 Clash / Mihomo 订阅或节点链接，保存后即可选地区节点。")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                            }
                            .padding(20)
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
                .padding(16)
            }
            .navigationTitle("地区节点与测速")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        .presentationCornerRadius(28)
    }
}

// 3. Wi-Fi Repeater Scan & Connect Half-Sheet
struct RepeaterControlSheet: View {
    @Bindable var store: F50Store
    @Environment(\.dismiss) private var dismiss
    @State private var selectedWiFi: ScannedWiFi?
    @State private var wifiPassword: String = ""
    /// Remember a successfully joined uplink as a profile (ubus f50pro-wifi-profiles) so auto-select can return to it.
    @State private var rememberJoin: Bool = true
    @State private var rememberNote: String = ""

    private var rememberAvailable: Bool { store.wifiProfiles.checked && store.wifiProfiles.available }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if store.snapshot.repeaterConnected {
                        GlassWell(cornerRadius: 16) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("已连接中继：\(store.snapshot.repeaterSSID)")
                                        .font(.subheadline.weight(.bold))
                                    Text("IP：\(store.snapshot.repeaterIP) · 接入本机即享自动代理")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("断开", role: .destructive) {
                                    Task { await store.disconnectRepeater() }
                                }
                                .nativeGlassButton()
                            }
                            .padding(12)
                        }
                    }

                    Button {
                        Task { await store.scanWiFi() }
                    } label: {
                        HStack {
                            if store.isScanningWiFi { ProgressView().controlSize(.small) }
                            Label(store.isScanningWiFi ? "正在扫描周边 Wi-Fi..." : "扫描酒店 / 办公室 Wi-Fi", systemImage: "wifi.circle.fill")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .nativeGlassButton(prominent: true)
                    .disabled(store.isScanningWiFi)

                    if let target = selectedWiFi {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("连接 \(target.ssid) (\(target.band.uppercased()))")
                                .font(.subheadline.weight(.bold))
                            GlassWell(cornerRadius: 12) {
                                SecureField("输入该 Wi-Fi 密码（开放网络可留空）", text: $wifiPassword)
                                    .padding(11)
                            }
                            if rememberAvailable {
                                Toggle(isOn: $rememberJoin) {
                                    Text("同时记住，下次到这里自动连接")
                                        .font(.caption.weight(.semibold))
                                }
                                .tint(.accentColor)
                                if rememberJoin {
                                    GlassWell(cornerRadius: 12) {
                                        TextField("备注（可留空，如：家 / 公司）", text: $rememberNote)
                                            .padding(11)
                                    }
                                }
                            }
                            Button {
                                let pw = wifiPassword
                                let remember = rememberAvailable && rememberJoin
                                let note = rememberNote.trimmingCharacters(in: .whitespaces)
                                Task {
                                    let joined = await store.connectRepeater(wifi: target, password: pw)
                                    if joined && remember {
                                        await store.rememberRepeaterJoin(wifi: target, password: pw, name: note)
                                    }
                                    selectedWiFi = nil
                                    wifiPassword = ""
                                    rememberNote = ""
                                    dismiss()
                                }
                            } label: {
                                Text("保存并连接中继（25 秒防失联）")
                                    .frame(maxWidth: .infinity)
                            }
                            .nativeGlassButton(prominent: true)
                        }
                        .padding(13)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.accentColor.opacity(0.08)))
                    }

                    ForEach(store.scannedWiFi) { wifi in
                        let known = store.wifiProfiles.profiles.contains { $0.ssid == wifi.ssid }
                        Button {
                            store.hapticSelectionTrigger += 1
                            withAnimation(.snappy(duration: 0.24)) {
                                selectedWiFi = wifi
                                wifiPassword = ""
                                rememberNote = known ? (store.wifiProfiles.profiles.first { $0.ssid == wifi.ssid }?.name ?? "") : ""
                            }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "wifi", variableValue: Double(wifi.signalBars) / 3.0)
                                    .foregroundStyle(.cyan)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(wifi.ssid)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        if known {
                                            Text("已记忆")
                                                .font(.caption2.weight(.semibold))
                                                .padding(.horizontal, 6).padding(.vertical, 2)
                                                .background(Color.green.opacity(0.15), in: Capsule())
                                                .foregroundStyle(.green)
                                        }
                                    }
                                    Text("\(wifi.band.uppercased()) · CH \(wifi.channel) · \(wifi.signal) dBm")
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if wifi.encryption != "none" {
                                    Image(systemName: "lock.fill")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(12)
                            .background(GlassWell(cornerRadius: 14) { Color.clear })
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(16)
            }
            .navigationTitle("酒店 Wi-Fi 中继")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } }
            }
        }
        .task {
            if store.scannedWiFi.isEmpty { await store.scanWiFi() }
            await store.refreshWifiProfiles()
        }
        .presentationDetents([.medium, .large])
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        .presentationCornerRadius(28)
    }
}

// 4. Quick Tools Sheet (Share Wi-Fi QR + Hotspot Rename + Dual-Boot Switch + Reboot)
struct QuickToolsSheet: View {
    @Bindable var store: F50Store
    @Environment(\.dismiss) private var dismiss
    @State private var ssid = ""
    @State private var password = ""
    @State private var confirmAndroid = false
    @State private var revealWifiPassword = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // Instant Share Wi-Fi QR Card (Colleagues scan boss's phone to join F50 Pro Wi-Fi!)
                    VStack(spacing: 10) {
                        HStack {
                            Label("亮码分享本机 Wi-Fi", systemImage: "qrcode")
                                .font(.subheadline.weight(.bold))
                            Spacer()
                            Text(store.snapshot.apBand)
                                .font(.caption2.weight(.bold).monospaced())
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(Color.accentColor.opacity(0.15)))
                        }

                        if (store.connectionState.isLiveOrDemo && !store.snapshot.apSSID.isEmpty && (!store.snapshot.apPassword.isEmpty || store.connectionState == .connected)),
                           let qrImg = makeQRCodeUIImage(from: store.snapshot.wifiQRString) {
                            Image(uiImage: qrImg)
                                .interpolation(.none)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 164, height: 164)
                                .padding(10)
                                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white))

                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("名称：\(store.snapshot.apSSID)")
                                        .font(.caption.weight(.bold).monospaced())
                                    Text(store.snapshot.apPassword.isEmpty ? "密码：开放网络（无密码）" : "密码：\(revealWifiPassword ? store.snapshot.apPassword : "••••••••")")
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if !store.snapshot.apPassword.isEmpty {
                                    Button {
                                        store.hapticSelectionTrigger += 1
                                        revealWifiPassword.toggle()
                                    } label: {
                                        Image(systemName: revealWifiPassword ? "eye.slash" : "eye")
                                    }
                                    .nativeGlassButton()

                                    Button("复制密码") {
                                        UIPasteboard.general.string = store.snapshot.apPassword
                                        store.hapticSuccessTrigger += 1
                                        store.showToast("Wi-Fi 密码已复制")
                                    }
                                    .nativeGlassButton()
                                }
                            }
                            Text("同事/朋友用手机自带相机扫此码即可直接连入免小火箭 Wi-Fi")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            if let pairStr = store.pairingQRString,
                               let dualImg = renderDualQRShareCard(
                                   ssid: store.snapshot.apSSID,
                                   wifiPassword: store.snapshot.apPassword,
                                   host: store.routerHost,
                                   wifiQR: store.snapshot.wifiQRString,
                                   pairQR: pairStr
                               ) {
                                ShareLink(
                                    item: Image(uiImage: dualImg),
                                    preview: SharePreview("\(store.snapshot.apSSID) 双码交接卡", image: Image(uiImage: dualImg))
                                ) {
                                    Label("分享 / 保存双码交接卡片", systemImage: "square.and.arrow.up")
                                        .font(.caption.weight(.bold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 4)
                                }
                                .nativeGlassButton(prominent: true)
                            }
                        } else {
                            Text("连上路由器真机后将自动生成本机 Wi-Fi 扫码分享卡片（安装包零硬编码密码）")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(uiColor: .secondarySystemGroupedBackground)))

                    if store.snapshot.capabilities.supportsRepeater {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("修改本机 Wi-Fi 热点")
                                .font(.subheadline.weight(.bold))
                            GlassWell(cornerRadius: 12) {
                                TextField("热点名称", text: $ssid).padding(11)
                            }
                            GlassWell(cornerRadius: 12) {
                                SecureField("新密码（至少 8 位）", text: $password).padding(11)
                            }
                            Button {
                                Task {
                                    await store.updateHotspot(ssid: ssid, password: password)
                                    dismiss()
                                }
                            } label: {
                                Text("应用新 Wi-Fi 名称与密码").frame(maxWidth: .infinity)
                            }
                            .nativeGlassButton(prominent: true)
                            .disabled(ssid.isEmpty || password.count < 8)
                        }
                        .padding(14)
                        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(uiColor: .secondarySystemGroupedBackground)))
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text(store.snapshot.capabilities.supportsDualBoot ? "双系统与电源" : "设备电源")
                            .font(.subheadline.weight(.bold))
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                            if store.snapshot.capabilities.supportsDualBoot {
                                SheetToggleTile(icon: "arrow.triangle.swap", tint: .orange, title: "切原厂安卓", subtitle: "槽 _a 兜底", isOn: false) {
                                    confirmAndroid = true
                                }
                            }
                            SheetToggleTile(icon: "arrow.counterclockwise", tint: .red, title: "重启设备", subtitle: "约 25 秒", isOn: false) {
                                Task { await store.rebootRouter(); dismiss() }
                            }
                        }
                    }
                }
                .padding(16)
            }
            .navigationTitle("热点分享")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } }
            }
        }
        .onAppear { ssid = store.snapshot.apSSID }
        .alert("切换至原厂 Android？", isPresented: $confirmAndroid) {
            Button("取消", role: .cancel) {}
            Button("确认切换", role: .destructive) {
                Task { await store.switchToAndroidSystem(); dismiss() }
            }
        } message: {
            Text("重启后将进入原厂安卓系统；长按机身右侧红色功能键 5 秒可随时切回 OpenWrt。")
        }
        .presentationDetents([.medium, .large])
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        .presentationCornerRadius(28)
    }
}

// 5. Add Subscription Half-Sheet
struct AddSubscriptionSheet: View {
    @Bindable var store: F50Store
    @Environment(\.dismiss) private var dismiss
    @State private var name = "公司订阅"
    @State private var url = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                GlassWell(cornerRadius: 14) {
                    TextField("订阅别名（如 公司订阅）", text: $name)
                        .padding(12)
                }
                GlassWell(cornerRadius: 14) {
                    TextField("粘贴 Clash / Mihomo 订阅链接 (https://...)", text: $url, axis: .vertical)
                        .lineLimit(2...4)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.caption.monospaced())
                        .padding(12)
                }

                HStack(spacing: 10) {
                    Button {
                        if let clip = UIPasteboard.general.string {
                            url = clip.trimmingCharacters(in: .whitespacesAndNewlines)
                            store.hapticSelectionTrigger += 1
                        }
                    } label: {
                        Label("从剪贴板粘贴", systemImage: "doc.on.clipboard")
                            .frame(maxWidth: .infinity)
                    }
                    .nativeGlassButton()

                    Button {
                        Task {
                            await store.addSubscription(name: name, url: url)
                            dismiss()
                        }
                    } label: {
                        Text("保存并拉取")
                            .frame(maxWidth: .infinity)
                    }
                    .nativeGlassButton(prominent: true)
                    .disabled(url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                Spacer()
            }
            .padding(16)
            .navigationTitle("导入代理订阅")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("关闭") { dismiss() } }
            }
        }
        .presentationDetents([.medium])
        .presentationCornerRadius(28)
    }
}

// 6. Built-In Interactive Product Manual Sheet (Real Hardware + Official ZTE Reference)
struct InteractiveManualSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // Hardware Positions Summary
                    manualCard(title: "01 · 实机按键与接口方位（立置正面）") {
                        bullet("面板黑条", "左为 Wi-Fi 灯、中为信号条灯、右为红色 5G+ 标志")
                        bullet("右侧边缘", "红色多功能实体键（盲操核心）")
                        bullet("左侧边缘", "双面 Nano-SIM 卡槽（上卡位 SIM 1 / 下卡位 SIM 2）")
                        bullet("顶部边缘", "RESET 复位孔（官方按 2 秒重置，日常勿随意戳）")
                        bullet("底部边缘", "USB Type-C 接口（官方要求 5V ⎓ 2.0A，无内置电池）")
                        bullet("正面中央", "方形 N 标志为 NFC 感应区（原厂安卓一碰连）")
                    }

                    manualCard(title: "02 · OpenWrt 3 秒记灯口诀（默认模式）") {
                        bullet("看信号灯", "紫色 = 自动代理已开（免小火箭）｜ 绿色 = 原生直连")
                        bullet("看 Wi-Fi 灯", "黄 / 白 = 走 5G 流量卡 ｜ 青 / 蓝 = 走 Wi-Fi 中继")
                        bullet("四色组合", "黄+紫(5G代理) · 白+绿(5G直连) · 青+紫(中继代理) · 蓝+绿(纯中继)")
                    }

                    manualCard(title: "03 · 右侧红色功能键盲操") {
                        bullet("1× 短按", "切换有效 SIM 卡")
                        bullet("2× 连按", "一键开关 OpenClash 代理")
                        bullet("3× 连按", "纯 5G 流量 / Wi-Fi 中继一键互换")
                        bullet("5s 长按", "OpenWrt ↔ 原厂 Android 双向热切换")
                    }

                    manualCard(title: "04 · 原厂 Android 官方灯色对照（槽 _a）") {
                        bullet("Wi-Fi 灯", "白常亮 = 5GHz 正常 ｜ 蓝常亮 = 2.4GHz 正常")
                        bullet("信号灯", "白 = 电信贴片/外置 SIM 1 ｜ 蓝 = 移动贴片/外置 SIM 2 ｜ 绿 = 联通贴片 ｜ 红 = 无服务")
                        bullet("原厂入口", "连背面标签 Wi-Fi 访问 192.168.0.1 或 :2333 (UFI-TOOLS)")
                        bullet("返回软路由", "长按右侧红键 5 秒重启即回 OpenWrt")
                    }

                    manualCard(title: "05 · 供电散热与急救须知") {
                        bullet("标准供电", "务必使用 5V/2A 及以上充电宝/充电头，防止 5G 高载重启")
                        bullet("防卡死", "直接拔掉底部 Type-C 断电 5 秒重插即可，无需戳顶部 RESET 孔")
                        bullet("防变砖", "OpenWrt 若连续 3 次启动异常会自动退回原厂安卓兜底")
                    }
                }
                .padding(16)
            }
            .navigationTitle("F50 Pro 随身说明书")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        .presentationCornerRadius(28)
    }

    private func manualCard<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.bold))
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(uiColor: .secondarySystemGroupedBackground)))
    }

    private func bullet(_ key: String, _ val: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(key)
                .font(.caption.weight(.bold))
                .foregroundStyle(.primary)
                .frame(width: 72, alignment: .leading)
            Text(val)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - On-Device Shareable Dual-QR Handover Card Renderer (Wi-Fi + App Pairing)

@MainActor
private func renderDualQRShareCard(
    ssid: String,
    wifiPassword: String,
    host: String,
    wifiQR: String,
    pairQR: String
) -> UIImage? {
    guard let wifiImg = makeQRCodeUIImage(from: wifiQR),
          let pairImg = makeQRCodeUIImage(from: pairQR) else { return nil }

    let card = VStack(alignment: .leading, spacing: 14) {
        HStack {
            Text("F50 PRO · 双码免密交接卡")
                .font(.system(size: 13, weight: .heavy, design: .monospaced))
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color(red: 0.85, green: 0.28, blue: 0.12)))
            Spacer()
            Text("私密留存 · 勿公开")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Color(red: 0.85, green: 0.28, blue: 0.12))
        }

        HStack(spacing: 16) {
            VStack(spacing: 6) {
                Image(uiImage: wifiImg)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 150, height: 150)
                    .padding(8)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                Text("1. 相机扫连 Wi-Fi")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color(red: 0.09, green: 0.09, blue: 0.08))
            }

            VStack(spacing: 6) {
                Image(uiImage: pairImg)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 150, height: 150)
                    .padding(8)
                    .background(Color.white)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(red: 0.85, green: 0.28, blue: 0.12), lineWidth: 2))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                Text("2. App 扫码直连")
                    .font(.system(size: 12, weight: .heavy))
                    .foregroundStyle(Color(red: 0.85, green: 0.28, blue: 0.12))
            }
        }

        VStack(alignment: .leading, spacing: 4) {
            Text("Wi-Fi 名称：\(ssid)")
            Text("Wi-Fi 密码：\(wifiPassword)")
            Text("路由器地址：http://\(host) (root)")
        }
        .font(.system(size: 12, weight: .semibold, design: .monospaced))
        .foregroundStyle(Color(red: 0.15, green: 0.15, blue: 0.14))
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(red: 0.94, green: 0.92, blue: 0.88)))
    }
    .padding(20)
    .frame(width: 396)
    .background(Color(red: 0.97, green: 0.96, blue: 0.93))

    let renderer = ImageRenderer(content: card)
    renderer.scale = 3.0
    return renderer.uiImage
}
