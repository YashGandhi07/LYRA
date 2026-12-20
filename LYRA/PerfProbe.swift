#if DEBUG
import Darwin
import Foundation

/// Debug builds only (-debugPerf YES): measures on the device and writes Documents/perf.json. Nothing leaves it.
enum PerfProbe {
    nonisolated(unsafe) static var marks: [String: Double] = [:]
    static var enabled: Bool { UserDefaults.standard.bool(forKey: "debugPerf") }

    /// Seconds since the process started (kernel start time), so launch includes everything before main().
    static func sinceLaunch() -> Double {
        var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        sysctl(&mib, 4, &info, &size, nil, 0)
        let s = info.kp_proc.p_un.__p_starttime
        return Date().timeIntervalSince1970 - (Double(s.tv_sec) + Double(s.tv_usec) / 1e6)
    }

    static func mark(_ name: String) { if enabled, marks[name] == nil { marks[name] = (sinceLaunch() * 1000).rounded() } }
    static func time<T>(_ name: String, _ work: () -> T) -> T {
        guard enabled else { return work() }
        let t = Date(); let r = work()
        marks[name, default: 0] += (Date().timeIntervalSince(t) * 1000).rounded()
        return r
    }

    static func memoryMB() -> Double {
        var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
        return kr == KERN_SUCCESS ? (Double(info.phys_footprint) / 1_048_576).rounded() : -1
    }

    static func cpuSeconds() -> Double {
        var u = rusage(); getrusage(RUSAGE_SELF, &u)
        return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6
    }

    /// Samples memory and CPU at a few points after launch, then writes the report.
    static func start() {
        guard enabled else { return }
        Task.detached {
            var out: [String: Any] = [:]
            for s in [3.0, 10.0, 20.0, 40.0] {
                try? await Task.sleep(for: .seconds(s == 3 ? 3 : s == 10 ? 7 : s == 20 ? 10 : 20))
                out["memoryMB@\(Int(s))s"] = memoryMB(); out["cpuSeconds@\(Int(s))s"] = (cpuSeconds() * 100).rounded() / 100
            }
            out["ms"] = marks
            let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("perf.json")
            try? JSONSerialization.data(withJSONObject: out, options: [.sortedKeys, .prettyPrinted]).write(to: url)
        }
    }
}
#endif
