import SwiftUI

// MARK: - 1. One-Tap Network Diagnostics & Self-Healing Half-Sheet

struct DiagnosticsSheet: View {
    @Bindable var store: F50Store
    @Environment(\.dismiss) private var dismiss
    @State private var confirmApplyOpt = false
    @State private var confirmRollbackOpt = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    // Header Action Strip
                    HStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(Color.accentColor.opacity(0.16))
                                .frame(width: 42, height: 42)
                            if store.isRunningDiagnostics {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "stethoscope")
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("全链路网络体检与一键自愈")
                                .font(.subheadline.weight(.bold))
                            Text("依次排查管理通道、5G 基带、代理内核与最快节点")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(store.isRunningDiagnostics ? "检测中" : "重测") {
                            Task { await store.runDiagnostics() }
                        }
                        .nativeGlassButton(prominent: true)
                        .disabled(store.isRunningDiagnostics)
                    }
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(uiColor: .secondarySystemGroupedBackground)))

                    // Step-by-Step Checklist
                    ForEach(store.diagnosticSteps) { step in
                        HStack(alignment: .top, spacing: 11) {
                            statusIcon(step.status)
                                .frame(width: 24, height: 24)
                                .padding(.top, 1)

                            VStack(alignment: .leading, spacing: 3) {
                                Text(step.title)
                                    .font(.subheadline.weight(.semibold))
                                Text(statusDetail(step.status))
                                    .font(.caption)
                                    .foregroundStyle(statusTextColor(step.status))

                                if let fixTitle = step.fixTitle, let actionId = step.fixActionId {
                                    Button {
                                        Task { await store.executeDiagnosticFix(actionId) }
                                    } label: {
                                        Text(fixTitle)
                                            .font(.caption.weight(.semibold))
                                    }
                                    .nativeGlassButton(prominent: true)
                                    .padding(.top, 4)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(13)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(uiColor: .secondarySystemGroupedBackground)))
                    }
                    // 5G / OpenClash Pitfall Audit & One-Tap Self-Healing (Auto-backup + Rollback!)
                    if store.snapshot.networkAudit.available {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Label("5G 避坑体检与一键自愈", systemImage: "gauge.with.dots.needle.67percent")
                                    .font(.subheadline.weight(.bold))
                                Spacer()
                                let issues = store.snapshot.networkAudit.issueCount
                                let total = store.snapshot.networkAudit.items.count
                                Text(issues == 0 ? "\(total)/\(total) 全优" : "\(issues) 项可修复")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(issues == 0 ? .green : .orange)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Capsule().fill((issues == 0 ? Color.green : Color.orange).opacity(0.15)))
                            }

                            ForEach(store.snapshot.networkAudit.items) { item in
                                HStack(alignment: .top, spacing: 9) {
                                    Image(systemName: item.passed ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                        .font(.subheadline)
                                        .foregroundStyle(item.passed ? .green : .orange)
                                        .padding(.top, 1)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.title)
                                            .font(.caption.weight(.semibold))
                                        Text(item.detail)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength: 0)
                                }
                            }

                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 8) {
                                    Button {
                                        confirmApplyOpt = true
                                    } label: {
                                        HStack(spacing: 6) {
                                            if store.isApplyingNetworkOptimization {
                                                ProgressView().controlSize(.small)
                                            } else {
                                                Image(systemName: "wand.and.stars")
                                            }
                                            Text(store.isApplyingNetworkOptimization ? "正在自愈写入..." : "一键修复 5G 暗坑")
                                                .font(.caption.weight(.bold))
                                        }
                                        .frame(maxWidth: .infinity)
                                    }
                                    .nativeGlassButton(prominent: true)
                                    .disabled(store.isApplyingNetworkOptimization)

                                    if store.networkOptimizationBackup != nil {
                                        Button(role: .destructive) {
                                            confirmRollbackOpt = true
                                        } label: {
                                            Label("回滚", systemImage: "arrow.uturn.backward")
                                                .font(.caption.weight(.semibold))
                                        }
                                        .nativeGlassButton()
                                        .disabled(store.isApplyingNetworkOptimization)
                                    }
                                }

                                Text("写入前自动备份原配置到本机，也可复制命令到电脑终端运行完整脚本：")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                HStack(spacing: 8) {
                                    Button {
                                        UIPasteboard.general.string = store.sshOptimizeCommand
                                        store.hapticSuccessTrigger += 1
                                        store.showToast("已复制一键优化 SSH 命令")
                                    } label: {
                                        Label("复制 SSH 优化命令", systemImage: "terminal.fill")
                                            .font(.caption2.weight(.semibold))
                                            .frame(maxWidth: .infinity)
                                    }
                                    .nativeGlassButton()

                                    Button {
                                        UIPasteboard.general.string = store.sshAuditCommand
                                        store.hapticSelectionTrigger += 1
                                        store.showToast("已复制只读体检命令")
                                    } label: {
                                        Label("复制体检命令", systemImage: "doc.on.clipboard")
                                            .font(.caption2.weight(.semibold))
                                    }
                                    .nativeGlassButton()
                                }
                            }
                            .padding(.top, 4)
                        }
                        .padding(14)
                        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(uiColor: .secondarySystemGroupedBackground)))
                    }
                }
                .padding(16)
            }
            .navigationTitle("一键网络体检")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } }
            }
            .alert("一键修复 5G 网络暗坑？", isPresented: $confirmApplyOpt) {
                Button("取消", role: .cancel) {}
                Button("立即修复") {
                    Task {
                        await store.applyNetworkOptimizations()
                        await store.runDiagnostics()
                    }
                }
            } message: {
                Text("将自动备份当前 dhcp / openclash 配置，关闭 LAN IPv6 RA/DHCPv6/NDP、双端开启 AAAA 过滤、开启大陆直连降发热与提速、安装国内 DNS（223.5.5.5/119.29.29.29）及 0.0.0.0 假节点覆写钩子，并清理 /tmp/openclash.change。")
            }
            .alert("回滚到优化前的配置？", isPresented: $confirmRollbackOpt) {
                Button("取消", role: .cancel) {}
                Button("确认回滚", role: .destructive) {
                    Task {
                        await store.rollbackNetworkOptimizations()
                        await store.runDiagnostics()
                    }
                }
            } message: {
                Text("将恢复上次一键自愈前备份的 dhcp 与 openclash 参数并重启网络服务。")
            }
        }
        .onAppear {
            Task { await store.runDiagnostics() }
        }
        .presentationDetents([.medium, .large])
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        .presentationCornerRadius(28)
    }

    @ViewBuilder
    private func statusIcon(_ s: DiagnosticStatus) -> some View {
        switch s {
        case .pending:
            Image(systemName: "circle.dotted").foregroundStyle(.secondary)
        case .running:
            ProgressView().controlSize(.small)
        case .pass:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).font(.title3)
        case .warn:
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.title3)
        case .fail:
            Image(systemName: "xmark.octagon.fill").foregroundStyle(.red).font(.title3)
        }
    }

    private func statusDetail(_ s: DiagnosticStatus) -> String {
        switch s {
        case .pending: return "等待检测..."
        case .running: return "正在实时探测..."
        case .pass(let m), .warn(let m), .fail(let m): return m
        }
    }

    private func statusTextColor(_ s: DiagnosticStatus) -> Color {
        switch s {
        case .pending, .running: return .secondary
        case .pass: return .secondary
        case .warn: return .orange
        case .fail: return .red
        }
    }
}

// MARK: - 2. Modular Addons & Online Firmware Update Center Sheet

struct AddonsFirmwareSheet: View {
    @Bindable var store: F50Store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    // Firmware Card
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("OpenWrt \(store.firmwareInfo.openwrtVersion)")
                                    .font(.headline.weight(.bold))
                                Text("\(store.firmwareInfo.imageVersion) · 内核 \(store.firmwareInfo.kernel)")
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button {
                                Task { await store.checkOnlineFirmwareUpdate() }
                            } label: {
                                if store.isCheckingFirmware {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Label("检查更新", systemImage: "arrow.down.circle")
                                        .font(.caption.weight(.semibold))
                                }
                            }
                            .nativeGlassButton(prominent: true)
                            .disabled(store.isCheckingFirmware)
                        }

                        HStack(spacing: 14) {
                            Label("可用存储 \(store.firmwareInfo.diskFreeMB) MB", systemImage: "internaldrive")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            if let latest = store.firmwareInfo.latestReleaseVersion {
                                Label(store.firmwareInfo.hasUpdate ? "有新版 \(latest)" : "已是最新 (\(latest))", systemImage: store.firmwareInfo.hasUpdate ? "sparkles" : "checkmark.seal.fill")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(store.firmwareInfo.hasUpdate ? .orange : .green)
                            }
                        }
                    }
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(uiColor: .secondarySystemGroupedBackground)))

                    // Suite Auto-Update & Mirror Acceleration Card
                    SuiteUpdateCardView(store: store, inSheet: true)

                    // Modular Addons List (f50pro-addons)
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("模块化扩展热拔插（\(store.addons.filter(\.enabled).count)/\(store.addons.count) 已挂载）")
                                .font(.subheadline.weight(.bold))
                            Spacer()
                        }

                        ForEach(store.addons) { addon in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(addon.name)
                                            .font(.subheadline.weight(.semibold))
                                        if addon.protectedUI {
                                            Text("核心保护")
                                                .font(.system(size: 9.5, weight: .bold))
                                                .foregroundStyle(.orange)
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1.5)
                                                .background(Capsule().fill(Color.orange.opacity(0.14)))
                                        }
                                    }
                                    Text("\(addon.id) · v\(addon.version)")
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                    if !addon.description.isEmpty {
                                        Text(addon.description)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(2)
                                    }
                                }
                                Spacer(minLength: 8)
                                Toggle("", isOn: Binding(
                                    get: { addon.enabled },
                                    set: { _ in Task { await store.toggleAddon(addon) } }
                                ))
                                .labelsHidden()
                                .disabled(addon.protectedUI)
                            }
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Color(uiColor: .secondarySystemGroupedBackground)))
                        }
                    }
                }
                .padding(16)
            }
            .navigationTitle("扩展与固件中心")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } }
            }
        }
        .onAppear {
            Task { await store.refreshAddonsAndFirmware() }
        }
        .presentationDetents([.medium, .large])
        .presentationCornerRadius(28)
    }
}
