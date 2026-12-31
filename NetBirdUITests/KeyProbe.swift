import XCTest

final class KeyProbe: XCTestCase {
    func testKeys() {
        let app = XCUIApplication()
        app.launchEnvironment["OUTPUT"] = "row 1 ready"
        app.launch()
        XCTAssertTrue(app.webViews.staticTexts["row 1 ready"].waitForExistence(timeout: 120))
        app.webViews.firstMatch.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 30))
        let keys: [(String, XCUIKeyboardKey)] = [
            ("F1", .F1), ("F2", .F2), ("F4", .F4), ("F5", .F5), ("F6", .F6), ("F12", .F12), ("delete", .delete),
            ("forwardDelete", .forwardDelete), ("escape", .escape), ("home", .home), ("end", .end), ("pageUp", .pageUp),
            ("up", .upArrow), ("return", .return), ("enter", .enter), ("space", .space),
        ]
        for (name, key) in keys {
            note("-- \(name) \(key.rawValue.unicodeScalars.map { String($0.value, radix: 16) })")
            app.typeKey(key, modifierFlags: [])
        }
        for text in ["\u{8}", "\u{7F}", "\u{F728}", "x"] {
            note("-- text \(text.debugDescription)")
            app.typeKey(text, modifierFlags: [])
        }
        note("-- delete with control"); app.typeKey(.delete, modifierFlags: .control)
        note("-- delete with option"); app.typeKey(.delete, modifierFlags: .option)
        note("-- typeText delete"); app.typeText(XCUIKeyboardKey.delete.rawValue)
        note("-- end " + app.staticTexts["input"].label)
    }

    private func note(_ text: String) {
        let path = "/tmp/out/keys.txt"
        if !FileManager.default.fileExists(atPath: path) { FileManager.default.createFile(atPath: path, contents: nil) }
        guard let file = FileHandle(forWritingAtPath: path) else { return }
        file.seekToEndOfFile()
        file.write(Data((text + "\n").utf8))
        file.closeFile()
    }
}
