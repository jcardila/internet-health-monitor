import Foundation

/// Resultado de medir un camino (Wi-Fi o datos móviles).
public struct PathResult: Codable, Sendable, Identifiable {
    public var kind: LinkType
    /// "Wi-Fi" o "Datos móviles".
    public var title: String
    /// Para datos móviles: línea y tecnología ("Línea 2 · 5G").
    public var subtitle: String?
    public var diagnosis: Diagnosis
    public var internet: LinkStats
    public var router: LinkStats
    public var provider: LinkStats
    public var cloud: LinkStats
    public var routerAddress: String?
    public var providerAddress: String?
    public var interfaceName: String?

    public var id: String { kind.rawValue }

    public init(kind: LinkType, title: String, subtitle: String?, diagnosis: Diagnosis, internet: LinkStats = .empty,
                router: LinkStats = .empty, provider: LinkStats = .empty, cloud: LinkStats = .empty,
                routerAddress: String? = nil, providerAddress: String? = nil, interfaceName: String? = nil) {
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.diagnosis = diagnosis
        self.internet = internet
        self.router = router
        self.provider = provider
        self.cloud = cloud
        self.routerAddress = routerAddress
        self.providerAddress = providerAddress
        self.interfaceName = interfaceName
    }

    public var severity: Health { diagnosis.severity }
    public var isConnected: Bool { diagnosis.code != .noConnection }

    /// Las estadísticas que se usaron para juzgar internet (TCP si la red bloquea el ping).
    public var endToEnd: LinkStats { diagnosis.icmpBlocked ? cloud : internet }
}

/// Resultado completo de una revisión: los dos caminos y el estado de cada línea celular.
public struct CheckReport: Codable, Sendable {
    public var date: Date
    /// Camino que el celular usa por defecto en este momento (iOS prefiere el Wi-Fi si funciona).
    public var defaultPath: LinkType?
    public var paths: [PathResult]
    public var lines: [CellularLine]
    public var vpnActive: Bool

    public init(date: Date, defaultPath: LinkType?, paths: [PathResult], lines: [CellularLine], vpnActive: Bool) {
        self.date = date
        self.defaultPath = defaultPath
        self.paths = paths
        self.lines = lines
        self.vpnActive = vpnActive
    }

    public var wifi: PathResult? { paths.first { $0.kind == .wifi } }
    public var cellular: PathResult? { paths.first { $0.kind == .cellular } }

    /// El camino en uso: el que iOS usa por defecto o, si no se sabe, el primero conectado.
    public var current: PathResult? {
        if let d = defaultPath, let p = paths.first(where: { $0.kind == d && $0.isConnected }) { return p }
        return paths.first { $0.isConnected } ?? paths.first
    }

    /// El camino que mejor funciona: menor gravedad y, a igual gravedad, mejor calidad estimada.
    public var best: PathResult? {
        let measured = paths.filter { $0.isConnected && $0.severity != .unknown }
        return measured.min { a, b in
            if a.severity != b.severity { return a.severity < b.severity }
            return (a.diagnosis.mos ?? 0) > (b.diagnosis.mos ?? 0)
        }
    }

    /// Gravedad general: la del camino en uso.
    public var severity: Health { current?.severity ?? .down }

    /// Frase principal: el estado del camino en uso y, si el otro funciona claramente mejor, la sugerencia.
    public var headline: String {
        guard let current, current.isConnected else { return "Sin conexión a internet" }
        if let best, best.kind != current.kind, best.severity < current.severity, current.severity.isProblem {
            return "\(best.title) funciona mejor que \(current.title)"
        }
        if current.severity == .good { return "Todo bien por \(current.title)" }
        return current.diagnosis.text.shortText
    }

    /// Resumen en texto para compartir (WhatsApp, Teams, correo…).
    public func summaryText() -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "es_CO")
        df.dateStyle = .medium
        df.timeStyle = .short
        var lines: [String] = ["Monitor de Conexión (iPhone) · \(df.string(from: date))", headline, ""]
        for p in paths {
            var head = "\(p.title)"
            if let s = p.subtitle { head += " (\(s))" }
            if p.kind == defaultPath { head += " [en uso]" }
            lines.append("\(head): \(p.severity.label) — \(p.diagnosis.text.title)")
            if p.isConnected {
                let e = p.endToEnd
                var m: [String] = []
                if let med = e.medianMs { m.append("latencia \(Int(med.rounded())) ms") }
                if let j = e.jitterMs { m.append("variación \(Int(j.rounded())) ms") }
                if e.hasData { m.append("pérdida \(Int(e.lossPct.rounded())) %") }
                m.append("calidad \(CallQuality.label(p.diagnosis.mos).lowercased())")
                lines.append("  " + m.joined(separator: " · "))
                lines.append("  Cadena: " + p.diagnosis.chain.map { "\($0.label) \(Self.symbol($0.health))" }.joined(separator: " → "))
            }
        }
        if !self.lines.isEmpty {
            lines.append("")
            for l in self.lines {
                let state = l.radio.map { $0.label } ?? "sin servicio"
                lines.append("\(l.name): \(state)\(l.carriesData ? " · lleva los datos" : "")")
            }
        }
        if vpnActive { lines.append("VPN activa") }
        return lines.joined(separator: "\n")
    }

    /// Símbolo de estado en texto (el estado nunca depende solo del color).
    public static func symbol(_ h: Health) -> String {
        switch h {
        case .good: return "✓"
        case .fair: return "!"
        case .poor: return "!!"
        case .down: return "✕"
        case .unknown: return "…"
        }
    }
}

extension CheckReport {
    /// Datos de ejemplo para vistas previas y para el widget antes de la primera revisión.
    public static var sample: CheckReport {
        let wifiCtx = NetworkContext(hasConnection: true, linkType: .wifi)
        let wifi = Assessment(context: wifiCtx, router: .sample(4), routerMeasurable: true,
                              providerHop: ProviderHop(address: "181.49.1.1", ttl: 2), provider: .sample(9),
                              internet: .sample(24), cloud: .sample(40, count: 8))
        let cellCtx = NetworkContext(hasConnection: true, linkType: .cellular, radio: .nr, lineName: "Línea 2")
        let cell = Assessment(context: cellCtx, providerHop: ProviderHop(address: "10.0.0.1", ttl: 1),
                              provider: .sample(30), internet: .sample(48, lost: 2), cloud: .sample(60, count: 8))
        return CheckReport(
            date: Date(), defaultPath: .wifi,
            paths: [
                PathResult(kind: .wifi, title: "Wi-Fi", subtitle: nil, diagnosis: DiagnosisEngine.diagnose(wifi),
                           internet: wifi.internet, router: wifi.router, provider: wifi.provider, cloud: wifi.cloud),
                PathResult(kind: .cellular, title: "Datos móviles", subtitle: "Línea 2 · 5G",
                           diagnosis: DiagnosisEngine.diagnose(cell), internet: cell.internet,
                           provider: cell.provider, cloud: cell.cloud),
            ],
            lines: [CellularLine(id: "1", name: "Línea 1", radio: .lte, carriesData: false),
                    CellularLine(id: "2", name: "Línea 2", radio: .nr, carriesData: true)],
            vpnActive: false)
    }
}

extension LinkStats {
    /// Serie estable de ejemplo (para vistas previas).
    public static func sample(_ ms: Double, count: Int = 30, lost: Int = 0) -> LinkStats {
        var s: [Double?] = (0..<count).map { ms + Double($0 % 3) }
        for i in 0..<min(lost, count) { s[i * max(1, count / max(1, lost))] = nil }
        return compute(s)
    }
}
