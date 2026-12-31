//
//  SSHScrollback.swift
//  NetbirdKit
//
//  The output of one SSH session, kept so a terminal that attaches later can
//  replay it. Only the newest part is kept, but a full-screen program switches
//  to the alternate screen and turns mouse tracking on just once, when it
//  starts. The terminal modes set by dropped output are therefore remembered:
//  without them a replay puts the program on the wrong screen, where neither
//  scrolling nor the arrow keys reach it.
//

import Foundation

struct SSHScrollback {

    private let limit: Int
    private var output = Data()
    /// Modes the dropped output left behind.
    private var droppedModes = SSHTerminalModes()

    init(limit: Int) {
        self.limit = limit
    }

    var isEmpty: Bool { output.isEmpty }

    /// What a freshly reset terminal has to be fed to catch up.
    var replay: Data { droppedModes.sequences + output }

    /// Undoes the modes still in force. A program cannot do that itself once
    /// its connection is gone, and the next shell would inherit them.
    var modeReset: Data {
        var modes = droppedModes
        modes.read(output, upTo: output.count)
        return modes.reset
    }

    mutating func append(_ data: Data) {
        output.append(data)
        guard output.count > limit else { return }
        let cut = droppedModes.read(output, upTo: output.count - limit)
        output = Data(output.dropFirst(cut))
    }

    mutating func removeAll() {
        self = SSHScrollback(limit: limit)
    }
}

/// The DEC private modes (`CSI ? n h` and `CSI ? n l`) some output leaves behind.
private struct SSHTerminalModes {

    /// The modes a soft reset (`CSI ! p`) puts back to their defaults in xterm.
    private static let softResetModes: Set<Int> = [1, 6, 7, 25, 45, 66, 1004, 2004, 2026]

    /// The last change of each mode, in the order they came: the mouse
    /// tracking modes replace each other, so the last one has to stay last.
    private var changes: [(mode: Int, isSet: Bool)] = []

    var sequences: Data {
        Data(changes.map { "\u{1b}[?\($0.mode)\($0.isSet ? "h" : "l")" }.joined().utf8)
    }

    /// Turns off what is on. The soft reset at the end brings back the modes
    /// that are on by default, and the colors and scroll region with them.
    var reset: Data {
        let modesOn = changes.filter { $0.isSet }
        guard !modesOn.isEmpty else { return Data() }
        return Data((modesOn.map { "\u{1b}[?\($0.mode)l" }.joined() + "\u{1b}[!p").utf8)
    }

    /// Reads the mode changes that start before `end`. Returns `end`, or the
    /// end of the change that runs across it, so that no change is cut in two.
    @discardableResult
    mutating func read(_ bytes: Data, upTo end: Int) -> Int {
        var index = 0
        while let escape = bytes[index..<end].firstIndex(of: 0x1b) {
            index = escape + 1
            guard index < bytes.count else { break }
            if bytes[index] == UInt8(ascii: "c") {
                // A full reset, as sent by `reset`.
                changes.removeAll()
            } else if bytes[index...].starts(with: Array("[!p".utf8)) {
                changes.removeAll { Self.softResetModes.contains($0.mode) }
            } else if bytes[index...].starts(with: Array("[?".utf8)) {
                let parameters = bytes[(index + 2)...].prefix {
                    (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) || $0 == UInt8(ascii: ";")
                }
                guard parameters.endIndex < bytes.count else { break }
                let final = bytes[parameters.endIndex]
                guard final == UInt8(ascii: "h") || final == UInt8(ascii: "l") else { continue }
                for mode in parameters.split(separator: UInt8(ascii: ";")).compactMap({ Int(String(decoding: $0, as: UTF8.self)) }) {
                    changes.removeAll { $0.mode == mode }
                    changes.append((mode, final == UInt8(ascii: "h")))
                }
                index = parameters.endIndex + 1
            }
            guard index < end else { return max(index, end) }
        }
        return end
    }
}
