import SwiftUI

/// Blob is monochrome: black surface, white ink at a few opacities, one grey for the character.
/// The open notch and Circle are glass: blur, a dark tint, and white rims where light catches.
enum Theme {
    static let surface = Color.black
    static let ink = Color.white
    static let secondary = Color.white.opacity(0.66)
    static let tertiary = Color.white.opacity(0.44)
    static let hairline = Color.white.opacity(0.12)
    static let fill = Color.white.opacity(0.08)
    static let fillStrong = Color.white.opacity(0.16)
    static let blob = Color(white: 0.58)
    static let blobEye = Color.black

    /// Extra black over the blur. Low enough to see through, high enough for white text.
    static let glassTint = 0.2

    /// Edge light for glass: bright along the top, faint down the sides, a little bounce at the bottom.
    static let rim = LinearGradient(colors: [Color.white.opacity(0.34), Color.white.opacity(0.08),
                                             Color.white.opacity(0.05), Color.white.opacity(0.14)],
                                    startPoint: .top, endPoint: .bottom)
    static let rimSoft = LinearGradient(colors: [Color.white.opacity(0.2), Color.white.opacity(0.04),
                                                 Color.white.opacity(0.08)],
                                        startPoint: .top, endPoint: .bottom)
    static let rimBright = LinearGradient(colors: [Color.white.opacity(0.5), Color.white.opacity(0.14),
                                                   Color.white.opacity(0.22)],
                                          startPoint: .top, endPoint: .bottom)
    /// The open notch's outline: invisible at the top (it meets the menu bar), lit along the bottom.
    static let notchRim = LinearGradient(colors: [Color.white.opacity(0), Color.white.opacity(0.06),
                                                  Color.white.opacity(0.2)],
                                         startPoint: .top, endPoint: .bottom)

    static func font(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }

    static func digits(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .rounded).monospacedDigit()
    }
}
