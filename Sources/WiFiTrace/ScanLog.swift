import Darwin
import Foundation

struct ScanRequest: Sendable, Equatable {
    let time: Date
    let pid: Int32
    let name: String
}

enum ScanLog {
    struct Result: Sendable {
        var requests = [ScanRequest]()
        var unreadable = 0
    }

    enum Failure: LocalizedError {
        case unavailable
        case timedOut
        case outputLimit
        case unexpectedFormat

        var errorDescription: String? {
            switch self {
            case .unavailable: "Wi-Fi scan request logs could not be read with current access."
            case .timedOut: "Reading Wi-Fi scan request logs timed out."
            case .outputLimit: "The Wi-Fi scan request log exceeded the read limit."
            case .unexpectedFormat: "The Wi-Fi scan request log returned an unexpected format."
            }
        }
    }

    static func recent() async throws -> Result {
        try Task.checkCancellation()
        let query = Task.detached(priority: .utility) {
            try parse(readRecent())
        }
        return try await withTaskCancellationHandler {
            let result = await query.result
            try Task.checkCancellation()
            return try result.get()
        } onCancel: {
            query.cancel()
        }
    }

    static func parse(_ output: Data) throws -> Result {
        let timestampFormat = Date.ISO8601FormatStyle(
            dateTimeSeparator: .space,
            timeZoneSeparator: .omitted,
            includingFractionalSeconds: true
        )
        let pattern = #/^Info: <airport\[[0-9]+\]> SCAN request received from pid ([0-9]+) \(([^\r\n]+)\) with priority=[0-9]+(?:, |$)/#
        var result = Result()
        var finished = false

        for line in output.split(separator: 0x0A) {
            guard !finished,
                  let record = (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any]
            else { throw Failure.unexpectedFormat }
            if record.keys.contains("finished") {
                finished = true
                continue
            }
            guard let message = record["eventMessage"] as? String,
                  let timestamp = record["timestamp"] as? String
            else { throw Failure.unexpectedFormat }
            guard message.contains("SCAN request received from pid ") else { continue }
            guard let match = message.prefixMatch(of: pattern),
                  let pid = Int32(match.1), pid > 0,
                  let time = try? timestampFormat.parse(timestamp) else {
                result.unreadable += 1
                continue
            }
            let name = match.2.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, !name.contains("<private>"), name.utf8.count <= 255,
                  !name.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else {
                result.unreadable += 1
                continue
            }
            result.requests.append(ScanRequest(time: time, pid: pid, name: name))
        }

        guard finished else { throw Failure.unexpectedFormat }
        return result
    }

    private static func readRecent() throws -> Data {
        try Task.checkCancellation()
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        let output = Pipe()
        defer { try? output.fileHandleForReading.close() }

        let pid = try spawn(writingTo: output.fileHandleForWriting.fileDescriptor)
        try? output.fileHandleForWriting.close()
        var ownsChild = true
        defer {
            if ownsChild {
                // This child can only be reaped by the waits below. Keep its PID reserved through cleanup.
                _ = kill(pid, SIGKILL)
                while waitpid(pid, nil, 0) == -1 && errno == EINTR {}
            }
        }

        let outputLimit = 256 * 1024
        var bytes = [UInt8](repeating: 0, count: 8192)
        var data = Data()
        var descriptor = pollfd(fd: output.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
        while true {
            try Task.checkCancellation()
            guard ContinuousClock.now < deadline else { throw Failure.timedOut }

            if descriptor.fd == -1 {
                var status: Int32 = 0
                let result = waitpid(pid, &status, WNOHANG)
                if result == pid {
                    ownsChild = false
                    guard status == 0 else { throw Failure.unavailable }
                    return data
                }
                if result == -1 && errno != EINTR {
                    if errno == ECHILD { ownsChild = false }
                    throw Failure.unavailable
                }
            }

            let readiness = poll(&descriptor, 1, 50)
            if readiness == 0 || (readiness == -1 && errno == EINTR) { continue }
            guard readiness > 0 else { throw Failure.unavailable }
            let count = bytes.withUnsafeMutableBytes { read(descriptor.fd, $0.baseAddress, $0.count) }
            if count == -1 && errno == EINTR { continue }
            guard count >= 0 else { throw Failure.unavailable }
            if count == 0 {
                descriptor.fd = -1
                continue
            }
            guard data.count + count <= outputLimit else { throw Failure.outputLimit }
            data.append(contentsOf: bytes.prefix(count))
        }
    }

    private static func spawn(writingTo descriptor: Int32) throws -> pid_t {
        let executable = "/usr/bin/log"
        var arguments = [
            executable, "show", "--last", "90s", "--style", "ndjson", "--info", "--predicate",
            #"process == "airportd" AND eventMessage CONTAINS "SCAN request received from pid ""#,
        ].map { strdup($0) } + [nil]
        var environment = [strdup("LC_ALL=C"), nil]
        defer {
            arguments.forEach { free($0) }
            environment.forEach { free($0) }
        }

        var actions: posix_spawn_file_actions_t?
        guard posix_spawn_file_actions_init(&actions) == 0 else { throw Failure.unavailable }
        defer { posix_spawn_file_actions_destroy(&actions) }
        var attributes: posix_spawnattr_t?
        guard posix_spawnattr_init(&attributes) == 0 else { throw Failure.unavailable }
        defer { posix_spawnattr_destroy(&attributes) }

        guard arguments.dropLast().allSatisfy({ $0 != nil }), environment[0] != nil,
              posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT)) == 0,
              posix_spawn_file_actions_adddup2(&actions, descriptor, STDOUT_FILENO) == 0,
              posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0) == 0,
              posix_spawn_file_actions_addopen(&actions, STDERR_FILENO, "/dev/null", O_WRONLY, 0) == 0
        else { throw Failure.unavailable }

        var pid: pid_t = 0
        guard posix_spawn(&pid, executable, &actions, &attributes, &arguments, &environment) == 0
        else { throw Failure.unavailable }
        return pid
    }
}
