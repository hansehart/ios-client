//
//  SSHTerminalUITests.swift
//  NetBirdUITests
//
//  Real fingers on the terminal screen: what the system selects and copies,
//  what scrolls, and what the keyboard types.
//

import XCTest

final class SSHTerminalUITests: XCTestCase {
    private let app = XCUIApplication()
    /// Asks for the mouse like Claude Code and tmux do.
    private let mouseMode = "\u{1b}[?1049h\u{1b}[H\u{1b}[?1000h\u{1b}[?1006h"

    override func setUp() {
        continueAfterFailure = false
    }

    // MARK: - Selection

    func testHoldingSelectsAWordForTheSystemsCopyMenu() {
        launch(showing: rows(80))

        word(in: "row 70").press(forDuration: 1)
        copyFromTheMenu(of: word(in: "row 70"))

        XCTAssertEqual(copied(), "alpha70")
    }

    func testDraggingOnSelectsSeveralLines() {
        launch(showing: rows(80))

        // Slow enough for a busy simulator. Where exactly the selection ends is
        // up to the system.
        word(in: "row 70").press(forDuration: 1, thenDragTo: word(in: "row 76"), withVelocity: 60, thenHoldForDuration: 1)
        app.buttons["Copy key"].tap()

        let text = copied()
        XCTAssertTrue(text.hasPrefix("alpha70 end\nrow 71 alpha71 end\nrow 72 "), text)
    }

    func testHoldingSelectsWhileAProgramTracksTheMouse() {
        launch(showing: mouseMode + rows(20))

        word(in: "row 10").press(forDuration: 1)
        copyFromTheMenu(of: word(in: "row 10"))

        XCTAssertEqual(copied(), "alpha10")
        XCTAssertEqual(app.staticTexts["input"].label, "")
    }

    func testThreeTapsSelectTheLine() {
        launch(showing: rows(80))

        row("row 70").tap(withNumberOfTaps: 3, numberOfTouches: 1)
        copyFromTheMenu(of: word(in: "row 70"))

        XCTAssertEqual(copied(), "row 70 alpha70 end")
    }

    func testAWrappedLineIsCopiedAsOne() {
        let url = "https://example.com/" + String(repeating: "a", count: 80)
        launch(showing: rows(80) + "\r\nrow 80 \(url)")

        row("row 80").tap(withNumberOfTaps: 3, numberOfTouches: 1)
        app.buttons["Copy key"].tap()

        XCTAssertEqual(copied(), "row 80 \(url)")
    }

    func testOutputWaitsWhileTextIsSelected() {
        launch(showing: rows(80))

        word(in: "row 70").press(forDuration: 1)
        app.buttons["More output"].tap()
        app.buttons["Copy key"].tap()
        XCTAssertEqual(copied(), "alpha70")
        XCTAssertFalse(app.webViews.staticTexts["row more"].exists)

        word(in: "row 77").tap()
        XCTAssertTrue(app.webViews.staticTexts["row more"].waitForExistence(timeout: 30))
    }

    // MARK: - Scrolling

    func testASwipeScrollsTheShell() {
        launch(showing: rows(200))
        XCTAssertFalse(row("row 100").exists)

        for _ in 0..<5 where !row("row 100").exists {
            app.webViews.firstMatch.swipeDown()
        }

        XCTAssertTrue(row("row 100").waitForExistence(timeout: 30))
        XCTAssertEqual(app.staticTexts["input"].label, "")
    }

    func testASwipeScrollsAProgramThatTracksTheMouse() {
        launch(showing: mouseMode + rows(20))

        app.webViews.firstMatch.swipeDown()

        XCTAssertTrue(waitForInput(containing: "[<64;"))
    }

    // MARK: - Keyboard

    func testTypingReachesTheSessionUnchanged() {
        launch(showing: rows(80))
        row("row 75").tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 30))

        app.typeText("teh  \"ls\" --all\n" + XCUIKeyboardKey.delete.rawValue)

        XCTAssertTrue(waitForInput(containing: "\\u{7F}"))
        let typed = app.staticTexts["input"].label.replacingOccurrences(of: "\"\"", with: "")
        XCTAssertEqual(typed, #""teh  \"ls\" --all\r\u{7F}""#)
    }

    func testDraggingTheSpaceBarMovesTheCursor() {
        for (drag, key) in [(CGVector(dx: -80, dy: 0), "D"), (CGVector(dx: 80, dy: 0), "C"), (CGVector(dx: 0, dy: -80), "A")] {
            launch(showing: rows(80))
            dragTheSpaceBar(by: drag)
            assertOnlyInput("\\u{1B}[\(key)")
        }
    }

    /// Up would replace the command with an older one.
    func testAnUnsteadyDragOfTheSpaceBarStaysInTheLine() {
        launch(showing: rows(80))
        dragTheSpaceBar(by: CGVector(dx: -80, dy: -30))
        assertOnlyInput("\\u{1B}[D")
    }

    /// The system closes the keyboard to select. Nothing may move until it is back.
    func testTheKeyboardReturnsAfterASelection() {
        launch(showing: rows(80))
        row("row 75").tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 30))
        XCTAssertTrue(row("row 40").waitForNonExistence(timeout: 30))
        let position = row("row 70").frame

        word(in: "row 70").press(forDuration: 1)
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 30))
        XCTAssertEqual(row("row 70").frame, position)

        word(in: "row 77").tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 30))
        XCTAssertEqual(row("row 70").frame, position)
    }

    func testTheKeyboardStaysClosedAfterASelectionWithoutIt() {
        launch(showing: rows(80))
        let position = row("row 70").frame

        word(in: "row 70").press(forDuration: 1)
        app.buttons["More output"].tap()
        word(in: "row 77").tap()

        // Output waits for the end of the selection, so the row marks it.
        XCTAssertTrue(app.webViews.staticTexts["row more"].waitForExistence(timeout: 30))
        XCTAssertFalse(app.keyboards.firstMatch.waitForExistence(timeout: 3))
        XCTAssertEqual(row("row 71").frame, position)
    }

    /// XCUITest sends no press for Backspace, Delete, Escape and Home, and the
    /// wrong one for function keys. SSHTerminalPageTests has some of those.
    func testHardwareKeysKeepTheirModifiers() {
        launch(showing: rows(80))
        row("row 75").tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 30))

        app.typeKey(.rightArrow, modifierFlags: [.control, .shift])
        app.typeKey(.tab, modifierFlags: .shift)
        app.typeKey("c", modifierFlags: .control)

        XCTAssertTrue(waitForInput(containing: "\\u{03}"))
        XCTAssertEqual(app.staticTexts["input"].label.replacingOccurrences(of: "\"\"", with: ""),
                       #""\u{1B}[1;6C\u{1B}[Z\u{03}""#)
    }

    func testPicture() {
        let log = (0..<40).map { i in ["row \(i) building the image", "row \(i) pushing the image to the registry", "row \(i) error: disk is full", "row \(i) retrying in 5 seconds"][i % 4] }
        launch(showing: log.joined(separator: "\r\n"))
        word(in: "row 14").press(forDuration: 1, thenDragTo: word(in: "row 19"), withVelocity: 60, thenHoldForDuration: 1)
        if !app.menuItems["Copy"].waitForExistence(timeout: 5) { word(in: "row 16").tap(); _ = app.menuItems["Copy"].waitForExistence(timeout: 10) }
        let picture = XCTAttachment(screenshot: app.screenshot()); picture.lifetime = .keepAlways; picture.name = "picture"; add(picture)
    }

    // MARK: - Helpers

    private func rows(_ count: Int) -> String {
        (0..<count).map { "row \($0) alpha\($0) end" }.joined(separator: "\r\n")
    }

    /// Opens the terminal with its last row in sight.
    private func launch(showing output: String) {
        app.launchEnvironment["OUTPUT"] = output
        app.launch()
        let ready = app.webViews.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'row '")).firstMatch
        XCTAssertTrue(ready.waitForExistence(timeout: 120))
    }

    private func row(_ start: String) -> XCUIElement {
        app.webViews.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", start + " ")).firstMatch
    }

    /// The middle of the second word: "row 70 alpha70 end" on a grid of 7-point cells.
    private func word(in start: String) -> XCUICoordinate {
        row(start).coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 75, dy: 0))
    }

    /// The system does not always open the menu with the selection, but it does
    /// for a tap on it.
    private func copyFromTheMenu(of selection: XCUICoordinate) {
        let copy = app.menuItems["Copy"]
        if !copy.waitForExistence(timeout: 5) {
            selection.tap()
        }
        XCTAssertTrue(copy.waitForExistence(timeout: 30))
        copy.tap()
    }

    /// What was copied, as soon as there is something.
    private func copied() -> String {
        XCTAssertTrue(waitForLabel("copied", NSPredicate(format: "label != ''")))
        return app.staticTexts["copied"].label
    }

    private func dragTheSpaceBar(by offset: CGVector) {
        row("row 75").tap()
        let space = app.keyboards.keys["space"]
        XCTAssertTrue(space.waitForExistence(timeout: 30))
        let middle = space.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let drag = { middle.press(forDuration: 1.5, thenDragTo: middle.withOffset(offset), withVelocity: 60, thenHoldForDuration: 0.5) }
        drag()
        // A new simulator covers the keyboard with an introduction at first.
        let introduction = app.buttons["Continue"]
        if introduction.waitForExistence(timeout: 3) {
            introduction.tap()
            drag()
        }
    }

    /// The same key several times and nothing else. How often is up to the system.
    private func assertOnlyInput(_ key: String) {
        XCTAssertTrue(waitForInput(containing: key + "\"\"" + key))
        XCTAssertEqual(app.staticTexts["input"].label.replacingOccurrences(of: "\"\(key)\"", with: ""), "")
    }

    private func waitForInput(containing text: String) -> Bool {
        waitForLabel("input", NSPredicate(format: "label CONTAINS %@", text))
    }

    private func waitForLabel(_ name: String, _ predicate: NSPredicate) -> Bool {
        app.staticTexts.matching(identifier: name).matching(predicate).firstMatch.waitForExistence(timeout: 30)
    }
}
