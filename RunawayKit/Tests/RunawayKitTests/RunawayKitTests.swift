import XCTest
@testable import RunawayKit

/// Simulated processes: each step adds `percent` of `step` seconds of CPU time.
struct Sim {
    var time: TimeInterval = 1000
    var cpu: [Int32: UInt64] = [:]

    mutating func step(_ watcher: inout Watcher, seconds step: TimeInterval = 15, _ load: [Int32: Double], names: [Int32: String] = [:]) {
        time += step
        var samples: [Sample] = []
        for (pid, percent) in load {
            cpu[pid, default: 0] += UInt64(percent / 100 * step * 1e9)
            samples.append(Sample(pid: pid, name: names[pid] ?? "p\(pid)", cpu: cpu[pid]!))
        }
        watcher.ingest(samples, at: time)
    }

    mutating func run(_ watcher: inout Watcher, minutes: Double, _ load: [Int32: Double]) {
        for _ in 0..<Int(minutes * 4) { step(&watcher, load) }
    }
}

final class WatcherTests: XCTestCase {
    func testFlagsOnlyAfterAWholeWindowOverTheLine() {
        var w = Watcher(rule: Rule(percent: 80, minutes: 5))
        var sim = Sim()
        sim.step(&w, [1: 95, 2: 10])
        sim.run(&w, minutes: 4.5, [1: 95, 2: 10])
        XCTAssertEqual(w.hogs, [], "not watched for 5 minutes yet")
        sim.run(&w, minutes: 1, [1: 95, 2: 10])
        XCTAssertEqual(w.hogs.map(\.pid), [1])
        XCTAssertEqual(w.hogs[0].percent, 95, accuracy: 0.5)
        XCTAssertGreaterThanOrEqual(w.hogs[0].seconds, 300)
    }

    func testShortBurstsDontCount() {
        var w = Watcher(rule: Rule(percent: 80, minutes: 5))
        var sim = Sim()
        sim.step(&w, [1: 0])
        for _ in 0..<4 {
            sim.run(&w, minutes: 2, [1: 100])
            sim.run(&w, minutes: 3, [1: 5])
        }
        XCTAssertEqual(w.hogs, [], "two busy minutes in every five is a burst, not a runaway")
    }

    func testCountsMoreThanOneCore() {
        var w = Watcher(rule: Rule(percent: 150, minutes: 2))
        var sim = Sim()
        sim.step(&w, [1: 0])
        sim.run(&w, minutes: 3, [1: 380])
        XCTAssertEqual(w.hogs.first?.percent ?? 0, 380, accuracy: 1)
    }

    func testStaysHotUntilItReallyCools() {
        var w = Watcher(rule: Rule(percent: 80, minutes: 2))
        var sim = Sim()
        sim.step(&w, [1: 0])
        sim.run(&w, minutes: 3, [1: 100])
        XCTAssertEqual(w.hogs.count, 1)
        sim.run(&w, minutes: 3, [1: 70])
        XCTAssertEqual(w.hogs.count, 1, "70% is within the slack below 80%")
        sim.run(&w, minutes: 3, [1: 10])
        XCTAssertEqual(w.hogs, [])
    }

    func testAnnouncesOnceUntilItCoolsDown() {
        var w = Watcher(rule: Rule(percent: 80, minutes: 2))
        var sim = Sim()
        sim.step(&w, [1: 0])
        sim.run(&w, minutes: 3, [1: 100])
        XCTAssertEqual(w.takeNew().map(\.pid), [1])
        sim.run(&w, minutes: 1, [1: 100])
        XCTAssertEqual(w.takeNew(), [])
        sim.run(&w, minutes: 3, [1: 0])
        sim.run(&w, minutes: 3, [1: 100])
        XCTAssertEqual(w.takeNew().map(\.pid), [1], "a new episode is announced again")
    }

    func testFilteredHogsWaitTheirTurn() {
        var w = Watcher(rule: Rule(percent: 80, minutes: 2))
        var sim = Sim()
        sim.step(&w, [1: 0])
        sim.run(&w, minutes: 3, [1: 100])
        XCTAssertEqual(w.takeNew { _ in false }, [], "e.g. the app in front")
        XCTAssertEqual(w.takeNew().map(\.pid), [1], "announced once it's no longer excluded")
    }

    func testReusedPidsStartOver() {
        var w = Watcher(rule: Rule(percent: 80, minutes: 2))
        var sim = Sim()
        sim.step(&w, [1: 0])
        sim.run(&w, minutes: 3, [1: 100])
        XCTAssertEqual(w.hogs.count, 1)
        sim.cpu[1] = 0
        sim.step(&w, [1: 100], names: [1: "other"])
        XCTAssertEqual(w.hogs, [], "a new process with the same pid has no history")
        XCTAssertEqual(w.busiest(limit: 5), [], "and no rate until its second sample")
    }

    func testEndedProcessesAreDropped() {
        var w = Watcher(rule: Rule(percent: 80, minutes: 2))
        var sim = Sim()
        sim.step(&w, [1: 0, 2: 0])
        sim.run(&w, minutes: 3, [1: 100, 2: 100])
        sim.step(&w, [2: 100])
        XCTAssertEqual(w.hogs.map(\.pid), [2])
    }

    func testBusiestUsesTheLastInterval() {
        var w = Watcher()
        var sim = Sim()
        sim.step(&w, [1: 0, 2: 0, 3: 0])
        sim.step(&w, seconds: 2, [1: 50, 2: 120, 3: 0.5])
        XCTAssertEqual(w.busiest(limit: 5).map(\.pid), [2, 1])
        XCTAssertEqual(w.busiest(limit: 5)[0].percent, 120, accuracy: 0.5)
    }

    func testChangingTheRuleStartsAfresh() {
        var w = Watcher(rule: Rule(percent: 80, minutes: 2))
        var sim = Sim()
        sim.step(&w, [1: 0])
        sim.run(&w, minutes: 3, [1: 100])
        XCTAssertEqual(w.takeNew().count, 1)
        w.rule = Rule(percent: 90, minutes: 2)
        XCTAssertEqual(w.hogs, [])
        sim.step(&w, [1: 100])
        XCTAssertEqual(w.takeNew().count, 1)
    }
}

final class AppsAndWordsTests: XCTestCase {
    func testHelpersBelongToTheirApp() {
        let helper = "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Versions/A/Helpers/"
            + "Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer)"
        XCTAssertEqual(Apps.bundle(forExecutable: helper), "/Applications/Google Chrome.app")
        XCTAssertEqual(Apps.key(name: "Google Chrome Helper (Renderer)", path: helper), "Google Chrome")
        XCTAssertEqual(Hog(pid: 1, name: "x", path: helper, percent: 0, seconds: 0).app, "Google Chrome")
        XCTAssertNil(Apps.bundle(forExecutable: "/usr/bin/yes"))
        XCTAssertEqual(Apps.key(name: "yes", path: "/usr/bin/yes"), "yes")
    }

    func testWords() {
        XCTAssertEqual(Words.duration(42), "42 s")
        XCTAssertEqual(Words.duration(6 * 60 + 10), "6 min")
        XCTAssertEqual(Words.duration(2 * 3600), "2 h")
        XCTAssertEqual(Words.duration(3600 + 25 * 60), "1 h 25 min")
        XCTAssertEqual(Words.percent(97.6), "98%")
    }
}
