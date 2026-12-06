import Foundation

// Equivalente en Swift de Core/Model (versión de escritorio). Mismos nombres y mismo orden.

/// Salud de un tramo o del conjunto. El orden numérico es el orden de gravedad.
public enum Health: Int, Codable, Sendable, Comparable, CaseIterable {
    case unknown = 0
    case good = 1
    case fair = 2
    case poor = 3
    case down = 4

    public static func < (lhs: Health, rhs: Health) -> Bool { lhs.rawValue < rhs.rawValue }

    public func worst(_ other: Health) -> Health { Swift.max(self, other) }

    public var isProblem: Bool { self >= .fair }

    /// Etiqueta corta para mostrar al usuario.
    public var label: String {
        switch self {
        case .good: return "Buena"
        case .fair: return "Inestable"
        case .poor: return "Con problemas"
        case .down: return "Sin conexión"
        case .unknown: return "Verificando"
        }
    }
}

/// Eslabones de la cadena de conexión, en el orden en que viaja el tráfico.
public enum Segment: Int, Codable, Sendable {
    case device = 0
    case link = 1      // Wi-Fi o red celular
    case router = 2    // puerta de enlace de la red Wi-Fi (no existe en datos móviles)
    case provider = 3  // primer salto del proveedor de internet o del operador celular
    case internet = 4
}

public enum LinkType: String, Codable, Sendable {
    case unknown
    case wifi
    case ethernet
    case cellular
    case other

    public var label: String {
        switch self {
        case .wifi: return "Wi-Fi"
        case .ethernet: return "Cable"
        case .cellular: return "Datos móviles"
        case .other: return "Otra"
        case .unknown: return "Desconocida"
        }
    }
}

public enum DiagnosisCode: String, Codable, Sendable, CaseIterable {
    case checking
    case allGood
    case goodButWeakLink
    case cloudUnreachable
    case dnsIssue
    case weakWifi
    case cableIssue
    case localNetwork
    case routerUnreachable
    case deviceBusy
    case providerIssue
    case externalIssue
    case degraded
    case noInternet
    case noConnection
    case captivePortal
    /// Solo en iPhone: red celular lenta (3G/2G) y con problemas.
    case weakCellular
}
