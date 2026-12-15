import Darwin
import Dispatch

enum GatewayReading: Equatable, Sendable {
    case reply(Double)
    case timeout
    case unavailable
    case disabled
}

actor GatewayProbe {
    private var active: (request: GatewayRequest, task: Task<GatewayReading, Never>)?

    func measure(interfaceName: String) async -> GatewayReading {
        guard !Task.isCancelled else { return .disabled }
        guard active == nil else { return .unavailable }

        let request = GatewayRequest()
        let task = Task { await request.run(interfaceName: interfaceName) }
        active = (request, task)
        let reading = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        clear(request)
        return Task.isCancelled ? .disabled : reading
    }

    func stop() async {
        guard let active else { return }
        active.task.cancel()
        _ = await active.task.value
        clear(active.request)
    }

    private func clear(_ request: GatewayRequest) {
        if active?.request === request {
            active = nil
        }
    }
}

private struct GatewayRoute: Equatable {
    let interfaceIndex: UInt32
    let address: UInt32

    static func primary(interfaceName: String) -> Self? {
        let index = if_nametoindex(interfaceName)
        guard index != 0 else { return nil }
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, AF_INET, NET_RT_DUMP2, 0]
        var size = 0
        guard sysctl(&mib, UInt32(mib.count), nil, &size, nil, 0) == 0, size > 0 else {
            return nil
        }

        // The route table may grow between the sysctl size query and the read.
        var table = [UInt8](repeating: 0, count: size + size / 2)
        size = table.count
        guard sysctl(&mib, UInt32(mib.count), &table, &size, nil, 0) == 0 else {
            return nil
        }
        return table.withUnsafeBytes { bytes in
            primaryRoute(in: UnsafeRawBufferPointer(rebasing: bytes[..<size]), index: index)
        }
    }

    private static func primaryRoute(in table: UnsafeRawBufferPointer, index: UInt32) -> Self? {
        var selected: Self?
        var offset = 0
        let headerSize = MemoryLayout<rt_msghdr2>.size
        while offset < table.count {
            guard offset + headerSize <= table.count else { return nil }
            let header = table.loadUnaligned(fromByteOffset: offset, as: rt_msghdr2.self)
            let end = offset + Int(header.rtm_msglen)
            guard end >= offset + headerSize, end <= table.count,
                  header.rtm_version == RTM_VERSION else { return nil }
            let addresses = UnsafeRawBufferPointer(rebasing: table[(offset + headerSize)..<end])
            offset = end

            let ignoredFlags = RTF_IFSCOPE | RTF_HOST
            guard header.rtm_flags & (RTF_UP | ignoredFlags) == RTF_UP,
                  header.rtm_addrs & (RTA_DST | RTA_GATEWAY) == (RTA_DST | RTA_GATEWAY) else {
                continue
            }

            var cursor = 0
            guard let destination = nextAddress(in: addresses, cursor: &cursor),
                  ipv4Address(in: destination) == 0,
                  let gateway = nextAddress(in: addresses, cursor: &cursor) else {
                continue
            }
            if header.rtm_addrs & RTA_NETMASK != 0 {
                guard let mask = nextAddress(in: addresses, cursor: &cursor),
                      mask.dropFirst(4).allSatisfy({ $0 == 0 }) else { continue }
            }

            // A scoped Wi-Fi route can remain present when Ethernet or a tunnel is primary.
            guard selected == nil, UInt32(header.rtm_index) == index,
                  header.rtm_flags & (RTF_GATEWAY | RTF_REJECT | RTF_BLACKHOLE) == RTF_GATEWAY,
                  let address = ipv4Address(in: gateway) else { return nil }
            let firstOctet = UInt32(bigEndian: address) >> 24
            guard firstOctet > 0, firstOctet != 127, firstOctet < 224 else { return nil }
            selected = Self(interfaceIndex: index, address: address)
        }
        return selected
    }

    private static func nextAddress(
        in bytes: UnsafeRawBufferPointer,
        cursor: inout Int
    ) -> UnsafeRawBufferPointer? {
        guard cursor < bytes.count else { return nil }
        let length = Int(bytes[cursor])
        // Darwin route messages pad each sockaddr to four bytes, including an empty mask.
        let paddedLength = max(4, (length + 3) & ~3)
        guard cursor + paddedLength <= bytes.count else { return nil }
        let address = UnsafeRawBufferPointer(rebasing: bytes[cursor..<(cursor + length)])
        cursor += paddedLength
        return address
    }

    private static func ipv4Address(in bytes: UnsafeRawBufferPointer) -> UInt32? {
        guard bytes.count >= 8, bytes[1] == AF_INET else { return nil }
        return bytes.loadUnaligned(fromByteOffset: 4, as: UInt32.self)
    }
}

// All mutable state belongs to this serial queue. The read source's cancel handler
// closes the socket before the awaiting actor can start another probe.
private final class GatewayRequest: @unchecked Sendable {
    private let queue = DispatchQueue(label: "WiFiTrace.gateway", qos: .utility)
    private var completion: CheckedContinuation<GatewayReading, Never>?
    private var source: (read: DispatchSourceRead, timer: DispatchSourceTimer, socket: Int32)?
    private var cancelled = false

    func run(interfaceName: String) async -> GatewayReading {
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                queue.async {
                    if self.cancelled {
                        continuation.resume(returning: .disabled)
                        return
                    }
                    self.completion = continuation
                    self.start(interfaceName: interfaceName)
                }
            }
        } onCancel: {
            queue.async {
                self.cancelled = true
                self.finish(.disabled)
            }
        }
    }

    private func start(interfaceName: String) {
        guard let route = GatewayRoute.primary(interfaceName: interfaceName) else {
            finish(.unavailable)
            return
        }
        let socket = Darwin.socket(AF_INET, SOCK_DGRAM, IPPROTO_ICMP)
        guard socket >= 0 else {
            finish(.unavailable)
            return
        }
        var interfaceIndex = route.interfaceIndex
        var ttl: Int32 = 1
        let optionSize = socklen_t(MemoryLayout<Int32>.size)
        guard setsockopt(socket, IPPROTO_IP, IP_BOUND_IF, &interfaceIndex, optionSize) == 0,
              setsockopt(socket, IPPROTO_IP, IP_TTL, &ttl, optionSize) == 0 else {
            close(socket)
            finish(.unavailable)
            return
        }

        var destination = sockaddr_in()
        let destinationSize = socklen_t(MemoryLayout<sockaddr_in>.size)
        destination.sin_len = UInt8(destinationSize)
        destination.sin_family = sa_family_t(AF_INET)
        destination.sin_addr.s_addr = route.address
        let request = echoRequest()
        let start = DispatchTime.now()
        let sent = withUnsafePointer(to: &destination) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                sendto(socket, request, request.count, MSG_DONTWAIT, $0, destinationSize)
            }
        }
        guard sent == request.count else {
            close(socket)
            finish(.unavailable)
            return
        }

        let read = DispatchSource.makeReadSource(fileDescriptor: socket, queue: queue)
        let timer = DispatchSource.makeTimerSource(queue: queue)
        source = (read, timer, socket)
        let deadline = start + .milliseconds(1200)
        read.setEventHandler { [weak self] in
            guard let self, self.source != nil else { return }
            let reading = self.receive(socket, from: route.address, matching: request, start: start, deadline: deadline)
            if let reading {
                self.finish(reading, route: route, interfaceName: interfaceName)
            }
        }
        timer.setEventHandler { [weak self] in
            self?.finish(.timeout, route: route, interfaceName: interfaceName)
        }
        timer.schedule(deadline: deadline, leeway: .milliseconds(5))
        read.activate()
        timer.activate()
    }

    private func receive(
        _ socket: Int32,
        from address: UInt32,
        matching request: [UInt8],
        start: DispatchTime,
        deadline: DispatchTime
    ) -> GatewayReading? {
        var buffer = [UInt8](repeating: 0, count: 128)
        let count = recv(socket, &buffer, buffer.count, MSG_DONTWAIT)
        if count < 0 {
            return errno == EAGAIN || errno == EINTR ? nil : .unavailable
        }
        let now = DispatchTime.now()
        if now >= deadline { return .timeout }
        guard count >= 20, buffer[0] >> 4 == 4, buffer[9] == IPPROTO_ICMP else { return nil }
        let headerLength = Int(buffer[0] & 0x0F) * 4
        let sender = buffer.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 12, as: UInt32.self) }
        guard sender == address, headerLength >= 20, count == headerLength + request.count,
              buffer[headerLength] == ICMP_ECHOREPLY, buffer[headerLength + 1] == 0,
              buffer[(headerLength + 4)..<count].elementsEqual(request.dropFirst(4)) else { return nil }
        return .reply(Double(now.uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000)
    }

    private func echoRequest() -> [UInt8] {
        // The echo identifier, sequence and payload jointly distinguish this single request.
        let token = (0..<12).map { _ in UInt8.random(in: .min ... .max) }
        var request = [UInt8(ICMP_ECHO), 0, 0, 0] + token
        var sum: UInt32 = 0
        for offset in stride(from: 0, to: request.count, by: 2) {
            sum += UInt32(request[offset]) << 8 | UInt32(request[offset + 1])
        }
        while sum > 0xFFFF {
            sum = (sum & 0xFFFF) + (sum >> 16)
        }
        let checksum = ~UInt16(sum)
        request[2] = UInt8(checksum >> 8)
        request[3] = UInt8(truncatingIfNeeded: checksum)
        return request
    }

    private func finish(_ reading: GatewayReading, route: GatewayRoute, interfaceName: String) {
        let current = GatewayRoute.primary(interfaceName: interfaceName)
        finish(current == route ? reading : .unavailable)
    }

    private func finish(_ reading: GatewayReading) {
        guard let completion else { return }
        self.completion = nil
        guard let source else {
            completion.resume(returning: reading)
            return
        }
        self.source = nil
        let socket = source.socket
        source.timer.cancel()
        source.read.setCancelHandler {
            close(socket)
            completion.resume(returning: reading)
        }
        source.read.cancel()
    }
}
