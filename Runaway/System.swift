import Darwin
import Foundation
import IOKit.ps
import RunawayKit

/// Reads CPU time for every process this user owns, through libproc. A pass over ~800 processes takes about 1.5 ms.
/// Other users' processes (root daemons) aren't readable without privileges, and couldn't be quit anyway.
@MainActor
final class Sampler {
    private struct Identity {
        var start: UInt64
        var name: String
        var path: String?
    }

    private var identities: [pid_t: Identity] = [:]
    private let numer: UInt64, denom: UInt64

    init() {
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        // CPU times come in Mach ticks (41.67 ns each on Apple silicon), not nanoseconds.
        numer = UInt64(timebase.numer)
        denom = UInt64(timebase.denom)
    }

    func sample() -> [Sample] {
        var pids = [pid_t](repeating: 0, count: Int(max(proc_listallpids(nil, 0), 0)) + 64)
        let count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        var samples: [Sample] = []
        var seen: [pid_t: Identity] = [:]
        for pid in pids.prefix(max(count, 0)) where pid > 0 {
            var usage = rusage_info_v2()
            let status = withUnsafeMutablePointer(to: &usage) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V2, $0) }
            }
            guard status == 0 else { continue }
            // Names and paths only change when the pid is reused, which also changes the start time.
            var identity = identities[pid]
            if identity?.start != usage.ri_proc_start_abstime {
                let path = Self.path(pid)
                identity = Identity(start: usage.ri_proc_start_abstime,
                                    name: path.map { ($0 as NSString).lastPathComponent } ?? Self.name(pid), path: path)
            }
            guard let identity else { continue }
            seen[pid] = identity
            let ticks = usage.ri_user_time + usage.ri_system_time
            samples.append(Sample(pid: pid, name: identity.name, path: identity.path, cpu: ticks * numer / denom))
        }
        identities = seen
        return samples
    }

    private static func path(_ pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return text(buffer)
    }

    /// A NUL-terminated C buffer as a String.
    private static func text(_ buffer: [CChar]) -> String {
        String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    private static func name(_ pid: pid_t) -> String {
        var buffer = [CChar](repeating: 0, count: 64)
        proc_name(pid, &buffer, UInt32(buffer.count))
        let name = text(buffer)
        return name.isEmpty ? "pid \(pid)" : name
    }
}

enum Power {
    /// True on battery. A Mac without a battery always reports the power adapter.
    static func onBattery() -> Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let source = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() else { return false }
        return (source as String) == kIOPMBatteryPowerKey
    }
}
