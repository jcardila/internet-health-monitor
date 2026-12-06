import Testing
@testable import HealthCore

/// Constructores de escenarios: equivalen a tests/InternetHealth.Core.Tests/Builders.cs.
enum Build {
    static func stats(_ samples: Double?...) -> LinkStats { LinkStats.compute(samples) }

    static func steady(_ ms: Double, _ count: Int = 30, lost: Int = 0, wobble: Double = 0) -> LinkStats {
        var list: [Double?] = []
        for i in 0..<count {
            let lostSoFar = list.filter { $0 == nil }.count
            let isLost = lost > 0 && i % max(1, count / lost) == 0 && lostSoFar < lost
            list.append(isLost ? nil : ms + (i % 2 == 0 ? wobble : -wobble))
        }
        return LinkStats.compute(list)
    }

    static func allLost(_ count: Int = 30) -> LinkStats { LinkStats.compute(Array(repeating: nil, count: count)) }

    static func wifi(vpn: Bool = false) -> NetworkContext {
        NetworkContext(hasConnection: true, linkType: .wifi, interfaceName: "en0", localAddress: "192.168.1.20",
                       gateway: "192.168.1.1", vpnActive: vpn)
    }

    static func cellular(_ radio: RadioTech = .lte) -> NetworkContext {
        NetworkContext(hasConnection: true, linkType: .cellular, interfaceName: "pdp_ip0", radio: radio, lineName: "Línea 2")
    }

    static func assess(ctx: NetworkContext? = nil, router: LinkStats? = nil, routerMeasurable: Bool? = nil,
                       provider: LinkStats? = nil, hopKnown: Bool = true, internet: LinkStats? = nil,
                       cloud: LinkStats? = nil, cloudFailures: Int = 0, dnsFailures: Int = 0,
                       captive: Bool? = false) -> Assessment {
        let c = ctx ?? wifi()
        let isCell = c.linkType == .cellular
        return Assessment(
            context: c,
            router: isCell ? .empty : (router ?? steady(3)),
            routerMeasurable: routerMeasurable ?? !isCell,
            providerHop: hopKnown ? ProviderHop(address: "181.49.1.1", ttl: 3) : nil,
            provider: provider ?? steady(9),
            internet: internet ?? steady(25),
            cloud: cloud ?? steady(40, 6),
            cloudConsecutiveFailures: cloudFailures,
            dnsConsecutiveFailures: dnsFailures,
            captivePortal: captive)
    }
}

private func D(_ a: Assessment) -> Diagnosis { DiagnosisEngine.diagnose(a) }

// MARK: - Escenarios portados de DiagnosisTests.cs (deben dar lo mismo que en el PC)

@Test func healthyConnectionIsAllGood() {
    let d = D(Build.assess())
    #expect(d.code == .allGood)
    #expect(d.severity == .good)
    #expect(d.chain.count == 5)
    #expect(d.chain.allSatisfy { $0.health == .good })
}

@Test func routerSlowToPingDoesNotRaiseAlarmWhenInternetIsFine() {
    let router = Build.stats(3, 80, nil, 4, 95, 3, nil, 5, 70, 4, 3, 90)
    let d = D(Build.assess(router: router))
    #expect(d.code == .allGood)
    #expect(d.node(.router)?.health == .good)
}

@Test func singleLostInternetPingIsNotAProblem() {
    #expect(D(Build.assess(internet: Build.steady(25, 30, lost: 1))).severity == .good)
}

@Test func localLossBlamesLocalNetwork() {
    let d = D(Build.assess(router: Build.steady(10, 30, lost: 4, wobble: 5), internet: Build.steady(40, 30, lost: 4)))
    #expect(d.code == .localNetwork)
    #expect(d.culprit == .router)
}

@Test func cleanLanButLossyProviderBlamesProvider() {
    let d = D(Build.assess(provider: Build.steady(15, 30, lost: 4), internet: Build.steady(40, 30, lost: 4)))
    #expect(d.code == .providerIssue)
    #expect(d.culprit == .provider)
}

@Test func cleanLanAndProviderMeansExternalProblem() {
    let d = D(Build.assess(internet: Build.steady(40, 30, lost: 4)))
    #expect(d.code == .externalIssue)
    #expect(d.culprit == .internet)
}

@Test func cleanLanUnknownProviderBlamesExitToInternet() {
    #expect(D(Build.assess(hopKnown: false, internet: Build.steady(40, 30, lost: 4))).code == .providerIssue)
}

@Test func routerThatIgnoresPingGivesNeutralDiagnosis() {
    let d = D(Build.assess(router: Build.allLost(), routerMeasurable: false, hopKnown: false,
                           internet: Build.steady(40, 30, lost: 4)))
    #expect(d.code == .degraded)
    #expect(d.node(.router)?.measured == false)
}

@Test func noInternetWhenRouterOk() {
    let d = D(Build.assess(provider: Build.allLost(), internet: Build.allLost(), cloud: Build.allLost(6), cloudFailures: 6))
    #expect(d.code == .noInternet)
    #expect(d.severity == .down)
}

@Test func routerUnreachableWhenRouterStopsAnswering() {
    let d = D(Build.assess(router: Build.allLost(), internet: Build.allLost(), cloud: Build.allLost(6), cloudFailures: 6))
    #expect(d.code == .routerUnreachable)
    #expect(d.culprit == .router)
}

@Test func icmpBlockedNetworksUseTcpMeasurements() {
    let d = D(Build.assess(provider: Build.allLost(), internet: Build.allLost(), cloud: Build.steady(35, 10)))
    #expect(d.icmpBlocked)
    #expect(d.code == .allGood)
}

@Test func microsoft365UnreachableWhileInternetOk() {
    let d = D(Build.assess(cloudFailures: 3))
    #expect(d.code == .cloudUnreachable)
    #expect(d.severity == .fair)
}

@Test func captivePortalHasPriority() {
    let d = D(Build.assess(internet: Build.allLost(), cloud: Build.allLost(6), cloudFailures: 6, captive: true))
    #expect(d.code == .captivePortal)
}

@Test func disconnected() {
    let d = D(Build.assess(ctx: NetworkContext(hasConnection: false, linkType: .wifi)))
    #expect(d.code == .noConnection)
    #expect(d.severity == .down)
}

@Test func tooFewSamplesMeansChecking() {
    #expect(D(Build.assess(internet: Build.stats(20, 21))).code == .checking)
}

@Test func vpnAddsAHintWhenThereAreProblems() {
    let bad = D(Build.assess(ctx: Build.wifi(vpn: true), internet: Build.steady(40, 30, lost: 4)))
    #expect(bad.text.steps.joined(separator: " ").contains("VPN"))
    let ok = D(Build.assess(ctx: Build.wifi(vpn: true)))
    #expect(!ok.text.steps.joined(separator: " ").contains("VPN"))
}

@Test func highJitterAloneDegradesQuality() {
    #expect(D(Build.assess(internet: Build.steady(40, 30, wobble: 35))).severity >= .fair)
}

// MARK: - Datos móviles (solo iPhone)

@Test func cellularChainHasNoRouter() {
    let d = D(Build.assess(ctx: Build.cellular(.nr)))
    #expect(d.code == .allGood)
    #expect(d.chain.map(\.label) == ["Tu celular", "Celular", "Operador", "Internet"])
    #expect(d.node(.link)?.detail == "Línea 2 · 5G")
}

@Test func cellularLossWithGoodRadioAndLossyOperatorBlamesOperator() {
    let d = D(Build.assess(ctx: Build.cellular(.lte), provider: Build.steady(30, 30, lost: 4),
                           internet: Build.steady(60, 30, lost: 4)))
    #expect(d.code == .providerIssue)
    #expect(d.text.title.contains("operador"))
    #expect(!d.text.steps.joined().contains("router"))
}

@Test func cellularProblemsOn3gBlameTheSignal() {
    let d = D(Build.assess(ctx: Build.cellular(.threeG), internet: Build.steady(120, 30, lost: 4, wobble: 40)))
    #expect(d.code == .weakCellular)
    #expect(d.culprit == .link)
}

@Test func cellularWithOperatorNotAnsweringIsNeutral() {
    let d = D(Build.assess(ctx: Build.cellular(.lte), hopKnown: false, internet: Build.steady(60, 30, lost: 4)))
    #expect(d.code == .degraded)
}

@Test func cellularOperatorSlowToPingIsIgnoredWhenInternetIsFine() {
    let d = D(Build.assess(ctx: Build.cellular(.lte), provider: Build.steady(30, 30, lost: 8, wobble: 40)))
    #expect(d.code == .allGood)
}

@Test func cellularNoInternet() {
    let d = D(Build.assess(ctx: Build.cellular(.lte), provider: Build.allLost(), internet: Build.allLost(),
                           cloud: Build.allLost(6), cloudFailures: 6))
    #expect(d.code == .noInternet)
    #expect(d.text.title.contains("datos móviles"))
}

@Test func cellularOn2gWorkingIsInformative() {
    let d = D(Build.assess(ctx: Build.cellular(.twoG)))
    #expect(d.code == .goodButWeakLink)
    #expect(d.severity == .good)
    #expect(d.text.shortText.contains("2G"))
}

// MARK: - Textos

@Test func messagesAreNeutralAndShortTextsFit() {
    for ctx in [Build.wifi(), Build.cellular(.threeG), Build.wifi(vpn: true)] {
        for code in DiagnosisCode.allCases {
            let t = Messages.build(code, Build.assess(ctx: ctx))
            let all = ([t.title, t.summary] + t.steps).joined(separator: " ")
            #expect(!(all.lowercased().contains("tu router") && !all.contains("Si tienes acceso")), "\(code)")
            #expect(t.shortText.count <= 60, "\(code): texto corto muy largo")
        }
    }
}

@Test func chainLabelsFitUnderEachNode() {
    for ctx in [Build.wifi(), Build.cellular()] {
        for node in D(Build.assess(ctx: ctx)).chain {
            #expect(node.label.count <= 10, "etiqueta muy larga: \(node.label)")
        }
    }
}
