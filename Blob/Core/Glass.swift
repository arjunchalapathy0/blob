import AppKit
import SwiftUI

/// Blob's glass: a live blur of whatever is behind the window, tinted dark so white text stays
/// readable, with a rim of light along the top edge like a pane catching the light.
/// Built from NSVisualEffectView, so it looks the same on every macOS Blob runs on.
struct VisualEffect: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow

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

/// A floating pane of glass in the shape you give it: blur, dark tint, sheen, rim and a soft shadow.
/// For things that float over the desktop (Circle's card and bar). Inside the notch, which is
/// already glass, use `glassFill` instead.
struct GlassPane<S: InsettableShape>: ViewModifier {
    let shape: S
    var tint: Double = Theme.glassTint
    var shadow = true

    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    VisualEffect(material: .hudWindow)
                    Color.black.opacity(tint)
                    LinearGradient(colors: [Color.white.opacity(0.09), Color.white.opacity(0)],
                                   startPoint: .top, endPoint: .center)
                }
                .clipShape(shape)
            }
            .overlay(shape.strokeBorder(Theme.rim, lineWidth: 1))
            .shadow(color: .black.opacity(shadow ? 0.35 : 0), radius: 24, y: 12)
            .environment(\.colorScheme, .dark)
    }
}

extension View {
    func glassPane<S: InsettableShape>(_ shape: S, tint: Double = Theme.glassTint, shadow: Bool = true) -> some View {
        modifier(GlassPane(shape: shape, tint: tint, shadow: shadow))
    }
}

/// The notch's own surface. Closed, it is solid black so it melts into the hardware notch. Open, it
/// turns to smoked glass: still black where it meets the notch and the menu bar, then clearing into
/// a blur of what's behind. "Translucent notch" in Settings turns the glass off.
struct NotchSurface: View {
    let open: Bool
    let headerHeight: CGFloat
    @AppStorage(Prefs.glassNotch) private var glass = true

    var body: some View {
        ZStack {
            if glass {
                VisualEffect(material: .hudWindow)
                GeometryReader { geo in
                    let h = max(geo.size.height, 1)
                    let solid = min(1, headerHeight / h)
                    let clear = min(1, (headerHeight + 52) / h)
                    LinearGradient(stops: [
                        .init(color: .black, location: 0),
                        .init(color: .black, location: solid),
                        .init(color: .black.opacity(Theme.glassTint), location: clear),
                        .init(color: .black.opacity(Theme.glassTint), location: 1),
                    ], startPoint: .top, endPoint: .bottom)
                }
            }
            Theme.surface.opacity(open && glass ? 0 : 1)
        }
    }
}
