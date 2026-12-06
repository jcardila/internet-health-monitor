import AppIntents
import HealthCore
import HealthProbe
import HealthUI
import SwiftUI
import WidgetKit

/// Botón del widget: revisa la conexión sin abrir la app (iOS 17+).
public struct RevisarConexionIntent: AppIntent {
    public static var title: LocalizedStringResource = "Revisar conexión"
    public static var description = IntentDescription("Mide el Wi-Fi y los datos móviles y actualiza el widget.")

    public init() {}

    public func perform() async throws -> some IntentResult {
        let report = await QuickCheck().run()
        ReportStore.save(report)
        return .result()
    }
}

public struct ConexionEntry: TimelineEntry {
    public let date: Date
    public let report: CheckReport?
}

/// Muestra la última revisión. Si tiene más de una hora, el widget hace una revisión propia cuando
/// iOS lo actualiza (iOS decide cuándo; suele ser cada hora o más). Es un "monitoreo ligero" que no
/// gasta batería de forma apreciable.
public struct ConexionProvider: TimelineProvider {
    static let refresh: TimeInterval = 60 * 60

    public init() {}

    public func placeholder(in context: Context) -> ConexionEntry {
        ConexionEntry(date: Date(), report: .sample)
    }

    public func getSnapshot(in context: Context, completion: @escaping (ConexionEntry) -> Void) {
        completion(ConexionEntry(date: Date(), report: ReportStore.load() ?? .sample))
    }

    public func getTimeline(in context: Context, completion: @escaping (Timeline<ConexionEntry>) -> Void) {
        Task {
            var report = ReportStore.load()
            if report == nil || Date().timeIntervalSince(report!.date) > Self.refresh - 300 {
                let fresh = await QuickCheck().run()
                ReportStore.save(fresh)
                report = fresh
            }
            let entry = ConexionEntry(date: Date(), report: report)
            completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(Self.refresh))))
        }
    }
}

public struct ConexionWidget: Widget {
    public static let kind = "ConexionWidget"

    public init() {}

    public var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: ConexionProvider()) { entry in
            ConexionWidgetView(entry: entry)
        }
        .configurationDisplayName("Estado de la conexión")
        .description("El Wi-Fi y los datos móviles de un vistazo. Toca ↻ para revisar de nuevo.")
        .supportedFamilies(Self.families)
    }

    #if os(iOS)
    static let families: [WidgetFamily] = [.systemSmall, .systemMedium, .accessoryRectangular]
    #else
    static let families: [WidgetFamily] = [.systemSmall, .systemMedium]
    #endif
}

struct ConexionWidgetView: View {
    let entry: ConexionEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if let r = entry.report {
                Group {
                    switch family {
                    case .systemMedium: medium(r)
                    #if os(iOS)
                    case .accessoryRectangular: rectangular(r)
                    #endif
                    default: small(r)
                    }
                }
                .invalidatableContent()
            } else {
                VStack(alignment: .leading) {
                    Text("Sin revisiones aún").font(.headline)
                    Spacer()
                    refreshButton
                }
            }
        }
        .containerBackground(.fill.tertiary, for: .widget)
    }

    /// Hora de la última revisión. Mientras el botón ↻ mide (~15 s), iOS atenúa los datos marcados
    /// con invalidatableContent() hasta que llega el resultado nuevo (WidgetKit no redibuja a mitad
    /// de la acción: probado en el simulador).
    private func stamp(_ r: CheckReport) -> some View {
        Text(r.date, style: .time).font(.caption2).foregroundStyle(.secondary)
    }

    private var refreshButton: some View {
        Button(intent: RevisarConexionIntent()) {
            Image(systemName: "arrow.clockwise")
                .font(.body.weight(.semibold))
        }
        .buttonStyle(.bordered)
        .accessibilityLabel("Revisar conexión")
    }

    private func small(_ r: CheckReport) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: r.severity.symbol).foregroundStyle(r.severity.color)
                Text(r.current?.title ?? "Conexión").font(.headline).lineLimit(1)
            }
            Text(r.headline).font(.caption).lineLimit(3)
            Spacer(minLength: 0)
            HStack(alignment: .bottom) {
                stamp(r)
                Spacer()
                refreshButton
            }
        }
    }

    private func medium(_ r: CheckReport) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                ForEach(r.paths) { p in pathColumn(p, inUse: p.kind == r.current?.kind && p.isConnected) }
            }
            Spacer(minLength: 0)
            HStack(alignment: .bottom) {
                Text(r.headline).font(.caption).lineLimit(2)
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    refreshButton
                    stamp(r)
                }
            }
        }
    }

    private func pathColumn(_ p: PathResult, inUse: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(p.title, systemImage: p.kind.symbol)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
            if let s = p.subtitle {
                Text(s).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            Label(p.severity.label, systemImage: p.severity.symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(p.severity.color)
                .lineLimit(1)
            if let ms = p.endToEnd.medianMs, p.isConnected {
                Text("\(Int(ms.rounded())) ms\(inUse ? " · en uso" : "")")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    #if os(iOS)
    private func rectangular(_ r: CheckReport) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(r.paths) { p in
                Label("\(p.title): \(p.severity.label)", systemImage: p.severity.symbol)
                    .font(.caption)
                    .lineLimit(1)
            }
            stamp(r)
        }
    }
    #endif
}
