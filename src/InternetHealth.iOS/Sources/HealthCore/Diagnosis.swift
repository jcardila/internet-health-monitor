import Foundation

/// Todo lo que el motor de diagnóstico necesita saber en un instante (equivale a Assessment de Core,
/// sin tráfico del equipo ni llamadas: en iPhone no se pueden medir).
public struct Assessment: Sendable {
    public var context: NetworkContext
    public var router: LinkStats
    public var routerMeasurable: Bool
    public var providerHop: ProviderHop?
    public var provider: LinkStats
    public var internet: LinkStats
    public var cloud: LinkStats
    public var cloudConsecutiveFailures: Int
    public var dnsConsecutiveFailures: Int
    public var heavyUsage: Bool
    public var captivePortal: Bool?

    public init(context: NetworkContext, router: LinkStats = .empty, routerMeasurable: Bool = false,
                providerHop: ProviderHop? = nil, provider: LinkStats = .empty, internet: LinkStats = .empty,
                cloud: LinkStats = .empty, cloudConsecutiveFailures: Int = 0, dnsConsecutiveFailures: Int = 0,
                heavyUsage: Bool = false, captivePortal: Bool? = nil) {
        self.context = context
        self.router = router
        self.routerMeasurable = routerMeasurable
        self.providerHop = providerHop
        self.provider = provider
        self.internet = internet
        self.cloud = cloud
        self.cloudConsecutiveFailures = cloudConsecutiveFailures
        self.dnsConsecutiveFailures = dnsConsecutiveFailures
        self.heavyUsage = heavyUsage
        self.captivePortal = captivePortal
    }
}

/// Estado de un eslabón para dibujar la cadena.
public struct SegmentState: Codable, Sendable, Identifiable {
    public var segment: Segment
    public var health: Health
    public var measured: Bool
    public var label: String
    public var detail: String

    public var id: Int { segment.rawValue }

    public init(segment: Segment, health: Health, measured: Bool, label: String, detail: String) {
        self.segment = segment
        self.health = health
        self.measured = measured
        self.label = label
        self.detail = detail
    }
}

public struct DiagnosisText: Codable, Sendable {
    public var title: String
    public var summary: String
    public var steps: [String]
    /// Texto corto (máx. 60 caracteres) para el widget, como el de la bandeja en escritorio.
    public var shortText: String

    public init(title: String, summary: String, steps: [String], shortText: String) {
        self.title = title
        self.summary = summary
        self.steps = steps
        self.shortText = shortText
    }
}

public struct Diagnosis: Codable, Sendable {
    public var code: DiagnosisCode
    public var severity: Health
    public var culprit: Segment?
    public var chain: [SegmentState]
    public var text: DiagnosisText
    public var mos: Double?
    public var icmpBlocked: Bool

    public init(code: DiagnosisCode, severity: Health, culprit: Segment?, chain: [SegmentState],
                text: DiagnosisText, mos: Double?, icmpBlocked: Bool) {
        self.code = code
        self.severity = severity
        self.culprit = culprit
        self.chain = chain
        self.text = text
        self.mos = mos
        self.icmpBlocked = icmpBlocked
    }

    /// El eslabón de la cadena para un segmento (en datos móviles no hay router).
    public func node(_ segment: Segment) -> SegmentState? { chain.first { $0.segment == segment } }
}
