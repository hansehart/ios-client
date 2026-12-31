//
//  Real touches on the terminal page. OUTPUT names the folder on the Mac that
//  gets the event logs, the findings and the screenshots.
//

import XCTest

struct NeverMet: Error { let condition: String }

final class SelectionTests: XCTestCase {
    private let output = "/tmp/probe"
    private let app = XCUIApplication()
    private var id: String { name.components(separatedBy: " ").last!.replacingOccurrences(of: "]", with: "") }

    override func setUp() {
        continueAfterFailure = true
    }

    // MARK: - The Copy menu

    func test1PressShowsTheMenuAndCopies() throws {
        try launch()
        press(8, 10)
        copyFromMenu()
    }

    func test2DragShowsTheMenuAndCopies() throws {
        try launch()
        drag(fromRow: 10, toRow: 14)
        copyFromMenu()
    }

    // MARK: - The keyboard is open

    func test3PressWithKeyboard() throws {
        try launch(["KEYBOARD": "1"])
        openKeyboard()
        snap("open")
        press(8, 5)
        record("keyboard while selected", app.keyboards.firstMatch.exists)
        copyFromMenu()
        cell(40, 20).tap()
        record("selection gone after a tap", wait("selection", "label == ''"))
        record("keyboard back", app.keyboards.firstMatch.waitForExistence(timeout: 30))
        snap("back")
    }

    // MARK: - A whole line

    func test4TripleTapBySystem() throws {
        try launch()
        tripleTap()
    }

    func test5TripleTapByPage() throws {
        try launch(["LINE": "1"])
        tripleTap()
        copyFromMenu()
    }

    // MARK: - The magnifier

    func test6MagnifierInScreenshots() throws {
        try launch()
        try capture("screenshots") { slowDrag() }
    }

    func test7MagnifierInVideo() throws {
        try launch()
        try capture("video") { slowDrag() }
    }

    // MARK: - Helpers

    private func launch(_ environment: [String: String] = [:]) throws {
        app.launchEnvironment = ["NATIVE": "1", "EVENTS": "\(output)/\(id).events.txt"].merging(environment) { $1 }
        record("start", Date().timeIntervalSince1970)
        app.launch()
        let ready = app.staticTexts.matching(NSPredicate(format: "identifier == 'ready' AND label == 'yes'")).firstMatch
        try fulfil(NSPredicate(format: "exists == true"), on: ready)
    }

    /// Waits for the condition; the limit only ends a run that hangs.
    private func fulfil(_ condition: NSPredicate, on object: Any?) throws {
        let result = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: condition, object: object)], timeout: 300)
        guard result == .completed else { throw NeverMet(condition: condition.predicateFormat) }
    }

    private func tripleTap() {
        app.webViews.firstMatch.tap(withNumberOfTaps: 3, numberOfTouches: 1)
        record("whole line", wait("selection", "label CONTAINS 'row' AND label CONTAINS 'charlie'"))
        record("selected", value("selection"))
        snap("after")
    }

    private func slowDrag() {
        cell(8, 10).press(forDuration: 2, thenDragTo: cell(20, 14), withVelocity: XCUIGestureVelocity(40), thenHoldForDuration: 5)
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
        var found = copy.waitForExistence(timeout: 30)
        record("copy menu", found)
        if !found {
            snap("nomenu")
            let end = value("geometry").components(separatedBy: ";").last!.components(separatedBy: ",").compactMap(Double.init)
            guard end.count == 2 else { return XCTFail("no selection end") }
            point(end[0] - 12, end[1] - 8).tap()
            found = copy.waitForExistence(timeout: 30)
            record("copy menu after a tap on the selection", found)
        }
        snap("menu")
        guard found else { return XCTFail("no Copy in a menu") }
        copy.tap()
        XCTAssertTrue(wait("pasteboard", "label != ''"))
        record("pasteboard", value("pasteboard"))
    }

    /// capture.py on the Mac records while this file exists and says when it has begun.
    private func capture(_ kind: String, _ gesture: () -> Void) throws {
        let files = FileManager.default
        files.createFile(atPath: "\(output)/\(kind).wanted", contents: nil)
        try fulfil(NSPredicate { _, _ in files.fileExists(atPath: "\(self.output)/\(kind).running") }, on: nil)
        gesture()
        try files.removeItem(atPath: "\(output)/\(kind).wanted")
        try fulfil(NSPredicate { _, _ in !files.fileExists(atPath: "\(self.output)/\(kind).running") }, on: nil)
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
