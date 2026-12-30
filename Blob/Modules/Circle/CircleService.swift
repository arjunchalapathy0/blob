import AppKit
import Combine
import SwiftUI

/// Which Claude model answers Circle. Quicker feels more like a search; smarter solves harder things.
enum CircleModel: String, CaseIterable, Identifiable {
    case fast, balanced, best

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fast: "Fastest (Haiku)"
        case .balanced: "Balanced (Sonnet)"
        case .best: "Smartest (Opus)"
        }
    }

    /// The alias Claude Code understands.
    var cliName: String {
        switch self {
        case .fast: "haiku"
        case .balanced: "sonnet"
        case .best: "opus"
        }
    }

    static var current: CircleModel {
        CircleModel(rawValue: UserDefaults.standard.string(forKey: Prefs.circleModel) ?? "") ?? .balanced
    }
}

/// Circle: press the shortcut, the screen freezes, circle anything (or tap a line of text, or just
/// ask), and Claude says what it is, solves it or translates it. Answers come from Claude Code, so
/// they use the user's Claude subscription, never an API key.
@MainActor
final class CircleService: ObservableObject {
    enum Phase: Equatable { case hidden, selecting, thinking, answered, failed }

    @Published private(set) var phase: Phase = .hidden
    /// True for the moment the overlay animates away.
    @Published private(set) var closing = false
    /// The frozen screen, full resolution.
    @Published private(set) var image: CGImage?
    /// A small copy of it, blurred behind the frozen screen.
    @Published private(set) var backdrop: CGImage?
    /// What was circled, in the unit square with a top-left origin. Nil means the whole screen.
    @Published private(set) var selection: CGRect?
    @Published private(set) var textLines: [CGRect] = []
    @Published private(set) var asked = ""
    @Published private(set) var title = ""
    @Published private(set) var answer = ""
    @Published private(set) var step: String?
    @Published private(set) var error: String?
    @Published var draft = ""

    private let notices: NoticeCenter
    private weak var ask: AskService?
    private weak var agent: AgentService?
    private var panel: CirclePanel?
    private var keyMonitor: Any?
    private var task: Task<Void, Never>?
    private var sessionID: String?
    private var starting = false
    private var raw = ""

    init(notices: NoticeCenter, ask: AskService, agent: AgentService) {
        self.notices = notices
        self.ask = ask
        self.agent = agent
    }

    var isVisible: Bool { phase != .hidden }
    var isBusy: Bool { phase == .thinking }
    /// The answer card is showing.
    var showsCard: Bool { phase == .thinking || phase == .answered || phase == .failed }

    // MARK: - Show and hide

    func toggle() {
        if phase == .hidden { start() } else { dismiss() }
    }

    func start() {
        guard phase == .hidden, !starting else { return }
        guard CGPreflightScreenCaptureAccess() else {
            ask?.requestScreenAccess()
            notices.message("rectangle.dashed", "Allow Screen Recording, then try again", duration: 3)
            return
        }
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main
        else { return }
        starting = true
        Speech.shared.stop()
        Task {
            defer { starting = false }
            do {
                let shot = try await CircleCapture.screen(screen)
                reset()
                image = shot
                backdrop = CircleCapture.scaled(shot, maxEdge: 480)
                phase = .selecting
                showWindow(on: screen)
                agent?.voiceTarget = { [weak self] text in self?.heard(text) }
                let lines = await CircleCapture.textLines(in: shot)
                if image === shot { textLines = lines }
            } catch {
                notices.message("exclamationmark.triangle", "Couldn’t see the screen", duration: 2.5)
            }
        }
    }

    func dismiss() {
        guard phase != .hidden, !closing else { return }
        task?.cancel()
        task = nil
        Speech.shared.stop()
        agent?.voiceTarget = nil
        closing = true
        Task {
            try? await Task.sleep(for: .milliseconds(240))
            hideWindow()
            reset()
            phase = .hidden
            closing = false
        }
    }

    private func reset() {
        task?.cancel()
        task = nil
        image = nil
        backdrop = nil
        selection = nil
        textLines = []
        asked = ""
        title = ""
        answer = ""
        step = nil
        error = nil
        draft = ""
        sessionID = nil
        raw = ""
    }

    private func showWindow(on screen: NSScreen) {
        hideWindow()
        let panel = CirclePanel(screen: screen)
        let host = NSHostingView(rootView: CircleView().withServices(Services.shared))
        host.frame = NSRect(origin: .zero, size: screen.frame.size)
        host.autoresizingMask = [.width, .height]
        panel.contentView = host
        panel.setFrame(screen.frame, display: true)
        panel.makeKeyAndOrderFront(nil)
        self.panel = panel
        // Esc closes, even while the text field has focus.
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53 else { return event }
            MainActor.assumeIsolated { self?.dismiss() }
            return nil
        }
    }

    private func hideWindow() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel = nil
    }

    // MARK: - Choosing what to ask about

    /// Drawing again starts over.
    func beginDrawing() {
        guard phase != .selecting || selection != nil else { return }
        task?.cancel()
        task = nil
        Speech.shared.stop()
        selection = nil
        sessionID = nil
        raw = ""
        title = ""
        answer = ""
        error = nil
        step = nil
        phase = .selecting
    }

    /// The stop button: keeps whatever has arrived, or goes back to circling.
    func stop() {
        task?.cancel()
        task = nil
        step = nil
        if title.isEmpty, answer.isEmpty {
            selection = nil
            phase = .selecting
        } else {
            phase = .answered
        }
    }

    /// A circle or scribble: ask about its bounding box.
    func select(_ unit: CGRect) {
        selection = unit
        askNew(question: nil, voice: false)
    }

    /// A tap: the line of text under it, or the area around it.
    func tap(at point: CGPoint, aspect: CGFloat) {
        if let line = textLines.first(where: { $0.insetBy(dx: -0.004, dy: -0.004).contains(point) }) {
            select(line.insetBy(dx: -0.008, dy: -0.006 * aspect).intersection(CGRect(x: 0, y: 0, width: 1, height: 1)))
        } else {
            let w: CGFloat = 0.16, h: CGFloat = 0.16 * aspect
            let box = CGRect(x: point.x - w / 2, y: point.y - h / 2, width: w, height: h)
            select(box.intersection(CGRect(x: 0, y: 0, width: 1, height: 1)))
        }
    }

    /// The text field: a question about what's circled (or the whole screen), or a follow-up.
    func submit() {
        let question = draft
        draft = ""
        send(question, voice: false)
    }

    /// Hold right ⌥ while Circle is open and the words land here.
    private func heard(_ text: String) {
        send(text, voice: true)
    }

    private func send(_ text: String, voice: Bool) {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, phase != .hidden else { return }
        if phase == .answered, sessionID != nil {
            followUp(question, voice: voice)
        } else {
            askNew(question: question, voice: voice)
        }
    }

    // MARK: - Asking Claude

    private func askNew(question: String?, voice: Bool) {
        guard let image else { return }
        task?.cancel()
        sessionID = nil
        prepare(asking: question ?? "")
        let region = selection.map { CircleCapture.pixels($0, in: image) }
        task = Task { [weak self] in
            let encoded = await Task.detached(priority: .userInitiated) { () -> (Data?, Data?) in
                if let region {
                    return (CircleCapture.jpeg(image, crop: region, minEdge: 640, maxEdge: 1568, quality: 0.9),
                            CircleCapture.jpeg(image, maxEdge: 1280, quality: 0.72))
                }
                return (CircleCapture.jpeg(image, maxEdge: 1568, quality: 0.85), nil)
            }.value
            guard let self, !Task.isCancelled else { return }
            guard let main = encoded.0 else { return self.fail("Couldn’t read that part of the screen.") }
            var images = [(label: region == nil ? "The user's whole screen:" : "The part of the screen the user circled:",
                           jpeg: main)]
            if let context = encoded.1 { images.append((label: "Their whole screen, for context only:", jpeg: context)) }
            let prompt: String
            if let question {
                prompt = region == nil ? question : "About what they circled: \(question)"
            } else {
                prompt = "The user circled this. Work out what they want to know and answer."
            }
            await self.runClaude(images: images, prompt: prompt, resume: nil, voice: voice)
        }
    }

    private func followUp(_ question: String, voice: Bool) {
        task?.cancel()
        let resume = sessionID
        prepare(asking: question)
        task = Task { [weak self] in
            await self?.runClaude(images: [], prompt: question, resume: resume, voice: voice)
        }
    }

    private func prepare(asking question: String) {
        Speech.shared.stop()
        asked = question
        raw = ""
        title = ""
        answer = ""
        error = nil
        step = nil
        phase = .thinking
    }

    private func runClaude(images: [(label: String, jpeg: Data)], prompt: String, resume: String?, voice: Bool) async {
        guard let cli = await claudePath() else {
            return fail("Circle uses Claude Code with your Claude plan. Install it from claude.com/claude-code, then run claude in Terminal and type /login.")
        }
        var failure = await stream(cli: cli, images: images, prompt: prompt, resume: resume, inline: true)
        guard !Task.isCancelled else { return }
        // Older Claude Code versions can't take images on stdin; save them and let it read the files.
        if raw.isEmpty, let message = failure, Self.worthRetrying(message) {
            failure = await stream(cli: cli, images: images, prompt: prompt, resume: resume, inline: false)
            Self.clearWorkFolder()
            guard !Task.isCancelled else { return }
        }
        step = nil
        if raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            fail(failure ?? "No answer came back. Try again.")
        } else {
            phase = .answered
            if voice { Speech.shared.say(title.isEmpty ? answer : "\(title). \(answer)") }
        }
    }

    private func stream(cli: String, images: [(label: String, jpeg: Data)], prompt: String, resume: String?,
                        inline: Bool) async -> String? {
        var failure: String?
        do {
            try await ClaudeCLI.circle(cli: cli, images: images, prompt: prompt, resume: resume,
                                       model: CircleModel.current.cliName, inline: inline,
                                       workingDirectory: Self.workFolder) { [weak self] event in
                guard let self else { return }
                switch event {
                case .reset: self.raw = ""
                case .text(let text): self.raw += text; self.show()
                case .final(let text): self.raw = text; self.show()
                case .failure(let message): failure = message
                case .step(let label): self.step = label
                case .session(let id): self.sessionID = id
                }
            }
        } catch is CancellationError {
        } catch {
            failure = error.localizedDescription
        }
        return failure
    }

    /// The first line is the title; the rest is the answer.
    private func show() {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let newline = text.firstIndex(of: "\n") else {
            if text.count <= 60 { title = Self.titleLine(text); answer = "" } else { title = ""; answer = text }
            return
        }
        let first = String(text[..<newline])
        if first.count <= 60 {
            title = Self.titleLine(first)
            answer = text[newline...].trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            title = ""
            answer = text
        }
    }

    private func fail(_ message: String) {
        step = nil
        error = message
        phase = .failed
    }

    private func claudePath() async -> String? {
        if let path = ask?.cliPath { return path }
        return await Task.detached(priority: .userInitiated) { ClaudeCLI.locate() }.value
    }

    private static func titleLine(_ line: String) -> String {
        var t = line.trimmingCharacters(in: CharacterSet(charactersIn: "#*_`").union(.whitespaces))
        if t.hasSuffix(".") { t.removeLast() }
        return t
    }

    private static func worthRetrying(_ message: String) -> Bool {
        let lower = message.lowercased()
        return !(lower.contains("signed in") || lower.contains("usage limit") || lower.contains("too many steps"))
    }

    /// Claude Code keeps sessions per folder, so follow-ups need the same one every time.
    private static var workFolder: URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Blob/Circle", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func clearWorkFolder() {
        let fm = FileManager.default
        for file in (try? fm.contentsOfDirectory(at: workFolder, includingPropertiesForKeys: nil)) ?? []
        where file.pathExtension == "jpg" {
            try? fm.removeItem(at: file)
        }
    }

    // MARK: - Actions on the answer

    var answerText: String { title.isEmpty ? answer : "\(title)\n\n\(answer)" }

    func copyAnswer() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(answerText, forType: .string)
    }

    /// Opens a web search for what Circle found, and gets out of the way.
    func searchWeb() {
        let query = title.isEmpty ? asked : title
        guard !query.isEmpty, let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://www.google.com/search?q=\(encoded)") else { return }
        NSWorkspace.shared.open(url)
        dismiss()
    }

    func speakAnswer() {
        Speech.shared.say(title.isEmpty ? answer : "\(title). \(answer)", force: true)
    }
}

/// Full-screen, borderless and above everything, including full-screen apps and the menu bar.
/// It takes the keyboard without activating Blob, so the app underneath stays frontmost.
final class CirclePanel: NSPanel {
    convenience init(screen: NSScreen) {
        self.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                  backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isMovable = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        acceptsMouseMovedEvents = true
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
