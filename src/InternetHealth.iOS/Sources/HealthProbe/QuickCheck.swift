import Foundation
import HealthCore

public struct CloudTarget: Sendable {
    public var host: String
    public var port: UInt16
    public init(_ host: String, _ port: UInt16 = 443) {
        self.host = host
        self.port = port
    }
}

/// Parámetros de la revisión. Destinos iguales a los de escritorio (defaults.json) para que los
/// resultados sean comparables.
public struct CheckOptions: Sendable {
    /// 30 muestras: con menos, una sola pérdida superaría el umbral de 4 % (falsa alarma).
    public var samples = 30
    public var intervalMs = 200
    public var pingTimeoutMs = 1500
    public var internetTargets = ["1.1.1.1", "8.8.8.8", "9.9.9.9"]
    public var hopTarget = "1.1.1.1"
    public var maxHops = 8
    public var cloudTargets = [CloudTarget("teams.microsoft.com"), CloudTarget("outlook.office365.com")]
    /// Mínimo 5 (Thresholds.minSamples) para poder juzgar internet por TCP si la red bloquea el ping.
    public var cloudSamples = 8
    /// Mediciones de datos móviles que se descartan al empezar: con el Wi-Fi conectado el radio
    /// celular está en reposo y las primeras respuestas llegan tarde mientras despierta. Contarlas
    /// inflaba la variación (52 ms en LTE, «Inestable», en el iPhone de Juan el 6 dic.).
    public var cellularWarmup = 4

    public init() {}
}

/// Revisión al momento: mide el Wi-Fi y después los datos móviles, por separado (cada medición sale
/// obligatoriamente por su interfaz), y diagnostica cada camino con el mismo motor y los mismos
/// umbrales del PC. Dura unos 15 segundos.
///
/// Uno detrás del otro y no a la vez: en el iPhone el Wi-Fi y el radio celular comparten antenas y
/// medirlos juntos subía la variación del Wi-Fi (la app y el widget daban resultados distintos).
public final class QuickCheck: @unchecked Sendable {
    public let options: CheckOptions

    public init(options: CheckOptions = CheckOptions()) {
        self.options = options
    }

    public func run(progress: (@Sendable (Double) -> Void)? = nil) async -> CheckReport {
        let lines = CellularInfo.lines()
        let path = await PathSnapshot.current()
        let wantsCellular = !lines.isEmpty || Interfaces.list().contains { $0.kind == .cellular }

        // Con el Wi-Fi conectado, iOS puede tener los datos móviles en reposo: una conexión que exige
        // la red celular los despierta (y deja el DNS en caché para las mediciones).
        if wantsCellular, let t = options.cloudTargets.first {
            _ = await TcpProbe.connect(host: t.host, port: t.port, via: .cellular, timeoutMs: 4000, failOnWaiting: false)
        }

        let ifaces = Interfaces.list()
        let vpn = Interfaces.vpnActive(ifaces)
        let wifiIf = ifaces.first { $0.kind == .wifi && $0.ipv4 != nil }
        let cellIf = ifaces.first { $0.kind == .cellular && $0.ipv4 != nil }
            ?? ifaces.first { $0.kind == .cellular && $0.hasIPv6 }
        let dataLine = lines.first { $0.carriesData }

        let total = options.samples + (wantsCellular ? options.samples + options.cellularWarmup : 0)
        let counter = ProgressCounter(total: total, report: progress)

        var paths = [await measure(.wifi, iface: wifiIf, line: nil, vpn: vpn, counter: counter)]
        if wantsCellular {
            paths.append(await measure(.cellular, iface: cellIf, line: dataLine, vpn: vpn, counter: counter))
        }
        progress?(1)

        return CheckReport(date: Date(), defaultPath: path.primary, paths: paths, lines: lines, vpnActive: vpn)
    }

    // MARK: - Un camino

    private func measure(_ kind: LinkType, iface: NetInterface?, line: CellularLine?, vpn: Bool,
                         counter: ProgressCounter) async -> PathResult {
        let title = kind == .cellular ? "Datos móviles" : "Wi-Fi"
        let subtitle = kind == .cellular
            ? [line?.name, line?.radio?.label].compactMap { $0 }.joined(separator: " · ").nilIfEmpty
            : nil

        let warmup = kind == .cellular ? options.cellularWarmup : 0
        guard let iface else {
            counter.add(options.samples + warmup)
            let ctx = NetworkContext(hasConnection: false, linkType: kind, radio: line?.radio, lineName: line?.name,
                                     vpnActive: vpn)
            return PathResult(kind: kind, title: title, subtitle: subtitle,
                              diagnosis: DiagnosisEngine.diagnose(Assessment(context: ctx)))
        }

        let pinger = IcmpPinger(interfaceIndex: iface.index)
        let canPing = iface.ipv4 != nil

        // 1. Descubrir los saltos (pings con TTL 1, 2, 3… en paralelo).
        var routerAddr: String?
        var hop: ProviderHop?
        if canPing {
            let hops = await discoverHops(pinger)
            if kind != .cellular, let h1 = hops[1], h1.status == .ttlExpired, let a = h1.from,
               IpClassification.isPrivateLan(a) {
                routerAddr = a
            }
            for ttl in hops.keys.sorted() {
                guard let h = hops[ttl], h.status == .ttlExpired, let a = h.from else { continue }
                // En Wi-Fi el proveedor es el primer salto público (CGNAT cuenta). En datos móviles no
                // hay router: el primer salto que responde ya es la red del operador.
                if kind == .cellular || IpClassification.isProviderSide(a) {
                    hop = ProviderHop(address: a, ttl: ttl)
                    break
                }
            }
        }

        // 2. Muestras: internet, router y proveedor cada 200 ms; TCP a Microsoft 365 en paralelo.
        let n = options.samples
        let collector = Collector(samples: n, cloud: options.cloudSamples)
        let opts = options
        let router = routerAddr
        let providerHop = hop
        await withTaskGroup(of: Void.self) { group in
            // Las primeras `warmup` rondas (índices negativos) solo despiertan el radio: no se guardan.
            for i in -warmup..<n {
                group.addTask {
                    try? await Task.sleep(nanoseconds: UInt64((i + warmup) * opts.intervalMs) * 1_000_000)
                    if canPing {
                        async let inet = pinger.ping(opts.internetTargets[Self.targetIndex(i, opts.internetTargets.count)],
                                                     timeoutMs: opts.pingTimeoutMs)
                        async let rt: PingResult? = router == nil ? nil : pinger.ping(router!, timeoutMs: 1000)
                        async let pv: PingResult? = providerHop == nil ? nil
                            : pinger.ping(opts.hopTarget, timeoutMs: opts.pingTimeoutMs, ttl: providerHop!.ttl)
                        let (r1, r2, r3) = await (inet, rt, pv)
                        if i >= 0 { collector.set(i, internet: r1.status == .success ? r1.rttMs : nil,
                                      router: r2.flatMap { $0.responded ? $0.rttMs : nil },
                                      provider: r3.flatMap { $0.responded ? $0.rttMs : nil }) }
                    }
                    counter.add(1)
                }
            }
            let spacing = n * opts.intervalMs / max(1, opts.cloudSamples)
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(warmup * opts.intervalMs) * 1_000_000)
                for j in 0..<opts.cloudSamples {
                    let t = opts.cloudTargets[j % opts.cloudTargets.count]
                    let r = await TcpProbe.connect(host: t.host, port: t.port, via: kind)
                    collector.setCloud(j, r)
                    try? await Task.sleep(nanoseconds: UInt64(spacing) * 1_000_000)
                }
            }
        }

        // 3. Diagnóstico con el mismo motor del PC.
        let routerStats = router == nil ? LinkStats.empty : LinkStats.compute(collector.router)
        let ctx = NetworkContext(hasConnection: true, linkType: kind, interfaceName: iface.name,
                                 localAddress: iface.ipv4, gateway: router, radio: line?.radio,
                                 lineName: line?.name, vpnActive: vpn)
        let a = Assessment(
            context: ctx,
            router: routerStats,
            // Solo se juzga al router si respondió alguna vez (si no, "normal en algunos equipos").
            routerMeasurable: routerStats.received > 0,
            providerHop: hop,
            provider: hop == nil ? .empty : LinkStats.compute(collector.provider),
            internet: canPing
                ? LinkStats.compute(collector.internet, groups: (0..<n).map { $0 % opts.internetTargets.count })
                : LinkStats.compute(Array(repeating: nil, count: n)),
            cloud: LinkStats.compute(collector.cloud.map { $0?.ms },
                                     groups: (0..<opts.cloudSamples).map { $0 % opts.cloudTargets.count }),
            cloudConsecutiveFailures: collector.trailingCloudFailures,
            dnsConsecutiveFailures: collector.trailingDnsFailures)
        return PathResult(kind: kind, title: title, subtitle: subtitle, diagnosis: DiagnosisEngine.diagnose(a),
                          internet: a.internet, router: a.router, provider: a.provider, cloud: a.cloud,
                          routerAddress: router, providerAddress: hop?.address, interfaceName: iface.name)
    }

    /// Destino de la ronda `i`, alternando entre `count` destinos. Las rondas de calentamiento tienen
    /// índice negativo: `i % count` sería negativo y el arreglo se salía de rango (cierre de la 1.0.1, corregido en la 1.0.2).
    static func targetIndex(_ i: Int, _ count: Int) -> Int {
        ((i % count) + count) % count
    }

    /// Pings con TTL 1…maxHops en paralelo hacia el destino de referencia. Si ninguno responde
    /// (p. ej. el celular aún despertaba la red), se intenta una vez más.
    private func discoverHops(_ pinger: IcmpPinger) async -> [Int: PingResult] {
        var result: [Int: PingResult] = [:]
        for _ in 0..<2 {
            let missing = (1...options.maxHops).filter { result[$0]?.responded != true }
            let target = options.hopTarget
            await withTaskGroup(of: (Int, PingResult).self) { group in
                for ttl in missing {
                    group.addTask { (ttl, await pinger.ping(target, timeoutMs: 1000, ttl: ttl)) }
                }
                for await (ttl, r) in group where r.responded { result[ttl] = r }
            }
            if !result.isEmpty { break }
        }
        return result
    }
}

// MARK: - Auxiliares

private final class Collector: @unchecked Sendable {
    private let lock = NSLock()
    private(set) var internet: [Double?]
    private(set) var router: [Double?]
    private(set) var provider: [Double?]
    private(set) var cloud: [TcpResult?]

    init(samples: Int, cloud: Int) {
        internet = Array(repeating: nil, count: samples)
        router = Array(repeating: nil, count: samples)
        provider = Array(repeating: nil, count: samples)
        self.cloud = Array(repeating: nil, count: cloud)
    }

    func set(_ i: Int, internet: Double?, router: Double?, provider: Double?) {
        lock.lock(); defer { lock.unlock() }
        self.internet[i] = internet
        self.router[i] = router
        self.provider[i] = provider
    }

    func setCloud(_ i: Int, _ r: TcpResult) {
        lock.lock(); defer { lock.unlock() }
        cloud[i] = r
    }

    var trailingCloudFailures: Int { cloud.reversed().prefix { $0?.ok != true }.count }
    var trailingDnsFailures: Int { cloud.reversed().prefix { $0?.dnsFailed == true }.count }
}

private final class ProgressCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var done = 0
    private let total: Int
    private let report: (@Sendable (Double) -> Void)?

    init(total: Int, report: (@Sendable (Double) -> Void)?) {
        self.total = max(1, total)
        self.report = report
    }

    func add(_ n: Int) {
        lock.lock()
        done += n
        let value = min(0.99, Double(done) / Double(total))
        lock.unlock()
        report?(value)
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
