// swift-tools-version:5.10
// Paquete con todo lo que no depende de Xcode: la lógica del diagnóstico (HealthCore), las
// mediciones de red (HealthProbe), las pantallas (HealthUI) y el widget (ConexionWidgetKit).
// Compila y se prueba en el Mac con las herramientas de línea de comandos (`swift test`).
// El proyecto de Xcode (project.yml) usa este mismo paquete para armar la app de iPhone.
import PackageDescription

let package = Package(
    name: "InternetHealthKit",
    defaultLocalization: "es",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "InternetHealthKit", targets: ["HealthCore", "HealthProbe", "HealthUI"]),
        .executable(name: "ihm-probe", targets: ["ProbeCLI"]),
    ],
    targets: [
        .target(name: "HealthCore"),
        .target(name: "HealthProbe", dependencies: ["HealthCore"]),
        .target(name: "HealthUI", dependencies: ["HealthCore", "HealthProbe"]),
        // El widget se compila aquí solo para verificarlo en el Mac; en el iPhone lo arma la
        // extensión de Xcode con los mismos archivos (más WidgetBundle.swift, que tiene @main).
        .target(name: "ConexionWidgetKit", dependencies: ["HealthCore", "HealthProbe", "HealthUI"],
                path: "Widget", exclude: ["WidgetBundle.swift"]),
        .executableTarget(name: "ProbeCLI", dependencies: ["HealthCore", "HealthProbe"]),
        .testTarget(name: "HealthCoreTests", dependencies: ["HealthCore", "HealthProbe"]),
    ]
)
