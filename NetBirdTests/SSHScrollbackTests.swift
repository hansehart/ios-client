//
//  SSHScrollbackTests.swift
//  NetBirdTests
//
//  Covers what a terminal is fed when it attaches to a session whose oldest
//  output is gone, and when a session is dialled again.
//

import XCTest
@testable import NetBird

final class SSHScrollbackTests: XCTestCase {

    private func scrollback(limit: Int, _ output: String...) -> SSHScrollback {
        var scrollback = SSHScrollback(limit: limit)
        output.forEach { scrollback.append(Data($0.utf8)) }
        return scrollback
    }

    private func text(_ data: Data) -> String {
        String(decoding: data, as: UTF8.self)
    }

    func testReplaysTheOutputUnchangedWhileItFits() {
        let output = "\u{1b}[?1049h\u{1b}[?1000hhello"

        XCTAssertEqual(text(scrollback(limit: 100, output).replay), output)
    }

    /// A full-screen program sets its modes once, at the start of its output.
    func testKeepsTheModesOfDroppedOutput() {
        let scrollback = scrollback(limit: 5, "\u{1b}[?1049h\u{1b}[?1000;1006hold", "12345")

        XCTAssertEqual(text(scrollback.replay), "\u{1b}[?1049h\u{1b}[?1000h\u{1b}[?1006h12345")
    }

    func testKeepsOnlyTheLastChangeOfAMode() {
        let scrollback = scrollback(limit: 5, "\u{1b}[?1003h\u{1b}[?1000h\u{1b}[?1003l\u{1b}[?1003h", "12345")

        XCTAssertEqual(text(scrollback.replay), "\u{1b}[?1000h\u{1b}[?1003h12345")
    }

    func testDoesNotCutAModeChangeInTwo() {
        let scrollback = scrollback(limit: 8, "old\u{1b}[?1049h12345")

        XCTAssertEqual(text(scrollback.replay), "\u{1b}[?1049h12345")
    }

    func testAFullResetForgetsTheModes() {
        let scrollback = scrollback(limit: 5, "\u{1b}[?1000h\u{1b}c", "12345")

        XCTAssertEqual(text(scrollback.replay), "12345")
    }

    /// The connection dropped inside a full-screen program, which leaves its
    /// modes to the shell of the next one.
    func testModeResetTurnsOffWhatIsStillOn() {
        let scrollback = scrollback(limit: 20, "\u{1b}[?1049h\u{1b}[?1000h", "\u{1b}[?1006h\u{1b}[?2004h\u{1b}[?2004l")

        XCTAssertEqual(text(scrollback.modeReset), "\u{1b}[?1049l\u{1b}[?1000l\u{1b}[?1006l\u{1b}[!p")
    }

    /// The soft reset in it shows the cursor and wraps lines again, so neither
    /// may come back as off once the reset itself is dropped.
    func testADroppedModeResetLeavesTheDefaultModesOn() {
        var scrollback = scrollback(limit: 60, "\u{1b}[?7h\u{1b}[?25h\u{1b}[?1000h")
        scrollback.append(scrollback.modeReset)
        scrollback.append(Data(String(repeating: "x", count: 60).utf8))

        XCTAssertEqual(text(scrollback.replay), "\u{1b}[?1000l" + String(repeating: "x", count: 60))
    }

    func testModeResetIsEmptyInAPlainShell() {
        XCTAssertTrue(scrollback(limit: 100, "$ ls\r\n\u{1b}[?2004h\u{1b}[?2004l").modeReset.isEmpty)
    }
}
