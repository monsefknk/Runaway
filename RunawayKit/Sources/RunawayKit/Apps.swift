import Foundation

public enum Apps {
    /// The outermost .app bundle containing an executable, so helpers nested inside an app belong to it.
    public static func bundle(forExecutable path: String?) -> String? {
        guard let path else { return nil }
        var parts: [Substring] = []
        for component in path.split(separator: "/", omittingEmptySubsequences: false) {
            parts.append(component)
            if component.hasSuffix(".app") { return parts.joined(separator: "/") }
        }
        return nil
    }

    public static func displayName(ofBundle path: String) -> String {
        URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
    }

    /// What "Ignore" remembers: the app's name, or the process name for processes that aren't part of an app.
    public static func key(name: String, path: String?) -> String {
        bundle(forExecutable: path).map(displayName(ofBundle:)) ?? name
    }
}

public enum Words {
    public static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds / 60)
        if minutes < 1 { return "\(max(0, Int(seconds))) s" }
        if minutes < 60 { return "\(minutes) min" }
        let rest = minutes % 60
        return rest == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(rest) min"
    }

    public static func percent(_ value: Double) -> String { "\(Int(value.rounded()))%" }
}
