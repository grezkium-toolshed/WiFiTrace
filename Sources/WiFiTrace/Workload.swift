import Darwin

struct Workload: Codable, Equatable, Sendable {
    struct ProcessUse: Codable, Equatable, Sendable {
        let name: String
        let percent: Double
    }
    let cpuName: String?
    let cpuPercent: Double?
    let otherBusyProcesses: [ProcessUse]?
    let receivedPerSecond: Double?
    let sentPerSecond: Double?

    var leaders: [ProcessUse] {
        guard let cpuName, let cpuPercent else { return [] }
        return [ProcessUse(name: cpuName, percent: cpuPercent)] + (otherBusyProcesses ?? [])
    }
}

actor WorkloadSampler {
    private struct ProcessCounter {
        let started: UInt64
        let cpuTicks: UInt64

        static func read(pid: pid_t) -> Self? {
            var usage = rusage_info_v0()
            let result = withUnsafeMutablePointer(to: &usage) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, RUSAGE_INFO_V0, $0)
                }
            }
            guard result == 0, usage.ri_proc_start_abstime != 0, usage.ri_proc_exit_abstime == 0 else {
                return nil
            }
            let (ticks, overflow) = usage.ri_user_time.addingReportingOverflow(usage.ri_system_time)
            return overflow ? nil : Self(started: usage.ri_proc_start_abstime, cpuTicks: ticks)
        }
    }

    private struct InterfaceCounter {
        let name: String
        let index: UInt32
        let changedSeconds: Int64
        let changedMicros: Int64
        let received: UInt64
        let sent: UInt64

        static func read(name: String) -> Self? {
            let index = if_nametoindex(name)
            guard index > 0 else { return nil }
            var mib = [CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFDATA, Int32(index), IFDATA_GENERAL]
            var stats = ifmibdata()
            let expectedSize = MemoryLayout<ifmibdata>.size
            var size = expectedSize
            let active = UInt32(IFF_UP | IFF_RUNNING)
            guard sysctl(&mib, UInt32(mib.count), &stats, &size, nil, 0) == 0, size == expectedSize,
                  stats.ifmd_flags & active == active else { return nil }
            let reportedName = withUnsafeBytes(of: stats.ifmd_name) {
                String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self)
            }
            guard reportedName == name else { return nil }
            let data = stats.ifmd_data
            return Self(
                name: name,
                index: index,
                changedSeconds: Int64(data.ifi_lastchange.tv_sec),
                changedMicros: Int64(data.ifi_lastchange.tv_usec),
                received: data.ifi_ibytes,
                sent: data.ifi_obytes
            )
        }

        func rates(since previous: Self, elapsed: Double) -> (received: Double, sent: Double)? {
            // A reconfigured interface or a backward counter starts a new interval.
            guard name == previous.name, index == previous.index,
                  changedSeconds == previous.changedSeconds, changedMicros == previous.changedMicros,
                  received >= previous.received, sent >= previous.sent else { return nil }
            return (Double(received - previous.received) / elapsed, Double(sent - previous.sent) / elapsed)
        }
    }

    private struct Baseline {
        let time: ContinuousClock.Instant
        let processes: [pid_t: ProcessCounter]
        let network: InterfaceCounter?
    }

    private static let secondsPerTick: Double? = {
        var timebase = mach_timebase_info_data_t()
        guard mach_timebase_info(&timebase) == KERN_SUCCESS, timebase.denom != 0 else { return nil }
        return Double(timebase.numer) / Double(timebase.denom) / 1_000_000_000
    }()

    private var baseline: Baseline?

    func reset() {
        baseline = nil
    }

    func read(interface: String?, pids: [pid_t]) -> Workload? {
        let current = Baseline(
            time: .now,
            processes: Self.processCounters(pids),
            network: interface.flatMap { InterfaceCounter.read(name: $0) }
        )
        let previous = baseline
        baseline = current
        guard let previous else { return nil }
        let interval = previous.time.duration(to: current.time)
        guard interval > .zero, interval <= .seconds(6) else { return nil }
        let elapsed = Double(interval.components.seconds) + Double(interval.components.attoseconds) / 1e18

        let cpu = Self.busiestProcesses(current: current.processes, previous: previous.processes, elapsed: elapsed)
        let network = previous.network.flatMap { current.network?.rates(since: $0, elapsed: elapsed) }
        guard !cpu.isEmpty || network != nil else { return nil }
        return Workload(
            cpuName: cpu.first?.name,
            cpuPercent: cpu.first?.percent,
            otherBusyProcesses: cpu.count > 1 ? Array(cpu.dropFirst()) : nil,
            receivedPerSecond: network?.received,
            sentPerSecond: network?.sent
        )
    }

    private static func processCounters(_ pids: [pid_t]) -> [pid_t: ProcessCounter] {
        let collector = getpid()
        var counters: [pid_t: ProcessCounter] = [:]
        counters.reserveCapacity(pids.count)
        for pid in pids where pid > 0 && pid != collector {
            counters[pid] = ProcessCounter.read(pid: pid)
        }
        return counters
    }

    private static func busiestProcesses(
        current: [pid_t: ProcessCounter],
        previous: [pid_t: ProcessCounter],
        elapsed: Double
    ) -> [Workload.ProcessUse] {
        guard let secondsPerTick else { return [] }
        var leaders = [(pid: pid_t, started: UInt64, ticks: UInt64)]()
        for (pid, counter) in current {
            guard let before = previous[pid], counter.started == before.started,
                  counter.cpuTicks > before.cpuTicks else { continue }
            let ticks = counter.cpuTicks - before.cpuTicks
            if leaders.count == 3 && ticks <= leaders[2].ticks { continue }
            let i = leaders.firstIndex { $0.ticks < ticks } ?? leaders.count
            leaders.insert((pid, counter.started, ticks), at: i)
            if leaders.count > 3 { leaders.removeLast() }
        }
        var result = [Workload.ProcessUse]()
        for leader in leaders {
            let percent = Double(leader.ticks) * secondsPerTick * 100 / elapsed
            if !result.isEmpty && percent < 5 { break }
            var bytes = [UInt8](repeating: 0, count: Int(MAXCOMLEN) * 2 + 1)
            let capacity = UInt32(bytes.count)
            guard proc_name(leader.pid, &bytes, capacity) > 0,
                  ProcessCounter.read(pid: leader.pid)?.started == leader.started else { continue }
            let name = String(decoding: bytes.prefix(while: { $0 != 0 }), as: UTF8.self)
            guard let basename = name.split(separator: "/").last else { continue }
            result.append(.init(name: ActivityEvent.label(String(basename)), percent: percent))
        }
        return result
    }
}
