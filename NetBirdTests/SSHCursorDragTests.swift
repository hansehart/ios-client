//
//  SSHCursorDragTests.swift
//  NetBirdTests
//
//  Covers how far a drag of the space bar moves the cursor, and that a finger
//  that is not quite steady stays in the line.
//

import XCTest
@testable import NetBird

final class SSHCursorDragTests: XCTestCase {

    private struct Move {
        let dx, dy: CGFloat
        var times = 1
    }

    /// All steps of one drag.
    private func steps(_ moves: Move...) -> SSHCursorDrag.Steps {
        var point = CGPoint(x: 100, y: 100)
        var drag = SSHCursorDrag(at: point)
        var all = SSHCursorDrag.Steps()
        for move in moves {
            for _ in 0..<move.times {
                point.x += move.dx
                point.y += move.dy
                let steps = drag.move(to: point)
                all.cols += steps.cols
                all.rows += steps.rows
            }
        }
        return all
    }

    func testASteadyDragMovesAlongTheLine() {
        XCTAssertEqual(steps(Move(dx: -3.5, dy: 0, times: 20)), .init(cols: -10, rows: 0))
        XCTAssertEqual(steps(Move(dx: 3.5, dy: 0, times: 20)), .init(cols: 10, rows: 0))
    }

    func testASteadyDragMovesThroughTheRows() {
        XCTAssertEqual(steps(Move(dx: 0, dy: -7, times: 6)), .init(cols: 0, rows: -3))
        XCTAssertEqual(steps(Move(dx: 0, dy: 7, times: 6)), .init(cols: 0, rows: 3))
    }

    func testDriftingUpStaysInTheLine() {
        XCTAssertEqual(steps(Move(dx: -3.5, dy: -1.5, times: 20)), .init(cols: -10, rows: 0))
    }

    /// The finger rolls a little when it rests before it lifts.
    func testRollingUpAfterAPauseStaysInTheLine() {
        XCTAssertEqual(steps(Move(dx: -7, dy: 0, times: 20), Move(dx: 0, dy: -5, times: 4)), .init(cols: -20, rows: 0))
    }

    /// Back at its start, the drag still was one along the line.
    func testRollingUpAfterDraggingBackStaysInTheLine() {
        XCTAssertEqual(steps(Move(dx: -7, dy: 0, times: 5), Move(dx: 7, dy: 0, times: 5), Move(dx: 0, dy: -5, times: 4)),
                       .init(cols: 0, rows: 0))
    }

    func testDriftingSidewaysStaysInTheColumn() {
        XCTAssertEqual(steps(Move(dx: 1, dy: -3.5), Move(dx: -1, dy: -3.5), Move(dx: 1, dy: -3.5), Move(dx: -1, dy: -3.5)),
                       .init(cols: 0, rows: -1))
    }

    func testADragThroughTheRowsCanGoOnAlongTheLine() {
        XCTAssertEqual(steps(Move(dx: 0, dy: -7, times: 4), Move(dx: 7, dy: 0, times: 3)), .init(cols: 3, rows: -2))
    }

    /// The six points to the right are no step yet, and do not delay the turn.
    func testATurnIsFeltAtOnce() {
        XCTAssertEqual(steps(Move(dx: 6, dy: 0), Move(dx: -7, dy: 0)), .init(cols: -1, rows: 0))
    }

    func testAJumpIsLimited() {
        XCTAssertEqual(steps(Move(dx: 700, dy: 0), Move(dx: 7, dy: 0)), .init(cols: 9, rows: 0))
    }
}
