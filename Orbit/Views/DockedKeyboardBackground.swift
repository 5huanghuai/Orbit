import UIKit
import SwiftUI
import rootshellVNC
import SwiftTerm

// Match the accessory tint behind the keyboard corners.
struct DockedKeyboardBackground: UIViewRepresentable {
    static let tint = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(red: 0.13, green: 0.13, blue: 0.14, alpha: 1)
            : UIColor(red: 0.78, green: 0.79, blue: 0.81, alpha: 1)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        view.clipsToBounds = true
        view.keyboardLayoutGuide.usesBottomSafeArea = false
        let backing = UIView()
        backing.translatesAutoresizingMaskIntoConstraints = false
        backing.backgroundColor = Self.tint
        view.addSubview(backing)
        NSLayoutConstraint.activate([
            backing.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            backing.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            backing.topAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor, constant: 44),
            backing.heightAnchor.constraint(equalTo: view.heightAnchor)
        ])
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}
