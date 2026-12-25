import SwiftUI

// MARK: - Root View (Living Canvas + Floating Top HUD + 1-Tap Simple <-> Pro Morphing Dock)

struct RootView: View {
    @State private var store = F50Store()
    @State private var showDualBootConfirm = false
    @Namespace private var glassMorphNS
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private var contentMaxWidth: CGFloat {
        horizontalSizeClass == .regular ? 760 : .infinity
    }

    private var dockMaxWidth: CGFloat {
        horizontalSizeClass == .regular ? 540 : .infinity
    }

    var body: some View {
        ZStack {
            // 1. Full-Screen Living Ambient Background
            LivingAmbientCanvas(
                wifiColor: store.connectionState.isLiveOrDemo ? store.snapshot.wifiLED.swiftUIColor : .gray,
                netColor: store.connectionState.isLiveOrDemo ? store.snapshot.netLED.swiftUIColor : .gray,
                isOnline: store.connectionState.isLiveOrDemo && (store.snapshot.cellularOnline || store.snapshot.repeaterConnected)
            )

            // 2. Main Interactive Content Stage
            VStack(spacing: 0) {
                topFloatingHUD
                    .frame(maxWidth: contentMaxWidth)
                    .padding(.horizontal, 16)
                    .padding(.top, verticalSizeClass == .compact ? 2 : 6)
                    .padding(.bottom, verticalSizeClass == .compact ? 6 : 10)

                if store.isAdvancedMode {
                    ProWorkspaceView(store: store)
                        .transition(.asymmetric(
                            insertion: .move(edge: .trailing).combined(with: .opacity),
                            removal: .move(edge: .trailing).combined(with: .opacity)
                        ))
                } else {
                    SimpleBossView(store: store)
                        .transition(.asymmetric(
                            insertion: .move(edge: .leading).combined(with: .opacity),
                            removal: .move(edge: .leading).combined(with: .opacity)
                        ))
                }
            }

            // 3. Bottom Thumb-Zone Morphing Liquid Glass Dock
            VStack {
                Spacer()
                bottomMorphingDock
                    .frame(maxWidth: dockMaxWidth)
                    .padding(.horizontal, 16)
                    .padding(.bottom, verticalSizeClass == .compact ? 4 : 10)
            }

            // 4. Floating Glass Toast Notification (safe-area & landscape aware)
            if let toast = store.toastMessage {
                VStack {
                    HStack(spacing: 8) {
                        Image(systemName: store.toastIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(store.toastIsError ? .red : .green)
                        Text(toast)
                            .font(.caption.weight(.semibold))
                            .lineLimit(2)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .liquidGlassCapsule(tint: store.toastIsError ? Color.red.opacity(0.18) : nil)
                    .padding(.top, verticalSizeClass == .compact ? 46 : 56)
                    .padding(.horizontal, 20)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                .allowsHitTesting(false)
            }
        }
        // Full-Chain Native Sensory Feedback (iOS 17+/26/27)
        .sensoryFeedback(.selection, trigger: store.hapticSelectionTrigger)
        .sensoryFeedback(.impact(weight: .light), trigger: store.hapticImpactTrigger)
        .sensoryFeedback(.success, trigger: store.hapticSuccessTrigger)
        // Non-Interrupting Half-Sheets
        .sheet(isPresented: $store.showConnectSheet) { ConnectionSheet(store: store) }
        .sheet(isPresented: $store.showProxySheet) { ProxyControlSheet(store: store) }
        .sheet(isPresented: $store.showRepeaterSheet) { RepeaterControlSheet(store: store) }
        .sheet(isPresented: $store.showQuickToolsSheet) { QuickToolsSheet(store: store) }
        .sheet(isPresented: $store.showManualSheet) { InteractiveManualSheet() }
        .sheet(isPresented: $store.showSubscriptionSheet) { AddSubscriptionSheet(store: store) }
        .sheet(isPresented: $store.showSmartImportSheet) { SmartImportSheet(store: store) }
        .sheet(isPresented: $store.showDiagnosticsSheet) { DiagnosticsSheet(store: store) }
        .sheet(isPresented: $store.showAddonsSheet) { AddonsFirmwareSheet(store: store) }
        .sheet(isPresented: $store.showWebAdminSheet) { WebAdminSheet(store: store, initialPortal: store.webAdminPortal) }
        .alert("切换至原厂 Android 15？", isPresented: $showDualBootConfirm) {
            Button("取消", role: .cancel) {}
            Button("一键切换并重启", role: .destructive) {
                Task { await store.switchToAndroidSystem() }
            }
        } message: {
            Text("当前运行槽 _b（OpenWrt 软路由）。确认后将重启进入槽 _a（原厂安卓系统）；任意时候长按机身右侧红色功能键 5 秒可随时切回 OpenWrt。")
        }
        .onOpenURL { url in store.handleIncomingURL(url) }
        .onAppear { store.start() }
        .onDisappear { store.stopPolling() }
        .onChange(of: scenePhase) { _, newPhase in
            switch newPhase {
            case .active:
                store.handleBecameActive()
            case .background:
                store.handleEnteredBackground()
            default:
                break
            }
        }
    }

    // MARK: - Top Floating Liquid Glass HUD (375pt Safe, Single Accent CTA)

    private var topFloatingHUD: some View {
        LiquidGlassContainer(spacing: 8) {
            HStack(spacing: 8) {
                // Left: Connection Status Pill
                Button {
                    store.hapticSelectionTrigger += 1
                    store.showConnectSheet = true
                } label: {
                    HStack(spacing: 6) {
                        if store.connectionState == .connecting || store.connectionState == .reconnecting {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(store.connectionState.dotColor)
                        } else {
                            Circle()
                                .fill(store.connectionState.dotColor)
                                .frame(width: 8, height: 8)
                        }
                        Text(store.connectedBadgeText)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 11)
                    .frame(height: 38)
                    .liquidGlassCapsule(interactive: true)
                }
                .buttonStyle(.plain)
                .layoutPriority(1)

                Spacer(minLength: 2)

                // Middle-Right: 1-Tap Dual-Boot System Switcher Pill (only on F50 Pro dual-boot firmware)
                if store.snapshot.capabilities.supportsDualBoot {
                    Button {
                        store.hapticSelectionTrigger += 1
                        showDualBootConfirm = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.orange)
                            Text("双系统")
                                .font(.caption.weight(.bold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }
                        .foregroundStyle(Color.primary)
                        .padding(.horizontal, 10)
                        .frame(height: 38)
                        .liquidGlassCapsule(interactive: true)
                    }
                    .buttonStyle(.plain)
                }

                // Right: Hero 1-Tap Simple <-> Advanced Mode Toggle!
                Button {
                    store.toggleAdvancedMode()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: store.isAdvancedMode ? "sparkles" : "slider.horizontal.3")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text(store.isAdvancedMode ? "返回极简" : "高级功能")
                            .font(.caption.weight(.bold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        if !store.isAdvancedMode && store.hasNewSuiteUpdate {
                            Circle()
                                .fill(Color.green)
                                .frame(width: 7, height: 7)
                        }
                    }
                    .foregroundStyle(store.isAdvancedMode ? Color.white : Color.primary)
                    .padding(.horizontal, 11)
                    .frame(height: 38)
                    .liquidGlassCapsule(
                        interactive: true,
                        tint: store.isAdvancedMode ? Color.accentColor : nil
                    )
                    .liquidGlassMorphID("modeSwitchPill", in: glassMorphNS)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Bottom Thumb-Zone Liquid Glass Dock (Morphs between Simple Bar & 5-Tab Pro Bar)

    @ViewBuilder
    private var bottomMorphingDock: some View {
        if store.isAdvancedMode {
            FloatingGlassTabBar(
                activeMode: store.activeProTab,
                badgeMode: store.hasNewSuiteUpdate ? .system : nil,
                onSelectMode: { store.selectProTab($0) },
                onSwipeStep: { store.stepProTab($0) }
            )
            .liquidGlassMorphID("bottomGlassDock", in: glassMorphNS)
        } else {
            LiquidGlassContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Button {
                        store.hapticSelectionTrigger += 1
                        store.showManualSheet = true
                    } label: {
                        Label("随身说明书", systemImage: "book.closed.fill")
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .padding(.horizontal, 10)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .liquidGlassCapsule(interactive: true)
                    }
                    .buttonStyle(.plain)

                    Button {
                        store.hapticSelectionTrigger += 1
                        store.showSmartImportSheet = true
                    } label: {
                        Label("导入代理配置", systemImage: "square.and.arrow.down.on.square.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .padding(.horizontal, 10)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .liquidGlassCapsule(interactive: true, tint: .accentColor)
                    }
                    .buttonStyle(.plain)
                }
            }
            .liquidGlassMorphID("bottomGlassDock", in: glassMorphNS)
        }
    }
}
