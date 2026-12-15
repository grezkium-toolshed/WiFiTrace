import Foundation

// WiFiTrace CSV has a fixed schema. Fields are numbers or known, comma-free labels.
// Only accept that format, and keep opened recordings separate from the live store.
enum Recording {
    static let header = "utc_time,wifi,band,channel,width_mhz,noise_dbm,signal_dbm,tx_mbps,router_status,router_ms,built_in_active,external_active_count,external_modes,marker"
    enum Invalid: Error { case file, value }

    static func read(_ url: URL) throws -> [Sample] {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let limit = 16 * 1024 * 1024
        guard let data = try handle.read(upToCount: limit + 1), data.count <= limit,
              let text = String(data: data, encoding: .utf8) else { throw Invalid.file }
        var lines = text.split(whereSeparator: \.isNewline).makeIterator()
        guard lines.next() == Substring(header) else { throw Invalid.file }
        let time = ISO8601DateFormatter()
        time.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var result = [Sample]()
        while let line = lines.next() {
            guard result.count < 45000, line.utf8.count < 2048 else { throw Invalid.file }
            let col = line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            guard col.count == 14, let date = time.date(from: col[0]),
                  date > (result.last?.time ?? .distantPast),
                  date.timeIntervalSince(result.first?.time ?? date) <= History.retention + 1,
                  let state = Radio.State(rawValue: col[1]),
                  ["", "2.4 GHz", "5 GHz", "6 GHz"].contains(col[2]),
                  let probe = Sample.Probe(rawValue: col[8]), ["0","1"].contains(col[13]) else { throw Invalid.value }
            let radio = Radio(state: state, noise: try number(col[5], -127 ... -1), signal: try number(col[6], -127 ... -1),
                              txMbps: try decimal(col[7], 0 ... 1_000_000), channel: try number(col[3], 1 ... 1000),
                              band: col[2].isEmpty ? nil : col[2], width: try number(col[4], 1 ... 1000))
            let delay = try decimal(col[9], 0 ... 1200)
            guard (probe == .reply) == (delay != nil) else { throw Invalid.value }
            let gateway: GatewayReading
            switch probe {
            case .reply: guard let delay else { throw Invalid.value }; gateway = .reply(delay)
            case .timeout: gateway = .timeout
            case .unavailable: gateway = .unavailable
            case .disabled: gateway = .disabled
            }
            var displays: Displays?
            if let count = try number(col[11], 0 ... 16) {
                guard ["0", "1"].contains(col[10]) else { throw Invalid.value }
                let modes = try col[12].split(separator: "+").map { field -> Displays.Mode in
                    let pair = field.trimmingCharacters(in: .whitespaces).split(separator: "@", omittingEmptySubsequences: false)
                    guard (1...2).contains(pair.count) else { throw Invalid.value }
                    let dimensions = pair[0].split(separator: "x", omittingEmptySubsequences: false)
                    guard dimensions.count == 2, let w = try number(String(dimensions[0]), 1...100000),
                          let h = try number(String(dimensions[1]), 1...100000) else { throw Invalid.value }
                    var hz: Int?
                    if pair.count == 2 {
                        guard pair[1].hasSuffix("Hz"), let rate = try number(String(pair[1].dropLast(2)), 0...10000) else { throw Invalid.value }
                        hz = rate
                    }
                    return .init(width: w, height: h, hertz: hz)
                }
                guard modes.count == count else { throw Invalid.value }
                displays = Displays(builtIn: col[10] == "1", external: modes)
            } else if !col[10].isEmpty || !col[12].isEmpty { throw Invalid.value }
            var row = Sample(time: date, radio: radio, displays: displays, gateway: gateway)
            row.marked = col[13] == "1"
            result.append(row)
        }
        guard !result.isEmpty else { throw Invalid.file }
        return result
    }

    private static func number(_ string: String, _ range: ClosedRange<Int>) throws -> Int? {
        if string.isEmpty { return nil }
        guard let n = Int(string), range.contains(n) else { throw Invalid.value }
        return n
    }
    private static func decimal(_ string: String, _ range: ClosedRange<Double>) throws -> Double? {
        if string.isEmpty { return nil }
        guard let n = Double(string), n.isFinite, range.contains(n) else { throw Invalid.value }
        return n
    }
}
