import SwiftUI

/// The logo's soft colour field: teal, orange and violet light that fades out
/// downwards. For brand moments only (sign-in, onboarding, the top of Today,
/// celebrations), always behind content and never behind a card, list or chart.
///
/// Quiet text placed straight on it takes `NorthColor.mutedForeground`, which
/// holds 4.5:1 over every part of the wash; the system's `.secondary` does not.
/// With Increase Contrast or Reduce Transparency on, it draws nothing.
public struct NorthWash: View {
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    /// Where each light sits, in the wash's own unit square, and how far it
    /// reaches. `ThemeContrastTests` samples text contrast from the same values.
    static let lights = [
        Light(colorSet: "WashTeal", color: NorthColor.Brand.washTeal, x: 0.1, y: 0.05),
        Light(colorSet: "WashOrange", color: NorthColor.Brand.washOrange, x: 0.95, y: 0.1),
        Light(colorSet: "WashViolet", color: NorthColor.Brand.washViolet, x: 0.6, y: 0.55),
    ]
    static let reach = 0.75

    struct Light {
        let colorSet: String
        let color: Color
        let x: Double
        let y: Double
    }

    public init() {}

    public var body: some View {
        if contrast == .increased || reduceTransparency {
            Color.clear
        } else {
            ZStack {
                ForEach(Self.lights, id: \.colorSet) { light in
                    EllipticalGradient(colors: [light.color, light.color.opacity(0)], center: UnitPoint(x: light.x, y: light.y),
                                       startRadiusFraction: 0, endRadiusFraction: Self.reach)
                }
            }
            .mask {
                LinearGradient(stops: [.init(color: .black, location: 0.45), .init(color: .clear, location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

public extension View {
    /// Lays the wash behind the top of a screen, under the status bar and the
    /// navigation title.
    func northWash(height: CGFloat) -> some View {
        background(alignment: .top) {
            NorthWash()
                .frame(height: height)
                .frame(maxWidth: .infinity)
                .ignoresSafeArea(edges: .top)
        }
    }
}

/// The logo's ribbon as a gradient, for one thin line or ring on a brand
/// moment. Never a fill behind text, a button or a chart.
public enum NorthRibbon {
    private static let colors = [NorthColor.Brand.teal, NorthColor.Brand.blue, NorthColor.Brand.violet,
                                 NorthColor.Brand.coral, NorthColor.Brand.orange]

    public static var line: LinearGradient {
        LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)
    }

    public static var ring: AngularGradient {
        AngularGradient(colors: colors + [colors[0]], center: .center, startAngle: .degrees(160), endAngle: .degrees(520))
    }
}
