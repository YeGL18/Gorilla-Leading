import ActivityKit
import SwiftUI
import WidgetKit

// MARK: - Live Activity

struct GorillaLiveActivity: Widget {
    let kind: String = "GorillaLiveActivity"

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: GorillaActivityAttributes.self) { context in
            GorillaLockScreenView(state: context.state)
                .activityBackgroundTint(context.state.lockScreenStyle.backgroundTint)
        } dynamicIsland: { context in
            DynamicIsland {
                // Expanded — leading: tile icon + state name.
                // Padding kept near zero to use the island's extreme margins;
                // text scales down instead of truncating.
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 8) {
                        tileIcon(context.state.state, size: 30, symbolSize: 13)
                        Text(context.state.state.localizedLabel(languageCode: context.state.languageCode))
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .padding(.leading, 2)
                }
                // Expanded — trailing: big live timer
                DynamicIslandExpandedRegion(.trailing) {
                    HStack {
                        Spacer(minLength: 0)
                        timerText(context.state, size: 28, color: GorillaLADesign.timerColor)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .padding(.trailing, 2)
                    }
                }
                // Expanded — bottom: full-height gorilla watermark pinned to
                // the top-right + contextual info row pinned to the bottom.
                // ALL children are fixed-size — no Spacer / infinity frames:
                // flexible elements have collapsed this region on-device
                // before, wiping the text and the watermark. The watermark
                // stays layout-affecting so the island keeps its full height
                // (camera cutout lands on the gorilla's eye — intentional).
                DynamicIslandExpandedRegion(.bottom) {
                    GorillaInfoRow(state: context.state)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 4)
                        .frame(minHeight: 48, alignment: .bottom)
                }
            } compactLeading: {
                // Icon + state label
                HStack(spacing: 4) {
                    Image(systemName: context.state.state.symbol)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(context.state.state.color)
                    Text(context.state.state.localizedLabel(languageCode: context.state.languageCode))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            } compactTrailing: {
                // Timer: live-updating via TimelineView (compact auto-refresh)
                compactTimerText(context.state)
            } minimal: {
                Image(systemName: context.state.state.symbol)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(context.state.state.color)
            }
        }
    }

    /// Test-page style tile icon: colored tile + white SF Symbol.
    /// Exception: 停留中 pause bars are black on the yellow tile.
    private func tileIcon(_ state: GorillaActivityState, size: CGFloat, symbolSize: CGFloat) -> some View {
        Image(systemName: state.symbol)
            .font(.system(size: symbolSize, weight: .bold))
            .foregroundStyle(state == .stationary ? GorillaLADesign.pauseGlyph : .white)
            .frame(width: size, height: size)
            .background(state.color, in: RoundedRectangle(cornerRadius: size * 9 / 34, style: .continuous))
    }

    /// Live-updating timer — SF Rounded semibold + tabular digits, native .timer
    /// in the language selected for the host app.
    private func timerText(_ state: GorillaActivityAttributes.ContentState, size: CGFloat, color: Color) -> some View {
        Text(state.startDate, style: .timer)
            .font(.system(size: size, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(color)
            .multilineTextAlignment(.trailing)
            .environment(\.locale, Locale(identifier: state.languageCode ?? GorillaActivityLocalization.languageCode))
    }

    /// Compact timer — SF Rounded semibold + tabular digits, native .timer
    /// in the language selected for the host app.
    private func compactTimerText(_ state: GorillaActivityAttributes.ContentState) -> some View {
        Text(state.startDate, style: .timer)
            .font(.system(size: 14, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(state.state.color)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: 60, alignment: .trailing)
            .environment(\.locale, Locale(identifier: state.languageCode ?? GorillaActivityLocalization.languageCode))
    }
}

// MARK: - Previews

private let parkingPreview = GorillaActivityAttributes.ContentState(
    state: .parking, startDate: .now, location: "台北101", area: "P1區域", floor: "B2", spot: "B1258"
)
private let drivingPreview = GorillaActivityAttributes.ContentState(
    state: .driving, startDate: .now, destinationName: "香港國際機場"
)
private let stationaryPreview = GorillaActivityAttributes.ContentState(
    state: .stationary, startDate: .now, location: "銀湖・天峰"
)
private let nonAutomotivePreview = GorillaActivityAttributes.ContentState(
    state: .nonAutomotiveParking, startDate: .now, location: "中央公園", area: "入口廣場"
)
private let walkingPreview = GorillaActivityAttributes.ContentState(
    state: .walking, startDate: .now, location: "香港都會大學"
)
private let cyclingPreview = GorillaActivityAttributes.ContentState(
    state: .cycling, startDate: .now, destinationName: "大埔海濱公園"
)

#Preview(as: .dynamicIsland(.compact), using: GorillaActivityAttributes()) {
    GorillaLiveActivity()
} contentStates: {
    parkingPreview
    drivingPreview
    stationaryPreview
    nonAutomotivePreview
    walkingPreview
    cyclingPreview
}

#Preview(as: .dynamicIsland(.expanded), using: GorillaActivityAttributes()) {
    GorillaLiveActivity()
} contentStates: {
    parkingPreview
    drivingPreview
    stationaryPreview
    nonAutomotivePreview
    walkingPreview
    cyclingPreview
}

#Preview(as: .content, using: GorillaActivityAttributes()) {
    GorillaLiveActivity()
} contentStates: {
    parkingPreview
    drivingPreview
    stationaryPreview
    nonAutomotivePreview
    walkingPreview
    cyclingPreview
}
