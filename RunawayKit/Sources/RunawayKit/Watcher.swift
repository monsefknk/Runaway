import Foundation

/// One process at one moment.
public struct Sample: Sendable, Equatable {
    public var pid: Int32
    public var name: String
    public var path: String?
    /// CPU time used since the process started, in nanoseconds.
    public var cpu: UInt64

    public init(pid: Int32, name: String, path: String? = nil, cpu: UInt64) {
        self.pid = pid
        self.name = name
        self.path = path
        self.cpu = cpu
    }
}

/// "Tell me when a process averages `percent` of a core for `minutes`."
public struct Rule: Sendable, Equatable {
    /// Percent of one CPU core: 100 is one core flat out, 200 is two.
    public var percent: Double
    public var minutes: Double

    public init(percent: Double = 80, minutes: Double = 5) {
        self.percent = percent
        self.minutes = minutes
    }

    var seconds: TimeInterval { minutes * 60 }
}

/// A process that has been over the line for the whole window.
public struct Hog: Sendable, Equatable, Identifiable {
    public var pid: Int32
    public var name: String
    public var path: String?
    /// Average over the rule's window (or over the last interval, for the busiest list).
    public var percent: Double
    /// How long it has been running hot, counting the window that first put it over the line.
    public var seconds: TimeInterval

    public init(pid: Int32, name: String, path: String?, percent: Double, seconds: TimeInterval) {
        self.pid = pid
        self.name = name
        self.path = path
        self.percent = percent
        self.seconds = seconds
    }

    public var id: Int32 { pid }
    /// The app it belongs to, for helpers like "Google Chrome Helper (Renderer)".
    public var app: String? { Apps.bundle(forExecutable: path).map(Apps.displayName(ofBundle:)) }
}

/// Keeps a short CPU history per process and decides which ones are running away.
/// Pure logic: the app feeds it samples; tests feed it made-up ones.
public struct Watcher: Sendable {
    public var rule: Rule {
        didSet {
            guard rule != oldValue else { return }
            for pid in tracks.keys {
                tracks[pid]?.hotSince = nil
                tracks[pid]?.announced = false
            }
        }
    }

    struct Point: Sendable {
        var time: TimeInterval
        var cpu: UInt64
    }

    struct Track: Sendable {
        var name: String
        var path: String?
        var last: Point
        var history: [Point]
        var recent: Double = 0
        var average: Double?
        var hotSince: TimeInterval?
        var announced = false
    }

    var tracks: [Int32: Track] = [:]
    /// History points are kept at least this far apart, however often the app samples.
    static let spacing: TimeInterval = 10

    public init(rule: Rule = Rule()) { self.rule = rule }

    /// Feeds one round of samples taken at `time` (seconds on a monotonic clock).
    public mutating func ingest(_ samples: [Sample], at time: TimeInterval) {
        var seen = Set<Int32>()
        for s in samples {
            seen.insert(s.pid)
            let point = Point(time: time, cpu: s.cpu)
            // A new pid, or a reused one (different name, or less CPU than before), starts over.
            guard var t = tracks[s.pid], t.name == s.name, s.cpu >= t.last.cpu, time > t.last.time else {
                tracks[s.pid] = Track(name: s.name, path: s.path, last: point, history: [point])
                continue
            }
            t.recent = Self.percent(from: t.last, to: point)
            t.last = point
            if time - (t.history.last?.time ?? -.infinity) >= Self.spacing { t.history.append(point) }
            // Keep the newest point that is at least a window old, and everything after it.
            let cutoff = time - rule.seconds
            while t.history.count >= 2, t.history[1].time <= cutoff { t.history.removeFirst() }
            if let base = t.history.first, base.time <= cutoff {
                let average = Self.percent(from: base, to: point)
                t.average = average
                if average >= rule.percent {
                    if t.hotSince == nil { t.hotSince = base.time }
                } else if average < rule.percent * 0.8 {
                    // Some slack before calling it cooled down, so a hog hovering at the line doesn't flap.
                    t.hotSince = nil
                    t.announced = false
                }
            } else {
                t.average = nil
            }
            tracks[s.pid] = t
        }
        tracks = tracks.filter { seen.contains($0.key) }
    }

    static func percent(from a: Point, to b: Point) -> Double {
        let dt = b.time - a.time
        guard dt > 0 else { return 0 }
        return Double(b.cpu - a.cpu) / 1e9 / dt * 100
    }

    /// Processes over the line right now, hottest first.
    public var hogs: [Hog] {
        tracks.compactMap { pid, t -> Hog? in
            guard let since = t.hotSince, let average = t.average else { return nil }
            return Hog(pid: pid, name: t.name, path: t.path, percent: average, seconds: t.last.time - since)
        }
        .sorted { $0.percent > $1.percent }
    }

    /// The busiest processes over the last interval, for the live list.
    public func busiest(limit: Int, above: Double = 1) -> [Hog] {
        let list = tracks.compactMap { pid, t -> Hog? in
            t.recent >= above ? Hog(pid: pid, name: t.name, path: t.path, percent: t.recent, seconds: 0) : nil
        }
        return Array(list.sorted { $0.percent > $1.percent }.prefix(limit))
    }

    /// Hogs not announced yet that pass `filter`. Each is returned once, then again only after it cools down.
    public mutating func takeNew(where filter: (Hog) -> Bool = { _ in true }) -> [Hog] {
        let fresh = hogs.filter { tracks[$0.pid]?.announced == false && filter($0) }
        for hog in fresh { tracks[hog.pid]?.announced = true }
        return fresh
    }

    /// Drops a process's history, after it was quit.
    public mutating func forget(_ pid: Int32) { tracks[pid] = nil }
}
