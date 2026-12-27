import SwiftUI
import SwiftTerm

private extension UIColor {
    convenience init(rgb: Int) {
        self.init(red: CGFloat((rgb >> 16) & 255) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                  blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }
}

enum TerminalTheme: String, CaseIterable {
    case graphite = "Graphite", lunar = "Lunar", marine = "Lagoon", amber = "Ember"
    var background: UIColor {
        switch self {
        case .graphite: UIColor(rgb: 0x14171e)
        case .lunar: UIColor(rgb: 0x101326)
        case .marine: UIColor(rgb: 0x071f24)
        case .amber: UIColor(rgb: 0x211819)
        }
    }
    var text: UIColor { UIColor(rgb: self == .graphite ? 0xdce1e9 : palette[7]) }
    var tint: UIColor { UIColor(rgb: self == .graphite ? 0x67bbfc : palette[6]) }
    var palette: [Int] {
        let base: [Int] = switch self {
        case .graphite: [0x474f60, 0xff808b, 0x85d9a3, 0xe7c482, 0x85b5f9, 0xc9a8f4, 0x71c9da, 0xd6dbe5]
        case .lunar: [0x404568, 0xff7595, 0x6fefb9, 0xffd486, 0x87acff, 0xd49aff, 0x71d9ff, 0xe4e5ff]
        case .marine: [0x35616a, 0xfa8f86, 0xadf8a3, 0xffdb80, 0x6ecaee, 0xc3acff, 0x4aeacc, 0xe5fafa]
        case .amber: [0x74414a, 0xff827f, 0xc9de86, 0xffdb7b, 0xb0baff, 0xffa4d1, 0xffb575, 0xffefe2]
        }
        return base + [0x858ca8] + Array(base.dropFirst().dropLast()) + [0xffffff]
    }
}

struct AppearanceView: View {
    @AppStorage("terminalTheme") private var theme = TerminalTheme.graphite
    @AppStorage("terminalFont") private var size = 14
    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 7) {
                        Image(systemName: "folder")
                        Text("~/Projects")
                        Rectangle().fill(.white.opacity(0.13)).frame(height: 1)
                        Text("80×24").foregroundStyle(.white.opacity(0.64))
                    }.font(.system(size: 12, design: .monospaced)).foregroundStyle(SwiftUI.Color(uiColor: theme.tint)).padding(.bottom, 8)
                    Text("orbit@mac ~ % ls").foregroundStyle(SwiftUI.Color(uiColor: theme.text))
                    Text("Desktop    Downloads").foregroundStyle(SwiftUI.Color(uiColor: UIColor(rgb: theme.palette[4])))
                    Text("orbit@mac ~ % ▏").foregroundStyle(SwiftUI.Color(uiColor: theme.tint))
                }.font(.system(size: CGFloat(size), design: .monospaced))
                    .padding(.vertical, 12).listRowBackground(SwiftUI.Color(uiColor: theme.background))
            } header: { GroupTitle("Preview") }
            Section {
                ForEach(TerminalTheme.allCases, id: \.self) { option in
                    Button {
                        theme = option
                    } label: {
                        HStack {
                            Circle().fill(SwiftUI.Color(uiColor: option.background))
                                .overlay(Circle().stroke(SwiftUI.Color(uiColor: option.tint), lineWidth: 3)).frame(width: 20)
                            Text(option.rawValue).foregroundStyle(SwiftUI.Color.ink)
                            Spacer()
                            if theme == option { Image(systemName: "checkmark") }
                        }.frame(minHeight: 30)
                    }
                }
            } header: { GroupTitle("Color scheme") }
            Stepper("Text size  \(size) pt", value: $size, in: 9...22)
        }.navigationTitle("Terminal appearance").navigationBarTitleDisplayMode(.inline)
    }
}
