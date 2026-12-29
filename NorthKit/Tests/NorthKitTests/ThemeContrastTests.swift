#if canImport(UIKit)
import SwiftUI
import Testing
import UIKit
@testable import NorthKit

/// WCAG AA for the tokens where iOS really draws them. The web's
/// `contrast.mjs` covers the web's surfaces; these are the system's, plus the
/// tints and the wash at the strength the screens use.
struct ThemeContrastTests {
    static let styles: [UIUserInterfaceStyle] = [.light, .dark]

    /// The plain and grouped system backgrounds, and the brand card.
    private static func surfaces(_ style: UIUserInterfaceStyle) throws -> [(name: String, color: RGBA)] {
        let system: [(String, UIColor)] = [
            ("systemBackground", .systemBackground), ("secondarySystemBackground", .secondarySystemBackground),
            ("systemGroupedBackground", .systemGroupedBackground),
            ("secondarySystemGroupedBackground", .secondarySystemGroupedBackground),
        ]
        return try system.map { ($0.0, RGBA($0.1, style)) } + [("Card", token("Card", style)), ("Surface", token("Surface", style))]
    }

    @Test(arguments: styles, [
        "Foreground", "MutedForeground", "Signal", "SignalText", "Agent", "AgentText", "TrainText", "Ember", "Success", "Warning",
        "Destructive", "DayWaterText", "DayFoodText", "DayFatText", "DaySleepText", "DayMoveText", "DayNowText",
    ])
    func smallTextReads(style: UIUserInterfaceStyle, name: String) throws {
        for surface in try Self.surfaces(style) {
            let ratio = try Self.token(name, style).contrast(on: surface.color)
            #expect(ratio >= 4.5, "\(name) on \(surface.name): \(ratio)")
        }
    }

    @Test(arguments: styles, [
        "Train", "DayWater", "DayFood", "DayProtein", "DayCarb", "DayFat", "DayMove", "DayExercise", "DayStand", "DaySleep",
        "DayCaffeine", "DayScreen", "DayNow", "SportRun", "SportRide", "SportSwim", "SportWalk", "SportStrength", "SportOther",
    ])
    func marksStandOut(style: UIUserInterfaceStyle, name: String) throws {
        for surface in try Self.surfaces(style) {
            let ratio = try Self.token(name, style).contrast(on: surface.color)
            #expect(ratio >= 3, "\(name) on \(surface.name): \(ratio)")
        }
    }

    /// Chips, badges and avatars: text on a tint of its own colour.
    @Test(arguments: styles, [
        Tint(text: "SignalText", fill: "Signal", opacity: 0.18), Tint(text: "AgentText", fill: "Agent", opacity: 0.12),
        Tint(text: "TrainText", fill: "Train", opacity: 0.12), Tint(text: "DayMoveText", fill: "DayMove", opacity: 0.15),
    ])
    func textReadsOnItsOwnTint(style: UIUserInterfaceStyle, tint: Tint) throws {
        for surface in try Self.surfaces(style) {
            let fill = try Self.token(tint.fill, style).withAlpha(tint.opacity).over(surface.color)
            let ratio = try Self.token(tint.text, style).contrast(on: fill)
            #expect(ratio >= 4.5, "\(tint.text) on its tint over \(surface.name): \(ratio)")
        }
    }

    /// The wash as `NorthWash` draws it, sampled across its frame. The fade at
    /// the bottom only weakens it, so it is left out.
    @Test(arguments: styles, ["Foreground", "MutedForeground"])
    func textReadsOverTheWash(style: UIUserInterfaceStyle, name: String) throws {
        let ground = RGBA(.systemBackground, style)
        let text = try Self.token(name, style)
        let lights = try NorthWash.lights.map { ($0, try Self.token($0.colorSet, style)) }
        let steps = stride(from: 0.0, through: 1, by: 0.05)
        var worst = Double.infinity
        for x in steps {
            for y in steps {
                let mixed = lights.reduce(ground) { below, light in
                    let falloff = max(0, 1 - hypot(x - light.0.x, y - light.0.y) / NorthWash.reach)
                    return light.1.withAlpha(light.1.alpha * falloff).over(below)
                }
                worst = min(worst, text.contrast(on: mixed))
            }
        }
        #expect(worst >= 4.5, "\(name) over the wash: \(worst)")
    }

    struct Tint: Sendable {
        let text: String
        let fill: String
        let opacity: Double
    }

    private static func token(_ name: String, _ style: UIUserInterfaceStyle) throws -> RGBA {
        RGBA(try #require(UIColor(named: name, in: NorthKitBundle.bundle, compatibleWith: nil), "missing \(name)"), style)
    }
}

/// An sRGB colour as WCAG measures it.
private struct RGBA {
    var red, green, blue, alpha: Double

    init(_ color: UIColor, _ style: UIUserInterfaceStyle) {
        var (r, g, b, a): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        color.resolvedColor(with: UITraitCollection(userInterfaceStyle: style)).getRed(&r, green: &g, blue: &b, alpha: &a)
        (red, green, blue, alpha) = (Double(r), Double(g), Double(b), Double(a))
    }

    func withAlpha(_ value: Double) -> RGBA {
        var copy = self
        copy.alpha = value
        return copy
    }

    func over(_ ground: RGBA) -> RGBA {
        var mixed = ground
        mixed.red = red * alpha + ground.red * (1 - alpha)
        mixed.green = green * alpha + ground.green * (1 - alpha)
        mixed.blue = blue * alpha + ground.blue * (1 - alpha)
        return mixed
    }

    func contrast(on ground: RGBA) -> Double {
        let (a, b) = (luminance, ground.luminance)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    private var luminance: Double {
        func linear(_ channel: Double) -> Double {
            channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }
}
#endif
