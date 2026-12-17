import AppKit
import Observation
import RunawayKit
import ServiceManagement
import os

enum WatchMode: String, CaseIterable {
    case battery, always
}

@MainActor @Observable
final class Store {
    private(set) var hogs: [Hog] = []
    private(set) var busiest: [Hog] = []
    private(set) var onBattery = false
    /// Processes already asked to quit once: the next click forces it.
    private(set) var asked: Set<Int32> = []
    private(set) var ignored: [String]

    var percent: Double { didSet { save(); applyRule() } }
    var minutes: Double { didSet { save(); applyRule() } }
    var mode: WatchMode { didSet { save(); tick() } }
    var ignoreFrontmost: Bool { didSet { save(); tick() } }
    var menuOpen = false {
        didSet {
            if menuOpen { tick() } else { schedule() }
        }
    }

    var watching: Bool { mode == .always || onBattery }

    @ObservationIgnored private var watcher: Watcher
    @ObservationIgnored private let sampler = Sampler()
    @ObservationIgnored private let notifier = Notifier()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private let log = Logger(subsystem: "dev.portfolio.runaway", category: "watch")
    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private var live = true

    init(live: Bool) {
        let stored = UserDefaults.standard
        let percent = stored.object(forKey: "percent") as? Double ?? 80
        let minutes = stored.object(forKey: "minutes") as? Double ?? 5
        self.percent = percent
        self.minutes = minutes
        mode = WatchMode(rawValue: stored.string(forKey: "mode") ?? "") ?? .battery
        ignoreFrontmost = stored.object(forKey: "ignoreFrontmost") as? Bool ?? true
        ignored = stored.stringArray(forKey: "ignored") ?? []
        watcher = Watcher(rule: Rule(percent: percent, minutes: minutes))
        guard live else { return }
        notifier.setUp()
        notifier.onAction = { [weak self] action, pid, key in
            switch action {
            case "quit": self?.quit(pid)
            case "ignore": self?.ignore(key)
            default: break
            }
        }
        tick()
    }

    /// For the README screenshots.
    init(preview hogs: [Hog], busiest: [Hog], onBattery: Bool) {
        percent = 80
        minutes = 5
        mode = .battery
        ignoreFrontmost = true
        ignored = []
        watcher = Watcher()
        self.hogs = hogs
        self.busiest = busiest
        self.onBattery = onBattery
        live = false
    }

    func tick() {
        guard live else { return }
        onBattery = Power.onBattery()
        let samples = sampler.sample()
        watcher.ingest(samples, at: ProcessInfo.processInfo.systemUptime)
        let skip = excludedKeys()
        let me = getpid()
        let counts = { (h: Hog) in h.pid != me && !skip.contains(Apps.key(name: h.name, path: h.path)) }
        hogs = watching ? watcher.hogs.filter(counts) : []
        busiest = watcher.busiest(limit: 6, above: 2).filter { $0.pid != me }
        if watching {
            for hog in watcher.takeNew(where: counts) {
                log.notice("Running hot: \(hog.name, privacy: .public) at \(Int(hog.percent))% for \(Int(hog.seconds)) s")
                notifier.post(hog, onBattery: onBattery)
            }
        }
        asked.formIntersection(samples.map(\.pid))
        schedule()
    }

    /// Every 2 s while the menu is open, 15 s while watching, and once a minute while paused on the adapter
    /// (still sampling, so a process that was already hot is caught as soon as you unplug).
    private func schedule() {
        let interval: TimeInterval = menuOpen ? 2 : (watching ? 15 : 60)
        guard timer?.timeInterval != interval else { return }
        timer?.invalidate()
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        timer.tolerance = interval / 4
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func excludedKeys() -> Set<String> {
        var keys = Set(ignored)
        if ignoreFrontmost, let front = NSWorkspace.shared.frontmostApplication?.bundleURL?.path {
            keys.insert(Apps.displayName(ofBundle: front))
        }
        return keys
    }

    private func applyRule() {
        watcher.rule = Rule(percent: percent, minutes: minutes)
        tick()
    }

    private func save() {
        defaults.set(percent, forKey: "percent")
        defaults.set(minutes, forKey: "minutes")
        defaults.set(mode.rawValue, forKey: "mode")
        defaults.set(ignoreFrontmost, forKey: "ignoreFrontmost")
    }

    // MARK: Actions

    /// Asks politely first (like ⌘Q, so apps can save); a second click forces it.
    func quit(_ pid: Int32) {
        let force = asked.contains(pid)
        if let app = NSRunningApplication(processIdentifier: pid) {
            _ = force ? app.forceTerminate() : app.terminate()
        } else {
            kill(pid, force ? SIGKILL : SIGTERM)
        }
        asked.insert(pid)
        if force { watcher.forget(pid) }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            self?.tick()
        }
    }

    func ignore(_ hog: Hog) { ignore(Apps.key(name: hog.name, path: hog.path)) }

    func ignore(_ key: String) {
        guard !key.isEmpty, !ignored.contains(key) else { return }
        ignored.append(key)
        defaults.set(ignored, forKey: "ignored")
        tick()
    }

    func clearIgnored() {
        ignored = []
        defaults.removeObject(forKey: "ignored")
        tick()
    }

    var opensAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do { try newValue ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() }
            catch { log.error("Open at login: \(error.localizedDescription, privacy: .public)") }
        }
    }

    /// Icon for a process: its app's icon, or the executable's.
    static func icon(for hog: Hog) -> NSImage {
        if let app = Apps.bundle(forExecutable: hog.path) { return NSWorkspace.shared.icon(forFile: app) }
        if let path = hog.path { return NSWorkspace.shared.icon(forFile: path) }
        return NSWorkspace.shared.icon(for: .unixExecutable)
    }
}
