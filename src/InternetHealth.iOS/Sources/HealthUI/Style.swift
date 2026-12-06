import HealthCore
import SwiftUI

/// Paleta de estados común a todas las versiones (CLAUDE.md): el estado nunca depende solo del
/// color, siempre va con símbolo y texto.
public extension Health {
    var color: Color {
        switch self {
        case .good: return Color(hex: 0x0CA30C)
        case .fair: return Color(hex: 0xFAB219)
        case .poor: return Color(hex: 0xEC835A)
        case .down: return Color(hex: 0xD03B3B)
        case .unknown: return Color(hex: 0x898781)
        }
    }

    var symbol: String {
        switch self {
        case .good: return "checkmark.circle.fill"
        case .fair: return "exclamationmark.triangle.fill"
        case .poor: return "exclamationmark.octagon.fill"
        case .down: return "xmark.circle.fill"
        case .unknown: return "ellipsis.circle.fill"
        }
    }
}

public extension LinkType {
    var symbol: String {
        switch self {
        case .wifi: return "wifi"
        case .cellular: return "antenna.radiowaves.left.and.right"
        case .ethernet: return "cable.connector"
        default: return "network"
        }
    }
}

public extension Segment {
    func symbol(cellular: Bool) -> String {
        switch self {
        case .device: return "iphone"
        case .link: return cellular ? "antenna.radiowaves.left.and.right" : "wifi"
        case .router: return "wifi.router"
        case .provider: return "building.2"
        case .internet: return "globe"
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

/// Insignia de estado: símbolo + texto, sobre el color del estado.
public struct StatusBadge: View {
    let health: Health
    var text: String?

    public init(_ health: Health, text: String? = nil) {
        self.health = health
        self.text = text
    }

    public var body: some View {
        Label(text ?? health.label, systemImage: health.symbol)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(health.color)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(health.color.opacity(0.14), in: Capsule())
    }
}
