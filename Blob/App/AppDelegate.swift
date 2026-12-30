import AppKit
import Combine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let services = Services.shared
    private var controllers: [NotchWindowController] = []
    private var bag = Set<AnyCancellable>()
    private var lastLayoutPrefs: [Bool] = []
    private let toggleKey = HotKey()
    private let circleKey = HotKey()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        services.start()
        let firstLaunch = UserDefaults.standard.string(forKey: "lastLaunchedVersion") == nil
        if firstLaunch { UserDefaults.standard.set(true, forKey: Prefs.welcomePending) }
        rebuild()
        announceUpdateIfNeeded()
        AppIconChoice.applyAtLaunch()
        welcomeIfPending()
        openTabIfAsked()

        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .debounce(for: .milliseconds(400), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.rebuild() }
            .store(in: &bag)

        NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .debounce(for: .milliseconds(150), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.preferencesChanged() }
            .store(in: &bag)

        lastLayoutPrefs = layoutPrefs
        toggleKey.onPressed = { [weak self] in self?.toggleFromHotkey() }
        circleKey.onPressed = { [weak self] in self?.services.circle.toggle() }
        applyHotKeys()
    }

    func applicationWillTerminate(_ notification: Notification) {
        services.tools.releaseCaffeinate()
        services.nowPlaying.stop()
    }

    /// Shows "Updated to x.y.z" in the notch the first time a new version launches.
    private func announceUpdateIfNeeded() {
        let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let key = "lastLaunchedVersion"
        let previous = UserDefaults.standard.string(forKey: key)
        UserDefaults.standard.set(current, forKey: key)
        guard let previous, previous != current else { return }
        Task {
            try? await Task.sleep(for: .seconds(1))
            services.notices.message("sparkles", "Updated to \(current)", duration: 4)
        }
    }

    /// A new copy opens the notch by itself and says hello, so there's something to see.
    private func welcomeIfPending() {
        guard Prefs.bool(Prefs.welcomePending) else { return }
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            controllers.first?.vm.open()
        }
    }

    /// `Blob.app --args -openTab stats` opens the notch on that tab and keeps it open, for screenshots.
    private func openTabIfAsked() {
        guard let name = UserDefaults.standard.string(forKey: "openTab"), let tab = ModuleID(rawValue: name) else { return }
        UserDefaults.standard.set(false, forKey: Prefs.welcomePending)
        Task {
            try? await Task.sleep(for: .seconds(1))
            controllers.first?.vm.toggleFromHotkey()
            controllers.first?.vm.select(tab)
        }
    }

    private var layoutPrefs: [Bool] { [Prefs.bool(Prefs.allDisplays)] }

    private func applyHotKeys() {
        toggleKey.register(Prefs.bool(Prefs.toggleHotkey) ? .toggleNotch : nil)
        circleKey.register(CircleShortcut.current.combo)
    }

    private func toggleFromHotkey() {
        if controllers.contains(where: { $0.vm.phase == .open }) {
            controllers.forEach { $0.vm.close() }
            return
        }
        let point = NSEvent.mouseLocation
        let target = controllers.first { $0.vm.screen.frame.contains(point) } ?? controllers.first
        target?.vm.toggleFromHotkey()
    }

    private func preferencesChanged() {
        controllers.forEach { $0.applyPreferences() }
        applyHotKeys()
        if layoutPrefs != lastLayoutPrefs {
            lastLayoutPrefs = layoutPrefs
            rebuild()
        }
    }

    private func rebuild() {
        controllers.forEach { $0.teardown() }
        let screens: [NSScreen]
        if Prefs.bool(Prefs.allDisplays) {
            screens = NSScreen.screens
        } else {
            screens = NotchGeometry.preferredScreen.map { [$0] } ?? []
        }
        controllers = screens.map { NotchWindowController(screen: $0, services: services) }
    }
}
