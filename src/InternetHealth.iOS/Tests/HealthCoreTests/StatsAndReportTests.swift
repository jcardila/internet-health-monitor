import Foundation
import Testing
@testable import HealthCore
@testable import HealthProbe

@Test func statsComputeLossMedianAndJitter() {
    let s = LinkStats.compute([10, nil, 20, 30, nil])
    #expect(s.sent == 5)
    #expect(s.received == 3)
    #expect(abs(s.lossPct - 40) < 0.001)
    #expect(s.medianMs == 20)
    #expect(s.jitterMs == 10)
    #expect(s.trailingLosses == 1)
    #expect(s.lastMs == 30)
}

@Test func jitterIsMeasuredPerTargetWhenTargetsAlternate() {
    // Caso real (hotspot del iPhone, 6 dic.): 1.1.1.1 responde ~40 ms más lento que 8.8.8.8 y
    // 9.9.9.9. Alternando destinos, el jitter "mezclado" daba ~35 ms (falsa alarma de inestable).
    var samples: [Double?] = []
    for i in 0..<30 {
        let base: Double = i % 3 == 0 ? 70 : 30
        samples.append(base + Double(i % 2))
    }
    let groups = (0..<30).map { $0 % 3 }
    #expect((LinkStats.compute(samples).jitterMs ?? 0) > 25)
    let s = LinkStats.compute(samples, groups: groups)
    #expect((s.jitterMs ?? 99) <= 1)
    #expect(s.received == 30)
    #expect(s.medianMs == LinkStats.compute(samples).medianMs)
}

@Test func oneLossInThirtyIsBelowTheFairThreshold() {
    // Con 30 muestras, 1 pérdida = 3,3 %: no debe ser alarma (mismo criterio que en el PC).
    let s = Build.steady(25, 30, lost: 1)
    #expect(s.lossPct < Thresholds.e2eFairLoss)
}

@Test func mosMatchesDesktopValues() {
    // Mismos valores que CallQuality.cs para una conexión típica.
    let r = CallQuality.rFactor(rttMs: 25, jitterMs: 2, lossPct: 0)
    #expect(abs(r - (93.2 - 39.0 / 40)) < 0.0001)
    #expect(CallQuality.label(CallQuality.mos(rFactor: r)) == "Excelente")
}

@Test func reportSuggestsTheBetterPath() throws {
    var r = CheckReport.sample
    // Wi-Fi con problemas y datos móviles bien → sugerir los datos.
    let badWifi = Assessment(context: Build.wifi(), router: Build.steady(3), routerMeasurable: true,
                             providerHop: ProviderHop(address: "181.49.1.1", ttl: 2),
                             provider: Build.steady(9), internet: Build.steady(60, 30, lost: 5, wobble: 30),
                             cloud: Build.steady(40, 6))
    r.paths[0].diagnosis = DiagnosisEngine.diagnose(badWifi)
    let goodCell = Assessment(context: Build.cellular(.nr), providerHop: ProviderHop(address: "10.0.0.1", ttl: 1),
                              provider: Build.steady(20), internet: Build.steady(35), cloud: Build.steady(50, 6))
    r.paths[1].diagnosis = DiagnosisEngine.diagnose(goodCell)
    #expect(r.best?.kind == .cellular)
    #expect(r.headline == "Datos móviles funciona mejor que Wi-Fi")
    #expect(r.summaryText().contains("[en uso]"))
}

@Test func reportRoundTripsAsJson() throws {
    let data = try JSONEncoder().encode(CheckReport.sample)
    let back = try JSONDecoder().decode(CheckReport.self, from: data)
    #expect(back.paths.count == 2)
    #expect(back.lines.count == 2)
}

// MARK: - Paquetes ICMP (como MacPinger de la versión de Mac)

@Test func icmpChecksumIsValid() {
    var packet = IcmpPacket.echoRequest(id: 0x1234, sequence: 7)
    #expect(IcmpPacket.checksum(packet) == 0) // la suma de un paquete con su checksum da 0
    packet[8] ^= 0xFF
    #expect(IcmpPacket.checksum(packet) != 0)
}

@Test func icmpParsesEchoReplyAndTimeExceeded() {
    let request = IcmpPacket.echoRequest(id: 0xABCD, sequence: 3)
    var reply = request
    reply[0] = 0 // echo reply
    let ipHeader: [UInt8] = [0x45] + Array(repeating: 0, count: 19)
    #expect(IcmpPacket.parse(ipHeader + reply, id: 0xABCD, sequence: 3) == .success)
    #expect(IcmpPacket.parse(reply, id: 0xABCD, sequence: 3) == .success)       // sin cabecera IP
    #expect(IcmpPacket.parse(ipHeader + reply, id: 0xABCD, sequence: 4) == nil) // otro ping
    // Tiempo excedido: cabecera IP + ICMP tipo 11 + cabecera IP original + 8 bytes del paquete original.
    let exceeded: [UInt8] = ipHeader + [11, 0, 0, 0, 0, 0, 0, 0] + ipHeader + Array(request[0..<8])
    #expect(IcmpPacket.parse(exceeded, id: 0xABCD, sequence: 3) == .ttlExpired)
}

@Test func ipClassification() {
    #expect(IpClassification.isPrivateLan("192.168.1.1"))
    #expect(IpClassification.isPrivateLan("10.20.0.1"))
    #expect(!IpClassification.isPrivateLan("181.49.1.1"))
    #expect(IpClassification.isCgnat("100.64.3.1"))
    #expect(IpClassification.isProviderSide("100.64.3.1"))
    #expect(!IpClassification.isProviderSide("172.16.0.1"))
}

@Test func vpnServicesAreRecognizedButNotTheNormalLinks() {
    // Servicios que publica una VPN configurada en Ajustes…
    #expect(Interfaces.isVpnService("utun3"))
    #expect(Interfaces.isVpnService("ipsec0"))
    #expect(Interfaces.isVpnService("ppp0"))
    // …y los que existen siempre (Wi-Fi y datos móviles) no cuentan.
    #expect(!Interfaces.isVpnService("en0"))
    #expect(!Interfaces.isVpnService("pdp_ip0"))
}

@Test func reportStoreLooksForTheGroupThatAltStoreCreated() {
    // Fuera de un .app con ALTAppGroups solo queda el nombre original.
    #expect(ReportStore.groupCandidates.last == ReportStore.appGroup)
}

@Test func warmupRoundsPickAValidTarget() {
    // Las rondas de calentamiento de los datos móviles usan índices negativos (-4…-1).
    for i in -4..<30 {
        let t = QuickCheck.targetIndex(i, 3)
        #expect((0..<3).contains(t))
    }
    // Las rondas que sí se guardan conservan el destino de siempre (el jitter se agrupa por destino).
    #expect(QuickCheck.targetIndex(4, 3) == 4 % 3)
}
