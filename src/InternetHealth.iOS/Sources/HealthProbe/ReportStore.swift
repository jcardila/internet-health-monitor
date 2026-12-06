import Foundation
import HealthCore

/// Guarda la última revisión en el celular (solo localmente, sin enviar nada a ningún servidor).
///
/// La app y el widget comparten la revisión por un App Group. AltStore crea el grupo con la cuenta
/// gratuita, pero le agrega el equipo al final ("group.com.jcardila.internethealthmonitor.ABCDE12345")
/// y deja el nombre real en la llave ALTAppGroups del Info.plist. Si no hay grupo (p. ej. instalada
/// desde Xcode con Personal Team), cada uno guarda la suya y todo sigue funcionando.
public enum ReportStore {
    public static let appGroup = "group.com.jcardila.internethealthmonitor"
    private static let key = "lastReport"

    /// Nombre real del grupo: el que dejó AltStore o, si no, el original.
    static var groupCandidates: [String] {
        let alt = (Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? [])
            .filter { $0.hasPrefix(appGroup) }
        return alt + [appGroup]
    }

    private static let defaults: UserDefaults = {
        for group in groupCandidates
        where FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil {
            if let shared = UserDefaults(suiteName: group) { return shared }
        }
        return .standard
    }()

    /// true si la app y el widget comparten la revisión.
    public static var isShared: Bool { defaults !== UserDefaults.standard }

    public static func save(_ report: CheckReport) {
        guard let data = try? JSONEncoder().encode(report) else { return }
        defaults.set(data, forKey: key)
    }

    public static func load() -> CheckReport? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(CheckReport.self, from: data)
    }
}
