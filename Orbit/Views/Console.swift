import SwiftUI
import SwiftTerm

/// A shell-reported path is display data only.
@MainActor @Observable
final class TerminalContext {
    var directory: String?
    var grid = ""

    nonisolated static func displayPath(_ bytes: ArraySlice<UInt8>) -> String? {
        guard bytes.count <= 4096, let string = String(bytes: bytes, encoding: .utf8),
              string.hasPrefix("file://"), let components = URLComponents(string: string),
              components.user == nil, components.password == nil, components.port == nil,
              components.query == nil, components.fragment == nil,
              let path = components.percentEncodedPath.removingPercentEncoding, path.first == "/",
              path.unicodeScalars.allSatisfy({ !$0.properties.isBidiControl && !CharacterSet.controlCharacters.contains($0)
                  && !CharacterSet.newlines.contains($0) }) else { return nil }
        return path.count <= 192 ? path : "…" + path.suffix(191)
    }

    func label(account: String) -> String? {
        guard let directory else { return nil }
        if !account.isEmpty && !account.contains("/") {
            for root in ["/Users/", "/home/"] {
                let home = root + account
                if directory == home || directory == home + "/" { return "~" }
                if directory.hasPrefix(home + "/") { return "~" + directory.dropFirst(home.count) }
            }
        }
        return directory
    }
}

final class RemoteTerminal: TerminalView {
    @objc var inlinePredictionType: UITextInlinePredictionType = .no
    @objc var writingToolsBehavior: UIWritingToolsBehavior = .none
    @objc var mathExpressionCompletionType: UITextMathExpressionCompletionType = .no
    var onFocus: ((Bool) -> Void)?
    override func becomeFirstResponder() -> Bool {
        let success = super.becomeFirstResponder()
        if success { onFocus?(true) }
        return success
    }
    override func resignFirstResponder() -> Bool {
        let success = super.resignFirstResponder()
        if success {
            controlModifier = false
            metaModifier = false
            (inputAccessoryView as? SessionKeyboard)?.refresh()
            onFocus?(false)
        }
        return success
    }
    nonisolated override func isProcessTrusted(source: Terminal) -> Bool { false }
}

@MainActor
final class Console: NSObject, TerminalViewDelegate {
    let view: RemoteTerminal
    let context = TerminalContext()
    private weak var connection: SSHConnection?
    private var theme: TerminalTheme?
    private var pending = [UInt8]()
    private var flush: Task<Void, Never>?
    private var lastSize: (Int, Int)?
    private var finished = false
    private var directoryObserver: TerminalOscObservation?

    init(_ connection: SSHConnection, viewport: CGSize? = nil, workspace: Bool = false) {
        self.connection = connection
        // SwiftTerm reports the measured grid after layout.
        let font = UIFont.monospacedSystemFont(ofSize: 14, weight: .regular)
        let fallback = CGSize(width: 80 * ("M" as NSString).size(withAttributes: [.font: font]).width,
                              height: 24 * font.lineHeight)
        let initial = viewport.flatMap { $0.width > 0 && $0.height > 0 ? $0 : nil } ?? fallback
        view = RemoteTerminal(frame: CGRect(origin: .zero, size: initial),
                              font: font)
        super.init()
        view.terminalDelegate = self
        view.setCursorStyle(.steadyBar)
        directoryObserver = view.observeOscEvents(codes: [7]) { [weak self] event in
            let directory = TerminalContext.displayPath(event.payload[...])
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.finished else { return }
                self.context.directory = directory
            }
        }
        view.inputView = nil
        view.keyboardAppearance = .default
        view.inputAccessoryView = SessionKeyboard.terminal(view, workspace: workspace)
        view.accessibilityIdentifier = "shell"
        view.contentInsetAdjustmentBehavior = .never
    }

    // Batch bursts from full-screen TUIs without breaking escape sequences.
    func feed(_ bytes: [UInt8]) {
        guard !finished else { return }
        pending.append(contentsOf: bytes)
        if pending.count >= 64 * 1024 { drain() }
        guard flush == nil && !pending.isEmpty else { return }
        flush = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(12))
            guard !Task.isCancelled, let self else { return }
            self.flush = nil
            self.drain()
        }
    }

    private func drain() {
        guard !pending.isEmpty else { return }
        let batch = pending
        pending.removeAll(keepingCapacity: true)
        view.feed(byteArray: batch[...])
    }

    func hideKeyboard() {
        view.controlModifier = false
        view.metaModifier = false
        _ = view.resignFirstResponder()
    }

    func end() {
        finished = true
        directoryObserver?.cancel()
        directoryObserver = nil
        flush?.cancel()
        pending = []
        hideKeyboard()
        view.terminalDelegate = nil
        view.updateUiClosed()
    }

    func configure(_ theme: TerminalTheme, size: Int) {
        if view.font.pointSize != CGFloat(size) {
            view.font = .monospacedSystemFont(ofSize: CGFloat(size), weight: .regular)
        }
        guard self.theme != theme else { return }
        self.theme = theme
        view.isOpaque = false
        view.backgroundColor = .clear
        view.nativeBackgroundColor = .clear
        view.nativeForegroundColor = theme.text
        view.caretColor = theme.tint
        view.selectedTextBackgroundColor = theme.tint.withAlphaComponent(0.3)
        view.installColors(theme.palette.map { hex in
            SwiftTerm.Color(red: UInt16((hex >> 16) & 255) * 257, green: UInt16((hex >> 8) & 255) * 257,
                            blue: UInt16(hex & 255) * 257)
        })
    }

    func send(source: TerminalView, data: ArraySlice<UInt8>) {
        connection?.write(Array(data))
    }
    func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
        guard newCols > 0, newRows > 0, newCols != lastSize?.0 || newRows != lastSize?.1 else { return }
        lastSize = (newCols, newRows)
        DispatchQueue.main.async { [weak context] in context?.grid = "\(newCols)×\(newRows)" }
        connection?.resize(cols: newCols, rows: newRows)
    }
    func setTerminalTitle(source: TerminalView, title: String) {}
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
    func scrolled(source: TerminalView, position: Double) {}
    func requestOpenLink(source: TerminalView, request: TerminalLinkRequest) {}
    func clipboardCopy(source: TerminalView, content: Data) {}
    func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
}
