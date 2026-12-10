// SPDX-License-Identifier: GPL-3.0-or-later

nonisolated public struct ReviewLayerTapChord: Sendable {
    private typealias Device = ReviewLayerLogic.Device

    public static let modifiers = Device.leftOption | Device.leftControl
    private static let tapLimit: UInt64 = 600_000_000
    private static let gapLimit: UInt64 = 500_000_000

    private enum Phase: Sendable {
        case ready
        case pressing(UInt, UInt64)
        case together(UInt64)
        case releasing(UInt, UInt64)
    }

    private var phase = Phase.ready
    private var firstRelease: UInt64?

    public init() {}

    public mutating func cancel() { self = Self() }

    public mutating func modifierChanged(keyCode: Int64, flags: UInt, timestamp: UInt64) -> Bool {
        let changed: UInt
        switch keyCode {
        case 58: changed = Device.leftOption
        case 59: changed = Device.leftControl
        default: cancel(); return false
        }
        let held = flags & Device.all
        guard held & ~Self.modifiers == 0 else { cancel(); return false }

        switch phase {
        case .ready where held == changed:
            if let firstRelease, !Self.within(Self.gapLimit, from: firstRelease, to: timestamp) {
                self.firstRelease = nil
            }
            phase = .pressing(changed, timestamp)
        case .pressing(let first, let start) where changed != first && held == Self.modifiers:
            phase = .together(start)
        case .together(let start) where held == (Self.modifiers ^ changed):
            phase = .releasing(held, start)
        case .releasing(let remaining, let start) where changed == remaining && held == 0:
            guard Self.within(Self.tapLimit, from: start, to: timestamp) else { cancel(); return false }
            phase = .ready
            if firstRelease != nil {
                firstRelease = nil
                return true
            }
            firstRelease = timestamp
        default:
            cancel()
        }
        return false
    }

    private static func within(_ limit: UInt64, from start: UInt64, to end: UInt64) -> Bool {
        end >= start && end - start <= limit
    }
}
