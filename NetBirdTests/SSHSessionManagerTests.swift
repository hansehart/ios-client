//
//  SSHSessionManagerTests.swift
//  NetBirdTests
//
//  Covers which SSH commands run in order and which run side by side.
//

import XCTest
import NetBirdSDK
@testable import NetBird

final class SSHSessionManagerTests: XCTestCase {

    /// A manager with sessions "a" and "b". Their dial fails at once without a
    /// running client, and a session stays listed after that.
    private func makeManager() throws -> SSHSessionManager {
        let client = try XCTUnwrap(NetBirdSDKNewClient("", "", "", "", "test", "", "", nil, nil))
        let manager = SSHSessionManager()
        for id in ["a", "b"] {
            let reply = manager.open(command: SSHCommand(kind: .open, sessionID: id, host: "host", port: 22, user: "user"),
                                     nbClient: client)
            XCTAssertTrue(reply.ok)
        }
        return manager
    }

    func testInputOfASessionRunsInOrder() throws {
        let manager = try makeManager()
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
    func testBlockedInputHoldsUpNothingElse() throws {
        let manager = try makeManager()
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
