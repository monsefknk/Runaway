import AppKit
import RunawayKit
import SwiftUI

@main
struct RunawayApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra {
            MenuView(store: delegate.store)
                .onAppear { delegate.store.menuOpen = true }
                .onDisappear { delegate.store.menuOpen = false }
        } label: {
            let store = delegate.store
            HStack(spacing: 2) {
                Image(systemName: store.hogs.isEmpty
                      ? (store.watching ? "gauge.with.dots.needle.33percent" : "gauge.with.dots.needle.0percent")
                      : "flame.fill")
                if !store.hogs.isEmpty { Text("\(store.hogs.count)") }
            }
            .accessibilityLabel(store.hogs.isEmpty ? "Nothing running hot" : "\(store.hogs.count) running hot")
        }
        .menuBarExtraStyle(.window)
    }
}

/// Command-line modes, for checking a build without the menu:
///   Runaway -list        the busiest processes over two seconds
///   Runaway -selftest    starts a busy process and checks that a 10-second rule catches it
///   Runaway -snapshot <folder>   renders the README screenshots
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let store: Store

    override init() {
        let cli = CommandLine.arguments.contains { ["-list", "-selftest", "-snapshot"].contains($0) }
        store = Store(live: !cli)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        if args.contains("-list") { CLI.list(); exit(0) }
        if args.contains("-selftest") { exit(CLI.selftest() ? 0 : 1) }
        if let i = args.firstIndex(of: "-snapshot"), i + 1 < args.count {
            Snapshots.write(to: URL(fileURLWithPath: args[i + 1]))
            exit(0)
        }
    }
}

@MainActor
enum CLI {
    static func list() {
        let sampler = Sampler()
        var watcher = Watcher()
        watcher.ingest(sampler.sample(), at: ProcessInfo.processInfo.systemUptime)
        Thread.sleep(forTimeInterval: 2)
        watcher.ingest(sampler.sample(), at: ProcessInfo.processInfo.systemUptime)
        print(Power.onBattery() ? "On battery." : "On the power adapter.")
        print("Busiest over the last 2 seconds:")
        for hog in watcher.busiest(limit: 10, above: 0.5) {
            let percent = Words.percent(hog.percent)
            let app = hog.app.map { $0 == hog.name ? "" : "  (\($0))" } ?? ""
            print(String(repeating: " ", count: max(0, 5 - percent.count)) + percent + "  \(hog.name)\(app)  pid \(hog.pid)")
        }
    }

    static func selftest() -> Bool {
        let burner = Process()
        burner.executableURL = URL(fileURLWithPath: "/usr/bin/yes")
        burner.standardOutput = FileHandle.nullDevice
        do { try burner.run() } catch {
            print("✗ couldn't start a test process: \(error.localizedDescription)")
            return false
        }
        defer { burner.terminate() }
        let sampler = Sampler()
        var watcher = Watcher(rule: Rule(percent: 50, minutes: 10.0 / 60))
        let start = ProcessInfo.processInfo.systemUptime
        while ProcessInfo.processInfo.systemUptime - start < 25 {
            watcher.ingest(sampler.sample(), at: ProcessInfo.processInfo.systemUptime)
            if let hog = watcher.takeNew().first(where: { $0.pid == burner.processIdentifier }) {
                let after = Int(ProcessInfo.processInfo.systemUptime - start)
                print("✓ flagged \(hog.name) (pid \(hog.pid)) at \(Words.percent(hog.percent)) after \(after) s with a 50%/10 s rule")
                return true
            }
            Thread.sleep(forTimeInterval: 1)
        }
        print("✗ the busy test process was never flagged")
        return false
    }
}
