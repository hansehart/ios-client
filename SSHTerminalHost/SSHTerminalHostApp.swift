//
//  SSHTerminalHostApp.swift
//  SSHTerminalHost
//
//  Shows the terminal screen without a session, for the UI tests. It writes the
//  OUTPUT of its launch environment and lists what comes back in labels.
//  "More output" writes one more row.
//

import UIKit
import WebKit

@main
final class SSHTerminalHostApp: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        window = UIWindow(frame: UIScreen.main.bounds)
        window?.rootViewController = SSHTerminalHostController()
        window?.makeKeyAndVisible()
        return true
    }
}

private final class SSHTerminalHostController: UIViewController {
    private let screen = SSHTerminalScreen()
    private let input = UILabel()
    private let copied = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        UIPasteboard.general.string = ""
        NotificationCenter.default.addObserver(forName: UIPasteboard.changedNotification, object: nil, queue: .main) { [weak self] _ in
            self?.copied.text = UIPasteboard.general.string
        }

        screen.onReady = { [weak self] _, _ in
            self?.write(ProcessInfo.processInfo.environment["OUTPUT"] ?? "")
        }
        screen.onInput = { [weak self] in self?.input.text = (self?.input.text ?? "") + $0.debugDescription }

        let copyKey = UIButton(type: .system, primaryAction: UIAction(title: "Copy key") { [weak self] _ in
            self?.screen.webView.evaluateJavaScript("window.getTerminalSelection()") { text, _ in
                UIPasteboard.general.string = text as? String
            }
        })

        let moreOutput = UIButton(type: .system, primaryAction: UIAction(title: "More output") { [weak self] _ in
            self?.write("\r\nrow more")
        })

        input.accessibilityIdentifier = "input"
        copied.accessibilityIdentifier = "copied"
        let bar = UIStackView(arrangedSubviews: [copyKey, moreOutput, input, copied])
        bar.distribution = .fillEqually
        let stack = UIStackView(arrangedSubviews: [bar, screen])
        stack.axis = .vertical
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            bar.heightAnchor.constraint(equalToConstant: 44),
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
        ])
    }

    private func write(_ output: String) {
        screen.webView.evaluateJavaScript("window.writeFromHost('\(Data(output.utf8).base64EncodedString())');")
    }
}
