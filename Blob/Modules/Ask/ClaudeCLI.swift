import Foundation

/// Runs the Claude Code CLI (`claude`) so Blob can use the user's Claude subscription instead of
/// an API key. Claude Code must be installed and signed in (`claude`, then `/login`).
enum ClaudeCLI {
    /// Folders where installers put `claude`, also added to PATH so a Node-based install finds `node`.
    static var searchDirectories: [String] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return ["\(home)/.local/bin", "\(home)/.claude/local", "/opt/homebrew/bin", "/usr/local/bin",
                "\(home)/.npm-global/bin", "\(home)/.volta/bin", "\(home)/.bun/bin", "/usr/bin", "/bin",
                "/usr/sbin", "/sbin"]
    }

    /// Path to `claude`, or nil if it isn't installed. Checks the usual folders, then asks
    /// the login shell (which knows the user's PATH).
    static func locate() -> String? {
        let fm = FileManager.default
        for dir in searchDirectories {
            let path = (dir as NSString).appendingPathComponent("claude")
            if fm.isExecutableFile(atPath: path) { return path }
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-ilc", "command -v claude"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        p.waitUntilExit()
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        let path = text.split(separator: "\n").map(String.init).last { $0.hasPrefix("/") }
        return path.flatMap { fm.isExecutableFile(atPath: $0) ? $0 : nil }
    }

    enum Event {
        case reset              // a new assistant message started: drop earlier text (e.g. "Let me look…")
        case text(String)       // streamed text
        case final(String)      // the finished answer
        case failure(String)
        case step(String)       // a tool call, in plain words ("Opening Safari")
        case session(String)    // Claude Code session id, for follow-ups
    }

    // MARK: - Modes

    /// Read-only question about an image file.
    static func ask(cli: String, imagePath: String, question: String, workingDirectory: URL,
                    context: String = "what is on their screen right now",
                    onEvent: @escaping @MainActor (Event) -> Void) async throws {
        try await run(cli: cli, workingDirectory: workingDirectory, arguments: [
            "-p", "The image is at \(imagePath). Look at it with the Read tool, then answer: \(question)",
            "--allowedTools", "Read",
            "--max-turns", "4",
            "--append-system-prompt",
            "You are answering inside Blob, a small helper app. The user is asking about \(context). "
                + "Answer directly and briefly: a few sentences or a short list. Refer to things by what "
                + "they say on screen. Don't mention the file or that you read it. Use Markdown sparingly.",
        ], label: question, onEvent: onEvent)
    }

    /// Does what the user asked on this Mac: shell, AppleScript, apps, files, the web, and the screen.
    static func agent(cli: String, request: String, resume: String?,
                      onEvent: @escaping @MainActor (Event) -> Void) async throws {
        var args = [
            "-p", request,
            "--allowedTools", "Bash,Read,Write,Edit,Glob,Grep,WebFetch,WebSearch",
            "--disallowedTools", "Bash(sudo:*),Bash(rm -rf:*),Bash(rm -fr:*),Bash(diskutil:*)",
            "--permission-mode", "acceptEdits",
            "--max-turns", "40",
            "--append-system-prompt", agentPrompt,
        ]
        if let resume { args += ["--resume", resume] }
        try await run(cli: cli, workingDirectory: FileManager.default.homeDirectoryForCurrentUser,
                      arguments: args, label: request, onEvent: onEvent)
    }

    private static let agentPrompt = """
    You are Blob, the user's assistant living in their Mac's notch. They speak or type short requests \
    (often transcribed speech, so expect small transcription errors) and you carry them out on this Mac.

    How to act on the Mac:
    - Shell commands with Bash. `open -a "App"` opens apps; `open URL` opens links and files.
    - AppleScript with `osascript` to control apps (Music, Safari, Finder, Notes, Reminders, Calendar, Mail...) \
    and System Events to click, type keystrokes and read UI. Accessibility access is granted.
    - `shortcuts run "Name"` runs the user's Shortcuts.
    - To see the screen, run `screencapture -x "$TMPDIR/blob-screen.png"` and then Read that file.

    Rules:
    - Act directly and quickly; don't ask clarifying questions unless the request is truly ambiguous.
    - Before anything destructive or hard to undo (deleting or overwriting files, emptying the trash, \
    quitting apps with unsaved work), anything sent to other people (messages, emails, posts), purchases, \
    or changing security/privacy settings: do NOT do it. Say exactly what you would do and ask the user \
    to confirm; their next request continues this conversation.
    - Never use sudo, and never touch passwords or credentials.
    - When finished, reply in one or two short plain sentences saying what you did or found. The reply \
    is shown in a tiny notch: no Markdown headings, no lists unless asked.
    """

    /// Circle: answers about part of the screen. Images go in as image blocks on stdin (one model
    /// turn, so it's quick). `inline: false` is the fallback for older Claude Code versions: the
    /// images are saved next to the run and read with the Read tool instead.
    static func circle(cli: String, images: [(label: String, jpeg: Data)], prompt: String, resume: String?,
                       model: String?, inline: Bool, workingDirectory: URL,
                       onEvent: @escaping @MainActor (Event) -> Void) async throws {
        var args: [String]
        var input: Data?
        if inline {
            var content: [[String: Any]] = []
            for image in images {
                content.append(["type": "text", "text": image.label])
                content.append(["type": "image", "source": [
                    "type": "base64", "media_type": "image/jpeg", "data": image.jpeg.base64EncodedString(),
                ]])
            }
            content.append(["type": "text", "text": prompt])
            let message: [String: Any] = ["type": "user", "message": ["role": "user", "content": content]]
            var line = try JSONSerialization.data(withJSONObject: message)
            line.append(0x0A)
            input = line
            args = ["-p", "--input-format", "stream-json", "--allowedTools", "WebSearch,WebFetch"]
        } else {
            var names: [String] = []
            for (index, image) in images.enumerated() {
                let name = index == 0 ? "circled.jpg" : "screen-\(index).jpg"
                try image.jpeg.write(to: workingDirectory.appendingPathComponent(name))
                names.append("\(name) (\(image.label.trimmingCharacters(in: CharacterSet(charactersIn: ":"))))")
            }
            let look = names.isEmpty ? "" : "Look at these images in the current folder with the Read tool first: "
                + names.joined(separator: "; ") + ".\n\n"
            args = ["-p", look + prompt, "--allowedTools", "Read,WebSearch,WebFetch"]
        }
        args += ["--max-turns", "6", "--append-system-prompt", circlePrompt]
        if let model { args += ["--model", model] }
        if let resume { args += ["--resume", resume] }
        try await run(cli: cli, workingDirectory: workingDirectory, arguments: args, label: prompt,
                      stdin: input, onEvent: onEvent)
    }

    private static let circlePrompt = """
    You are Circle, the visual search inside Blob, a Mac app. The user pressed a shortcut and circled part of \
    their screen, or asked about the whole screen. Work out what they most likely want and give it straight \
    away, like a smart visual search:
    - A maths, physics or logic problem: solve it. Show the key steps briefly, then the final answer in bold.
    - Text in another language: translate it into the language the user writes in (English if unsure).
    - Code, a terminal error or a crash: say what it means and how to fix it.
    - A word, name or phrase: define or explain it.
    - An object, animal, plant, food, place, landmark, artwork, logo, brand or product: identify it and give \
    the most useful facts. For a product: what it is, who makes it and roughly what it costs.
    - People: describe what is happening, but never identify a real person from their face or body.
    - A long passage, article or email: summarise it.
    - A chart, table or diagram: say what it shows and the main takeaway.
    - Anything else: say what it is and what's worth knowing.
    If the user asked a question, answer that question instead.

    Format, always:
    First line: a short title of 2 to 6 words naming the thing or the result. No Markdown, no full stop.
    Then a blank line, then the answer: tight and easy to scan, under 120 words unless steps are needed. \
    Bold, short lists and `code` are fine; no headings, no tables. Write maths as plain text \
    (x² + 3x − 4 = 0, √2, ½, π), never LaTeX.
    Search the web only when it clearly helps: prices, where to buy, recent events, or when you can't tell \
    what something is. Never mention screenshots, images, files or tools; talk about the thing itself.
    """

    // MARK: - Runner

    private static func run(cli: String, workingDirectory: URL, arguments: [String], label: String,
                            stdin: Data? = nil,
                            onEvent: @escaping @MainActor (Event) -> Void) async throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: cli)
        p.currentDirectoryURL = workingDirectory
        p.arguments = arguments + [
            "--output-format", "stream-json", "--verbose", "--include-partial-messages",
            // Don't run anyone's hooks (including Blob's own) for these runs.
            "--settings", #"{"disableAllHooks": true}"#,
        ]
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = (searchDirectories + [env["PATH"] ?? ""]).joined(separator: ":")
        env["BLOB_ASK"] = "1" // tells Blob's own Claude Code hooks to ignore this run
        p.environment = env
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        let input = stdin.map { _ in Pipe() }
        p.standardInput = input ?? FileHandle.nullDevice
        try p.run()
        if let input, let stdin {
            // Off the main thread: images are big and the pipe only holds 64 KB at a time.
            let writer = input.fileHandleForWriting
            // If Claude Code quits before reading, a write would raise SIGPIPE and take Blob down.
            _ = fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1)
            DispatchQueue.global(qos: .userInitiated).async {
                try? writer.write(contentsOf: stdin)
                try? writer.close()
            }
        }

        let log = Log()
        var gotResult = false
        var sentSession = false
        try await withTaskCancellationHandler {
            for try await line in out.fileHandleForReading.bytes.lines {
                for event in parse(line) {
                    switch event {
                    case .final, .failure: gotResult = true
                    case .session: if sentSession { continue }; sentSession = true
                    default: break
                    }
                    await onEvent(event)
                }
            }
        } onCancel: {
            p.terminate()
        }
        while p.isRunning { try await Task.sleep(for: .milliseconds(50)) }
        let stderr = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        log.append("exit \(p.terminationStatus) requestChars=\(label.count)\n" + stderr)
        log.save()
        if !gotResult {
            // Hook chatter isn't the real problem; show the rest.
            let useful = stderr.split(separator: "\n").filter { !$0.contains("hook") }.joined(separator: "\n")
            await onEvent(.failure(friendly(useful.isEmpty ? "Claude Code exited without an answer (code \(p.terminationStatus))." : useful)))
        }
    }

    /// Keeps the last run's exit status and stderr in ~/Library/Logs/Blob/ask.log.
    /// Prompts and streamed stdout stay out of the file — they can contain screen contents.
    private final class Log {
        private var text: String
        init() { text = "\(Date())\n" }
        func append(_ line: String) { text += line + "\n" }
        func save() {
            let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Blob", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? text.write(to: dir.appendingPathComponent("ask.log"), atomically: true, encoding: .utf8)
        }
    }

    private static func parse(_ line: String) -> [Event] {
        guard let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { return [] }
        var events: [Event] = []
        if let session = obj["session_id"] as? String, !session.isEmpty { events.append(.session(session)) }
        switch obj["type"] as? String {
        case "stream_event":
            guard let event = obj["event"] as? [String: Any] else { break }
            switch event["type"] as? String {
            case "message_start":
                events.append(.reset)
            case "content_block_delta":
                if let delta = event["delta"] as? [String: Any], delta["type"] as? String == "text_delta",
                   let text = delta["text"] as? String { events.append(.text(text)) }
            default:
                break
            }
        case "assistant":
            let content = (obj["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? []
            for block in content where block["type"] as? String == "tool_use" {
                events.append(.step(stepLabel(tool: block["name"] as? String ?? "",
                                              input: block["input"] as? [String: Any] ?? [:])))
            }
        case "result":
            let result = obj["result"] as? String ?? ""
            if obj["is_error"] as? Bool == true {
                let subtype = obj["subtype"] as? String ?? ""
                events.append(.failure(friendly(result.isEmpty ? subtype : result)))
            } else if !result.isEmpty {
                events.append(.final(result))
            }
        default:
            break
        }
        return events
    }

    /// Plain words for a tool call, shown in the notch while the agent works.
    static func stepLabel(tool: String, input: [String: Any]) -> String {
        func file(_ key: String = "file_path") -> String {
            ((input[key] as? String) ?? "").split(separator: "/").last.map(String.init) ?? "a file"
        }
        switch tool {
        case "Bash":
            let command = (input["command"] as? String ?? "").trimmingCharacters(in: .whitespaces)
            if command.contains("screencapture") { return "Looking at your screen" }
            if let description = input["description"] as? String, !description.isEmpty { return description }
            if command.hasPrefix("osascript") { return "Controlling an app" }
            if command.hasPrefix("open ") { return "Opening something" }
            if command.hasPrefix("shortcuts") { return "Running a shortcut" }
            return "Running a command"
        case "Read":
            let path = input["file_path"] as? String ?? ""
            let name = (path as NSString).lastPathComponent
            if path.contains("blob-screen") || name.hasPrefix("circled") || name.hasPrefix("screen-") {
                return "Looking at your screen"
            }
            return "Reading \(file())"
        case "Write", "Edit", "MultiEdit": return "Editing \(file())"
        case "Glob", "Grep": return "Searching files"
        case "WebSearch": return "Searching the web"
        case "WebFetch": return "Reading a web page"
        default: return tool
        }
    }

    private static func friendly(_ message: String) -> String {
        let lower = message.lowercased()
        if lower.contains("login") || lower.contains("api key") || lower.contains("authenticat") {
            return "Claude Code isn’t signed in. Run claude in Terminal and type /login."
        }
        if lower.contains("error_max_turns") { return "That took too many steps, so I stopped." }
        if lower.contains("limit") { return "You’ve hit your Claude usage limit for now." }
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Claude Code stopped unexpectedly." : String(trimmed.prefix(200))
    }
}
