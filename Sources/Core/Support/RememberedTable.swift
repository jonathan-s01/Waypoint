// SPDX-License-Identifier: GPL-3.0-or-later
// A table of choices kept in the user defaults as JSON (letter jump, Quick Nav, and type and read, by place): read once,
// written at each change, and the oldest choices dropped when there are too many, since pages and fields come and go.
import Foundation

final class RememberedTable<Entry: Codable> {
    private let key: String
    private lazy var loaded: [String: Entry] = UserDefaults.standard.data(forKey: key)
        .flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) } ?? [:]

    init(key: String) { self.key = key }

    var value: [String: Entry] {
        get { loaded }
        set {
            loaded = newValue
            if let data = try? JSONEncoder().encode(newValue) { UserDefaults.standard.set(data, forKey: key) }
        }
    }
}

nonisolated public enum RememberedTableLogic {
    /// The table with only its `limit` newest entries.
    public static func trimmed<Entry, Age: Comparable>(_ table: [String: Entry], limit: Int, by age: (Entry) -> Age) -> [String: Entry] {
        guard table.count > limit else { return table }
        var t = table
        for k in table.sorted(by: { age($0.value) < age($1.value) }).prefix(table.count - limit).map(\.key) { t[k] = nil }
        return t
    }
}
