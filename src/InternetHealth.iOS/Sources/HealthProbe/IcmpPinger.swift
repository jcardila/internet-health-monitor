import Darwin
import Foundation

public struct PingResult: Sendable {
    public enum Status: Sendable, Equatable { case success, ttlExpired, timeout, failed }

    public var status: Status
    public var rttMs: Double?
    /// Dirección que respondió (el destino o, con TTL, el salto intermedio).
    public var from: String?

    public var responded: Bool { status == .success || status == .ttlExpired }

    static let failed = PingResult(status: .failed, rttMs: nil, from: nil)
    static let timeout = PingResult(status: .timeout, rttMs: nil, from: nil)
}

/// Armado y lectura de paquetes ICMP de eco (misma lógica que MacPinger de la versión de Mac).
public enum IcmpPacket {
    public static func echoRequest(id: UInt16, sequence: UInt16) -> [UInt8] {
        var p = [UInt8](repeating: 0, count: 40)
        p[0] = 8 // eco (echo request)
        p[4] = UInt8(id >> 8); p[5] = UInt8(id & 0xFF)
        p[6] = UInt8(sequence >> 8); p[7] = UInt8(sequence & 0xFF)
        for i in 8..<p.count { p[i] = UInt8(i) }
        let sum = checksum(p)
        p[2] = UInt8(sum >> 8); p[3] = UInt8(sum & 0xFF)
        return p
    }

    public static func checksum(_ data: [UInt8]) -> UInt16 {
        var sum: UInt32 = 0
        var i = 0
        while i + 1 < data.count {
            sum += UInt32(data[i]) << 8 | UInt32(data[i + 1])
            i += 2
        }
        if data.count % 2 == 1 { sum += UInt32(data[data.count - 1]) << 8 }
        while sum >> 16 != 0 { sum = (sum & 0xFFFF) + (sum >> 16) }
        return ~UInt16(sum)
    }

    /// .success si es nuestro eco, .ttlExpired si un salto intermedio lo descartó, nil si no es nuestro.
    public static func parse(_ data: [UInt8], id: UInt16, sequence: UInt16) -> PingResult.Status? {
        let icmp = skipIpHeader(data[...])
        guard icmp.count >= 8 else { return nil }
        let t = icmp[icmp.startIndex]
        if t == 0 { return matches(icmp, id, sequence) ? .success : nil }
        if t == 11 { // tiempo excedido: trae la cabecera IP + 8 bytes de nuestro paquete original
            let original = skipIpHeader(icmp.dropFirst(8))
            guard original.count >= 8, original[original.startIndex] == 8 else { return nil }
            return matches(original, id, sequence) ? .ttlExpired : nil
        }
        return nil
    }

    private static func matches(_ icmp: ArraySlice<UInt8>, _ id: UInt16, _ seq: UInt16) -> Bool {
        let s = icmp.startIndex
        return (UInt16(icmp[s + 4]) << 8 | UInt16(icmp[s + 5])) == id
            && (UInt16(icmp[s + 6]) << 8 | UInt16(icmp[s + 7])) == seq
    }

    /// iOS y macOS entregan la cabecera IPv4 junto con el mensaje ICMP.
    private static func skipIpHeader(_ data: ArraySlice<UInt8>) -> ArraySlice<UInt8> {
        guard data.count >= 20, data[data.startIndex] >> 4 == 4 else { return data }
        let ihl = Int(data[data.startIndex] & 0x0F) * 4
        return data.count > ihl ? data.dropFirst(ihl) : []
    }
}

/// Ping ICMP sin permisos de administrador (socket ICMP de tipo datagrama, como el ejemplo SimplePing
/// de Apple). Con `interfaceIndex` el ping sale obligatoriamente por esa interfaz (IP_BOUND_IF): así
/// se mide el Wi-Fi y los datos móviles por separado aunque los dos estén activos.
public final class IcmpPinger: @unchecked Sendable {
    public let interfaceIndex: UInt32?
    private let lock = NSLock()
    private var sequence: UInt16 = 0
    private static let queue = DispatchQueue(label: "ihm.icmp", qos: .userInitiated, attributes: .concurrent)
    /// IP_BOUND_IF de <netinet/in.h> (Swift no siempre lo importa).
    private static let ipBoundIf: Int32 = 25

    public init(interfaceIndex: UInt32? = nil) {
        self.interfaceIndex = interfaceIndex
    }

    public func ping(_ target: String, timeoutMs: Int, ttl: Int? = nil) async -> PingResult {
        let seq = nextSequence()
        return await withCheckedContinuation { cont in
            Self.queue.async {
                cont.resume(returning: self.pingBlocking(target, timeoutMs: timeoutMs, ttl: ttl, seq: seq))
            }
        }
    }

    private func nextSequence() -> UInt16 {
        lock.lock(); defer { lock.unlock() }
        sequence &+= 1
        return sequence
    }

    private func pingBlocking(_ target: String, timeoutMs: Int, ttl: Int?, seq: UInt16) -> PingResult {
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        guard inet_pton(AF_INET, target, &addr.sin_addr) == 1 else { return .failed }

        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_ICMP)
        guard fd >= 0 else { return .failed }
        defer { close(fd) }

        if var idx = interfaceIndex,
           setsockopt(fd, IPPROTO_IP, Self.ipBoundIf, &idx, socklen_t(MemoryLayout<UInt32>.size)) != 0 {
            return .failed
        }
        if let ttl {
            var t = Int32(min(max(ttl, 1), 255))
            setsockopt(fd, IPPROTO_IP, IP_TTL, &t, socklen_t(MemoryLayout<Int32>.size))
        }

        let id = UInt16.random(in: 1...UInt16.max)
        let packet = IcmpPacket.echoRequest(id: id, sequence: seq)
        let start = DispatchTime.now().uptimeNanoseconds
        let sent = packet.withUnsafeBytes { buf in
            withUnsafePointer(to: &addr) { p in
                p.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    sendto(fd, buf.baseAddress, buf.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
        guard sent == packet.count else { return .failed }

        var buffer = [UInt8](repeating: 0, count: 1500)
        let deadline = start + UInt64(timeoutMs) * 1_000_000
        while true {
            let now = DispatchTime.now().uptimeNanoseconds
            if now >= deadline { return .timeout }
            var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let r = poll(&pfd, 1, Int32((deadline - now) / 1_000_000) + 1)
            if r == 0 { return .timeout }
            if r < 0 {
                if errno == EINTR { continue }
                return .failed
            }
            var from = sockaddr_in()
            var fromLen = socklen_t(MemoryLayout<sockaddr_in>.size)
            let n = buffer.withUnsafeMutableBytes { buf in
                withUnsafeMutablePointer(to: &from) { p in
                    p.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        recvfrom(fd, buf.baseAddress, buf.count, 0, $0, &fromLen)
                    }
                }
            }
            if n < 0 {
                if errno == EINTR { continue }
                return .failed
            }
            guard n > 0, let status = IcmpPacket.parse(Array(buffer[0..<n]), id: id, sequence: seq) else { continue }
            let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
            return PingResult(status: status, rttMs: ms, from: Interfaces.string(from.sin_addr))
        }
    }
}
