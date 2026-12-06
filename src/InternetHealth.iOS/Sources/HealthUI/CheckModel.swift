import Foundation
import HealthCore
import HealthProbe
import SwiftUI
#if canImport(WidgetKit)
import WidgetKit
#endif

/// Estado de la pantalla principal: la última revisión y si hay una en curso.
@MainActor
public final class CheckModel: ObservableObject {
    @Published public private(set) var report: CheckReport?
    @Published public private(set) var running = false
    @Published public private(set) var progress = 0.0

    public init(report: CheckReport? = ReportStore.load()) {
        self.report = report
    }

    /// Al volver a la app: toma la revisión que haya hecho el widget (si es más nueva) y revisa de
    /// nuevo si la última tiene más de 2 minutos.
    public func refreshOnAppear() async {
        if !running, let stored = ReportStore.load(), stored.date > (report?.date ?? .distantPast) {
            report = stored
        }
        await runIfStale()
    }

    /// Revisión automática al abrir la app si la última tiene más de 2 minutos.
    public func runIfStale() async {
        if let r = report, Date().timeIntervalSince(r.date) < 120 { return }
        await run()
    }

    public func run() async {
        guard !running else { return }
        running = true
        progress = 0
        let result = await QuickCheck().run { [weak self] p in
            Task { @MainActor in self?.progress = max(self?.progress ?? 0, p) }
        }
        report = result
        ReportStore.save(result)
        running = false
        progress = 1
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }
}
