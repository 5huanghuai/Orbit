import SwiftUI

struct CloseButton: ToolbarContent {
    @Environment(\.dismiss) var dismiss
    var body: some ToolbarContent {
        ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
    }
}

extension View {
    func problem(_ error: Binding<String?>) -> some View {
        alert("Orbit", isPresented: Binding(get: { error.wrappedValue != nil }, set: { if !$0 { error.wrappedValue = nil } })) {
            Button("OK") {}
        } message: { Text(error.wrappedValue ?? "") }
    }
}
