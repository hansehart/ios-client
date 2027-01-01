//
//  SSHCursorDrag.swift
//  NetBird
//
//  Turns a drag of the held space bar into steps of the terminal's cursor.
//  Follows the FloatingCursorTracker of SwiftTerm.
//

import Foundation

struct SSHCursorDrag {
    /// Positive to the right and down.
    struct Steps: Equatable {
        var cols = 0
        var rows = 0
    }

    /// How far the finger moves for one step.
    private static let step = CGVector(dx: 7, dy: 14)
    private static let maxStepsPerMove: CGFloat = 8

    private var point: CGPoint
    /// What no step was made for yet.
    private var rest = CGVector.zero
    private var height: CGFloat = 0
    private var width: CGFloat = 0
    private var maxWidth: CGFloat = 0
    private var movedRows = false

    init(at point: CGPoint) {
        self.point = point
    }

    mutating func move(to newPoint: CGPoint) -> Steps {
        let move = CGVector(dx: newPoint.x - point.x, dy: newPoint.y - point.y)
        point = newPoint
        width += move.dx
        height += move.dy
        maxWidth = max(maxWidth, abs(width))

        // A turn starts over, so it is felt at once.
        if move.dx * rest.dx < 0 { rest.dx = 0 }
        if move.dy * rest.dy < 0 { rest.dy = 0 }
        rest.dx += move.dx
        rest.dy += move.dy
        // In a shell, a row up replaces the command with an older one. That
        // takes a drag that clearly goes up, not a finger that drifts or rolls.
        if !movedRows, abs(height) < 2 * maxWidth { rest.dy = 0 }

        var steps = Steps()
        if abs(rest.dx) >= Self.step.dx, abs(rest.dx / Self.step.dx) >= abs(rest.dy / Self.step.dy) {
            steps.cols = Self.steps(in: rest.dx / Self.step.dx)
            rest = CGVector(dx: rest.dx.truncatingRemainder(dividingBy: Self.step.dx), dy: 0)
        } else if abs(rest.dy) >= Self.step.dy {
            steps.rows = Self.steps(in: rest.dy / Self.step.dy)
            rest = CGVector(dx: 0, dy: rest.dy.truncatingRemainder(dividingBy: Self.step.dy))
            movedRows = true
        }
        return steps
    }

    private static func steps(in distance: CGFloat) -> Int {
        Int(min(max(distance, -maxStepsPerMove), maxStepsPerMove))
    }
}
