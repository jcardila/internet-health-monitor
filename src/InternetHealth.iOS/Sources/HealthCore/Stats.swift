import Foundation

/// Estadísticas de un tramo calculadas sobre una serie de muestras (equivale a LinkStats de Core).
/// Las latencias están en milisegundos. nil significa "sin datos suficientes".
public struct LinkStats: Codable, Sendable, Equatable {
    public var sent: Int
    public var received: Int
    public var lossPct: Double
    public var meanMs: Double?
    public var medianMs: Double?
    public var p95Ms: Double?
    public var minMs: Double?
    public var maxMs: Double?
    public var jitterMs: Double?
    public var lastMs: Double?
    public var trailingLosses: Int

    public init(sent: Int, received: Int, lossPct: Double, meanMs: Double? = nil, medianMs: Double? = nil,
                p95Ms: Double? = nil, minMs: Double? = nil, maxMs: Double? = nil, jitterMs: Double? = nil,
                lastMs: Double? = nil, trailingLosses: Int = 0) {
        self.sent = sent
        self.received = received
        self.lossPct = lossPct
        self.meanMs = meanMs
        self.medianMs = medianMs
        self.p95Ms = p95Ms
        self.minMs = minMs
        self.maxMs = maxMs
        self.jitterMs = jitterMs
        self.lastMs = lastMs
        self.trailingLosses = trailingLosses
    }

    public static let empty = LinkStats(sent: 0, received: 0, lossPct: 0)

    public var hasData: Bool { sent > 0 }
    public var lost: Int { sent - received }
    public var allLost: Bool { sent > 0 && received == 0 }

    /// Calcula las estadísticas de una serie en orden cronológico (nil = muestra perdida).
    /// Mismo cálculo que SampleBuffer.Compute de la versión de escritorio: el jitter es el promedio
    /// de las diferencias absolutas entre respuestas consecutivas (saltando las perdidas).
    ///
    /// `groups` (opcional, mismo largo que `samples`) indica a qué destino se envió cada muestra. Si
    /// se alternan destinos (1.1.1.1, 8.8.8.8, 9.9.9.9), el jitter se calcula solo entre respuestas
    /// consecutivas del MISMO destino: si no, la diferencia normal entre destinos (p. ej. 40 ms) se
    /// contaría como variación y daría una falsa alarma.
    public static func compute(_ samples: [Double?], groups: [Int]? = nil) -> LinkStats {
        guard !samples.isEmpty else { return .empty }
        if let groups, groups.count == samples.count, Set(groups).count > 1 {
            var stats = compute(samples)
            var last: [Int: Double] = [:]
            var sum = 0.0
            var n = 0
            for (v, g) in zip(samples, groups) {
                guard let v else { continue }
                if let prev = last[g] {
                    sum += abs(v - prev)
                    n += 1
                }
                last[g] = v
            }
            stats.jitterMs = n > 0 ? sum / Double(n) : nil
            return stats
        }
        let sent = samples.count
        var trailing = 0
        for s in samples.reversed() {
            if s == nil { trailing += 1 } else { break }
        }
        let values = samples.compactMap { $0 }
        let received = values.count
        let loss = 100.0 * Double(sent - received) / Double(sent)
        guard received > 0 else {
            return LinkStats(sent: sent, received: 0, lossPct: loss, trailingLosses: trailing)
        }
        var jitterSum = 0.0
        var jitterN = 0
        for i in 1..<values.count {
            jitterSum += abs(values[i] - values[i - 1])
            jitterN += 1
        }
        let sorted = values.sorted()
        return LinkStats(
            sent: sent, received: received, lossPct: loss,
            meanMs: values.reduce(0, +) / Double(received),
            medianMs: percentile(sorted, 0.5),
            p95Ms: percentile(sorted, 0.95),
            minMs: sorted.first, maxMs: sorted.last,
            jitterMs: jitterN > 0 ? jitterSum / Double(jitterN) : nil,
            lastMs: values.last,
            trailingLosses: trailing)
    }

    private static func percentile(_ sorted: [Double], _ p: Double) -> Double {
        if sorted.count == 1 { return sorted[0] }
        let pos = p * Double(sorted.count - 1)
        let lo = Int(pos.rounded(.down))
        let hi = Int(pos.rounded(.up))
        if lo == hi { return sorted[lo] }
        return sorted[lo] + (sorted[hi] - sorted[lo]) * (pos - Double(lo))
    }
}

/// Estimación de calidad de voz/video a partir de latencia, jitter y pérdida
/// (modelo E simplificado, ITU-T G.107). Devuelve un MOS entre 1 y 5. Igual que CallQuality de Core.
public enum CallQuality {
    public static func rFactor(rttMs: Double, jitterMs: Double, lossPct: Double) -> Double {
        let effective = rttMs + jitterMs * 2 + 10
        var r = effective < 160 ? 93.2 - effective / 40 : 93.2 - (effective - 120) / 10
        r -= lossPct * 2.5
        return min(max(r, 0), 100)
    }

    public static func mos(rFactor r: Double) -> Double {
        if r <= 0 { return 1 }
        if r >= 100 { return 4.5 }
        let mos = 1 + 0.035 * r + 7e-6 * r * (r - 60) * (100 - r)
        return min(max(mos, 1), 5)
    }

    public static func mos(_ stats: LinkStats) -> Double? {
        guard stats.hasData else { return nil }
        if stats.allLost { return 1 }
        return mos(rFactor: rFactor(rttMs: stats.meanMs ?? 0, jitterMs: stats.jitterMs ?? 0, lossPct: stats.lossPct))
    }

    public static func label(_ mos: Double?) -> String {
        guard let mos else { return "Midiendo…" }
        if mos >= 4.2 { return "Excelente" }
        if mos >= 3.9 { return "Buena" }
        if mos >= 3.5 { return "Aceptable" }
        if mos >= 3.0 { return "Regular" }
        return "Mala"
    }
}
