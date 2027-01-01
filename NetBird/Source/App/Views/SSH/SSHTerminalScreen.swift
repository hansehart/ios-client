//
//  SSHTerminalScreen.swift
//  NetBird
//
//  The terminal on screen: xterm.js in a WKWebView and the text view that owns
//  the keyboard. The page draws, scrolls and offers its text for the system to
//  select. It never takes the focus itself, because WebKit selects nothing
//  outside a focused field.
//

import UIKit
import WebKit

#if os(iOS)

/// JS -> Swift: WKScriptMessageHandler with the names below.
/// Swift -> JS: evaluateJavaScript against the `window.*` functions terminal.html defines.
final class SSHTerminalScreen: UIView, WKScriptMessageHandler {
    private static let messages = ["terminalReady", "terminalInput", "terminalResize", "terminalFocus"]

    var onReady: (_ cols: Int, _ rows: Int) -> Void = { _, _ in }
    var onInput: (String) -> Void = { _ in }
    var onResize: (_ cols: Int, _ rows: Int) -> Void = { _, _ in }
    var onKeyboard: (_ active: Bool) -> Void = { _ in }

    let webView: WKWebView
    private let keyboard = SSHTerminalKeyboard()

    override init(frame: CGRect) {
        webView = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        super.init(frame: frame)

        webView.scrollView.bounces = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.isOpaque = false
        webView.backgroundColor = .black
        // The page handles the keyboard inset itself by refitting xterm to the
        // shrunken view; letting the web view scroll instead would slide the
        // grid out from under the cursor.
        webView.scrollView.isScrollEnabled = false
        for name in Self.messages {
            webView.configuration.userContentController.add(self, name: name)
        }

        keyboard.onText = { [weak self] in self?.call("window.typeText(text)", ["text": $0]) }
        keyboard.onPaste = { [weak self] in self?.call("window.pasteText(text)", ["text": $0]) }
        keyboard.onKey = { [weak self] in self?.call("window.pressKey(key)", ["key": $0]) }
        keyboard.onActive = { [weak self] active in
            self?.call("window.setKeyboardActive(active)", ["active": active])
            self?.onKeyboard(active)
        }
        // Text that is still being composed, such as pinyin, shows on the last
        // row. Otherwise the web view covers the text view.
        keyboard.onComposing = { [weak self] composing in
            guard let self else { return }
            self.bringSubviewToFront(composing ? self.keyboard : self.webView)
        }

        for view in [keyboard, webView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
            NSLayoutConstraint.activate([
                view.leadingAnchor.constraint(equalTo: leadingAnchor),
                view.trailingAnchor.constraint(equalTo: trailingAnchor),
                view.bottomAnchor.constraint(equalTo: bottomAnchor),
            ])
        }
        webView.topAnchor.constraint(equalTo: topAnchor).isActive = true

        if let url = Bundle.main.url(forResource: "terminal", withExtension: "html", subdirectory: "Terminal") {
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// The script handlers retain this view; without this the whole terminal
    /// leaks on every dismissal.
    func close() {
        for name in Self.messages {
            webView.configuration.userContentController.removeScriptMessageHandler(forName: name)
        }
    }

    private func call(_ script: String, _ arguments: [String: Any]) {
        webView.callAsyncJavaScript(script, arguments: arguments, in: nil, in: .page)
    }

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any] else { return }
        switch message.name {
        case "terminalReady":
            guard let cols = body["cols"] as? Int, let rows = body["rows"] as? Int else { return }
            onReady(cols, rows)

        case "terminalInput":
            guard let text = body["data"] as? String else { return }
            onInput(text)

        case "terminalResize":
            guard let cols = body["cols"] as? Int, let rows = body["rows"] as? Int else { return }
            onResize(cols, rows)

        case "terminalFocus":
            guard let wantsKeyboard = body["keyboard"] as? Bool else { return }
            _ = wantsKeyboard ? keyboard.becomeFirstResponder() : webView.becomeFirstResponder()

        default:
            break
        }
    }
}

// MARK: - Keyboard

/// Takes what is typed and hands it on, so it stays empty. A text view brings
/// everything the system's keyboards need, such as composing Chinese.
private final class SSHTerminalKeyboard: UITextView, UITextViewDelegate {
    var onText: (String) -> Void = { _ in }
    var onPaste: (String) -> Void = { _ in }
    /// A key that types no text, as the page's `KeyboardEvent`.
    var onKey: ([String: Any]) -> Void = { _ in }
    var onActive: (Bool) -> Void = { _ in }
    var onComposing: (Bool) -> Void = { _ in }

    init() {
        super.init(frame: .zero, textContainer: nil)
        delegate = self
        isScrollEnabled = false
        backgroundColor = .black
        textColor = .white
        font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        // Each of these rewrites commands.
        autocorrectionType = .no
        autocapitalizationType = .none
        spellCheckingType = .no
        smartQuotesType = .no
        smartDashesType = .no
        smartInsertDeleteType = .no
        if #available(iOS 17.0, *) {
            inlinePredictionType = .no
        }
        inputAssistantItem.leadingBarButtonGroups = []
        inputAssistantItem.trailingBarButtonGroups = []
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func textViewDidBeginEditing(_ textView: UITextView) { onActive(true) }

    func textViewDidEndEditing(_ textView: UITextView) {
        keyRepeat?.invalidate()
        onActive(false)
    }

    func textViewDidChange(_ textView: UITextView) {
        onComposing(markedTextRange != nil)
        guard markedTextRange == nil, !text.isEmpty else { return }
        let typed = text.replacingOccurrences(of: "\n", with: "\r")
        text = ""
        onText(typed)
    }

    /// Keeps the delete key repeating while it is held.
    override var hasText: Bool { true }

    override func deleteBackward() {
        if markedTextRange != nil {
            super.deleteBackward()
        } else {
            onKey(["key": "Backspace", "keyCode": 8])
        }
    }

    override func paste(_ sender: Any?) {
        if let text = UIPasteboard.general.string { onPaste(text) }
    }

    // MARK: Cursor

    /// Where the held space bar last moved the cursor to.
    private var cursorPoint = CGPoint.zero

    override func beginFloatingCursor(at point: CGPoint) { cursorPoint = point; probe("begin \(point) bounds \(bounds)") }

    private var probed = ""
    private func probe(_ line: String) { probed += line + "\n"; UIPasteboard.general.string = probed }
    override func caretRect(for position: UITextPosition) -> CGRect {
        switch ProcessInfo.processInfo.environment["CARET"] {
        case "middle": return CGRect(x: bounds.midX, y: 0, width: 2, height: bounds.height)
        case "tall": return CGRect(x: bounds.midX, y: -500, width: 2, height: 1000)
        case "bounds": return bounds
        default: return super.caretRect(for: position)
        }
    }

    /// Sends an arrow key for each cell. A step drops what the finger drifted
    /// on the other axis, or moving along a command would recall an older one.
    override func updateFloatingCursor(at point: CGPoint) {
        probe("\(point.x),\(point.y)")
        let cell = " ".size(withAttributes: [.font: font as Any])
        let cols = Int((point.x - cursorPoint.x) / cell.width)
        let rows = Int((point.y - cursorPoint.y) / cell.height)
        if cols != 0, abs(cols) >= abs(rows) {
            cursorPoint = CGPoint(x: cursorPoint.x + CGFloat(cols) * cell.width, y: point.y)
            press(cols < 0 ? .keyboardLeftArrow : .keyboardRightArrow, times: abs(cols))
        } else if rows != 0 {
            cursorPoint = CGPoint(x: point.x, y: cursorPoint.y + CGFloat(rows) * cell.height)
            press(rows < 0 ? .keyboardUpArrow : .keyboardDownArrow, times: abs(rows))
        }
    }

    override func endFloatingCursor() { probe("end") }

    private func press(_ usage: UIKeyboardHIDUsage, times: Int) {
        guard let key = Self.keys[usage] else { return }
        for _ in 0..<times { onKey(["key": key.name, "keyCode": key.code]) }
    }

    // MARK: Hardware keyboard

    /// The keys that type no text, with the names and codes a page knows them by.
    private static let keys: [UIKeyboardHIDUsage: (name: String, code: Int)] = [
        .keyboardDeleteOrBackspace: ("Backspace", 8),
        .keyboardTab: ("Tab", 9),
        .keyboardReturnOrEnter: ("Enter", 13),
        .keypadEnter: ("Enter", 13),
        .keyboardEscape: ("Escape", 27),
        .keyboardPageUp: ("PageUp", 33),
        .keyboardPageDown: ("PageDown", 34),
        .keyboardEnd: ("End", 35),
        .keyboardHome: ("Home", 36),
        .keyboardLeftArrow: ("ArrowLeft", 37),
        .keyboardUpArrow: ("ArrowUp", 38),
        .keyboardRightArrow: ("ArrowRight", 39),
        .keyboardDownArrow: ("ArrowDown", 40),
        .keyboardInsert: ("Insert", 45),
        .keyboardDeleteForward: ("Delete", 46),
        .keyboardF1: ("F1", 112),
        .keyboardF2: ("F2", 113),
        .keyboardF3: ("F3", 114),
        .keyboardF4: ("F4", 115),
        .keyboardF5: ("F5", 116),
        .keyboardF6: ("F6", 117),
        .keyboardF7: ("F7", 118),
        .keyboardF8: ("F8", 119),
        .keyboardF9: ("F9", 120),
        .keyboardF10: ("F10", 121),
        .keyboardF11: ("F11", 122),
        .keyboardF12: ("F12", 123),
    ]

    /// The codes of the characters whose code is not the character itself.
    private static let symbolCodes = ["[": 219, "\\": 220, "]": 221]

    /// Repeats a held key, which the system does for text only.
    private var keyRepeat: Timer?

    /// The key for the page, or nil where it types text or belongs to the system.
    private static func pageKey(for key: UIKey) -> [String: Any]? {
        guard !key.modifierFlags.contains(.command) else { return nil }
        let control = key.modifierFlags.contains(.control)
        var pageKey = keys[key.keyCode]
        // Ctrl makes a control code of the character, wherever the layout has it.
        if pageKey == nil, control, let character = key.charactersIgnoringModifiers.first {
            let code = character.uppercased().unicodeScalars.first.map { Int($0.value) } ?? 0
            pageKey = (String(character), symbolCodes[String(character)] ?? code)
        }
        guard let pageKey else { return nil }
        return [
            "key": pageKey.name,
            "keyCode": pageKey.code,
            "shiftKey": key.modifierFlags.contains(.shift),
            "ctrlKey": control,
            "altKey": key.modifierFlags.contains(.alternate),
        ]
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        // Composing needs these keys itself, to pick a suggestion for example.
        guard markedTextRange == nil else { return super.pressesBegan(presses, with: event) }
        let others = presses.filter { press in
            guard let key = press.key.flatMap(Self.pageKey) else { return true }
            onKey(key)
            keyRepeat?.invalidate()
            let timer = Timer(fire: Date() + 0.4, interval: 0.05, repeats: true) { [weak self] _ in self?.onKey(key) }
            RunLoop.main.add(timer, forMode: .common)
            keyRepeat = timer
            return false
        }
        if !others.isEmpty { super.pressesBegan(others, with: event) }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        keyRepeat?.invalidate()
        super.pressesEnded(presses, with: event)
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        keyRepeat?.invalidate()
        super.pressesCancelled(presses, with: event)
    }
}

#endif
