import SwiftUI

// MARK: - Living Ambient Canvas (Reacts to Live F50 Pro Dual RGB LEDs)

struct LivingAmbientCanvas: View {
    let wifiColor: Color
    let netColor: Color
    let isOnline: Bool

    @Environment(\.colorScheme) private var colorScheme
    @State private var drift = false

    var body: some View {
        ZStack {
            Color(uiColor: .systemGroupedBackground)

            // Soft refractive color clouds beneath Liquid Glass HUD
            Circle()
                .fill(wifiColor.opacity(colorScheme == .dark ? 0.24 : 0.20))
                .frame(width: 340, height: 340)
                .blur(radius: 95)
                .offset(x: drift ? -70 : -110, y: drift ? -200 : -150)

            Circle()
                .fill(netColor.opacity(colorScheme == .dark ? 0.28 : 0.22))
                .frame(width: 360, height: 360)
                .blur(radius: 105)
                .offset(x: drift ? 110 : 75, y: drift ? -110 : -170)

            Circle()
                .fill((isOnline ? Color.accentColor : Color.gray).opacity(colorScheme == .dark ? 0.16 : 0.12))
                .frame(width: 300, height: 300)
                .blur(radius: 90)
                .offset(x: drift ? 30 : -40, y: drift ? 230 : 280)
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 6.5).repeatForever(autoreverses: true), value: drift)
        .animation(.snappy(duration: 0.45), value: wifiColor)
        .animation(.snappy(duration: 0.45), value: netColor)
        .onAppear { drift = true }
    }
}

// MARK: - Live Blinking LED Dot (Mirrors /usr/sbin/f50pro-leds 250ms Tick Cadence)

struct LiveLEDDot: View {
    let color: LEDColor
    let effect: LEDEffect
    var size: CGFloat = 8

    var body: some View {
        if color != .off && effect != .solid {
            TimelineView(.periodic(from: .now, by: 0.25)) { context in
                let tick = Int(context.date.timeIntervalSinceReferenceDate / 0.25)
                let lit = effect.isLit(atTick: tick)
                Circle()
                    .fill(lit ? color.swiftUIColor : LEDColor.off.swiftUIColor)
                    .frame(width: size, height: size)
                    .shadow(color: lit ? color.swiftUIColor.opacity(0.75) : .clear, radius: 3)
            }
        } else {
            Circle()
                .fill(color.swiftUIColor)
                .frame(width: size, height: size)
        }
    }
}

// MARK: - Photorealistic Interactive ZTE F50 Pro Digital Twin
// Exact physical match: top RESET pinhole, left SIM slot, right RED function button,
// bottom USB-C, top piano-black visor (Wi-Fi LED + 3-bar Signal LED + red 5G+ badge),
// horizontal fluted matte white shell + centered square N (NFC).

struct F50DeviceTwinView: View {
    let wifiLED: LEDColor
    var wifiEffect: LEDEffect = .solid
    let netLED: LEDColor
    var netEffect: LEDEffect = .solid
    let isOnline: Bool
    var compact: Bool = false
    var onTapRedButton: (() -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme
    @State private var pulse = false

    private var bodySize: CGFloat { compact ? 136 : 164 }
    private var needsBlinkTimeline: Bool {
        (wifiLED != .off && wifiEffect != .solid) || (netLED != .off && netEffect != .solid)
    }

    @ViewBuilder
    private func visorLEDCluster(wifiLit: Bool, netLit: Bool) -> some View {
        let activeWifiColor = wifiLit ? wifiLED.swiftUIColor : LEDColor.off.swiftUIColor
        let activeNetColor = netLit ? netLED.swiftUIColor : LEDColor.off.swiftUIColor

        // Wi-Fi Backlit Icon
        Image(systemName: "wifi")
            .font(.system(size: compact ? 12.5 : 15, weight: .bold))
            .foregroundStyle(activeWifiColor)
            .shadow(color: (wifiLit && wifiLED != .off) ? activeWifiColor.opacity(0.9) : .clear, radius: 5)

        // 3-Bar Signal Backlit Icon
        Image(systemName: "cellularbars")
            .font(.system(size: compact ? 12.5 : 15, weight: .bold))
            .foregroundStyle(activeNetColor)
            .shadow(color: (netLit && netLED != .off) ? activeNetColor.opacity(0.9) : .clear, radius: 5)
    }

    var body: some View {
        ZStack {
            ZStack {
                // Top RESET pinhole hint
                Capsule()
                    .fill(Color.primary.opacity(0.32))
                    .frame(width: 10, height: 3)
                    .offset(x: bodySize * 0.22, y: -bodySize / 2 - 1.5)

                // Left SIM Tray slot hint
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .stroke(Color.primary.opacity(0.35), lineWidth: 1.2)
                    .frame(width: 4, height: bodySize * 0.24)
                    .offset(x: -bodySize / 2 - 2, y: bodySize * 0.14)

                // Right Iconic RED Physical Function Button (Interactive!)
                Button {
                    onTapRedButton?()
                } label: {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(Color(red: 0.86, green: 0.15, blue: 0.15))
                        .frame(width: 7, height: bodySize * 0.20)
                        .shadow(color: Color.red.opacity(0.45), radius: 4, x: 1, y: 0)
                }
                .buttonStyle(.plain)
                .offset(x: bodySize / 2 + 3, y: -bodySize * 0.02)

                // Bottom USB-C Connector
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(Color(white: 0.18))
                    .frame(width: bodySize * 0.20, height: 8)
                    .overlay(
                        Capsule()
                            .fill(Color(white: 0.62))
                            .frame(width: bodySize * 0.11, height: 2)
                    )
                    .offset(y: bodySize / 2 + 4)

                // Main Fluted Matte White Shell
                ZStack(alignment: .top) {
                    RoundedRectangle(cornerRadius: compact ? 20 : 24, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color(red: 0.99, green: 0.99, blue: 0.98), Color(red: 0.94, green: 0.94, blue: 0.92)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .overlay {
                            // Horizontal Fluted Wave Grooves below black visor
                            VStack(spacing: compact ? 6.5 : 8) {
                                Spacer().frame(height: compact ? 38 : 46)
                                ForEach(0..<8, id: \.self) { _ in
                                    Rectangle()
                                        .fill(
                                            LinearGradient(
                                                colors: [Color.black.opacity(0.055), Color.white.opacity(0.65)],
                                                startPoint: .top,
                                                endPoint: .bottom
                                            )
                                        )
                                        .frame(height: compact ? 3.5 : 4.2)
                                }
                                Spacer(minLength: 4)
                            }
                            .clipShape(RoundedRectangle(cornerRadius: compact ? 20 : 24, style: .continuous))
                        }
                        .overlay(
                            RoundedRectangle(cornerRadius: compact ? 20 : 24, style: .continuous)
                                .strokeBorder(
                                    colorScheme == .dark ? Color.white.opacity(0.24) : Color.black.opacity(0.14),
                                    lineWidth: 1
                                )
                        )
                        .shadow(color: .black.opacity(colorScheme == .dark ? 0.42 : 0.18), radius: 18, y: 10)

                    // Iconic Glossy Piano-Black Top Visor Bar
                    HStack(spacing: compact ? 10 : 12) {
                        if needsBlinkTimeline {
                            TimelineView(.periodic(from: .now, by: 0.25)) { context in
                                let tick = Int(context.date.timeIntervalSinceReferenceDate / 0.25)
                                visorLEDCluster(
                                    wifiLit: wifiEffect.isLit(atTick: tick),
                                    netLit: netEffect.isLit(atTick: tick)
                                )
                            }
                        } else {
                            visorLEDCluster(wifiLit: wifiLED != .off, netLit: netLED != .off)
                        }

                        Spacer()

                        // Red Rounded 5G+ Badge
                        ZStack(alignment: .topTrailing) {
                            RoundedRectangle(cornerRadius: compact ? 6 : 7.5, style: .continuous)
                                .fill(Color(red: 0.86, green: 0.15, blue: 0.15))
                                .frame(width: compact ? 24 : 28, height: compact ? 20 : 24)
                            Text("5G")
                                .font(.system(size: compact ? 9.5 : 11, weight: .black, design: .rounded))
                                .foregroundStyle(Color(white: 0.08))
                                .frame(width: compact ? 24 : 28, height: compact ? 20 : 24)
                            Text("+")
                                .font(.system(size: compact ? 6.5 : 7.5, weight: .black))
                                .foregroundStyle(Color(white: 0.08))
                                .offset(x: -2.5, y: 1.5)
                        }
                    }
                    .padding(.horizontal, compact ? 10 : 12)
                    .frame(height: compact ? 30 : 36)
                    .background(
                        RoundedRectangle(cornerRadius: compact ? 11 : 13, style: .continuous)
                            .fill(Color(red: 0.07, green: 0.075, blue: 0.09))
                    )
                    .padding(.horizontal, compact ? 6 : 7)
                    .padding(.top, compact ? 6 : 7)

                    // Centered Square N (NFC) Emblem
                    ZStack {
                        RoundedRectangle(cornerRadius: compact ? 4.5 : 5.5, style: .continuous)
                            .fill(Color(white: 0.46))
                            .frame(width: compact ? 20 : 24, height: compact ? 20 : 24)
                        Text("N")
                            .font(.system(size: compact ? 12 : 14, weight: .bold, design: .rounded))
                            .foregroundStyle(Color(white: 0.96))
                    }
                    .offset(y: bodySize * 0.56)
                }
                .frame(width: bodySize, height: bodySize)
            }
        }
        // Keep layout frame 100% constant; render expanding aura rings purely in background using scaleEffect
        .frame(width: bodySize + 18, height: bodySize + 18)
        .background {
            if isOnline {
                ZStack {
                    ForEach(0..<2, id: \.self) { idx in
                        RoundedRectangle(cornerRadius: compact ? 26 : 32, style: .continuous)
                            .stroke(netLED.swiftUIColor.opacity(pulse ? 0.0 : 0.24), lineWidth: 1.5)
                            .frame(width: bodySize + 12, height: bodySize + 12)
                            .scaleEffect(pulse ? (1.26 + CGFloat(idx) * 0.14) : 1.0)
                            .animation(
                                .easeOut(duration: 2.6).repeatForever(autoreverses: false).delay(Double(idx) * 1.1),
                                value: pulse
                            )
                    }
                }
                .allowsHitTesting(false)
            }
        }
        .onAppear { pulse = true }
    }
}

// MARK: - Live Throughput Sparkline

struct SpeedSparkline: View {
    let values: [Double]
    let tint: Color

    var body: some View {
        GeometryReader { geo in
            let safeValues = values.map { max(0, $0) }
            let maxVal = max(safeValues.max() ?? 1, 1024)
            let count = safeValues.count
            let stepX = count > 1 ? geo.size.width / CGFloat(count - 1) : geo.size.width

            ZStack {
                if count >= 2 {
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: geo.size.height))
                        for (idx, val) in safeValues.enumerated() {
                            let x = CGFloat(idx) * stepX
                            let y = max(2, geo.size.height - CGFloat(val / maxVal) * max(1, geo.size.height - 4))
                            path.addLine(to: CGPoint(x: x, y: y))
                        }
                        path.addLine(to: CGPoint(x: geo.size.width, y: geo.size.height))
                        path.closeSubpath()
                    }
                    .fill(
                        LinearGradient(
                            colors: [tint.opacity(0.28), tint.opacity(0.02)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    Path { path in
                        for (idx, val) in safeValues.enumerated() {
                            let x = CGFloat(idx) * stepX
                            let y = max(2, geo.size.height - CGFloat(val / maxVal) * max(1, geo.size.height - 4))
                            if idx == 0 { path.move(to: CGPoint(x: x, y: y)) }
                            else { path.addLine(to: CGPoint(x: x, y: y)) }
                        }
                    }
                    .stroke(tint, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                } else {
                    Capsule()
                        .fill(tint.opacity(0.25))
                        .frame(height: 2)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                }
            }
        }
    }
}
