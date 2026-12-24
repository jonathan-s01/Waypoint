// SPDX-License-Identifier: GPL-3.0-or-later
// Waypoint off and on: Right Option + Right Shift + / (Waypoint, not in upstream TurnOver).
//
// Off means no screen reader: Waypoint is silent and its keys are released, and VoiceOver is NOT started. That is
// the difference from Command Control Period, which quits and hands the Mac to VoiceOver (kept as the way out).
// The state is saved, so Waypoint stays off through a restart, a login or a crash and relaunch. A deliberate quit
// clears it (the app asks for that in main.swift), so opening Waypoint again always starts it on.
//
// While off, nothing may start VoiceOver: the hand-over functions in HandOver and the lead watcher ask `isPaused`.
// A listen of its own (a small event tap on a thread of its own) hears the chords whether the reader is on or off.
//
// Three chords on the slash key, all with Right Option: alone, VoiceOver on or off (Waypoint steps back for it, or
// comes back when it goes off; with Waypoint off it only turns VoiceOver on or off); with Right Shift, Waypoint off
// or on; with Right Shift and Right Command, a complete restart of the app.
import Foundation
import ApplicationServices
import CoreGraphics

nonisolated public enum WaypointPause {
    public static let defaultsKey = "waypoint.paused"
    private static let flag = Locked(UserDefaults.standard.bool(forKey: defaultsKey))

    /// Waypoint is off by its own key. Read from any thread.
    public static var isPaused: Bool { flag.value }

    /// Off or on, remembered across restarts.
    public static func set(_ paused: Bool) {
        flag.value = paused
        UserDefaults.standard.set(paused, forKey: defaultsKey)
    }

    // MARK: The chord

    public static let slashKeyCode: Int64 = 44
    // The device-dependent modifier bits (IOKit's NX_DEVICE*KEYMASK): left and right of each key are told apart here.
    private static let rightOption: UInt64 = 0x40
    private static let rightShift: UInt64 = 0x04
    private static let rightCommand: UInt64 = 0x10
    private static let otherModifiers: UInt64 = 0x01 | 0x02 | 0x08 | 0x20 | 0x2000   // left Control, Shift, Command, Option; right Control

    public enum Chord: Equatable {
        /// Right Option, Right Shift and slash: Waypoint off or on.
        case toggle
        /// Right Option and slash: VoiceOver on or off.
        case voiceOver
        /// Right Option, Right Command, Right Shift and slash: quit and start again.
        case restart
    }

    /// Which chord the slash key makes with these modifiers held, if any. Fn and Caps Lock do not count.
    public static func chord(keyCode: Int64, rawFlags: UInt64) -> Chord? {
        guard keyCode == slashKeyCode, rawFlags & rightOption != 0 else { return nil }
        switch rawFlags & (rightShift | rightCommand | otherModifiers) {
        case 0: return .voiceOver
        case rightShift: return .toggle
        case rightShift | rightCommand: return .restart
        default: return nil
        }
    }

    /// Right Option and Right Shift held with the slash key, and no other modifier.
    public static func isChord(keyCode: Int64, rawFlags: UInt64) -> Bool {
        chord(keyCode: keyCode, rawFlags: rawFlags) == .toggle
    }

    // MARK: Hearing it

    private static let handler = Locked<(@MainActor (Chord) -> Void)?>(nil)
    private static let tap = Locked<CFMachPort?>(nil)
    /// The thread that makes the tap and then runs it is there (one is enough).
    private static let threadRuns = Locked(false)
    private static let swallowingKeyUp = Locked(false)
    private static let silentUntil = Locked(Date.distantPast)

    /// The names of the modifier keys of a chord ("right option", "right shift") are not said while it is being made and
    /// let go: they ran on for seconds after "Waypoint off" (the owner, 12 Dec 2026). Any thread.
    public static var echoSilenced: Bool { isPaused || Date() < silentUntil.value }

    /// Starts listening; calling it again does nothing once it runs. Needs the same Accessibility and Input Monitoring
    /// permission as the reader's keys. Without it the tap is tried again every few seconds: this chord is the only way
    /// back on by key, and while Waypoint is off nothing else would call this again.
    public static func listen(_ onChord: @escaping @MainActor (Chord) -> Void) {
        handler.value = onChord
        threadRuns.lock.lock()
        let runs = threadRuns.unsafeValue
        threadRuns.unsafeValue = true
        threadRuns.lock.unlock()
        guard !runs else { return }
        let thread = Thread {
            let mask = CGEventMask(1 << CGEventType.keyDown.rawValue | 1 << CGEventType.keyUp.rawValue)
            func make() -> CFMachPort? {
                CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
                                  eventsOfInterest: mask, callback: tapCallback, userInfo: nil)
            }
            var made = make()
            if made == nil { Log.error("waypoint off/on: could not create the key tap (Accessibility or Input Monitoring not granted?); trying again until it can be") }
            while made == nil {
                Thread.sleep(forTimeInterval: 3)
                if AXIsProcessTrusted() { made = make() }
            }
            guard let port = made else { return }
            tap.value = port
            CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
            CGEvent.tapEnable(tap: port, enable: true)
            Log.info("waypoint off/on: listening for Right Option + / (VoiceOver), with Right Shift (off or on) and with Right Shift and Right Command (restart)")
            CFRunLoopRun()
        }
        thread.name = "waypoint.pause-chord"
        thread.start()
    }

    private static let tapCallback: CGEventTapCallBack = { _, type, event, _ in WaypointPause.handle(type, event) }

    private static func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let port = tap.value { CGEvent.tapEnable(tap: port, enable: true) }
        case .keyDown:
            guard let chord = chord(keyCode: event.getIntegerValueField(.keyboardEventKeycode), rawFlags: event.flags.rawValue) else { break }
            swallowingKeyUp.value = true
            silentUntil.value = Date().addingTimeInterval(3)
            // Held down, it repeats: one press is one change.
            if event.getIntegerValueField(.keyboardEventAutorepeat) == 0, let action = handler.value { onMain { action(chord) } }
            return nil
        case .keyUp:
            if event.getIntegerValueField(.keyboardEventKeycode) == slashKeyCode, swallowingKeyUp.value {
                swallowingKeyUp.value = false
                return nil
            }
        default: break
        }
        return Unmanaged.passUnretained(event)
    }

    // MARK: The sound

    /// Two tones as skim mode has: rising for on, falling for off.
    @MainActor public static func tone(on: Bool) {
        let (first, second) = on ? (700.0, 1050.0) : (1050.0, 700.0)
        Tones.beep(first, 30, volume: 0.15)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { Tones.beep(second, 40, volume: 0.15) }
    }
}
