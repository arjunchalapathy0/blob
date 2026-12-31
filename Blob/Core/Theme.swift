import SwiftUI

/// White ink on Liquid Glass, with colour from two places: each tab has its own (see
/// `ModuleID.tint`), and Blob and Circle share one blue-to-pink gradient.
enum Theme {
    static let surface = Color.black
    static let ink = Color.white
    #if os(macOS)
    // Brighter on the Mac, where text sits on glass over whatever is behind the notch.
    static let secondary = Color.white.opacity(0.88)
    static let tertiary = Color.white.opacity(0.74)
    #else
    static let secondary = Color.white.opacity(0.66)
    static let tertiary = Color.white.opacity(0.44)
    #endif
    static let hairline = Color.white.opacity(0.12)
    static let fill = Color.white.opacity(0.08)
    static let fillStrong = Color.white.opacity(0.16)
    static let blob = LinearGradient(colors: [Color(red: 0.36, green: 0.78, blue: 1), Color(red: 0.49, green: 0.5, blue: 1),
                                              Color(red: 0.93, green: 0.47, blue: 0.86)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing)
    static let violet = Color(red: 0.55, green: 0.42, blue: 1)
    /// Loops back to where it starts, so it can run around an outline without a seam.
    static let spectrum: [Color] = [Color(red: 0.3, green: 0.72, blue: 1), Color(red: 0.55, green: 0.42, blue: 1),
                                    Color(red: 1, green: 0.4, blue: 0.75), Color(red: 1, green: 0.62, blue: 0.35),
                                    Color(red: 0.3, green: 0.72, blue: 1)]
    static let blobEye = Color.black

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
    static func font(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }

    static func digits(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .rounded).monospacedDigit()
    }
}
