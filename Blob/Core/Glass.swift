import AppKit
import SwiftUI

/// The blur used before macOS 26, where Liquid Glass doesn't exist.
struct VisualEffect: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .popover

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
    }
}

/// Apple's Liquid Glass on macOS 26 and later (built with Xcode 26 or later); a blur with a lit
/// edge everywhere else.
struct LiquidGlass<S: Shape>: View {
    let shape: S

    var body: some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            native
        } else {
            fallback
        }
        #else
        fallback
        #endif
    }

    #if compiler(>=6.2)
    @available(macOS 26.0, *)
    @ViewBuilder private var native: some View {
        switch UserDefaults.standard.string(forKey: "glassStyle") ?? "a" {
        case "b": Color.clear.glassEffect(.clear, in: shape).environment(\.colorScheme, .light).overlay(rim)
        case "c": shape.fill(Color.black.opacity(0.28)).glassEffect(.clear, in: shape).overlay(rim)
        case "d": Color.clear.glassEffect(.regular.tint(.black.opacity(0.3)), in: shape)
                .environment(\.colorScheme, .light).overlay(rim)
        default: Color.clear.glassEffect(.clear, in: shape).overlay(rim)
        }
    }
    #endif

    /// Light caught along the edge, so the pane reads as glass over any background.
    private var rim: some View {
        shape.stroke(LinearGradient(colors: [.white.opacity(0.15), .white.opacity(0.35), .white.opacity(0.75)],
                                    startPoint: .top, endPoint: .bottom), lineWidth: 1.5)
            .clipShape(shape)
    }

    private var fallback: some View {
        ZStack {
            VisualEffect()
            LinearGradient(colors: [Color.white.opacity(0.14), Color.white.opacity(0.02)],
                           startPoint: .top, endPoint: .bottom)
        }
        .clipShape(shape)
        .overlay(shape.stroke(Theme.rimBright, lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 20, y: 10)
    }
}

extension View {
    /// Floats the view on a pane of glass. For things over the desktop (Circle's card and bar).
    /// Inside the notch, which is already glass, use `glassFill` instead.
    func glassPane<S: Shape>(_ shape: S) -> some View {
        background(LiquidGlass(shape: shape))
            .environment(\.colorScheme, .dark)
    }
}

/// The notch's own surface. Closed, it is solid black so it melts into the hardware notch. Open, the
/// whole thing is Liquid Glass. "Liquid Glass notch" in Settings switches it back to black.
struct NotchSurface: View {
    let open: Bool
    let shape: NotchShape
    @AppStorage(Prefs.glassNotch) private var glass = true

    var body: some View {
        ZStack {
            if open && glass {
                LiquidGlass(shape: shape).transition(.opacity)
            }
            shape.fill(Theme.surface).opacity(open && glass ? 0 : 1)
        }
    }
}
