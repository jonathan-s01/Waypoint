// SPDX-License-Identifier: GPL-3.0-or-later
// The small JSON files Waypoint keeps what you made in (places, hub bookmarks, app keys). A file that cannot be read is
// moved aside, not taken as empty: the next save would write over it, and everything in it would be gone.
import Foundation

nonisolated public enum KeptFile {
    /// The file's contents; nil when there is none, or when it could not be read (it is then beside itself as
    /// "name.unreadable.json", numbered when there is one already).
    public static func load<T>(_ url: URL, decode: (Data) -> T?) -> T? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        if let data = try? Data(contentsOf: url), let value = decode(data) { return value }
        let base = url.deletingPathExtension().lastPathComponent
        var aside = url.deletingLastPathComponent().appendingPathComponent("\(base).unreadable.json")
        var n = 2
        while FileManager.default.fileExists(atPath: aside.path) {
            aside = url.deletingLastPathComponent().appendingPathComponent("\(base).unreadable-\(n).json"); n += 1
        }
        do {
            try FileManager.default.moveItem(at: url, to: aside)
            Log.warning("\(url.lastPathComponent) could not be read; kept as \(aside.lastPathComponent)")
        } catch { Log.warning("\(url.lastPathComponent) could not be read, nor moved aside: \(error.localizedDescription)") }
        return nil
    }

    public static func load<T: Decodable>(_ url: URL, as type: T.Type) -> T? {
        load(url) { try? JSONDecoder().decode(type, from: $0) }
    }

    /// Whether the data is in the file. The caller says so when it is not: "Saved" must be true.
    public static func save(_ data: Data?, to url: URL) -> Bool {
        guard let data else { return false }
        do { try data.write(to: url, options: .atomic); return true }
        catch { Log.warning("could not write \(url.lastPathComponent): \(error.localizedDescription)"); return false }
    }

    public static func save<T: Encodable>(_ value: T, to url: URL) -> Bool {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return save(try? encoder.encode(value), to: url)
    }
}
