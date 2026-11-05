import Foundation

public enum PhoneLoad {
    public struct Sample: Equatable, Sendable {
        public let busy: Double?
        public let thermal: Int?
    }

    public static func sample(adb: Adb, serial: String) async -> Sample {
        let stat = ["head", "-1", "/proc/stat"]
        let first = try? await adb.shell(serial: serial, stat).stdout
        try? await Task.sleep(for: .milliseconds(500))
        let second = try? await adb.shell(serial: serial, stat).stdout
        let thermal = try? await adb.shell(serial: serial, ["dumpsys", "thermalservice"]).stdout
        return Sample(busy: first.flatMap { a in second.flatMap { cpuBusy(first: a, second: $0) } },
                      thermal: thermal.flatMap(thermalStatus(fromDumpsys:)))
    }

    /// Share of CPU time not idle between two reads of /proc/stat's "cpu" line; waiting on I/O counts as idle.
    static func cpuBusy(first: String, second: String) -> Double? {
        func fields(_ line: String) -> [Double]? {
            let parts = line.split(separator: " ")
            guard parts.first == "cpu", parts.count >= 5 else { return nil }
            return parts.dropFirst().compactMap { Double($0) }
        }
        guard let a = fields(first), let b = fields(second), a.count == b.count else { return nil }
        let delta = zip(b, a).map { $0 - $1 }
        let total = delta.reduce(0, +)
        guard total > 0 else { return nil }
        return 1 - (delta[3] + delta[4]) / total
    }

    static func thermalStatus(fromDumpsys output: String) -> Int? {
        guard let range = output.range(of: "Thermal Status: ") else { return nil }
        return Int(output[range.upperBound...].prefix { $0.isNumber })
    }
}
