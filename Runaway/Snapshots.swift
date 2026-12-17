import AppKit
import RunawayKit
import SwiftUI

/// Renders the README screenshots from made-up processes.
@MainActor
enum Snapshots {
    static func write(to folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let helper = "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Versions/A/Helpers/"
            + "Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer)"
        let chrome = Hog(pid: 4211, name: "Google Chrome Helper (Renderer)", path: helper, percent: 142, seconds: 8 * 60 + 20)
        let node = Hog(pid: 977, name: "node", path: "/usr/local/bin/node", percent: 99, seconds: 6 * 60 + 5)
        let xcode = Hog(pid: 612, name: "Xcode", path: "/Applications/Xcode.app/Contents/MacOS/Xcode", percent: 23, seconds: 0)
        let safari = Hog(pid: 640, name: "Safari", path: "/Applications/Safari.app/Contents/MacOS/Safari", percent: 6, seconds: 0)
        let music = Hog(pid: 702, name: "Music", path: "/System/Applications/Music.app/Contents/MacOS/Music", percent: 3, seconds: 0)

        let hot = Store(preview: [chrome, node], busiest: [Hog(pid: 4211, name: chrome.name, path: helper, percent: 141, seconds: 0),
                                                           Hog(pid: 977, name: "node", path: node.path, percent: 98, seconds: 0), xcode, safari],
                        onBattery: true)
        let calm = Store(preview: [], busiest: [Hog(pid: 612, name: "Xcode", path: xcode.path, percent: 12, seconds: 0), safari, music],
                         onBattery: true)
        for dark in [false, true] {
            write(MenuView(store: hot), dark: dark, to: folder.appendingPathComponent("hot-\(dark ? "dark" : "light").png"))
            write(MenuView(store: calm), dark: dark, to: folder.appendingPathComponent("calm-\(dark ? "dark" : "light").png"))
        }
    }

    private static func write(_ view: some View, dark: Bool, to url: URL) {
        let wrapped = view.background(dark ? Color(white: 0.16) : Color(white: 0.96)).clipShape(RoundedRectangle(cornerRadius: 12))
        let host = NSHostingView(rootView: wrapped)
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let size = host.fittingSize
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.backgroundColor = .clear
        window.isOpaque = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = size
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
