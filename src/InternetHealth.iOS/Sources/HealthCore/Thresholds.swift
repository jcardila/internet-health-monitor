import Foundation

/// Umbrales de clasificación. Son los MISMOS valores de Core/Diagnosis/Thresholds.cs, para que el
/// resultado del iPhone sea comparable con el del PC. Si cambias uno allá, cámbialo aquí.
/// Se basan en la guía de red de Microsoft Teams (RTT < 100 ms, jitter < 30 ms, pérdida < 1 %), con
/// margen para el ruido del ping y así evitar falsas alarmas.
public enum Thresholds {
    public static let minSamples = 5

    // --- Extremo a extremo (internet) ---
    public static let goodMos = 4.0
    public static let fairMos = 3.5
    public static let e2eFairLoss = 4.0     // % (≥ 2 de 30 muestras)
    public static let e2ePoorLoss = 10.0
    public static let e2eFairJitter = 30.0
    public static let e2ePoorJitter = 60.0
    public static let e2eFairRtt = 150.0
    public static let e2ePoorRtt = 300.0
    public static let e2eDownLoss = 90.0

    // --- Red local (router): los routers dan baja prioridad al ping, umbrales holgados ---
    public static let routerFairLoss = 4.0
    public static let routerPoorLoss = 10.0
    public static let routerFairMedian = 40.0
    public static let routerPoorMedian = 100.0
    public static let routerFairJitter = 25.0
    public static let routerPoorJitter = 50.0

    // --- Primer salto del proveedor ---
    public static let providerFairLoss = 4.0
    public static let providerPoorLoss = 10.0
    public static let providerFairMedian = 60.0
    public static let providerPoorMedian = 150.0
    public static let providerFairJitter = 30.0
    public static let providerPoorJitter = 60.0

    // --- Enlace local ---
    public static let wifiPoorSignal = 35
    public static let wifiFairSignal = 55
    public static let wifiPoorRate = 12.0
    public static let wifiFairRate = 40.0

    public static func endToEnd(_ s: LinkStats) -> (health: Health, mos: Double?) {
        if s.sent < minSamples { return (.unknown, nil) }
        if s.lossPct >= e2eDownLoss { return (.down, 1) }
        let mos = CallQuality.mos(s) ?? 1
        let jitter = s.jitterMs ?? 0, rtt = s.meanMs ?? 0
        if s.lossPct >= e2ePoorLoss || jitter > e2ePoorJitter || rtt > e2ePoorRtt || mos < fairMos { return (.poor, mos) }
        if s.lossPct >= e2eFairLoss || jitter > e2eFairJitter || rtt > e2eFairRtt || mos < goodMos { return (.fair, mos) }
        return (.good, mos)
    }

    public static func router(_ s: LinkStats) -> Health {
        if s.sent < minSamples { return .unknown }
        if s.lossPct >= e2eDownLoss { return .down }
        let med = s.medianMs ?? 0, jit = s.jitterMs ?? 0
        if s.lossPct >= routerPoorLoss || med > routerPoorMedian || jit > routerPoorJitter { return .poor }
        if s.lossPct >= routerFairLoss || med > routerFairMedian || jit > routerFairJitter { return .fair }
        return .good
    }

    public static func provider(_ s: LinkStats) -> Health {
        if s.sent < minSamples { return .unknown }
        if s.lossPct >= e2eDownLoss { return .down }
        let med = s.medianMs ?? 0, jit = s.jitterMs ?? 0
        if s.lossPct >= providerPoorLoss || med > providerPoorMedian || jit > providerPoorJitter { return .poor }
        if s.lossPct >= providerFairLoss || med > providerFairMedian || jit > providerFairJitter { return .fair }
        return .good
    }

    /// Salud del enlace local. En iPhone no hay señal del Wi-Fi (iOS no la entrega): el Wi-Fi solo
    /// se juzga por sus mediciones. En datos móviles se usa la tecnología de la red (5G/LTE/3G/2G).
    public static func link(_ ctx: NetworkContext) -> Health {
        if !ctx.hasConnection { return .down }
        switch ctx.linkType {
        case .wifi:
            var h = Health.good
            if let q = ctx.wifiSignal {
                h = h.worst(q < wifiPoorSignal ? .poor : q < wifiFairSignal ? .fair : .good)
            }
            if let r = ctx.linkSpeedMbps, r > 0 {
                h = h.worst(r < wifiPoorRate ? .poor : r < wifiFairRate ? .fair : .good)
            }
            return h
        case .cellular:
            return cellular(ctx.radio)
        default:
            return .good
        }
    }

    /// 5G y LTE alcanzan para video; 3G es justo; 2G no alcanza. Sin dato no se culpa a la red.
    public static func cellular(_ radio: RadioTech?) -> Health {
        switch radio {
        case .threeG: return .fair
        case .twoG: return .poor
        default: return .good
        }
    }
}
