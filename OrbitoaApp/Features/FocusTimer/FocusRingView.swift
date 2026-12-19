import SwiftUI

/// Thick OLED focus progress ring with Cosmic Latte arc, directional capsule tip, and flush inner medallion.
public struct FocusRingView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isTipPulsing = false

    public let progress: Double
    public let emoji: String
    public let badgeColor: OrbitoaBadgeColor
    public let isRunning: Bool
    public let size: CGFloat
    public let ringWidth: CGFloat

    public init(
        progress: Double,
        emoji: String,
        badgeColor: OrbitoaBadgeColor = .cream,
        isRunning: Bool = false,
        size: CGFloat = 276,
        ringWidth: CGFloat = 34
    ) {
        self.progress = progress
        self.emoji = emoji
        self.badgeColor = badgeColor
        self.isRunning = isRunning
        self.size = size
        self.ringWidth = ringWidth
    }

    /// Clamped progress value in `0...1` safely handling non-finite inputs.
    public var normalizedProgress: Double {
        guard progress.isFinite else {
            return 0.0
        }
        return min(max(progress, 0.0), 1.0)
    }

    private var displayedProgress: Double {
        max(normalizedProgress, 0.02)
    }

    private var arcOpacity: Double {
        isRunning ? 1.0 : 0.72
    }

    private var medallionOpacity: Double {
        isRunning ? 1.0 : 0.68
    }

    public var body: some View {
        let ringDiameter = max(44, size - ringWidth)
        let ringRadius = ringDiameter / 2
        let innerSize = max(44, size - (ringWidth * 2))

        ZStack {
            Circle()
                .fill(OrbitoaColor.cosmicLatte.opacity(isRunning ? 0.08 : 0.04))
                .frame(width: size + 24, height: size + 24)
                .blur(radius: 18)
                .accessibilityHidden(true)

            Circle()
                .fill(badgeColor.fillColor.opacity(medallionOpacity))
                .frame(width: innerSize, height: innerSize)

            Text(emoji)
                .font(.system(size: innerSize * 0.46))
                .opacity(isRunning ? 1.0 : 0.72)
                .accessibilityHidden(true)

            Circle()
                .stroke(OrbitoaColor.oledElevated, lineWidth: ringWidth)
                .frame(width: ringDiameter, height: ringDiameter)

            progressArc(diameter: ringDiameter)

            tipCapsuleIndicator(radius: ringRadius)
        }
        .frame(width: size, height: size)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: normalizedProgress)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: isRunning)
        .onAppear { updatePulseState() }
        .onChange(of: isRunning) { _, _ in updatePulseState() }
        .onChange(of: reduceMotion) { _, _ in updatePulseState() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Focus progress ring for \(emoji)")
        .accessibilityValue("\(Int((normalizedProgress * 100).rounded())) percent complete")
    }

    private func progressArc(diameter: CGFloat) -> some View {
        Circle()
            .trim(from: 0, to: displayedProgress)
            .stroke(
                OrbitoaColor.cosmicLatte.opacity(arcOpacity),
                style: StrokeStyle(lineWidth: ringWidth, lineCap: .round)
            )
            .rotationEffect(.degrees(-90))
            .frame(width: diameter, height: diameter)
            .shadow(color: OrbitoaColor.cosmicLatte.opacity(isRunning ? 0.24 : 0.1), radius: 10, x: 0, y: 0)
    }

    private func tipCapsuleIndicator(radius: CGFloat) -> some View {
        let angle = -Double.pi / 2 + displayedProgress * 2 * Double.pi
        let offsetX = cos(angle) * radius
        let offsetY = sin(angle) * radius
        let shouldPulse = isRunning && !reduceMotion && isTipPulsing

        return ZStack {
            Capsule()
                .fill(OrbitoaColor.cosmicLatte.opacity(arcOpacity))
                .frame(width: max(36, ringWidth * 1.32), height: max(22, ringWidth * 0.88))

            Image(systemName: "arrow.right")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(OrbitoaColor.cosmicLatteInk)
        }
        .rotationEffect(.radians(angle + Double.pi / 2))
        .scaleEffect(shouldPulse ? 1.05 : 1.0)
        .offset(x: offsetX, y: offsetY)
        .accessibilityHidden(true)
    }

    private func updatePulseState() {
        if isRunning && !reduceMotion {
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) {
                isTipPulsing = true
            }
        } else {
            isTipPulsing = false
        }
    }
}

#Preview("Focus Ring — Running") {
    ZStack {
        OrbitoaColor.canvas.ignoresSafeArea()
        FocusRingView(progress: 0.08, emoji: "⏳", badgeColor: .cream, isRunning: true)
    }
    .preferredColorScheme(.dark)
}

#Preview("Focus Ring — Paused") {
    ZStack {
        OrbitoaColor.canvas.ignoresSafeArea()
        FocusRingView(progress: 0.16, emoji: "⏳", badgeColor: .cream, isRunning: false)
    }
    .preferredColorScheme(.dark)
}
