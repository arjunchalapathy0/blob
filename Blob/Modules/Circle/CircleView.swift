import SwiftUI

/// Circle's overlay. The screen freezes and dips back into a pane of glass (the "dive"), a band of
/// light sweeps across it, and you circle, scribble over or tap anything. The rest of the screen
/// dims, the circled part glows while Claude thinks, and the answer floats up beside it.
struct CircleView: View {
    @EnvironmentObject private var circle: CircleService
    @EnvironmentObject private var agent: AgentService
    @AppStorage(Prefs.voiceKey) private var voiceKey = true

    @State private var dived = false
    @State private var sweep: CGFloat = -0.5
    @State private var stroke: [CGPoint] = []
    @State private var strokeOpacity: Double = 1
    @State private var drawing = false
    @State private var hintShown = true
    @State private var cardHeight: CGFloat = 140
    @FocusState private var fieldFocused: Bool

    private static let dive: CGFloat = 0.955
    private static let corner: CGFloat = 20
    private static let cardWidth: CGFloat = 392
    private static let barHeight: CGFloat = 50
    private static let barWidth: CGFloat = 580

    var body: some View {
        GeometryReader { geo in
            let full = CGRect(origin: .zero, size: geo.size)
            let frame = Self.imageFrame(in: full)
            ZStack(alignment: .topLeading) {
                backdrop(full)
                screen(dived ? frame : full)
                canvas(frame)
                dimming(frame)
                strokeLayer
                glow(frame)
                if circle.showsCard { card(frame) }
                hint(frame)
                bar(frame)
            }
            .frame(width: full.width, height: full.height)
        }
        .ignoresSafeArea()
        .opacity(circle.closing ? 0 : 1)
        .animation(.easeOut(duration: 0.22), value: circle.closing)
        .animation(Springs.snap, value: circle.selection)
        .animation(Springs.soft, value: circle.phase)
        .environment(\.colorScheme, .dark)
        .task {
            try? await Task.sleep(for: .milliseconds(30))
            withAnimation(Springs.open) { dived = true }
            withAnimation(.easeInOut(duration: 1.25).delay(0.1)) { sweep = 1.5 }
            fieldFocused = true
            try? await Task.sleep(for: .seconds(6))
            withAnimation(.easeOut(duration: 0.3)) { hintShown = false }
        }
        .onChange(of: circle.closing) { _, closing in
            if closing { withAnimation(Springs.close) { dived = false } }
        }
    }

    // MARK: - The frozen screen

    private func backdrop(_ full: CGRect) -> some View {
        ZStack {
            Color.black
            if let backdrop = circle.backdrop {
                Image(decorative: backdrop, scale: 1)
                    .resizable()
                    .frame(width: full.width, height: full.height)
                    .blur(radius: 28)
                    .opacity(0.75)
            }
            Color.black.opacity(0.4)
        }
        .frame(width: full.width, height: full.height)
        .opacity(dived ? 1 : 0)
        .allowsHitTesting(false)
    }

    private func screen(_ rect: CGRect) -> some View {
        let shape = RoundedRectangle(cornerRadius: dived ? Self.corner : 0, style: .continuous)
        return Group {
            if let image = circle.image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: rect.width, height: rect.height)
                    .overlay(sweepLight)
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(Theme.rim, lineWidth: 1).opacity(dived ? 1 : 0))
                    .shadow(color: .black.opacity(dived ? 0.55 : 0), radius: 34, y: 16)
                    .offset(x: rect.minX, y: rect.minY)
            }
        }
        .allowsHitTesting(false)
    }

    /// One band of light across the glass as Circle opens.
    private var sweepLight: some View {
        GeometryReader { g in
            LinearGradient(colors: [.white.opacity(0), .white.opacity(0.2), .white.opacity(0)],
                           startPoint: .leading, endPoint: .trailing)
                .frame(width: g.size.width * 0.32, height: g.size.height * 1.6)
                .rotationEffect(.degrees(16))
                .offset(x: g.size.width * sweep, y: -g.size.height * 0.3)
                .blendMode(.plusLighter)
        }
        .allowsHitTesting(false)
    }

    // MARK: - Drawing

    private func canvas(_ frame: CGRect) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { value in
                        if !drawing {
                            drawing = true
                            stroke = [value.startLocation]
                            strokeOpacity = 1
                            circle.beginDrawing()
                            withAnimation(.easeOut(duration: 0.2)) { hintShown = false }
                        }
                        if let last = stroke.last, hypot(last.x - value.location.x, last.y - value.location.y) > 2.5 {
                            stroke.append(value.location)
                        }
                    }
                    .onEnded { value in
                        drawing = false
                        if hypot(value.translation.width, value.translation.height) < 8 {
                            circle.tap(at: Self.unit(value.location, in: frame),
                                       aspect: frame.width / max(frame.height, 1))
                        } else if let rect = Self.unitRect(stroke, in: frame) {
                            circle.select(rect)
                        }
                        withAnimation(.easeOut(duration: 0.5)) { strokeOpacity = 0 }
                    }
            )
    }

    /// The stroke glows like light drawn on glass: soft halo, brighter body, white core.
    @ViewBuilder private var strokeLayer: some View {
        if stroke.count > 1 {
            let path = Self.smooth(stroke)
            let style = { (width: CGFloat) in StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round) }
            ZStack {
                path.stroke(Color.white.opacity(0.08), style: style(22))
                path.stroke(Color.white.opacity(0.16), style: style(13))
                path.stroke(Color.white.opacity(0.42), style: style(6.5))
                path.stroke(Color.white, style: style(2.6))
            }
            .opacity(strokeOpacity)
            .allowsHitTesting(false)
        }
    }

    // MARK: - Selection

    /// Everything but the circled part dims, so the answer and the thing read together.
    @ViewBuilder private func dimming(_ frame: CGRect) -> some View {
        if let unit = circle.selection {
            let r = Self.viewRect(unit, in: frame)
            Color.black.opacity(0.45)
                .mask {
                    ZStack {
                        Rectangle()
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .frame(width: r.width, height: r.height)
                            .position(x: r.midX - frame.minX, y: r.midY - frame.minY)
                            .blendMode(.destinationOut)
                    }
                    .compositingGroup()
                }
                .frame(width: frame.width, height: frame.height)
                .clipShape(RoundedRectangle(cornerRadius: Self.corner, style: .continuous))
                .offset(x: frame.minX, y: frame.minY)
                .allowsHitTesting(false)
                .transition(.opacity)
        }
    }

    @ViewBuilder private func glow(_ frame: CGRect) -> some View {
        if let unit = circle.selection {
            SelectionGlow(rect: Self.viewRect(unit, in: frame), corner: 12, busy: circle.isBusy)
                .allowsHitTesting(false)
                .transition(.opacity.combined(with: .scale(scale: 1.04)))
        } else if circle.isBusy {
            // Asking about the whole screen: the light runs around its edge instead.
            SelectionGlow(rect: frame, corner: Self.corner, busy: true)
                .allowsHitTesting(false)
                .transition(.opacity)
        }
    }

    // MARK: - Answer

    private func card(_ frame: CGRect) -> some View {
        let place = placement(in: frame)
        return CircleCard(maxHeight: place.maxHeight)
            .background(GeometryReader { g in
                Color.clear.preference(key: CardHeightKey.self, value: g.size.height)
            })
            .onPreferenceChange(CardHeightKey.self) { cardHeight = $0 }
            .position(x: place.x + Self.cardWidth / 2,
                      y: place.below ? place.edge + cardHeight / 2 : place.edge - cardHeight / 2)
            .animation(Springs.soft, value: cardHeight)
            .transition(.scale(scale: 0.94, anchor: place.below ? .top : .bottom).combined(with: .opacity))
    }

    /// Below the circled part if it fits, else above, else inside it near the bottom.
    private func placement(in frame: CGRect) -> (x: CGFloat, edge: CGFloat, below: Bool, maxHeight: CGFloat) {
        let barTop = frame.maxY - 24 - Self.barHeight - 14
        guard let unit = circle.selection else {
            return (frame.midX - Self.cardWidth / 2, barTop, false, min(480, barTop - frame.minY - 40))
        }
        let sel = Self.viewRect(unit, in: frame)
        let x = min(max(sel.midX - Self.cardWidth / 2, frame.minX + 16), frame.maxX - 16 - Self.cardWidth)
        let below = barTop - (sel.maxY + 14)
        let above = (sel.minY - 14) - (frame.minY + 16)
        if below >= 260 || (below >= above && below >= 170) { return (x, sel.maxY + 14, true, min(480, below)) }
        if above >= 170 { return (x, sel.minY - 14, false, min(480, above)) }
        let bottom = min(sel.maxY - 16, barTop)
        return (x, bottom, false, min(480, max(220, bottom - sel.minY - 16)))
    }

    // MARK: - Hint and bar

    @ViewBuilder private func hint(_ frame: CGRect) -> some View {
        if hintShown, circle.phase == .selecting, circle.selection == nil {
            HStack(spacing: 9) {
                BlobCharacter(mood: .curious, size: 14)
                Text("Circle anything").font(Theme.font(13, .semibold)).foregroundStyle(Theme.ink)
                Text("or tap a line of text").font(Theme.font(12.5)).foregroundStyle(Theme.secondary)
            }
            .padding(.horizontal, 15).padding(.vertical, 9)
            .glassPane(Capsule())
            .position(x: frame.midX, y: frame.minY + 40)
            .allowsHitTesting(false)
            .transition(.opacity.combined(with: .offset(y: -8)))
        }
    }

    private func bar(_ frame: CGRect) -> some View {
        HStack(spacing: 10) {
            barLeading.frame(width: 30)
            TextField(placeholder, text: $circle.draft)
                .textFieldStyle(.plain)
                .font(Theme.font(14))
                .foregroundStyle(Theme.ink)
                .focused($fieldFocused)
                .onSubmit { circle.submit() }
            if circle.isBusy {
                IconButton(symbol: "stop.fill", size: 10, active: true, help: "Stop") { circle.stop() }
            } else if !circle.draft.isEmpty {
                IconButton(symbol: "arrow.up", size: 11, weight: .bold, active: true, help: "Ask") { circle.submit() }
            }
            IconButton(symbol: "xmark", size: 10, help: "Close (esc)") { circle.dismiss() }
        }
        .padding(.leading, 14).padding(.trailing, 8)
        .frame(width: Self.barWidth, height: Self.barHeight)
        .glassPane(Capsule())
        .position(x: frame.midX, y: frame.maxY - 24 - Self.barHeight / 2)
        .offset(y: dived ? 0 : 90)
        .opacity(dived ? 1 : 0)
    }

    @ViewBuilder private var barLeading: some View {
        switch agent.phase {
        case .listening: VoiceLevel(level: agent.level, bars: 5).frame(height: 18)
        case .transcribing: BlobCharacter(mood: .busy, size: 14)
        default:
            BlobCharacter(mood: circle.isBusy ? .busy : circle.phase == .answered ? .happy : .curious, size: 14)
        }
    }

    private var placeholder: String {
        switch agent.phase {
        case .listening: return "Listening…"
        case .transcribing: return "Transcribing…"
        default: break
        }
        if circle.phase == .answered { return "Ask a follow-up…" }
        if circle.selection != nil { return "Ask about what you circled…" }
        return voiceKey ? "Ask about your screen, or hold right ⌥ and talk" : "Ask about your screen…"
    }

    // MARK: - Geometry

    private static func imageFrame(in full: CGRect) -> CGRect {
        full.insetBy(dx: full.width * (1 - dive) / 2, dy: full.height * (1 - dive) / 2)
    }

    private static func unit(_ p: CGPoint, in f: CGRect) -> CGPoint {
        CGPoint(x: min(max((p.x - f.minX) / f.width, 0), 1), y: min(max((p.y - f.minY) / f.height, 0), 1))
    }

    private static func viewRect(_ u: CGRect, in f: CGRect) -> CGRect {
        CGRect(x: f.minX + u.minX * f.width, y: f.minY + u.minY * f.height,
               width: u.width * f.width, height: u.height * f.height)
    }

    /// The box around a stroke, padded. A quick underline still gets a box tall enough to read.
    private static func unitRect(_ points: [CGPoint], in f: CGRect) -> CGRect? {
        guard let first = points.first else { return nil }
        var box = CGRect(origin: first, size: .zero)
        for p in points { box = box.union(CGRect(origin: p, size: .zero)) }
        box = box.insetBy(dx: -10, dy: -10)
        if box.height < 34 { box = box.insetBy(dx: 0, dy: -(34 - box.height) / 2) }
        if box.width < 34 { box = box.insetBy(dx: -(34 - box.width) / 2, dy: 0) }
        box = box.intersection(f)
        guard !box.isNull, box.width > 4, box.height > 4 else { return nil }
        return CGRect(x: (box.minX - f.minX) / f.width, y: (box.minY - f.minY) / f.height,
                      width: box.width / f.width, height: box.height / f.height)
    }

    private static func smooth(_ points: [CGPoint]) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        guard points.count > 2 else {
            points.dropFirst().forEach { path.addLine(to: $0) }
            return path
        }
        for i in 1..<(points.count - 1) {
            let mid = CGPoint(x: (points[i].x + points[i + 1].x) / 2, y: (points[i].y + points[i + 1].y) / 2)
            path.addQuadCurve(to: mid, control: points[i])
        }
        path.addLine(to: points[points.count - 1])
        return path
    }
}

/// A lit outline around what was circled. While Claude thinks, light runs around it.
private struct SelectionGlow: View {
    let rect: CGRect
    let corner: CGFloat
    let busy: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: !busy)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let angle = busy ? t.truncatingRemainder(dividingBy: 2.4) / 2.4 * 360 : 0
            let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
            ZStack {
                shape.stroke(Color.white.opacity(busy ? 0.12 : 0.08), lineWidth: 14)
                shape.stroke(Color.white.opacity(0.22), lineWidth: 6)
                shape.stroke(AngularGradient(colors: [.white.opacity(0.4), .white, .white.opacity(0.4),
                                                      .white.opacity(0.9), .white.opacity(0.4)],
                                             center: .center, angle: .degrees(angle)),
                             lineWidth: 2.2)
            }
            .frame(width: rect.width, height: rect.height)
            .position(x: rect.midX, y: rect.midY)
        }
    }
}

/// The answer: what it is, the answer itself, and a few things to do with it.
private struct CircleCard: View {
    @EnvironmentObject private var circle: CircleService
    let maxHeight: CGFloat
    @State private var bodyHeight: CGFloat = 0
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            content
            if circle.phase == .answered { actions.transition(.opacity) }
        }
        .padding(18)
        .frame(width: 392, alignment: .leading)
        .glassPane(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .animation(Springs.snap, value: circle.phase)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            BlobCharacter(mood: mood, size: 17).padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                if !circle.asked.isEmpty {
                    Text(circle.asked)
                        .font(Theme.font(11, .semibold)).foregroundStyle(Theme.tertiary).lineLimit(1)
                }
                Text(headline)
                    .font(Theme.font(17, .semibold)).foregroundStyle(Theme.ink)
                    .lineLimit(2)
                    .contentTransition(.opacity)
                    .animation(.easeOut(duration: 0.15), value: headline)
            }
            Spacer(minLength: 0)
        }
    }

    private var mood: Mood {
        switch circle.phase {
        case .thinking: .busy
        case .failed: .alarmed
        default: .happy
        }
    }

    private var headline: String {
        if circle.phase == .failed { return "Couldn’t answer that" }
        if !circle.title.isEmpty { return circle.title }
        if circle.answer.isEmpty { return (circle.step ?? "Looking") + "…" }
        return "Here’s what I found"
    }

    @ViewBuilder private var content: some View {
        if let error = circle.error {
            Text(error)
                .font(Theme.font(12.5)).foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } else if !circle.answer.isEmpty {
            ScrollView(.vertical, showsIndicators: false) {
                Text(Self.markdown(circle.answer))
                    .font(Theme.font(13.5))
                    .foregroundStyle(Theme.ink.opacity(0.92))
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(GeometryReader { g in
                        Color.clear.preference(key: BodyHeightKey.self, value: g.size.height)
                    })
            }
            .onPreferenceChange(BodyHeightKey.self) { bodyHeight = $0 }
            .frame(height: min(bodyHeight, max(80, maxHeight - 130)))
        } else {
            ShimmerLines()
        }
    }

    private var actions: some View {
        HStack(spacing: 6) {
            PillButton(title: copied ? "Copied" : "Copy", symbol: copied ? "checkmark" : "doc.on.doc") {
                circle.copyAnswer()
                withAnimation(Springs.snap) { copied = true }
                Task {
                    try? await Task.sleep(for: .seconds(1.4))
                    withAnimation(Springs.snap) { copied = false }
                }
            }
            PillButton(title: "Search the web", symbol: "magnifyingglass") { circle.searchWeb() }
            PillButton(title: "Speak", symbol: "speaker.wave.2.fill") { circle.speakAnswer() }
            Spacer(minLength: 0)
        }
    }

    private static func markdown(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }
}

/// Placeholder lines with light passing over them while the answer is on its way.
private struct ShimmerLines: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { context in
            let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6
            VStack(alignment: .leading, spacing: 8) {
                ForEach([1.0, 0.86, 0.58], id: \.self) { width in
                    GeometryReader { g in
                        Capsule()
                            .fill(LinearGradient(stops: [
                                .init(color: .white.opacity(0.07), location: max(0, phase - 0.25)),
                                .init(color: .white.opacity(0.2), location: phase),
                                .init(color: .white.opacity(0.07), location: min(1, phase + 0.25)),
                            ], startPoint: .leading, endPoint: .trailing))
                            .frame(width: g.size.width * width)
                    }
                    .frame(height: 9)
                }
            }
        }
        .frame(height: 43)
    }
}

private struct CardHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private struct BodyHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
