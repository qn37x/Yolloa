import SwiftUI

/// Interactive circular minute dial for idle Focus setup with cardinal markers, radial ticks, and drag control.
public struct FocusDialView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public let minutes: Int
    public let size: CGFloat
    public let ringWidth: CGFloat
    public let onChangeMinutes: (Int) -> Void

    public init(
        minutes: Int,
        size: CGFloat = 276,
        ringWidth: CGFloat = 34,
        onChangeMinutes: @escaping (Int) -> Void
    ) {
        self.minutes = minutes
        self.size = size
        self.ringWidth = ringWidth
        self.onChangeMinutes = onChangeMinutes
    }

    private var clampedDialMinutes: Int {
        min(max(minutes, 1), 60)
    }

    private var dialFraction: Double {
        Double(clampedDialMinutes) / 60.0
    }

    public var body: some View {
        let trackDiameter = max(80, size - ringWidth)
        let trackRadius = trackDiameter / 2
        let labelRadius = max(40, trackRadius - ringWidth * 0.85)

        ZStack {
            Circle()
                .stroke(OrbitoaColor.oledElevated, lineWidth: ringWidth)
                .frame(width: trackDiameter, height: trackDiameter)

            cardinalLabels(radius: labelRadius)

            cosmicLatteArc(diameter: trackDiameter, radius: trackRadius)

            centerReadout
        }
        .frame(width: size, height: size)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    updateMinutes(for: value.location)
                }
        )
        .sensoryFeedback(.selection, trigger: clampedDialMinutes)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Focus duration dial")
        .accessibilityValue("\(minutes) minutes")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                onChangeMinutes(min(180, minutes + 5))
            case .decrement:
                onChangeMinutes(max(1, minutes - 5))
            @unknown default:
                break
            }
        }
    }

    private func cardinalLabels(radius: CGFloat) -> some View {
        ZStack {
            Text("60")
                .offset(y: -radius)
            Text("15")
                .offset(x: radius)
            Text("30")
                .offset(y: radius)
            Text("45")
                .offset(x: -radius)
        }
        .font(.system(size: 14, weight: .semibold).monospacedDigit())
        .foregroundStyle(OrbitoaColor.secondaryInk.opacity(0.85))
        .accessibilityHidden(true)
    }

    private func cosmicLatteArc(diameter: CGFloat, radius: CGFloat) -> some View {
        let tipAngle = -Double.pi / 2 + dialFraction * 2 * Double.pi
        let tipX = cos(tipAngle) * radius
        let tipY = sin(tipAngle) * radius
        let tickCount = max(2, clampedDialMinutes * 2)

        return ZStack {
            Circle()
                .trim(from: 0, to: dialFraction)
                .stroke(
                    OrbitoaColor.cosmicLatte,
                    style: StrokeStyle(lineWidth: ringWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .frame(width: diameter, height: diameter)
                .shadow(color: OrbitoaColor.cosmicLatte.opacity(0.22), radius: 10, x: 0, y: 0)

            ForEach(1..<tickCount, id: \.self) { index in
                let fraction = Double(index) / 120.0
                let degrees = fraction * 360.0
                Capsule()
                    .fill(OrbitoaColor.cosmicLatteInk.opacity(0.26))
                    .frame(width: 1.5, height: ringWidth * 0.44)
                    .offset(y: -radius)
                    .rotationEffect(.degrees(degrees))
            }

            Image(systemName: "arrow.down")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(OrbitoaColor.cosmicLatteInk)
                .rotationEffect(.radians(tipAngle))
                .offset(x: tipX, y: tipY)
        }
        .animation(
            reduceMotion ? nil : .interactiveSpring(response: 0.2, dampingFraction: 0.85),
            value: dialFraction
        )
        .accessibilityHidden(true)
    }

    private var centerReadout: some View {
        VStack(spacing: 4) {
            Text("\(minutes)")
                .font(OrbitoaTypography.outfit(size: 56, weight: .regular, relativeTo: .largeTitle).monospacedDigit())
                .foregroundStyle(OrbitoaColor.primaryInk)
                .contentTransition(.numericText())

            Text(minutes == 1 ? "MIN" : "MINS")
                .font(.system(size: 14, weight: .bold))
                .tracking(1.2)
                .foregroundStyle(OrbitoaColor.primaryInk)
        }
    }

    private func updateMinutes(for location: CGPoint) {
        let center = CGPoint(x: size / 2, y: size / 2)
        let dx = location.x - center.x
        let dy = location.y - center.y
        let distance = hypot(dx, dy)
        guard distance > size * 0.16 else { return }

        var angle = atan2(dy, dx) + Double.pi / 2
        if angle < 0 { angle += 2 * Double.pi }
        let rawMinutes = Int((angle / (2 * Double.pi) * 60.0).rounded())
        let resolved = rawMinutes == 0 ? 60 : min(max(rawMinutes, 1), 60)
        if resolved != minutes {
            onChangeMinutes(resolved)
        }
    }
}

#Preview("Focus Dial — 15 min") {
    ZStack {
        OrbitoaColor.canvas.ignoresSafeArea()
        FocusDialView(minutes: 15) { _ in }
    }
    .preferredColorScheme(.dark)
}
