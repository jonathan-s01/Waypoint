// SPDX-License-Identifier: GPL-3.0-or-later
// A page that streams a reply through a live region (a chat in Chrome) posts an announcement per update, and each one
// carries the whole text so far. Said as they came, every update repeated everything before it: on 15 Dec 2026, 528
// announcements in 20 s, up to 4,000 characters each, first audio 14 s late, then the speech queue stalled in "player
// stop" and the watchdog relaunched TurnOver (the same on 26 Nov 2026). Here only what is new is said, one piece at a
// time: what arrives while a piece is being said waits and is said, joined, when it ends.
import Foundation

package struct AnnouncementStream {
    package enum Step: Equatable {
        /// Say this now; `token` goes back to `finished` when it has been said or cut off.
        case speak(String, token: Int)
        /// A piece is being said: this is kept for after it.
        case hold
    }

    /// Updates further apart than this are separate announcements.
    package static let window: TimeInterval = 3

    package init() {}

    private var last = ""
    private var lastPid: pid_t = 0
    private var lastAt = Date.distantPast
    private var held = ""
    private var inFlight: Int?
    private var counter = 0

    /// An announcement from `pid` with `text`. An update that starts with the previous one, from the same process and
    /// soon after it, is the same stream growing; anything else starts a new one.
    package mutating func receive(_ text: String, pid: pid_t, now: Date = Date()) -> Step {
        let grows = pid == lastPid && !last.isEmpty && text.count > last.count && text.hasPrefix(last)
            && now.timeIntervalSince(lastAt) < Self.window
        let added = grows ? String(text.dropFirst(last.count)) : text
        last = text; lastPid = pid; lastAt = now
        if grows, inFlight != nil { held += added; return .hold }
        held = ""
        return start(added)
    }

    /// The piece with `token` was said (`spoken`) or cut off. The next piece to say, if text waited behind it.
    /// A piece cut off drops what waited: the listener stopped it.
    package mutating func finished(token: Int, spoken: Bool) -> Step? {
        guard token == inFlight else { return nil }
        inFlight = nil
        let next = held
        held = ""
        guard spoken, !next.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return start(next)
    }

    private mutating func start(_ piece: String) -> Step {
        counter += 1
        inFlight = counter
        return .speak(piece, token: counter)
    }
}
