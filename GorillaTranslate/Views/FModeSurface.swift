import SwiftUI

extension FModePalette {
    static var panel: Color { Color(hex: panelHex) }
    static var orange: Color { Color(hex: orangeHex) }
    static var amber: Color { Color(hex: amberHex) }
    static var needle: Color { Color(hex: needleHex) }
    static var ink: Color { Color(hex: inkHex) }
    static var ready: Color { Color(hex: readyHex) }
}

extension View {
    func fModePanel<S: InsettableShape>(in shape: S, highlighted: Bool = false) -> some View {
        let intensity = highlighted ? 1.0 : 0.72
        return background {
            shape.fill(FModePalette.panel)
                .overlay {
                    shape.fill(FModePalette.orange.opacity(highlighted ? 0.13 : 0.025))
                }
        }
        .overlay {
            shape.strokeBorder(FModePalette.orange.opacity(0.34 * intensity), lineWidth: 2.5)
                .blur(radius: 3)
                .allowsHitTesting(false)
        }
        .overlay {
            shape.strokeBorder(
                LinearGradient(colors: [FModePalette.amber.opacity(0.86 * intensity),
                                        FModePalette.orange.opacity(0.55 * intensity),
                                        FModePalette.orange.opacity(0.28 * intensity)],
                               startPoint: .topLeading, endPoint: .bottomTrailing),
                lineWidth: 1
            )
            .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    func gorillaControlStyle(fMode: Bool) -> some View {
        if fMode { buttonStyle(FModeButtonStyle()) }
        else { buttonStyle(.glass) }
    }

    @ViewBuilder
    func gorillaControlSurface<S: InsettableShape>(in shape: S, fMode: Bool, glass: Glass = .regular,
                                                   highlighted: Bool = false) -> some View {
        if fMode { fModePanel(in: shape, highlighted: highlighted) }
        else { glassEffect(glass, in: shape) }
    }
}

private struct FModeButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .foregroundStyle(FModePalette.ink)
            .fModePanel(in: Capsule(), highlighted: configuration.isPressed)
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: configuration.isPressed)
    }
}
