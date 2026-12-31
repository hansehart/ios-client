//
//  SSHTerminalPageTests.swift
//  NetBirdTests
//
//  Loads the real terminal page and checks what it sends to the SSH session,
//  and what a finger on it scrolls and selects.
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

    func testASwipeInTheShellScrollsTheScrollback() async throws {
        let page = try await TerminalPage.load()
        let lines = (0..<200).map { "line \($0)" }.joined(separator: "\r\n")
        try await page.call("writeFromHost", Data(lines.utf8))
        try await page.waitUntilParsed()

        try await page.swipe(fromRow: 4, toRow: 15)
        try await page.press(col: 6, row: 0)

        let topLine = try await page.selection()
        XCTAssertEqual(topLine, "\(200 - page.rows - 10)")
        XCTAssertEqual(page.input, [])
    }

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

    func testALongPressSelectsTheWordUnderTheFinger() async throws {
        let page = try await TerminalPage.load()
        try await page.call("writeFromHost", Data("cat /etc/hosts now".utf8))
        try await page.waitUntilParsed()

        try await page.press(col: 6, row: 0)

        let selection = try await page.selection()
        XCTAssertEqual(selection, "/etc/hosts")
    }

    func testDraggingAfterALongPressExtendsTheSelection() async throws {
        let page = try await TerminalPage.load()
        try await page.call("writeFromHost", Data("cat /etc/hosts now\r\nsecond row".utf8))
        try await page.waitUntilParsed()

        try await page.press(col: 6, row: 0, dragTo: (col: 5, row: 1))

        let selection = try await page.selection()
        XCTAssertEqual(selection, "/etc/hosts now\nsecond")
    }

    /// xterm switches its own mouse selection off while a program tracks the mouse.
    func testALongPressSelectsWhileAProgramTracksTheMouse() async throws {
        let page = try await TerminalPage.load()
        try await page.call("writeFromHost", Data("\u{1b}[?1049h\u{1b}[H\u{1b}[?1003h\u{1b}[?1006hcat /etc/hosts".utf8))
        try await page.waitUntilParsed()

        try await page.press(col: 6, row: 0)

        let selection = try await page.selection()
        XCTAssertEqual(selection, "/etc/hosts")
        XCTAssertEqual(page.input, [])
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

    /// Holds a finger down until it selects, and drags it on if asked to.
    func press(col: Int, row: Int, dragTo end: (col: Int, row: Int)? = nil) async throws {
        try await touch("touchstart", col: col, row: row, firingTimers: true)
        if let end {
            try await touch("touchmove", col: end.col, row: end.row)
        }
        try await touch("touchend", col: col, row: row)
    }

    func selection() async throws -> String? {
        try await webView.evaluateJavaScript("window.getTerminalSelection()") as? String
    }

    /// Sends a touch event at the center of a cell. `firingTimers` runs the
    /// timers it starts right away, so a long press needs no waiting.
    private func touch(_ type: String, col: Int, row: Int, firingTimers: Bool = false) async throws {
        _ = try await webView.evaluateJavaScript("""
        (function () {
          var screen = document.querySelector('.xterm-screen');
          var rect = screen.getBoundingClientRect();
          var event = new Event('\(type)', { bubbles: true, cancelable: true });
          event.touches = '\(type)' === 'touchend' ? [] : [{
            clientX: rect.left + (\(col) + 0.5) * rect.width / \(cols),
            clientY: rect.top + (\(row) + 0.5) * rect.height / \(rows),
          }];
          var timers = [];
          var setTimeout = window.setTimeout;
          if (\(firingTimers)) {
            window.setTimeout = function (callback) { timers.push(callback); };
          }
          screen.dispatchEvent(event);
          window.setTimeout = setTimeout;
          timers.forEach(function (callback) { callback(); });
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
