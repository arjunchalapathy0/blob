import SwiftUI

enum ModuleID: String, CaseIterable, Identifiable {
    case nowPlaying, ask, shelf, clipboard, calendar, timers, claude, tools, stats, camera

    var id: String { rawValue }

    var title: String {
        switch self {
        case .nowPlaying: "Now Playing"
        case .ask: "Ask"
        case .shelf: "Shelf"
        case .clipboard: "Clipboard"
        case .calendar: "Calendar"
        case .timers: "Timers"
        case .claude: "Claude Code"
        case .tools: "Tools"
        case .stats: "Stats"
        case .camera: "Mirror"
        }
    }

    var symbol: String {
        switch self {
        case .nowPlaying: "music.note"
        case .ask: "waveform"
        case .shelf: "tray"
        case .clipboard: "list.clipboard"
        case .calendar: "calendar"
        case .timers: "timer"
        case .claude: "sparkle"
        case .tools: "square.grid.2x2"
        case .stats: "gauge.with.dots.needle.33percent"
        case .camera: "camera"
        }
    }

    /// Each tab's colour: its selected tab, charts, bars and main buttons.
    var tint: Color {
        switch self {
        case .nowPlaying: Color(red: 1, green: 0.27, blue: 0.42)
        case .ask: Theme.violet
        case .shelf: Color(red: 0.2, green: 0.6, blue: 1)
        case .clipboard: Color(red: 1, green: 0.62, blue: 0.1)
        case .calendar: Color(red: 1, green: 0.3, blue: 0.28)
        case .timers: Color(red: 1, green: 0.55, blue: 0.1)
        case .claude: Color(red: 0.88, green: 0.48, blue: 0.34)
        case .tools: Color(red: 0.12, green: 0.72, blue: 0.75)
        case .stats: Color(red: 0.2, green: 0.8, blue: 0.42)
        case .camera: Color(red: 0.4, green: 0.45, blue: 1)
        }
    }

    var prefKey: String { "module.\(rawValue)" }
    var isEnabled: Bool { UserDefaults.standard.bool(forKey: prefKey) }

    static var enabled: [ModuleID] { allCases.filter(\.isEnabled) }
}
