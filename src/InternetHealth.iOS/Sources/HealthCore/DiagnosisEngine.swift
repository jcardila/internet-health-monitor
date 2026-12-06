import Foundation

/// Motor de diagnóstico: traducción de Core/Diagnosis/DiagnosisEngine.cs con los mismos principios.
/// Primero se evalúa la experiencia de extremo a extremo; solo si es mala se busca el eslabón
/// culpable. Así, un router que responde lento al ping no genera alarmas si todo funciona.
///
/// Diferencias en datos móviles: no hay router (la cadena es Tu celular → Celular → Operador →
/// Internet) y el enlace se juzga por la tecnología de la red (5G/LTE/3G/2G).
public enum DiagnosisEngine {
    public static func diagnose(_ a: Assessment) -> Diagnosis {
        let ctx = a.context
        let cellular = ctx.linkType == .cellular

        if !ctx.hasConnection {
            let chain = buildChain(a, link: .down, router: .unknown, provider: .unknown, internet: .unknown,
                                   e2e: .down, code: .noConnection, culprit: .link, severity: .down)
            return Diagnosis(code: .noConnection, severity: .down, culprit: .link, chain: chain,
                             text: Messages.build(.noConnection, a), mos: 1, icmpBlocked: false)
        }

        let link = Thresholds.link(ctx)

        // Redes que bloquean el ping: si todo el ICMP se pierde pero el TCP 443 funciona, se usa el TCP.
        let icmpBlocked = a.internet.sent >= Thresholds.minSamples && a.internet.allLost
            && a.cloud.received > 0 && a.cloudConsecutiveFailures == 0
        let (e2e, mos) = Thresholds.endToEnd(icmpBlocked ? a.cloud : a.internet)

        var router: Health = a.routerMeasurable ? Thresholds.router(a.router) : .unknown
        var provider: Health = a.providerHop != nil ? Thresholds.provider(a.provider) : .unknown

        // Si internet funciona, un salto que no responde simplemente filtra el ping.
        if e2e == .good || e2e == .fair {
            if provider == .down { provider = .unknown }
            if router == .down { router = .unknown }
        }
        // Si la experiencia es buena, las pérdidas o demoras en saltos intermedios son solo baja
        // prioridad del ICMP en esos equipos: no son un problema.
        if e2e == .good {
            if router > .good { router = .good }
            if provider > .good { provider = .good }
        }

        let cloud: Health = a.cloud.sent == 0 ? .unknown : a.cloudConsecutiveFailures >= 3 ? .down : .good
        let dnsFailing = a.dnsConsecutiveFailures >= 3

        var code: DiagnosisCode
        var culprit: Segment?
        var severity: Health

        if a.captivePortal == true {
            code = .captivePortal; culprit = .router; severity = .down
        } else if e2e == .unknown {
            code = .checking; culprit = nil; severity = .unknown
        } else if e2e == .down {
            severity = .down
            if a.routerMeasurable && router == .down {
                let weakWifi = ctx.linkType == .wifi && link >= .poor
                code = weakWifi ? .weakWifi : .routerUnreachable
                culprit = weakWifi ? .link : .router
            } else if cellular && link >= .poor {
                code = .weakCellular; culprit = .link
            } else {
                code = .noInternet; culprit = .provider
            }
        } else if e2e == .good {
            if cloud == .down {
                code = .cloudUnreachable; culprit = .internet; severity = .fair
            } else if dnsFailing {
                code = .dnsIssue; culprit = .internet; severity = .fair
            } else if link >= .poor {
                code = .goodButWeakLink; culprit = .link; severity = .good
            } else {
                code = .allGood; culprit = nil; severity = .good
            }
        } else if cellular {
            severity = e2e
            if link >= .fair {
                code = .weakCellular; culprit = .link
            } else if provider >= .fair {
                code = .providerIssue; culprit = .provider
            } else if provider == .good {
                code = .externalIssue; culprit = .internet
            } else {
                code = .degraded; culprit = nil
            }
        } else {
            severity = e2e
            let linkIsCulprit = (link >= .poor && router != .good) || (link == .fair && router >= .fair)
            if linkIsCulprit {
                code = ctx.linkType == .wifi ? .weakWifi : .cableIssue; culprit = .link
            } else if router >= .fair {
                code = .localNetwork; culprit = .router
            } else if a.heavyUsage {
                code = .deviceBusy; culprit = .device
            } else if provider >= .fair {
                code = .providerIssue; culprit = .provider
            } else if router == .good && provider == .good {
                code = .externalIssue; culprit = .internet
            } else if router == .good {
                code = .providerIssue; culprit = .provider
            } else {
                code = .degraded; culprit = nil
            }
        }

        var internetNode = e2e.worst(cloud == .down ? .fair : .unknown)
        if dnsFailing { internetNode = internetNode.worst(.fair) }
        let chain = buildChain(a, link: link, router: router, provider: provider, internet: internetNode,
                               e2e: e2e, code: code, culprit: culprit, severity: severity)
        return Diagnosis(code: code, severity: severity, culprit: culprit, chain: chain,
                         text: Messages.build(code, a), mos: mos, icmpBlocked: icmpBlocked)
    }

    private static func buildChain(_ a: Assessment, link: Health, router: Health, provider: Health,
                                   internet: Health, e2e: Health, code: DiagnosisCode, culprit: Segment?,
                                   severity: Health) -> [SegmentState] {
        let ctx = a.context
        let cellular = ctx.linkType == .cellular
        func mark(_ s: Segment, _ h: Health) -> Health { culprit == s && severity > .good ? h.worst(severity) : h }

        let device = SegmentState(segment: .device, health: mark(.device, ctx.hasConnection ? .good : .unknown),
                                  measured: true, label: "Tu celular", detail: "Funcionando")

        let linkLabel: String
        switch ctx.linkType {
        case .wifi: linkLabel = "Wi-Fi"
        case .ethernet: linkLabel = "Cable"
        case .cellular: linkLabel = "Celular"
        default: linkLabel = "Conexión"
        }
        let linkDetail: String
        if !ctx.hasConnection {
            linkDetail = cellular ? "Sin datos móviles" : "Desconectado"
        } else if cellular {
            let parts = [ctx.lineName, ctx.radio?.label].compactMap { $0 }
            linkDetail = parts.isEmpty ? "Conectado" : parts.joined(separator: " · ")
        } else if let q = ctx.wifiSignal {
            linkDetail = "Señal \(q) %"
        } else {
            linkDetail = "Conectado"
        }
        let linkState = SegmentState(segment: .link, health: mark(.link, link), measured: ctx.hasConnection,
                                     label: linkLabel, detail: linkDetail)

        let routerState: SegmentState
        if code == .noConnection {
            routerState = SegmentState(segment: .router, health: .unknown, measured: false, label: "Router", detail: "Sin datos")
        } else if !a.routerMeasurable {
            routerState = SegmentState(segment: .router, health: mark(.router, .unknown), measured: false, label: "Router",
                                       detail: "No responde a las pruebas (normal en algunos equipos)")
        } else {
            routerState = SegmentState(segment: .router, health: mark(.router, router), measured: true, label: "Router",
                                       detail: statsDetail(a.router))
        }

        let providerLabel = cellular ? "Operador" : "Proveedor"
        let providerState: SegmentState
        if a.providerHop == nil || provider == .unknown {
            let detail: String
            if code == .noInternet { detail = "Sin salida a internet" }
            else if code == .noConnection { detail = "Sin datos" }
            else if a.providerHop != nil { detail = "No responde a las pruebas" }
            else { detail = "Sin datos" }
            providerState = SegmentState(segment: .provider, health: mark(.provider, .unknown), measured: false,
                                         label: providerLabel, detail: detail)
        } else {
            providerState = SegmentState(segment: .provider, health: mark(.provider, provider), measured: true,
                                         label: providerLabel, detail: statsDetail(a.provider))
        }

        let internetDetail = e2e == .down ? "Sin respuesta" : statsDetail(a.internet.allLost ? a.cloud : a.internet)
        let internetState = SegmentState(segment: .internet, health: mark(.internet, internet),
                                         measured: e2e != .unknown, label: "Internet", detail: internetDetail)

        return cellular
            ? [device, linkState, providerState, internetState]
            : [device, linkState, routerState, providerState, internetState]
    }

    static func statsDetail(_ s: LinkStats) -> String {
        if !s.hasData { return "Sin datos" }
        if s.allLost { return "Sin respuesta" }
        let ms = s.medianMs ?? s.meanMs ?? 0
        return s.lossPct >= 1
            ? "\(Int(ms.rounded())) ms · pérdida \(Int(s.lossPct.rounded())) %"
            : "\(Int(ms.rounded())) ms"
    }
}
