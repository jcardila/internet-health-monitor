import Foundation
import HealthCore
import HealthProbe

// Prueba en el Mac de las mediciones del iPhone (mismo código): `swift run ihm-probe`.
// En el Mac solo hay Wi-Fi (o cable en en0); los datos móviles solo existen en el iPhone.
// Con --json imprime el resultado completo.

let json = CommandLine.arguments.contains("--json")
print("Revisando la conexión (unos 15 segundos)…")
let report = await QuickCheck().run()
if json {
    let enc = JSONEncoder()
    enc.outputFormatting = [.prettyPrinted, .sortedKeys]
    enc.dateEncodingStrategy = .iso8601
    print(String(decoding: try enc.encode(report), as: UTF8.self))
} else {
    print(report.summaryText())
    for p in report.paths where p.isConnected {
        print("")
        print("[\(p.title)] interfaz \(p.interfaceName ?? "-"), router \(p.routerAddress ?? "-"), proveedor \(p.providerAddress ?? "-")")
        print("  internet: \(describe(p.internet))")
        print("  router:   \(describe(p.router))")
        print("  proveedor:\(describe(p.provider))")
        print("  M365 TCP: \(describe(p.cloud))")
        for step in p.diagnosis.text.steps { print("  - \(step)") }
    }
}

func describe(_ s: LinkStats) -> String {
    guard s.hasData else { return " sin datos" }
    func f(_ v: Double?) -> String { v.map { String(format: "%.1f", $0) } ?? "-" }
    return " \(s.received)/\(s.sent) resp., pérdida \(String(format: "%.1f", s.lossPct)) %, mediana \(f(s.medianMs)) ms, jitter \(f(s.jitterMs)) ms"
}
