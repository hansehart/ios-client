//
//  SSHSessionManagerTests.swift
//  NetBirdTests
//
//  Covers which SSH commands run in order and which run side by side.
//

import XCTest
@testable import NetBird

final class SSHSessionManagerTests: XCTestCase {

    func testInputOfASessionRunsInOrder() {
        let manager = SSHSessionManager()
        let done = expectation(description: "all input ran")
        let count = 500
        var order: [Int] = []

        for i in 0..<count {
            let kind: SSHCommandKind = i.isMultiple(of: 10) ? .resize : .write
            manager.dispatch(SSHCommand(kind: kind, sessionID: "a")) {
                order.append(i)
                if order.count == count { done.fulfill() }
            }
        }

        wait(for: [done], timeout: 10)
        XCTAssertEqual(order, Array(0..<count))
    }

    /// A shell that stops reading blocks its own input only.
    func testBlockedInputHoldsUpNothingElse() {
        let manager = SSHSessionManager()
        let release = DispatchSemaphore(value: 0)
        defer { release.signal() }
        manager.dispatch(SSHCommand(kind: .write, sessionID: "a")) { release.wait() }

        let others = expectation(description: "other commands ran")
        others.expectedFulfillmentCount = 3
        manager.dispatch(SSHCommand(kind: .write, sessionID: "b")) { others.fulfill() }
        manager.dispatch(SSHCommand(kind: .poll, sessionID: "a")) { others.fulfill() }
        manager.dispatch(SSHCommand(kind: .close, sessionID: "a")) { others.fulfill() }

        wait(for: [others], timeout: 10)
    }
}
