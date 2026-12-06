import Foundation

/// Textos para el usuario, adaptados al celular. Mismas reglas que Core/Diagnosis/Messages.cs:
/// español claro, segunda persona, frases cortas, sin jerga, sin culpar, y neutros respecto a si la
/// red Wi-Fi es propia o ajena (nunca "tu router" a secas). El texto corto tiene máximo 60 caracteres.
public enum Messages {
    static let routerRestartStep =
        "Si tienes acceso al router o módem (por ejemplo, en casa), reinícialo: desconéctalo de la corriente 15 segundos, vuelve a conectarlo y espera 2 a 3 minutos."
    static let useCellularStep = "Mientras tanto, desactiva el Wi-Fi para usar los datos móviles."
    static let useWifiStep = "Si hay una red Wi-Fi confiable cerca, conéctate a ella."
    static let otherLineStep =
        "Si tienes dos líneas, prueba con los datos de la otra: Ajustes → Celular → Datos celulares."
    static let airplaneStep = "Activa el modo avión 10 segundos y desactívalo para que el celular busque de nuevo la red."
    static let coverageStep = "Muévete a un lugar con mejor cobertura (cerca de una ventana o al aire libre)."
    static let shareStep = "Si el problema continúa, usa «Compartir» para tener la evidencia a mano."

    public static func build(_ code: DiagnosisCode, _ a: Assessment?) -> DiagnosisText {
        let ctx = a?.context
        let cellular = ctx?.linkType == .cellular
        let radio = ctx?.radio?.label ?? "celular"

        var text: DiagnosisText
        switch code {
        case .checking:
            text = .init(title: "Revisando tu conexión…",
                         summary: "Estamos tomando mediciones. Esto toma unos segundos.",
                         steps: [], shortText: "Revisando la conexión…")

        case .allGood:
            text = .init(title: "Todo bien",
                         summary: cellular
                             ? "Los datos móviles están estables. Videos, videollamadas y apps deberían funcionar sin problemas."
                             : "La conexión Wi-Fi está estable. Videos, videollamadas y apps deberían funcionar sin problemas.",
                         steps: [], shortText: "Conexión estable")

        case .goodButWeakLink:
            text = cellular
                ? .init(title: "Funciona, pero la red celular es lenta",
                        summary: "Por ahora todo responde bien, pero estás en una red \(radio). Los videos podrían verse en baja calidad o detenerse.",
                        steps: [coverageStep, useWifiStep],
                        shortText: "Estable, pero en red \(radio)")
                : .init(title: "Funciona, pero el Wi-Fi conecta lento",
                        summary: "Por ahora todo funciona, pero el Wi-Fi está conectando a baja velocidad. Si empeora un poco podrías tener cortes.",
                        steps: ["Acércate al router o al punto de acceso Wi-Fi."],
                        shortText: "Estable, pero el Wi-Fi conecta lento")

        case .cloudUnreachable:
            text = .init(title: "Microsoft 365 no responde por esta conexión",
                         summary: "Tienes internet, pero no logramos conectarnos con Microsoft 365 (Teams, Outlook). Puede ser una falla temporal del servicio o un bloqueo en esta red.",
                         steps: ["Espera unos minutos y vuelve a revisar.",
                                 cellular ? useWifiStep : "Prueba con los datos móviles para ver si es esta red.",
                                 shareStep],
                         shortText: "Microsoft 365 no responde")

        case .dnsIssue:
            text = .init(title: "Hay problemas para encontrar sitios web",
                         summary: "La conexión funciona, pero el servicio que traduce los nombres de los sitios (DNS) está fallando. Algunas páginas o apps podrían no abrir.",
                         steps: cellular
                             ? [airplaneStep, otherLineStep]
                             : ["Desactiva el Wi-Fi y vuelve a activarlo.", routerRestartStep, useCellularStep],
                         shortText: "Problemas de DNS")

        case .weakWifi:
            text = .init(title: "La señal Wi-Fi está causando problemas",
                         summary: "Tu celular está conectado al Wi-Fi, pero la señal es débil y se están perdiendo datos. Por eso los videos se detienen o las llamadas se cortan, aunque veas las rayitas.",
                         steps: ["Acércate al router o al punto de acceso Wi-Fi, o quita obstáculos entre ambos.",
                                 "Si hay una red de 5 GHz disponible (su nombre suele terminar en «5G»), conéctate a ella.",
                                 "Desactiva el Wi-Fi y vuelve a activarlo.",
                                 useCellularStep],
                         shortText: "Problemas por señal Wi-Fi débil")

        case .weakCellular:
            text = .init(title: "La señal celular está causando problemas",
                         summary: "Estás en una red \(radio) y se están perdiendo datos o hay demoras. Por eso los videos se detienen o las llamadas se cortan, aunque veas las rayitas.",
                         steps: [coverageStep, useWifiStep, airplaneStep, otherLineStep],
                         shortText: "Problemas por señal celular débil")

        case .cableIssue:
            text = .init(title: "La conexión por cable tiene problemas",
                         summary: "Se están perdiendo datos entre el equipo y la red por el cable.",
                         steps: ["Revisa que el cable o adaptador esté bien conectado.", shareStep],
                         shortText: "Problemas en la conexión por cable")

        case .localNetwork:
            text = .init(title: "Hay problemas entre tu celular y el router",
                         summary: "La comunicación entre tu celular y el router de esta red Wi-Fi es inestable. El problema está en la red local, no en el proveedor de internet.",
                         steps: ["Acércate al router o al punto de acceso Wi-Fi.",
                                 "Desactiva el Wi-Fi y vuelve a activarlo.",
                                 routerRestartStep,
                                 useCellularStep],
                         shortText: "Problemas en la red Wi-Fi local")

        case .routerUnreachable:
            text = .init(title: "Tu celular no logra comunicarse con el router",
                         summary: "Tu celular está conectado al Wi-Fi, pero el router no responde. Sin esa comunicación no hay internet.",
                         steps: ["Desactiva el Wi-Fi y vuelve a activarlo.",
                                 "Si otros equipos en el mismo lugar tampoco tienen internet, el problema es del router.",
                                 routerRestartStep,
                                 useCellularStep],
                         shortText: "El router no responde")

        case .deviceBusy:
            text = .init(title: "Tu celular está usando mucho internet",
                         summary: "Tu celular está enviando o recibiendo muchos datos y eso está saturando la conexión.",
                         steps: ["Pausa descargas, actualizaciones de apps y copias de seguridad de iCloud en curso."],
                         shortText: "Tu celular está saturando la conexión")

        case .providerIssue:
            text = cellular
                ? .init(title: "La red del operador está inestable",
                        summary: "Tu celular está en una red \(radio), pero hay pérdidas o demoras dentro de la red del operador. Suele ser congestión en la zona o una falla temporal.",
                        steps: ["Espera unos minutos y vuelve a revisar.", airplaneStep, otherLineStep, useWifiStep],
                        shortText: "Problemas en la red del operador")
                : .init(title: "La salida a internet de esta red Wi-Fi está inestable",
                        summary: "Tu celular y su conexión con el router funcionan bien. El problema está entre el router y el proveedor de internet.",
                        steps: [routerRestartStep,
                                "Si el problema continúa más de 10 minutos, quien administra esa red debe llamar al proveedor de internet.",
                                useCellularStep],
                        shortText: "Problemas en la salida a internet")

        case .externalIssue:
            text = .init(title: "El problema no está en tu celular ni en tu conexión",
                         summary: cellular
                             ? "Tu celular y la red del operador responden bien. La lentitud viene de más allá: de internet o del servicio en línea."
                             : "Tu celular, el Wi-Fi y la red local funcionan bien. La lentitud viene de más allá: del proveedor de internet o del servicio en línea.",
                         steps: ["Espera unos minutos; estos problemas suelen ser temporales.",
                                 cellular ? useWifiStep : "Prueba con los datos móviles para comparar.",
                                 shareStep],
                         shortText: "Problema externo (no es tu celular)")

        case .degraded:
            text = cellular
                ? .init(title: "Tus datos móviles están inestables",
                        summary: "Detectamos pérdidas o demoras hacia internet. No podemos precisar si es la red del operador o algo más allá, porque sus equipos no responden a nuestras pruebas.",
                        steps: [coverageStep, airplaneStep, otherLineStep, useWifiStep],
                        shortText: "Datos móviles inestables")
                : .init(title: "Tu conexión Wi-Fi a internet está inestable",
                        summary: "Detectamos pérdidas o demoras hacia internet. No podemos precisar el punto exacto porque el router de esta red no responde a nuestras pruebas.",
                        steps: ["Acércate al router o al punto de acceso Wi-Fi.", routerRestartStep, useCellularStep],
                        shortText: "Conexión inestable")

        case .noInternet:
            text = cellular
                ? .init(title: "Los datos móviles no tienen internet",
                        summary: "La línea tiene red, pero no logramos llegar a internet por los datos móviles.",
                        steps: ["Revisa que los datos móviles estén activados y que la línea tenga plan o saldo de datos.",
                                airplaneStep, otherLineStep],
                        shortText: "Sin internet por datos móviles")
                : .init(title: "Esta red Wi-Fi no tiene internet",
                        summary: "Tu celular está conectado al Wi-Fi, pero la red no tiene salida a internet en este momento.",
                        steps: ["Revisa si otros equipos en el mismo lugar tienen internet.",
                                routerRestartStep,
                                "Si sigue sin internet, quien administra esa red debe llamar al proveedor de internet.",
                                useCellularStep],
                        shortText: "Sin internet por Wi-Fi")

        case .noConnection:
            text = cellular
                ? .init(title: "No hay datos móviles",
                        summary: "No hay una conexión de datos móviles activa: puede faltar cobertura, estar desactivados los datos o el modo avión.",
                        steps: ["Revisa en Ajustes → Celular que los datos celulares estén activados.", airplaneStep],
                        shortText: "Sin datos móviles")
                : .init(title: "No estás conectado a un Wi-Fi",
                        summary: "Tu celular no está conectado a ninguna red Wi-Fi.",
                        steps: ["Si quieres comparar, conéctate a una red Wi-Fi y vuelve a revisar."],
                        shortText: "Sin Wi-Fi")

        case .captivePortal:
            text = .init(title: "Esta red pide iniciar sesión",
                         summary: "Estás conectado a una red que requiere aceptar condiciones o iniciar sesión antes de dar internet (común en hoteles, aeropuertos y redes de invitados).",
                         steps: ["Abre Safari: debería mostrarse la página de inicio de sesión de la red."],
                         shortText: "La red pide iniciar sesión")
        }

        if let ctx, ctx.vpnActive,
           ![.allGood, .checking, .noConnection, .captivePortal].contains(code) {
            text.steps.insert("Tienes una VPN activa. Si no la necesitas en este momento, desconéctala y revisa si mejora.",
                              at: max(0, text.steps.count - 1))
        }
        return text
    }
}
