import Foundation
import HealthCore
import Network

/// Marca que solo se puede activar una vez (para responder una sola vez a una continuación).
final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func claim() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if done { return false }
        done = true
        return true
    }
}

public struct TcpResult: Sendable {
    public var ok: Bool
    public var ms: Double?
    public var dnsFailed: Bool
}

/// Conexión TCP (DNS + saludo TCP) a un servicio, obligando el camino: Wi-Fi o datos móviles.
/// Es la medición de respaldo cuando una red bloquea el ping, igual que en escritorio.
public enum TcpProbe {
    private static let queue = DispatchQueue(label: "ihm.tcp", qos: .userInitiated)

    public static func connect(host: String, port: UInt16, via type: LinkType?, timeoutMs: Int = 3000,
                               failOnWaiting: Bool = true) async -> TcpResult {
        let params = NWParameters.tcp
        switch type {
        case .wifi: params.requiredInterfaceType = .wifi
        case .cellular: params.requiredInterfaceType = .cellular
        case .ethernet: params.requiredInterfaceType = .wiredEthernet
        default: break
        }
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            return TcpResult(ok: false, ms: nil, dnsFailed: false)
        }
        let conn = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: params)
        let start = DispatchTime.now().uptimeNanoseconds
        let once = Once()
        return await withCheckedContinuation { (cont: CheckedContinuation<TcpResult, Never>) in
            let finish: @Sendable (TcpResult) -> Void = { r in
                guard once.claim() else { return }
                conn.stateUpdateHandler = nil
                conn.cancel()
                cont.resume(returning: r)
            }
            conn.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
                    finish(TcpResult(ok: true, ms: ms, dnsFailed: false))
                case .failed(let e):
                    finish(TcpResult(ok: false, ms: nil, dnsFailed: isDns(e)))
                case .waiting(let e):
                    if failOnWaiting { finish(TcpResult(ok: false, ms: nil, dnsFailed: isDns(e))) }
                default:
                    break
                }
            }
            conn.start(queue: queue)
            queue.asyncAfter(deadline: .now() + .milliseconds(timeoutMs)) {
                finish(TcpResult(ok: false, ms: nil, dnsFailed: false))
            }
        }
    }

    private static func isDns(_ e: NWError) -> Bool {
        if case .dns = e { return true }
        return false
    }
}

/// Estado del camino por defecto según iOS (qué interfaz usa el celular para salir a internet).
public struct PathInfo: Sendable {
    public var satisfied: Bool
    public var primary: LinkType?
}

public enum PathSnapshot {
    public static func current(timeoutMs: Int = 1500) async -> PathInfo {
        let monitor = NWPathMonitor()
        let once = Once()
        let queue = DispatchQueue(label: "ihm.path")
        return await withCheckedContinuation { (cont: CheckedContinuation<PathInfo, Never>) in
            monitor.pathUpdateHandler = { path in
                guard once.claim() else { return }
                monitor.cancel()
                let primary: LinkType?
                if path.usesInterfaceType(.wifi) { primary = .wifi }
                else if path.usesInterfaceType(.cellular) { primary = .cellular }
                else if path.usesInterfaceType(.wiredEthernet) { primary = .ethernet }
                else { primary = nil }
                cont.resume(returning: PathInfo(satisfied: path.status == .satisfied, primary: primary))
            }
            monitor.start(queue: queue)
            queue.asyncAfter(deadline: .now() + .milliseconds(timeoutMs)) {
                guard once.claim() else { return }
                monitor.cancel()
                cont.resume(returning: PathInfo(satisfied: false, primary: nil))
            }
        }
    }
}
