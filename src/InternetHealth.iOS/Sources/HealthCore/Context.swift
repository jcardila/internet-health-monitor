import Foundation

/// Tecnología de la red celular, tal como la informa iOS para cada línea.
public enum RadioTech: String, Codable, Sendable {
    case nr        // 5G
    case lte       // 4G
    case threeG
    case twoG
    case unknown

    public var label: String {
        switch self {
        case .nr: return "5G"
        case .lte: return "LTE"
        case .threeG: return "3G"
        case .twoG: return "2G"
        case .unknown: return "Celular"
        }
    }
}

/// Una línea celular (SIM física o eSIM). iOS no entrega el nombre del operador desde iOS 16:
/// las líneas se llaman "Línea 1", "Línea 2"… en el orden en que iOS las enumera.
public struct CellularLine: Codable, Sendable, Identifiable, Equatable {
    public var id: String
    public var name: String
    /// nil = la línea no tiene servicio en este momento.
    public var radio: RadioTech?
    /// true = iOS informa que esta línea es la de datos celulares.
    public var carriesData: Bool

    public init(id: String, name: String, radio: RadioTech?, carriesData: Bool) {
        self.id = id
        self.name = name
        self.radio = radio
        self.carriesData = carriesData
    }

    public var hasService: Bool { radio != nil }
}

/// Fotografía del entorno de red de un camino (Wi-Fi o datos móviles) en un momento dado.
public struct NetworkContext: Codable, Sendable {
    public var hasConnection: Bool
    public var linkType: LinkType
    public var interfaceName: String?
    public var localAddress: String?
    public var gateway: String?
    /// 0–100 %. En iPhone siempre es nil: iOS no deja leer la señal del Wi-Fi.
    public var wifiSignal: Int?
    public var linkSpeedMbps: Double?
    public var radio: RadioTech?
    public var lineName: String?
    public var vpnActive: Bool

    public init(hasConnection: Bool, linkType: LinkType, interfaceName: String? = nil, localAddress: String? = nil,
                gateway: String? = nil, wifiSignal: Int? = nil, linkSpeedMbps: Double? = nil,
                radio: RadioTech? = nil, lineName: String? = nil, vpnActive: Bool = false) {
        self.hasConnection = hasConnection
        self.linkType = linkType
        self.interfaceName = interfaceName
        self.localAddress = localAddress
        self.gateway = gateway
        self.wifiSignal = wifiSignal
        self.linkSpeedMbps = linkSpeedMbps
        self.radio = radio
        self.lineName = lineName
        self.vpnActive = vpnActive
    }

    public static let none = NetworkContext(hasConnection: false, linkType: .unknown)
}

public struct ProviderHop: Codable, Sendable, Equatable {
    public var address: String
    public var ttl: Int

    public init(address: String, ttl: Int) {
        self.address = address
        self.ttl = ttl
    }
}

public enum IpClassification {
    /// Direcciones privadas de red local (RFC 1918), loopback y link-local.
    public static func isPrivateLan(_ ip: String) -> Bool {
        guard let b = octets(ip) else { return false }
        return b[0] == 10
            || (b[0] == 172 && (16...31).contains(b[1]))
            || (b[0] == 192 && b[1] == 168)
            || b[0] == 127
            || (b[0] == 169 && b[1] == 254)
    }

    /// CGNAT (100.64.0.0/10): ya es red del proveedor.
    public static func isCgnat(_ ip: String) -> Bool {
        guard let b = octets(ip) else { return false }
        return b[0] == 100 && (64...127).contains(b[1])
    }

    /// Un salto pertenece al proveedor si no es una dirección de red local.
    public static func isProviderSide(_ ip: String) -> Bool { octets(ip) != nil && !isPrivateLan(ip) }

    private static func octets(_ ip: String) -> [Int]? {
        let parts = ip.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4, parts.allSatisfy({ (0...255).contains($0) }) else { return nil }
        return parts
    }
}
