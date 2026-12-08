import SwiftUI

enum GorillaLADesign {
    static let timerColor = Color(red: 234/255, green: 234/255, blue: 234/255)
    static let pauseGlyph = Color(red: 29/255, green: 27/255, blue: 32/255)
}

// MARK: - Shared timer text (SF Rounded semibold + tabular digits,
// native .timer, using the host app's selected language)

struct GorillaTimerText: View {
    let startDate: Date
    let size: CGFloat
    let color: Color
    let languageCode: String?

    var body: some View {
        Text(startDate, style: .timer)
            .font(.system(size: size, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .multilineTextAlignment(.trailing)
            .environment(\.locale, Locale(identifier: languageCode ?? GorillaActivityLocalization.languageCode))
    }
}

// MARK: - Lock Screen presentation

struct GorillaLockScreenView: View {
    let state: GorillaActivityAttributes.ContentState
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Top row: tile icon + state name | big timer
            HStack {
                HStack(spacing: 10) {
                    Image(systemName: state.state.symbol)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(state.state == .stationary ? GorillaLADesign.pauseGlyph : .white)
                        .frame(width: 34, height: 34)
                        .background(state.state.color, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    Text(state.state.localizedLabel(languageCode: state.languageCode))
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer()
                GorillaTimerText(startDate: state.startDate, size: 28, color: GorillaLADesign.timerColor,
                                 languageCode: state.languageCode)
            }

            GorillaInfoRow(state: state)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 20)
        .frame(maxWidth: .infinity)
        .frame(minHeight: 120)
        .background {
            switch state.lockScreenStyle {
            case .blackFade:
                LinearGradient(
                    stops: [
                        .init(color: .black, location: 0),
                        .init(color: .black.opacity(0.88), location: 0.26),
                        .init(color: .black.opacity(0.42), location: 0.71),
                        .init(color: .clear, location: 1)
                    ],
                    startPoint: .top, endPoint: .bottom
                )
                .accessibilityHidden(true)
            case .glow:
                let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
                let spectrum = LinearGradient(
                    stops: [
                        .init(color: Color(red: 0.64, green: 0.76, blue: 0.79), location: 0),
                        .init(color: Color(red: 0.33, green: 0.52, blue: 0.57), location: 0.35),
                        .init(color: Color(red: 0.39, green: 0.49, blue: 0.63), location: 0.70),
                        .init(color: Color(red: 0.64, green: 0.68, blue: 0.76), location: 1)
                    ],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
                shape
                    .fill(.black.opacity(0.46))
                    .overlay {
                        shape.fill(spectrum)
                            .opacity(isLuminanceReduced ? 0.09 : 0.18)
                    }
                    .overlay {
                        shape.strokeBorder(spectrum, lineWidth: 1)
                            .opacity(isLuminanceReduced ? 0.26 : 0.66)
                    }
                    .accessibilityHidden(true)
            case .transparent, .solid:
                EmptyView()
            }
        }
    }
}

// MARK: - Stable context: state changes update these; the system renders the timer.

struct GorillaInfoRow: View {
    let state: GorillaActivityAttributes.ContentState

    private var moving: Bool { [.driving, .walking, .cycling].contains(state.state) }
    private var place: String? {
        let value = moving ? (state.destinationName ?? state.location) : state.location
        return value?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? value : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let place {
                Label(place, systemImage: moving && state.destinationName != nil ? "flag.checkered" : "mappin.and.ellipse")
                    .font(.system(size: 17, weight: .semibold))
                    .lineLimit(2).minimumScaleFactor(0.85)
            }
            if !moving {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 18) { parkingDetails }
                    VStack(alignment: .leading, spacing: 8) { parkingDetails }
                }
            }
            if place == nil && (moving || (state.area == nil && state.floor == nil && state.spot == nil)) {
                Text("Gorilla Leading").font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.65))
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var parkingDetails: some View {
        if let area = state.area, !area.isEmpty { detail(area, symbol: "square.grid.2x2") }
        if state.state != .nonAutomotiveParking {
            if let floor = state.floor, !floor.isEmpty { detail(floor, symbol: "building.2") }
            if let spot = state.spot, !spot.isEmpty { detail(spot, symbol: "parkingsign.circle") }
        }
    }

    private func detail(_ value: String, symbol: String) -> some View {
        Label { Text(value).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8) }
            icon: { Image(systemName: symbol).foregroundStyle(state.state.color) }
            .font(.system(size: 15, weight: .semibold))
    }
}
