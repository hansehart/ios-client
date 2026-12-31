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

    // MARK: - Text layer

    func testLayerPressShowsTheMenuAndCopies() {
        launch(["LAYER": "1"])
        cell(8, 10).press(forDuration: 1.2)
        copyFromMenu()
    }

    func testLayerPressWithKeyboard() {
        launch(["LAYER": "1"])
        focus()
        cell(8, 5).press(forDuration: 1.2)
        copyFromMenu()
    }

    func testLayerPressAndDrag() {
        launch(["LAYER": "1"])
        drag(fromRow: 10, toRow: 14)
        copyFromMenu()
    }

    func testLayerHandleDrag() {
        launch(["LAYER": "1"])
        cell(8, 10).press(forDuration: 1.2)
        XCTAssertTrue(wait("selection") { !$0.isEmpty })
        let before = value("selection")
        let end = value("geometry").components(separatedBy: ";")[1].components(separatedBy: ",").compactMap(Double.init)
        guard end.count == 2 else { return XCTFail("no selection end") }
        point(end[0], end[1] + 4).press(forDuration: 0.1, thenDragTo: cell(20, 14), withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssertTrue(wait("selection") { $0 != before })
        record("selected", value("selection"))
        snap("after")
        copyFromMenu()
    }

    func testLayerPressWithMouseModeAndOutput() {
        launch(["LAYER": "1", "MOUSE": "1", "STREAM": "1"])
        drag(fromRow: 10, toRow: 14)
        record("input", value("input"))
        copyFromMenu()
    }

    func testLayerDoubleTap() {
        launch(["LAYER": "1"])
        app.webViews.firstMatch.doubleTap()
        record("found", wait("selection") { !$0.isEmpty })
        record("selected", value("selection"))
        snap("after")
    }

    func testLayerTripleTap() {
        launch(["LAYER": "1"])
        app.webViews.firstMatch.tap(withNumberOfTaps: 3, numberOfTouches: 1)
        record("found", wait("selection") { $0.contains("row") && $0.contains("charlie") })
        record("selected", value("selection"))
        snap("after")
    }

    func testLayerSwipeScrolls() {
        launch(["LAYER": "1"])
        let before = value("viewport")
        cell(8, 10).press(forDuration: 0, thenDragTo: cell(8, 25), withVelocity: .default, thenHoldForDuration: 0)
        XCTAssertTrue(wait("viewport") { $0 != before })
        record("viewport", before + " to " + value("viewport"))
        record("selected", value("selection"))
        cell(8, 10).press(forDuration: 1.2)
        record("selection after a swipe found", wait("selection") { !$0.isEmpty })
        record("selected", value("selection"))
    }

    // MARK: - Helpers

    private func launch(_ environment: [String: String] = [:]) {
        app.launchEnvironment = environment.merging(["EVENTS": "\(output)/\(id).events.txt"]) { $1 }
        record("start", Date().timeIntervalSince1970)
        app.launch()
        XCTAssertTrue(wait("ready", timeout: 60) { $0 == "yes" })
    }

    private func focus() {
        app.webViews.firstMatch.tap()
        record("keyboard", app.keyboards.firstMatch.waitForExistence(timeout: 10))
    }

    private func drag(fromRow: Int, toRow: Int) {
        let touches = value("touches")
        cell(8, fromRow).press(forDuration: 1.2, thenDragTo: cell(20, toRow), withVelocity: .slow, thenHoldForDuration: 0.5)
        XCTAssertTrue(wait("touches") { $0 != touches })
    }

    private func copyFromMenu() {
        record("selection found", wait("selection") { !$0.isEmpty })
        record("selected", value("selection"))
        let copy = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Copy'")).firstMatch
        let found = copy.waitForExistence(timeout: 10)
        record("copy menu", found)
        snap("menu")
        guard found else { return XCTFail("no Copy in a menu") }
        copy.tap()
        XCTAssertTrue(wait("pasteboard") { !$0.isEmpty })
        record("pasteboard", value("pasteboard"))
    }

    private func value(_ name: String) -> String {
        app.staticTexts[name].label
    }

    private func wait(_ name: String, timeout: TimeInterval = 10, until condition: @escaping (String) -> Bool) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in condition(self.value(name)) }, object: nil)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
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
