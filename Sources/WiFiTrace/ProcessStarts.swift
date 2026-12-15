import Darwin
import Foundation

struct ProcessStart: Sendable, Equatable {
    let time: Date
    let pid: Int32
    let name: String
    let parent: String?
}

actor ProcessStartSampler {
    struct Entry: Sendable {
        let pid: Int32
        let time: Date
        let name: String?
        let parentPID: Int32
    }

    struct Observation: Sendable {
        let began: Date
        let ended: Date
        let instant: ContinuousClock.Instant
        let processes: [Int32: Entry]

        func starts(
            since previous: Self,
            excluding ownPID: Int32,
            resolveName: (Entry) -> String?
        ) -> [ProcessStart]? {
            let elapsed = previous.instant.duration(to: instant)
            let wallElapsed = began.timeIntervalSince(previous.began)
            let elapsedSeconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
            guard elapsed > .zero, elapsed <= .seconds(6), wallElapsed > 0,
                  ended >= began, previous.ended >= previous.began,
                  abs(wallElapsed - elapsedSeconds) <= 0.5 else { return nil }

            let newEntries = processes.values.filter {
                $0.pid > 1 && $0.pid != ownPID && $0.time >= previous.began && $0.time <= ended &&
                    previous.processes[$0.pid]?.time != $0.time
            }
            guard newEntries.count <= 512 else { return nil }

            var result: [ProcessStart] = []
            for entry in newEntries {
                guard let name = resolveName(entry) ?? entry.name else { continue }
                let parent = parentName(for: entry, name: name, excluding: ownPID, resolveName: resolveName)
                result.append(ProcessStart(time: entry.time, pid: entry.pid, name: name, parent: parent))
            }
            return result.sorted { ($0.time, $0.pid) < ($1.time, $1.pid) }
        }

        private func parentName(
            for entry: Entry,
            name: String,
            excluding ownPID: Int32,
            resolveName: (Entry) -> String?
        ) -> String? {
            var child = entry
            for _ in 0..<8 {
                // Older timestamps establish parent identity without using a stale table entry.
                guard child.parentPID > 1, child.parentPID != ownPID,
                      let parent = processes[child.parentPID], parent.time < child.time,
                      let parentName = resolveName(parent) ?? parent.name, parentName != "launchd" else { return nil }
                if parentName != name { return parentName }
                child = parent
            }
            return nil
        }
    }

    private var previous: Observation?

    func reset() {
        previous = nil
    }

    struct Reading: Sendable {
        let starts: [ProcessStart]?
        let pids: [pid_t]
    }

    func read() -> Reading {
        let current = Self.observe()
        let before = previous
        previous = current
        guard let current else { return Reading(starts: nil, pids: []) }
        let starts = before.flatMap {
            current.starts(since: $0, excluding: getpid(), resolveName: Self.registeredName)
        }
        return Reading(starts: starts, pids: Array(current.processes.keys))
    }

    // Include root-owned services such as inventory jobs. Never resolve a
    // different login's name, even as the ancestor of a visible child.
    static func canRecord(owner: uid_t, effective: uid_t, user: uid_t) -> Bool {
        (owner == user || owner == 0) && (effective == user || effective == 0)
    }

    private static func observe() -> Observation? {
        let stride = MemoryLayout<kinfo_proc>.stride
        let maximumEntries = 16_384
        var mib = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
        for _ in 0..<3 {
            var size = 0
            guard sysctl(&mib, UInt32(mib.count), nil, &size, nil, 0) == 0,
                  size > 0, size <= maximumEntries * stride else { return nil }
            let capacity = min(maximumEntries, size / stride + max(size / stride / 4, 32))
            var rows = [kinfo_proc](repeating: kinfo_proc(), count: capacity)
            size = capacity * stride
            let instant = ContinuousClock.now
            let began = Date()
            let error = rows.withUnsafeMutableBufferPointer { buffer in
                sysctl(&mib, UInt32(mib.count), buffer.baseAddress, &size, nil, 0) == 0 ? 0 : errno
            }
            let ended = Date()
            if error == ENOMEM { continue }
            guard error == 0, size > 0, size <= capacity * stride, size.isMultiple(of: stride) else { return nil }

            var processes: [Int32: Entry] = [:]
            processes.reserveCapacity(size / stride)
            let user = getuid()
            for row in rows.prefix(size / stride) {
                guard canRecord(owner: row.kp_eproc.e_pcred.p_ruid,
                                effective: row.kp_eproc.e_ucred.cr_uid, user: user) else { continue }
                let pid = row.kp_proc.p_pid
                let started = row.kp_proc.p_un.__p_starttime
                guard pid > 0, let time = processTime(seconds: Int64(started.tv_sec), micros: Int64(started.tv_usec)) else {
                    continue
                }
                let name = basename(row.kp_proc.p_comm)
                let entry = Entry(pid: pid, time: time, name: name, parentPID: row.kp_eproc.e_ppid)
                guard processes.updateValue(entry, forKey: pid) == nil else { return nil }
            }
            guard processes[getpid()] != nil else { return nil }
            return Observation(began: began, ended: ended, instant: instant, processes: processes)
        }
        return nil
    }

    private static func registeredName(_ entry: Entry) -> String? {
        // The short kernel name works across user boundaries. A longer name is optional.
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(entry.pid, PROC_PIDTBSDINFO, 0, &info, size) == size,
              info.pbi_pid == UInt32(entry.pid),
              let seconds = Int64(exactly: info.pbi_start_tvsec),
              let micros = Int64(exactly: info.pbi_start_tvusec),
              processTime(seconds: seconds, micros: micros) == entry.time else { return nil }
        return basename(info.pbi_name)
    }

    private static func processTime(seconds: Int64, micros: Int64) -> Date? {
        guard seconds > 0, (0..<1_000_000).contains(micros) else { return nil }
        return Date(timeIntervalSince1970: Double(seconds) + Double(micros) / 1_000_000)
    }

    private static func basename<Name>(_ field: Name) -> String? {
        let name = withUnsafeBytes(of: field) {
            String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self)
        }
        guard let leaf = name.split(separator: "/", omittingEmptySubsequences: false).last else { return nil }
        let cleaned = leaf.unicodeScalars.map {
            CharacterSet.controlCharacters.contains($0) ? Character(" ") : Character($0)
        }
        let label = String(cleaned).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return label.isEmpty ? nil : label
    }
}
