#if canImport(ActivityKit)
import ActivityKit
#endif
import SwiftUI
#if canImport(WidgetKit)
import WidgetKit
#endif

#if canImport(ActivityKit) && canImport(WidgetKit)
/// Live Activity configuration for Orbitoa's Focus Timer on Lock Screen and Dynamic Island.
struct OrbitoaFocusLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: OrbitoaFocusActivityAttributes.self) { context in
            OrbitoaFocusLockScreenView(
                attributes: context.attributes,
                state: context.state
            )
            .activityBackgroundTint(OrbitoaWidgetPalette.canvasDark)
            .activitySystemActionForegroundColor(OrbitoaWidgetPalette.cosmicLatte)
            .widgetURL(URL(string: "orbitoa://focus"))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text(context.attributes.taskEmoji)
                        .font(.title2)
                        .frame(width: 36, height: 36)
                        .background(
                            OrbitoaWidgetPalette.color(hex: context.attributes.badgeColorHex),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 2) {
                        OrbitoaFocusCountdownLabel(state: context.state)
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(OrbitoaWidgetPalette.cosmicLatte)
                        Text(context.state.isRunning ? "Focusing" : "Paused")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.attributes.taskTitle)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        HStack {
                            Label(context.state.soundscapeName, systemImage: "headphones")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(Int((context.state.progressFraction * 100).rounded()))%")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(OrbitoaWidgetPalette.cosmicLatte)
                        }
                        ProgressView(value: context.state.progressFraction)
                            .tint(OrbitoaWidgetPalette.cosmicLatte)
                    }
                }
            } compactLeading: {
                Text(context.attributes.taskEmoji)
                    .font(.caption)
            } compactTrailing: {
                Text(context.state.formattedRemaining)
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(OrbitoaWidgetPalette.cosmicLatte)
            } minimal: {
                Text(context.attributes.taskEmoji)
                    .font(.caption2)
            }
            .widgetURL(URL(string: "orbitoa://focus"))
            .keylineTint(OrbitoaWidgetPalette.cosmicLatte)
        }
    }
}

/// Lock Screen and StandBy banner view for an active Orbitoa Focus session.
struct OrbitoaFocusLockScreenView: View {
    let attributes: OrbitoaFocusActivityAttributes
    let state: OrbitoaFocusActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Text(attributes.taskEmoji)
                    .font(.title3)
                    .frame(width: 38, height: 38)
                    .background(
                        OrbitoaWidgetPalette.color(hex: attributes.badgeColorHex),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text(attributes.taskTitle)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text("\(state.soundscapeName) • \(state.isRunning ? "Focusing" : "Paused")")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.76))
                }

                Spacer(minLength: 8)

                OrbitoaFocusCountdownLabel(state: state)
                    .font(.title2.weight(.bold).monospacedDigit())
                    .foregroundStyle(OrbitoaWidgetPalette.cosmicLatte)
            }

            ProgressView(value: state.progressFraction)
                .tint(OrbitoaWidgetPalette.cosmicLatte)
        }
        .padding(16)
    }
}

/// Shared countdown text capturing a single `Date()` instance to guarantee a valid `ClosedRange`.
private struct OrbitoaFocusCountdownLabel: View {
    let state: OrbitoaFocusActivityAttributes.ContentState

    var body: some View {
        let now = Date()
        if state.isRunning, let endDate = state.targetEndDate, endDate > now {
            Text(timerInterval: now...endDate, countsDown: true)
        } else {
            Text(state.formattedRemaining)
        }
    }
}
#endif
