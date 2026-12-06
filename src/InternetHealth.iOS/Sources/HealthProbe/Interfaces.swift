import Darwin
import Foundation
import HealthCore

/// Una interfaz de red activa del equipo.
public struct NetInterface: Sendable, Equatable {
    public var name: String
    public var index: UInt32
    public var ipv4: String?
    public var hasIPv6: Bool
    public var kind: LinkType
    /// utun/ipsec/ppp con IPv4: una VPN conectada.
    public var isVpn: Bool
}

public enum Interfaces {
    /// Interfaces activas. En iPhone: en0 = Wi-Fi, pdp_ip0/pdp_ip1… = datos móviles.
    /// Las utun existen siempre (iCloud, etc.): solo cuentan como VPN si tienen IPv4 (igual que en Mac).
    public static func list() -> [NetInterface] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return [] }
        defer { freeifaddrs(head) }

        var byName: [String: NetInterface] = [:]
        var order: [String] = []
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let ifa = cursor {
            cursor = ifa.pointee.ifa_next
            let flags = Int32(ifa.pointee.ifa_flags)
            guard let sa = ifa.pointee.ifa_addr,
                  flags & IFF_UP != 0, flags & IFF_RUNNING != 0, flags & IFF_LOOPBACK == 0 else { continue }
            let family = Int32(sa.pointee.sa_family)
            guard family == AF_INET || family == AF_INET6 else { continue }
            let name = String(cString: ifa.pointee.ifa_name)
            var entry = byName[name] ?? NetInterface(name: name, index: if_nametoindex(name), ipv4: nil, hasIPv6: false,
                                                     kind: kind(of: name), isVpn: false)
            if family == AF_INET {
                let a = sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
                entry.ipv4 = string(a)
                entry.isVpn = isTunnel(name)
            } else {
                let a6 = sa.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { $0.pointee.sin6_addr }
                // Las direcciones link-local (fe80::) no sirven para salir a internet.
                if !(a6.__u6_addr.__u6_addr8.0 == 0xFE && (a6.__u6_addr.__u6_addr8.1 & 0xC0) == 0x80) {
                    entry.hasIPv6 = true
                }
            }
            if byName[name] == nil { order.append(name) }
            byName[name] = entry
        }
        return order.compactMap { byName[$0] }
    }

    /// ¿Hay una VPN conectada?
    ///
    /// En iPhone NO sirve mirar las interfaces: las llamadas por LTE (VoLTE) y por Wi-Fi usan túneles
    /// ipsec/utun con dirección propia, y la app decía «Tienes una VPN activa» sin haberla (6 dic.).
    /// Se usan los servicios de red que el sistema publica en la configuración de proxies
    /// (__SCOPED__): ahí solo aparecen las VPN configuradas en Ajustes, no los túneles internos.
    public static func vpnActive(_ list: [NetInterface]) -> Bool {
        #if os(iOS)
        guard let settings = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any],
              let scoped = settings["__SCOPED__"] as? [String: Any] else { return false }
        return scoped.keys.contains(where: isVpnService)
        #else
        return list.contains { $0.isVpn }
        #endif
    }

    /// Nombre de un servicio de red publicado por una VPN (utun3, ipsec0, ppp0, tap0, tun0).
    public static func isVpnService(_ name: String) -> Bool {
        ["utun", "ipsec", "ppp", "tap", "tun"].contains { name.hasPrefix($0) }
    }

    static func kind(of name: String) -> LinkType {
        if name == "en0" { return .wifi }
        if name.hasPrefix("pdp_ip") { return .cellular }
        if name.hasPrefix("en") { return .ethernet }
        return .other
    }

    static func isTunnel(_ name: String) -> Bool {
        name.hasPrefix("utun") || name.hasPrefix("ipsec") || name.hasPrefix("ppp")
    }

    static func string(_ addr: in_addr) -> String {
        var a = addr
        var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        inet_ntop(AF_INET, &a, &buf, socklen_t(INET_ADDRSTRLEN))
        return String(cString: buf)
    }
}
