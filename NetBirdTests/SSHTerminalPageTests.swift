//
//  SSHTerminalPageTests.swift
//  NetBirdTests
//
//  Loads the real terminal page and checks what it sends to the SSH session.
//

import XCTest
import WebKit
@testable import NetBird

@MainActor
final class SSHTerminalPageTests: XCTestCase {

    /// Asks for the device attributes, the cursor position and the background color.
    private let queries = "\u{1b}[c\u{1b}[6n\u{1b}]11;?\u{1b}\\"

    /// Old output still holds the queries of programs that ran earlier. Answering
    /// them again types the answers into whatever runs now.
    func testReplayedQueriesSendNothing() async throws {
        let page = try await TerminalPage.load()

        try await page.call("replayFromHost", Data(String(repeating: queries, count: 200).utf8))
        try await page.waitUntilParsed()

        XCTAssertEqual(page.input, [])
    }

    func testLiveQueriesAreAnsweredAfterAReplay() async throws {
        let page = try await TerminalPage.load()

        try await page.call("replayFromHost", Data(queries.utf8))
        try await page.call("writeFromHost", Data(queries.utf8))
        try await page.waitUntilParsed()

        XCTAssertEqual(page.input.count, 3)
        XCTAssertEqual(page.input.first, "\u{1b}[?1;2c")
    }
}

@MainActor
private final class TerminalPage: NSObject, WKScriptMessageHandler {
    private(set) var input: [String] = []
    private let webView: WKWebView
    private let ready = XCTestExpectation(description: "terminal page is ready")
    private let parsed = XCTestExpectation(description: "everything written is parsed")
    /// Answer to the status query that waitUntilParsed sends.
    private let marker = "\u{1b}[0n"

    private override init() {
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 600))
        super.init()
        for name in ["terminalReady", "terminalInput"] {
            webView.configuration.userContentController.add(self, name: name)
        }
    }

    static func load() async throws -> TerminalPage {
        let page = TerminalPage()
        let url = try XCTUnwrap(Bundle.main.url(forResource: "terminal", withExtension: "html", subdirectory: "Terminal"))
        page.webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        let result = await XCTWaiter().fulfillment(of: [page.ready], timeout: 30)
        XCTAssertEqual(result, .completed)
        return page
    }

    func call(_ function: String, _ data: Data) async throws {
        _ = try await webView.evaluateJavaScript("window.\(function)('\(data.base64EncodedString())'); true")
    }

    /// Sends one last query and waits for its answer, which follows all earlier ones.
    func waitUntilParsed() async throws {
        try await call("writeFromHost", Data("\u{1b}[5n".utf8))
        let result = await XCTWaiter().fulfillment(of: [parsed], timeout: 30)
        XCTAssertEqual(result, .completed)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        if message.name == "terminalReady" {
            ready.fulfill()
        } else if let body = message.body as? [String: Any], let text = body["data"] as? String {
            if text == marker {
                parsed.fulfill()
            } else {
                input.append(text)
            }
        }
    }
}
