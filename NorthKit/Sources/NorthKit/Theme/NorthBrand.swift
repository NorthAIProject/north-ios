import SwiftUI

/// Brand artwork shared by the app and its extensions.
public enum NorthBrand {
    /// The Rumosol emblem, a figure with a star at its core inside ribbons that
    /// join four badges, as a vector PDF from the brand kit, with a light and a
    /// dark appearance. Fixed brand colour; never tint it. For 48 pt and up.
    public static let mark = Image("KhepriMark", bundle: .module)

    /// The emblem cut for small sizes, where the four symbols blur:
    /// the figure and its star only.
    public static let markSmall = Image("KhepriMarkSmall", bundle: .module)

    public static let name = "Rumosol"
    public static let tagline = "Your AI operating system for personal growth."
}
