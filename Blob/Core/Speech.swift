import AVFoundation

/// Blob's voice. When you talk to Blob it talks back, in the best voice installed on this Mac.
/// Premium and Enhanced voices sound far better; they're free in System Settings → Accessibility
/// → Spoken Content → System Voice → Manage Voices.
@MainActor
final class Speech {
    static let shared = Speech()

    private let synth = AVSpeechSynthesizer()

    /// Says the start of a reply: plain words, at most a few sentences. Only when "Speak replies" is
    /// on, unless `force` (the Speak button).
    func say(_ text: String, force: Bool = false) {
        guard force || Prefs.bool(Prefs.speakReplies) else { return }
        let words = Self.speakable(text)
        guard !words.isEmpty else { return }
        stop()
        let utterance = AVSpeechUtterance(string: words)
        utterance.voice = Self.voice
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 1.04
        utterance.prefersAssistiveTechnologySettings = false
        synth.speak(utterance)
    }

    func stop() {
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
    }

    /// The chosen voice, or the best one for the user's language.
    static var voice: AVSpeechSynthesisVoice? {
        if let id = UserDefaults.standard.string(forKey: Prefs.speechVoice), !id.isEmpty,
           let chosen = AVSpeechSynthesisVoice(identifier: id) {
            return chosen
        }
        return choices.first
    }

    /// Voices in the user's language, best first. For English, a British voice comes first:
    /// a good assistant should sound a little like a butler.
    static var choices: [AVSpeechSynthesisVoice] {
        let preferred = Locale.preferredLanguages.first ?? "en-US"
        let language = String(preferred.prefix(2))
        let voices = AVSpeechSynthesisVoice.speechVoices().filter {
            $0.language.hasPrefix(language) && !$0.voiceTraits.contains(.isNoveltyVoice)
        }
        func score(_ v: AVSpeechSynthesisVoice) -> Int {
            var s = 0
            switch v.quality {
            case .premium: s += 300
            case .enhanced: s += 200
            default: s += 100
            }
            if language == "en", v.language == "en-GB" { s += 20 }
            if v.language == preferred { s += 10 }
            return s
        }
        return voices.sorted { score($0) == score($1) ? $0.name < $1.name : score($0) > score($1) }
    }

    /// Markdown and symbols out, first few sentences in.
    static func speakable(_ text: String) -> String {
        var t = text
        for mark in ["**", "__", "`", "#", "> "] { t = t.replacingOccurrences(of: mark, with: "") }
        t = t.replacingOccurrences(of: "\n- ", with: ". ").replacingOccurrences(of: "\n* ", with: ". ")
        t = t.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        var sentences: [String] = []
        t.enumerateSubstrings(in: t.startIndex..., options: .bySentences) { sentence, _, _, stop in
            if let sentence { sentences.append(sentence) }
            if sentences.count >= 3 { stop = true }
        }
        let spoken = (sentences.isEmpty ? [t] : sentences).joined()
        return spoken.count > 420 ? String(spoken.prefix(420)) : spoken
    }
}
