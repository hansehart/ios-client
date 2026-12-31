//
//  Hosts the terminal page in a web view set up like the app's, for UI tests.
//  Launch environment, 1 to turn on: NATIVE (a native view owns the keyboard),
//  KEYBOARD (a tap opens it), LINE (the page selects a line on a triple tap),
//  MOUSE, STREAM. EVENTS names the log file.
//

import UIKit
import WebKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        window = UIWindow(frame: UIScreen.main.bounds)
        window?.rootViewController = ProbeController()
        window?.makeKeyAndVisible()
        return true
    }
}

/// Owns the keyboard in place of the page's textarea.
final class KeyboardView: UIView, UIKeyInput {
    var onText: (String) -> Void = { _ in }
    override var canBecomeFirstResponder: Bool { true }
    var hasText: Bool { true }
    func insertText(_ text: String) { onText(text) }
    func deleteBackward() { onText("\u{7f}") }
}

final class ProbeController: UIViewController, WKScriptMessageHandler {
    private let environment = ProcessInfo.processInfo.environment
    private var webView: WKWebView!
    private let keyboardView = KeyboardView()
    private var labels: [String: UILabel] = [:]
    private var input = ""

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .darkGray
        UIPasteboard.general.string = ""

        let configuration = WKWebViewConfiguration()
        for name in ["terminalReady", "terminalInput", "terminalResize", "probe"] {
            configuration.userContentController.add(self, name: name)
        }
        for (key, flag) in [("NATIVE", "probeNativeInput"), ("KEYBOARD", "probeTapOpensKeyboard"), ("LINE", "probeTripleTapSelectsLine")]
        where environment[key] == "1" {
            configuration.userContentController.addUserScript(
                WKUserScript(source: "window.\(flag) = true", injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        for name in ["events", "layer"] {
            let source = try! String(contentsOf: Bundle.main.url(forResource: name, withExtension: "js")!)
            configuration.userContentController.addUserScript(
                WKUserScript(source: source, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        }
        // Lets the scripts above reach the terminal, which the page keeps to itself.
        configuration.userContentController.addUserScript(WKUserScript(source: """
            (function () {
              var Terminal;
              Object.defineProperty(window, 'Terminal', {
                get: function () { return Terminal; },
                set: function (base) {
                  Terminal = class extends base { constructor(o) { super(o); window.probeTerm = this; } };
                }
              });
            })();
            """, injectionTime: .atDocumentStart, forMainFrameOnly: true))

        webView = WKWebView(frame: .zero, configuration: configuration)
        webView.scrollView.bounces = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.isScrollEnabled = false

        let copyKey = UIButton(type: .system)
        copyKey.setTitle("CopyKey", for: .normal)
        copyKey.addTarget(self, action: #selector(copySelection), for: .touchUpInside)

        let bar = UIStackView(arrangedSubviews: [copyKey] + ["ready", "geometry", "selection", "pasteboard", "input", "viewport", "touches"].map(label))
        bar.distribution = .fillEqually
        let stack = UIStackView(arrangedSubviews: [bar, webView])
        stack.axis = .vertical
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        view.addSubview(keyboardView)
        keyboardView.onText = { [weak self] in self?.typed($0) }
        NSLayoutConstraint.activate([
            bar.heightAnchor.constraint(equalToConstant: 30),
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
        ])

        NotificationCenter.default.addObserver(forName: UIPasteboard.changedNotification, object: nil, queue: .main) { [weak self] _ in
            self?.show("pasteboard", UIPasteboard.general.string ?? "")
        }
        for (name, text) in [(UIResponder.keyboardDidShowNotification, "keyboard shown"),
                             (UIResponder.keyboardDidHideNotification, "keyboard hidden")] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.log(text) }
        }

        let page = Bundle.main.url(forResource: "terminal", withExtension: "html", subdirectory: "Terminal")!
        webView.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
    }

    private func label(_ name: String) -> UILabel {
        let label = UILabel()
        label.font = .systemFont(ofSize: 6)
        label.accessibilityIdentifier = name
        label.accessibilityLabel = ""
        labels[name] = label
        return label
    }

    private func show(_ name: String, _ text: String) {
        labels[name]?.text = text
        labels[name]?.accessibilityLabel = text
    }

    private func log(_ text: String) {
        guard let path = environment["EVENTS"] else { return }
        let line = String(format: "%.3f %@\n", Date().timeIntervalSince1970, text)
        if let file = FileHandle(forWritingAtPath: path) {
            file.seekToEndOfFile()
            file.write(Data(line.utf8))
            file.closeFile()
        } else {
            try? line.write(toFile: path, atomically: true, encoding: .utf8)
        }
    }

    /// What the app's Copy key does.
    @objc private func copySelection() {
        webView.evaluateJavaScript("window.getTerminalSelection()") { value, _ in
            UIPasteboard.general.string = value as? String ?? ""
        }
    }

    private func typed(_ data: String) {
        let text = data.replacingOccurrences(of: "\u{1b}", with: "ESC")
        input += text + " "
        show("input", input)
        log("input " + text)
    }

    private func fill() {
        var text = environment["MOUSE"] == "1" ? "\u{1b}[?1049h\u{1b}[H\u{1b}[?1000h\u{1b}[?1003h\u{1b}[?1006h" : ""
        text += (0..<80).map { String(format: "row%02d alpha%02d bravo%02d charlie%02d", $0, $0, $0, $0) }.joined(separator: "\r\n")
        webView.evaluateJavaScript("window.writeFromHost('\(Data(text.utf8).base64EncodedString())'); true") { [weak self] _, _ in
            self?.webView.evaluateJavaScript("window.probeReady()")
        }
        guard environment["STREAM"] == "1" else { return }
        // Repaints the row above the last one the way a spinner does.
        var tick = 0
        Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            tick += 1
            let frame = "\u{1b}7\u{1b}[2;1H\u{1b}[2Kworking \(tick)\u{1b}8"
            self?.webView.evaluateJavaScript("window.writeFromHost('\(Data(frame.utf8).base64EncodedString())'); true")
        }
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any] else { return }
        switch message.name {
        case "terminalReady":
            fill()
        case "terminalInput":
            typed(body["data"] as? String ?? "")
        case "terminalResize":
            log("resize \(body)")
        default:
            if let text = body["log"] as? String { log(text + (text.hasPrefix("selection") ? " keyboard view first responder \(keyboardView.isFirstResponder)" : "")) }
            if body["tap"] != nil { keyboardView.becomeFirstResponder() }
            for name in ["ready", "geometry", "selection", "viewport", "touches"] {
                if let text = body[name] as? String { show(name, text) }
            }
        }
    }
}
