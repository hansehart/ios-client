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

    func textViewDidEndEditing(_ textView: UITextView) { onActive(false) }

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

    // MARK: Hardware keyboard

    /// The keys that type no text, with the names and codes a page knows them by.
    private static let keys: [String: (name: String, code: Int)] = {
        var keys: [String: (name: String, code: Int)] = [
            "\t": ("Tab", 9),
            UIKeyCommand.inputEscape: ("Escape", 27),
            UIKeyCommand.inputPageUp: ("PageUp", 33),
            UIKeyCommand.inputPageDown: ("PageDown", 34),
            UIKeyCommand.inputEnd: ("End", 35),
            UIKeyCommand.inputHome: ("Home", 36),
            UIKeyCommand.inputLeftArrow: ("ArrowLeft", 37),
            UIKeyCommand.inputUpArrow: ("ArrowUp", 38),
            UIKeyCommand.inputRightArrow: ("ArrowRight", 39),
            UIKeyCommand.inputDownArrow: ("ArrowDown", 40),
            // Forward delete. UIKeyCommand.inputDelete is the backspace key.
            "\u{7F}": ("Delete", 46),
        ]
        let functionKeys = [UIKeyCommand.f1, UIKeyCommand.f2, UIKeyCommand.f3, UIKeyCommand.f4,
                            UIKeyCommand.f5, UIKeyCommand.f6, UIKeyCommand.f7, UIKeyCommand.f8,
                            UIKeyCommand.f9, UIKeyCommand.f10, UIKeyCommand.f11, UIKeyCommand.f12]
        for (index, input) in functionKeys.enumerated() {
            keys[input] = ("F\(index + 1)", 112 + index)
        }
        return keys
    }()

    /// What Ctrl turns into a control code.
    private static let controlKeys: [String: (name: String, code: Int)] = {
        var keys: [String: (name: String, code: Int)] = [
            " ": (" ", 32), "[": ("[", 219), "\\": ("\\", 220), "]": ("]", 221),
        ]
        for code in UInt8(ascii: "a")...UInt8(ascii: "z") {
            let letter = String(UnicodeScalar(code))
            keys[letter] = (letter, Int(code) - 32)
        }
        return keys
    }()

    private static let commands: [UIKeyCommand] = {
        let modifiers: [UIKeyModifierFlags] = [[], .shift, .control, .alternate]
        let commands = keys.keys.flatMap { input in
            modifiers.map { UIKeyCommand(input: input, modifierFlags: $0, action: #selector(press)) }
        } + controlKeys.keys.map { UIKeyCommand(input: $0, modifierFlags: .control, action: #selector(press)) }
        commands.forEach { $0.wantsPriorityOverSystemBehavior = true }
        return commands
    }()

    /// Composing needs these keys itself, to pick a suggestion for example.
    override var keyCommands: [UIKeyCommand]? { markedTextRange == nil ? Self.commands : nil }

    @objc private func press(_ command: UIKeyCommand) {
        guard let input = command.input, let key = Self.keys[input] ?? Self.controlKeys[input] else { return }
        onKey([
            "key": key.name,
            "keyCode": key.code,
            "shiftKey": command.modifierFlags.contains(.shift),
            "ctrlKey": command.modifierFlags.contains(.control),
            "altKey": command.modifierFlags.contains(.alternate),
        ])
    }
}

#endif
