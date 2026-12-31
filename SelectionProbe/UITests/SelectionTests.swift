//
//  Real touches on the terminal page. OUTPUT names the folder on the Mac that
//  gets the event logs, the findings and the screenshots.
//

import XCTest

final class SelectionTests: XCTestCase {
    private let output = "/tmp/probe"
    private let app = XCUIApplication()
    private var id: String { name.components(separatedBy: " ").last!.replacingOccurrences(of: "]", with: "") }

    override func setUp() {
        continueAfterFailure = true
    }

    // MARK: - A native view owns the keyboard

    func test1PressShowsTheMenuAndCopies() {
        launch()
        press(8, 10)
        copyFromMenu()
    }

    func test2PressWithKeyboard() {
        launch()
        openKeyboard()
        press(8, 5)
        record("keyboard while selected", app.keyboards.firstMatch.exists)
        copyFromMenu()
        record("keyboard after the copy", app.keyboards.firstMatch.exists)
    }

    func test3PressAndDrag() {
        launch()
        capture { drag(fromRow: 10, toRow: 14) }
        copyFromMenu()
    }

    func test4HandleDrag() {
        launch()
        press(8, 10)
        let before = value("selection")
        let end = value("geometry").components(separatedBy: ";").last!.components(separatedBy: ",").compactMap(Double.init)
        guard end.count == 2 else { return XCTFail("no selection end") }
        capture { point(end[0], end[1] + 4).press(forDuration: 0.1, thenDragTo: cell(20, 14), withVelocity: .slow, thenHoldForDuration: 0.5) }
        record("handle moved the end", wait("selection", "label != %@", before))
        record("selected", value("selection"))
        snap("after")
    }

    func test5PressWithMouseModeAndOutput() {
        launch(["MOUSE": "1", "STREAM": "1"])
        drag(fromRow: 10, toRow: 14)
        record("input", value("input"))
        copyFromMenu()
    }

    func test6DoubleTap() {
        launch()
        cell(8, 10).doubleTap()
        record("found", wait("selection", "label != ''"))
        record("selected", value("selection"))
        snap("after")
    }

    func test7TripleTap() {
        launch()
        app.webViews.firstMatch.tap(withNumberOfTaps: 3, numberOfTouches: 1)
        record("whole line", wait("selection", "label CONTAINS 'row' AND label CONTAINS 'charlie'"))
        record("selected", value("selection"))
        snap("after")
    }

    func test8SwipeScrollsAndPressSelects() {
        launch()
        let before = value("viewport")
        cell(8, 10).press(forDuration: 0, thenDragTo: cell(8, 25), withVelocity: .default, thenHoldForDuration: 0)
        XCTAssertTrue(wait("viewport", "label != %@", before))
        record("viewport", before + " to " + value("viewport"))
        record("selected by the swipe", value("selection"))
        press(8, 10)
        record("selected by the press", value("selection"))
    }

    // MARK: - The page's textarea owns the keyboard

    func test9PressWithTheTextareaFocused() {
        launch(["NATIVE": "0"])
        press(8, 10)
        record("selected", value("selection"))
        snap("after")
    }

    // MARK: - Helpers

    private func launch(_ environment: [String: String] = [:]) {
        app.launchEnvironment = ["NATIVE": "1", "EVENTS": "\(output)/\(id).events.txt"].merging(environment) { $1 }
        record("start", Date().timeIntervalSince1970)
        app.launch()
        XCTAssertTrue(wait("ready", "label == 'yes'", timeout: 120))
    }

    private func openKeyboard() {
        let geometry = value("geometry")
        cell(8, 20).tap()
        record("keyboard", app.keyboards.firstMatch.waitForExistence(timeout: 30))
        XCTAssertTrue(wait("geometry", "label != %@", geometry))
    }

    private func press(_ col: Double, _ row: Int) {
        cell(col, row).press(forDuration: 1.2)
        record("press selected", wait("selection", "label != ''"))
    }

    private func drag(fromRow: Int, toRow: Int) {
        let touches = value("touches")
        cell(8, fromRow).press(forDuration: 1.2, thenDragTo: cell(20, toRow), withVelocity: .slow, thenHoldForDuration: 0.5)
        XCTAssertTrue(wait("touches", "label != %@", touches))
        record("drag selected", wait("selection", "label != ''"))
    }

    private func copyFromMenu() {
        record("selected", value("selection"))
        let copy = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Copy'")).firstMatch
        let found = copy.waitForExistence(timeout: 30)
        record("copy menu", found)
        snap("menu")
        guard found else { return XCTFail("no Copy in a menu") }
        copy.tap()
        XCTAssertTrue(wait("pasteboard", "label != ''"))
        record("pasteboard", value("pasteboard"))
    }

    /// The workflow takes screenshots while this file exists.
    private func capture(_ gesture: () -> Void) {
        let marker = "\(output)/capture"
        FileManager.default.createFile(atPath: marker, contents: nil)
        gesture()
        try? FileManager.default.removeItem(atPath: marker)
    }

    private func value(_ name: String) -> String {
        app.staticTexts[name].label
    }

    private func wait(_ name: String, _ condition: String, _ arguments: String..., timeout: TimeInterval = 30) -> Bool {
        let label = NSCompoundPredicate(andPredicateWithSubpredicates: [
            NSPredicate(format: "identifier == %@", name),
            NSPredicate(format: condition, argumentArray: arguments),
        ])
        return app.staticTexts.matching(label).firstMatch.waitForExistence(timeout: timeout)
    }

    /// The center of a terminal cell.
    private func cell(_ col: Double, _ row: Int) -> XCUICoordinate {
        let grid = value("geometry").components(separatedBy: ";")[0].components(separatedBy: ",").compactMap(Double.init)
        return point(grid[0] + (col + 0.5) * grid[2], grid[1] + (Double(row) + 0.5) * grid[3])
    }

    private func point(_ x: Double, _ y: Double) -> XCUICoordinate {
        app.webViews.firstMatch.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y))
    }

    private func record(_ key: String, _ value: Any) {
        let line = "\(id) | \(key) | \(String(describing: value).replacingOccurrences(of: "\n", with: "\\n"))\n"
        let path = "\(output)/findings.txt"
        if let file = FileHandle(forWritingAtPath: path) {
            file.seekToEndOfFile()
            file.write(Data(line.utf8))
            file.closeFile()
        } else {
            try? line.write(toFile: path, atomically: true, encoding: .utf8)
        }
    }

    private func snap(_ moment: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(output)/\(id).\(moment).png"))
    }
}
