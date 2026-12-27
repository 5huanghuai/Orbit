import SwiftUI
import UniformTypeIdentifiers

/// Only Orbit can read this drag. No hostname, password or key is exported.
struct DeviceReference: Codable, Transferable {
    let id: UUID
    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: UTType(exportedAs: "app.orbit.macremote.device-reference", conformingTo: .data))
            .visibility(.ownProcess)
    }
}

private struct DeviceDrop: ViewModifier {
    let tint: Color
    let accept: (UUID) -> Bool
    @State private var targeted = false
    @Environment(\.accessibilityReduceMotion) private var reduced

    func body(content: Content) -> some View {
        content
            .overlay {
                if targeted {
                    RoundedRectangle(cornerRadius: 23).strokeBorder(tint, lineWidth: 2.5)
                        .allowsHitTesting(false)
                }
            }
            .scaleEffect(targeted && !reduced ? 1.035 : 1)
            .animation(reduced ? nil : .snappy(duration: 0.22), value: targeted)
            .dropDestination(for: DeviceReference.self, action: { values, _ in
                guard values.count == 1, let id = values.first?.id else { return false }
                return accept(id)
            }, isTargeted: { targeted = $0 })
    }
}

extension View {
    func folderDropTarget(tint: Color, accept: @escaping (UUID) -> Bool) -> some View {
        modifier(DeviceDrop(tint: tint, accept: accept))
    }
}
