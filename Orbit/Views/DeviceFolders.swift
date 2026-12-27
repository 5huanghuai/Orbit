import SwiftUI
import UniformTypeIdentifiers

extension DeviceFolder.Tint {
    var color: Color {
        switch self {
        case .blue: .init(red: 0.04, green: 0.50, blue: 1)
        case .violet: .init(red: 0.53, green: 0.33, blue: 0.97)
        case .mint: .init(red: 0, green: 0.68, blue: 0.57)
        case .amber: .init(red: 0.99, green: 0.53, blue: 0.08)
        case .rose: .init(red: 0.95, green: 0.23, blue: 0.4)
        case .graphite: .init(red: 0.38, green: 0.43, blue: 0.55)
        }
    }
}
