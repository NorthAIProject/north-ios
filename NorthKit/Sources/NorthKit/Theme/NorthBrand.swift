import SwiftUI

/// Brand artwork shared by the app and its extensions.
public enum NorthBrand {
    /// The Rumosol emblem, an open ring turning toward a gold sun, as a vector
    /// PDF from the brand kit, with a light and a dark appearance. Fixed brand
    /// colour; never tint it. For 48 pt and up.
    public static let mark = Image("KhepriMark", bundle: .module)

    /// The emblem cut for small sizes, where the detailed mark's hairlines
    /// vanish: ring, arrowhead and sun only. Ivory ring on dark, navy on light.
    public static let markSmall = Image("KhepriMarkSmall", bundle: .module)

    public static let name = "Rumosol"
    public static let tagline = "Your AI operating system for personal growth."
}
