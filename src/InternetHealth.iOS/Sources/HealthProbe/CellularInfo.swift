import Foundation
import HealthCore
#if os(iOS)
import CoreTelephony
#endif

/// Líneas celulares (SIM o eSIM) y cuál lleva los datos, según CoreTelephony.
///
/// Límites de iOS (no de la app):
/// - Solo una línea usa datos a la vez. Con «Permitir cambio de datos celulares», iOS puede pasar los
///   datos a la otra línea según la cobertura; la app no puede forzarlo ni elegir la línea.
/// - Desde iOS 16 el nombre del operador no está disponible: las líneas se llaman "Línea 1", "Línea 2".
/// - No hay API pública para la intensidad de la señal (las rayitas).
public enum CellularInfo {
    public static func lines() -> [CellularLine] {
        #if os(iOS)
        let info = CTTelephonyNetworkInfo()
        let techs = info.serviceCurrentRadioAccessTechnology ?? [:]
        let dataId = info.dataServiceIdentifier
        var ids = Set(techs.keys)
        // Las líneas sin servicio no aparecen en serviceCurrentRadioAccessTechnology.
        if let providers = info.serviceSubscriberCellularProviders { ids.formUnion(providers.keys) }
        if let dataId { ids.insert(dataId) }
        return ids.sorted().enumerated().map { i, id in
            CellularLine(id: id, name: "Línea \(i + 1)", radio: techs[id].map(radio), carriesData: id == dataId)
        }
        #else
        return []
        #endif
    }

    #if os(iOS)
    static func radio(_ tech: String) -> RadioTech {
        switch tech {
        case CTRadioAccessTechnologyNR, CTRadioAccessTechnologyNRNSA:
            return .nr
        case CTRadioAccessTechnologyLTE:
            return .lte
        case CTRadioAccessTechnologyWCDMA, CTRadioAccessTechnologyHSDPA, CTRadioAccessTechnologyHSUPA,
             CTRadioAccessTechnologyCDMAEVDORev0, CTRadioAccessTechnologyCDMAEVDORevA,
             CTRadioAccessTechnologyCDMAEVDORevB, CTRadioAccessTechnologyeHRPD:
            return .threeG
        case CTRadioAccessTechnologyGPRS, CTRadioAccessTechnologyEdge, CTRadioAccessTechnologyCDMA1x:
            return .twoG
        default:
            return .unknown
        }
    }
    #endif
}
