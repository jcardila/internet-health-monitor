import HealthCore
import SwiftUI

/// Pantalla principal: botón de revisar, resumen, una tarjeta por camino (Wi-Fi y datos móviles) y
/// el estado de cada línea celular.
public struct ContentView: View {
    @StateObject private var model: CheckModel
    @Environment(\.scenePhase) private var scenePhase

    public init() {
        _model = StateObject(wrappedValue: CheckModel())
    }

    init(model: CheckModel) {
        _model = StateObject(wrappedValue: model)
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    summary
                    checkButton
                    if let r = model.report {
                        ForEach(r.paths) { p in
                            PathCard(path: p, inUse: p.kind == r.current?.kind && p.isConnected)
                        }
                        if !r.lines.isEmpty { LinesCard(lines: r.lines) }
                        ShareLink(item: r.summaryText()) {
                            Label("Compartir resultado", systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                    Text("Mide el Wi-Fi y los datos móviles por separado, con los mismos criterios del Monitor de Conexión del computador. Los datos se quedan en tu celular.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(16)
            }
            .navigationTitle("Conexión")
        }
        .task { await model.runIfStale() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await model.refreshOnAppear() } }
        }
    }

    @ViewBuilder private var summary: some View {
        if let r = model.report {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Image(systemName: r.severity.symbol)
                        .font(.title)
                        .foregroundStyle(r.severity.color)
                    Text(r.headline)
                        .font(.title3.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text("Revisado \(r.date, format: .relative(presentation: .named))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } else {
            Text(model.running
                 ? "Midiendo el Wi-Fi y los datos móviles. Toma unos 15 segundos."
                 : "Toca «Revisar conexión» para medir el Wi-Fi y los datos móviles.")
                .foregroundStyle(.secondary)
        }
    }

    private var checkButton: some View {
        VStack(spacing: 8) {
            Button {
                Task { await model.run() }
            } label: {
                Label(model.running ? "Revisando…" : "Revisar conexión", systemImage: "arrow.clockwise")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(model.running)
            if model.running {
                ProgressView(value: model.progress)
            }
        }
    }
}

/// Tarjeta de un camino: estado, explicación, cadena de eslabones, métricas y qué hacer.
struct PathCard: View {
    let path: PathResult
    let inUse: Bool
    @State private var showSteps = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(path.title).font(.headline)
                        if let s = path.subtitle {
                            Text(s).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                } icon: {
                    Image(systemName: path.kind.symbol)
                }
                if inUse {
                    Text("En uso")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.tint.opacity(0.15), in: Capsule())
                }
                Spacer()
                StatusBadge(path.severity)
            }

            Text(path.diagnosis.text.title).font(.subheadline.weight(.semibold))
            Text(path.diagnosis.text.summary)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if path.isConnected {
                ChainView(chain: path.diagnosis.chain, cellular: path.kind == .cellular,
                          culprit: path.diagnosis.culprit, severity: path.severity)
                MetricsRow(path: path)
            }

            if !path.diagnosis.text.steps.isEmpty {
                DisclosureGroup("Qué puedes hacer", isExpanded: $showSteps) {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(path.diagnosis.text.steps.enumerated()), id: \.offset) { i, step in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text("\(i + 1).").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                                Text(step).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(.top, 6)
                }
                .font(.subheadline.weight(.semibold))
            }
        }
        .padding(14)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 14))
        .onAppear { showSteps = path.severity.isProblem }
    }
}

/// Cadena de eslabones: Tu celular → Wi-Fi/Celular → (Router) → Proveedor/Operador → Internet.
struct ChainView: View {
    let chain: [SegmentState]
    let cellular: Bool
    let culprit: Segment?
    let severity: Health

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(chain.enumerated()), id: \.offset) { i, node in
                if i > 0 {
                    Rectangle()
                        .fill(.secondary.opacity(0.4))
                        .frame(height: 2)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 17)
                }
                VStack(spacing: 4) {
                    ZStack(alignment: .bottomTrailing) {
                        Image(systemName: node.segment.symbol(cellular: cellular))
                            .font(.system(size: 16))
                            .frame(width: 36, height: 36)
                            .background(node.health.color.opacity(node.measured ? 0.18 : 0.08), in: Circle())
                            .foregroundStyle(node.measured ? node.health.color : .secondary)
                        Image(systemName: node.health.symbol)
                            .font(.system(size: 11))
                            .foregroundStyle(node.health.color)
                            .background(Circle().fill(.background))
                    }
                    Text(node.label).font(.caption2.weight(.semibold)).lineLimit(1)
                    if culprit == node.segment && severity.isProblem {
                        Text("Aquí falla").font(.caption2).foregroundStyle(node.health.color)
                    }
                }
                .fixedSize()
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(node.label): \(node.health.label). \(node.detail)")
            }
        }
    }
}

struct MetricsRow: View {
    let path: PathResult

    var body: some View {
        let e = path.endToEnd
        HStack(spacing: 0) {
            metric("Latencia", e.medianMs.map { "\(Int($0.rounded())) ms" } ?? "—")
            metric("Variación", e.jitterMs.map { "\(Int($0.rounded())) ms" } ?? "—")
            metric("Pérdida", e.hasData ? "\(Int(e.lossPct.rounded())) %" : "—")
            metric("Calidad", CallQuality.label(path.diagnosis.mos))
        }
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.subheadline.weight(.semibold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Estado de cada línea (SIM o eSIM) y cuál lleva los datos.
struct LinesCard: View {
    let lines: [CellularLine]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Líneas", systemImage: "simcard.2").font(.headline)
            ForEach(lines) { line in
                HStack {
                    Text(line.name)
                    Spacer()
                    if line.carriesData {
                        Text("Datos")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.tint.opacity(0.15), in: Capsule())
                    }
                    if let radio = line.radio {
                        Label(radio.label, systemImage: "checkmark.circle.fill")
                            .foregroundStyle(Health.good.color)
                    } else {
                        Label("Sin servicio", systemImage: "xmark.circle.fill")
                            .foregroundStyle(Health.down.color)
                    }
                }
                .font(.subheadline)
            }
            Text("Solo una línea usa datos a la vez. Con «Permitir cambio de datos celulares», iOS puede pasar los datos a la otra según la cobertura; la medición de datos móviles corresponde a la línea que iOS informa como de datos.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 14))
    }
}

// Vista previa en Xcode (PreviewProvider en vez de #Preview: la macro no existe sin Xcode).
struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView(model: CheckModel(report: .sample))
    }
}
