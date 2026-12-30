import SwiftUI

// MARK: - iOS 26/27 Native Liquid Glass Foundation (F50Pro)
// Strictly implements native GlassEffectContainer, .glassEffect, .glassEffectID,
// .buttonStyle(.glass / .glassProminent), continuous Squircle geometry, and Control Center tiles.

struct LiquidGlassContainer<Content: View>: View {
    let spacing: CGFloat?
    @ViewBuilder let content: () -> Content

    init(spacing: CGFloat? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
    }
}

extension View {
    @ViewBuilder
    func liquidGlassCapsule(interactive: Bool = false, tint: Color? = nil) -> some View {
        if #available(iOS 26.0, *) {
            if let tint {
                self.glassEffect(.regular.tint(tint).interactive(interactive), in: .capsule)
            } else {
                self.glassEffect(.regular.interactive(interactive), in: .capsule)
            }
        } else {
            self
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.26), lineWidth: 0.75))
                .shadow(color: .black.opacity(0.08), radius: 10, y: 4)
        }
    }

    @ViewBuilder
    func liquidGlassCircle(interactive: Bool = false, tint: Color? = nil) -> some View {
        if #available(iOS 26.0, *) {
            if let tint {
                self.glassEffect(.regular.tint(tint).interactive(interactive), in: .circle)
            } else {
                self.glassEffect(.regular.interactive(interactive), in: .circle)
            }
        } else {
            self
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.26), lineWidth: 0.75))
                .shadow(color: .black.opacity(0.08), radius: 10, y: 4)
        }
    }

    @ViewBuilder
    func liquidGlassRounded(_ cornerRadius: CGFloat = 22, interactive: Bool = false, tint: Color? = nil) -> some View {
        if #available(iOS 26.0, *) {
            if let tint {
                self.glassEffect(.regular.tint(tint).interactive(interactive), in: .rect(cornerRadius: cornerRadius))
            } else {
                self.glassEffect(.regular.interactive(interactive), in: .rect(cornerRadius: cornerRadius))
            }
        } else {
            self
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(.white.opacity(0.26), lineWidth: 0.75)
                )
                .shadow(color: .black.opacity(0.08), radius: 12, y: 5)
        }
    }

    @ViewBuilder
    func liquidGlassMorphID<ID: Hashable & Sendable>(_ id: ID, in namespace: Namespace.ID) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffectID(id, in: namespace)
        } else {
            self
        }
    }

    @ViewBuilder
    func nativeGlassButton(prominent: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            if prominent {
                self.buttonStyle(.glassProminent)
            } else {
                self.buttonStyle(.glass)
            }
        } else {
            if prominent {
                self.buttonStyle(.borderedProminent)
            } else {
                self.buttonStyle(.bordered)
            }
        }
    }
}

// MARK: - Translucent Well (Recessed Glass Input / Metric Surface)

struct GlassWell<Content: View>: View {
    var cornerRadius: CGFloat = 14
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color.primary.opacity(0.055))
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
            )
    }
}

// MARK: - Floating Thumb-Zone Liquid Glass Mode Tab Bar (Tap + Swipe)

protocol GlassTabMode: CaseIterable, Identifiable, Equatable {
    var sfSymbol: String { get }
    var shortTitle: String { get }
}

struct FloatingGlassTabBar<Mode: GlassTabMode>: View where Mode.AllCases: RandomAccessCollection {
    let activeMode: Mode
    var badgeMode: Mode? = nil
    let onSelectMode: (Mode) -> Void
    let onSwipeStep: (Int) -> Void

    @Namespace private var activePillNamespace

    var body: some View {
        LiquidGlassContainer(spacing: 4) {
            HStack(spacing: 2) {
                ForEach(Array(Mode.allCases)) { mode in
                    let isSelected = activeMode == mode
                    let showBadge = (badgeMode == mode)
                    Button {
                        withAnimation(.snappy(duration: 0.26)) {
                            onSelectMode(mode)
                        }
                    } label: {
                        VStack(spacing: 2) {
                            Image(systemName: mode.sfSymbol)
                                .font(.system(size: 14.5, weight: isSelected ? .semibold : .medium))
                                .overlay(alignment: .topTrailing) {
                                    if showBadge {
                                        Circle()
                                            .fill(Color.green)
                                            .frame(width: 7, height: 7)
                                            .offset(x: 6, y: -2)
                                    }
                                }
                            Text(mode.shortTitle)
                                .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                                .lineLimit(1)
                                .fixedSize()
                        }
                        .foregroundStyle(isSelected ? Color.white : Color.primary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(Color.accentColor)
                                    .matchedGeometryEffect(id: "floatingGlassActivePill", in: activePillNamespace)
                            }
                        }
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(5)
            .frame(height: 54)
            .liquidGlassCapsule(interactive: true)
            .highPriorityGesture(
                DragGesture(minimumDistance: 20)
                    .onEnded { value in
                        let dx = value.translation.width
                        let dy = value.translation.height
                        guard abs(dx) > 28, abs(dx) > abs(dy) * 1.2 else { return }
                        onSwipeStep(dx < 0 ? 1 : -1)
                    }
            )
        }
    }
}

// MARK: - Control-Center-Style 2-Column Interactive Glass Tiles

struct FeatureToggleTile: View {
    let icon: String
    let tint: Color
    let title: String
    let subtitle: String
    let isOn: Bool
    var isBusy: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(isOn ? tint : tint.opacity(0.16))
                        .frame(width: 30, height: 30)
                    if isBusy {
                        ProgressView()
                            .controlSize(.small)
                            .tint(isOn ? .white : tint)
                    } else {
                        Image(systemName: icon)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(isOn ? Color.white : tint)
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.9)
                    Text(subtitle)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(isOn ? tint : .secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 2)

                Circle()
                    .fill(isOn ? tint : Color.primary.opacity(0.16))
                    .frame(width: 7, height: 7)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            .liquidGlassRounded(18, interactive: true, tint: isOn ? tint.opacity(0.18) : nil)
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
    }
}

struct FeatureActionTile: View {
    let icon: String
    let tint: Color
    let title: String
    let subtitle: String
    var badge: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(tint.opacity(0.16))
                        .frame(width: 30, height: 30)
                    Image(systemName: icon)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(tint)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.9)
                    Text(subtitle)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 2)

                if let badge {
                    Text(badge)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(tint)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(tint.opacity(0.14)))
                        .lineLimit(1)
                        .fixedSize()
                } else {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(.secondary.opacity(0.75))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            .liquidGlassRounded(18, interactive: true)
        }
        .buttonStyle(.plain)
    }
}

struct SheetToggleTile: View {
    let icon: String
    let tint: Color
    let title: String
    let subtitle: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(isOn ? tint : tint.opacity(0.14))
                        .frame(width: 32, height: 32)
                    Image(systemName: icon)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(isOn ? Color.white : tint)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(isOn ? tint : .secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)

                Circle()
                    .fill(isOn ? tint : Color.primary.opacity(0.14))
                    .frame(width: 8, height: 8)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(isOn ? tint.opacity(0.12) : Color(uiColor: .secondarySystemGroupedBackground))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(isOn ? tint.opacity(0.45) : Color.primary.opacity(0.06), lineWidth: isOn ? 1.25 : 0.75)
            )
        }
        .buttonStyle(.plain)
    }
}
