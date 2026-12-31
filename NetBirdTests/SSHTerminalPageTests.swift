//
//  SSHTerminalPageTests.swift
//  NetBirdTests
//
//  Loads the real terminal page and checks what it sends to the SSH session,
//  also when a finger or a key asks for it.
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

    // MARK: - Touch

    /// Claude Code, Codex and tmux keep their own history and ask for the mouse.
    func testASwipeReachesAProgramThatTracksTheMouse() async throws {
        let page = try await TerminalPage.load()
        try await page.call("writeFromHost", Data("\u{1b}[?1049h\u{1b}[?1000h\u{1b}[?1006h".utf8))
        try await page.waitUntilParsed()

        try await page.swipe(fromRow: 4, toRow: 8)
        try await page.waitUntilParsed()

        XCTAssertEqual(page.input, Array(repeating: "\u{1b}[<64;6;9M", count: 3))
    }

    /// less and vim run on the alternate screen without asking for the mouse.
    func testASwipeOnTheAlternateScreenSendsCursorKeys() async throws {
        let page = try await TerminalPage.load()
        try await page.call("writeFromHost", Data("\u{1b}[?1049h".utf8))
        try await page.waitUntilParsed()

        try await page.swipe(fromRow: 9, toRow: 5)
        try await page.waitUntilParsed()

        XCTAssertEqual(page.input, Array(repeating: "\u{1b}[B", count: 3))
    }

    func testATapClicksInAProgramThatTracksTheMouse() async throws {
        let page = try await TerminalPage.load()
        try await page.call("writeFromHost", Data("\u{1b}[?1049h\u{1b}[?1000h\u{1b}[?1006h".utf8))
        try await page.waitUntilParsed()

        try await page.tap(row: 4)
        try await page.waitUntilParsed()

        XCTAssertEqual(page.input, ["\u{1b}[<0;6;5M", "\u{1b}[<0;6;5m"])
    }

    // MARK: - Keys

    func testTypedTextAndKeysAreSentInOrder() async throws {
        let page = try await TerminalPage.load()

        try await page.type("ls")
        try await page.press(["key": "Backspace", "keyCode": 8])
        try await page.press(["key": "Delete", "keyCode": 46])
        try await page.press(["key": "F5", "keyCode": 116, "ctrlKey": true])
        try await page.press(["key": "c", "keyCode": 67, "ctrlKey": true])
        try await page.press(["key": "Tab", "keyCode": 9, "shiftKey": true])
        try await page.waitUntilParsed()

        XCTAssertEqual(page.input, ["ls", "\u{7f}", "\u{1b}[3~", "\u{1b}[15;5~", "\u{03}", "\u{1b}[Z"])
    }

    /// vim and less switch the arrow keys to their application sequences.
    func testArrowKeysFollowTheProgramsMode() async throws {
        let page = try await TerminalPage.load()
        try await page.press(["key": "ArrowUp", "keyCode": 38])
        try await page.call("writeFromHost", Data("\u{1b}[?1h".utf8))
        try await page.waitUntilParsed()

        try await page.press(["key": "ArrowUp", "keyCode": 38])
        try await page.waitUntilParsed()

        XCTAssertEqual(page.input, ["\u{1b}[A", "\u{1b}OA"])
    }
}

@MainActor
private final class TerminalPage: NSObject, WKScriptMessageHandler {
    private(set) var input: [String] = []
    private(set) var cols = 0
    private(set) var rows = 0
    private let webView: WKWebView
    private let ready = XCTestExpectation(description: "terminal page is ready")
    private var parsed = XCTestExpectation(description: "everything written is parsed")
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
        parsed = XCTestExpectation(description: "everything written is parsed")
        try await call("writeFromHost", Data("\u{1b}[5n".utf8))
        let result = await XCTWaiter().fulfillment(of: [parsed], timeout: 30)
        XCTAssertEqual(result, .completed)
    }

    /// Drags a finger over the rows. The first row only starts the scrolling.
    func swipe(fromRow: Int, toRow: Int) async throws {
        try await touch("touchstart", col: 5, row: fromRow)
        try await touch("touchmove", col: 5, row: fromRow + (toRow - fromRow).signum())
        try await touch("touchmove", col: 5, row: toRow)
        try await touch("touchend", col: 5, row: toRow)
    }

    func tap(row: Int) async throws {
        try await touch("touchstart", col: 5, row: row)
        try await touch("touchend", col: 5, row: row)
    }

    func type(_ text: String) async throws {
        _ = try await webView.callAsyncJavaScript("window.typeText(text)", arguments: ["text": text], in: nil, contentWorld: .page)
    }

    func press(_ key: [String: Any]) async throws {
        _ = try await webView.callAsyncJavaScript("window.pressKey(key)", arguments: ["key": key], in: nil, contentWorld: .page)
    }

    /// Sends a touch event at the center of a cell.
    private func touch(_ type: String, col: Int, row: Int) async throws {
        _ = try await webView.evaluateJavaScript("""
        (function () {
          var screen = document.querySelector('.xterm-screen');
          var rect = screen.getBoundingClientRect();
          var event = new Event('\(type)', { bubbles: true, cancelable: true });
          event.changedTouches = [{
            clientX: rect.left + (\(col) + 0.5) * rect.width / \(cols),
            clientY: rect.top + (\(row) + 0.5) * rect.height / \(rows),
          }];
          event.touches = '\(type)' === 'touchend' ? [] : event.changedTouches;
          screen.dispatchEvent(event);
          return true;
        })()
        """)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any] else { return }
        if message.name == "terminalReady" {
            cols = body["cols"] as? Int ?? 0
            rows = body["rows"] as? Int ?? 0
            ready.fulfill()
        } else if let text = body["data"] as? String {
            if text == marker {
                parsed.fulfill()
            } else {
                input.append(text)
            }
        }
    }
}
