// The activity log: what was done, never what a window said or what was typed. One JSON object per line.
import Foundation

public struct Act: Codable, Identifiable, Equatable { public var id = UUID(); public let when: Date; public let tool: String; public let what: String; public let result: String
    enum CodingKeys: String, CodingKey { case when, tool, what, result }
    public init(when: Date, tool: String, what: String, result: String) { self.when = when; self.tool = tool; self.what = what; self.result = result } }

public final class ActivityLog: @unchecked Sendable {
    public let file: URL; private let lock = NSLock()
    public init(_ folder: URL) { file = folder.appendingPathComponent("activity.jsonl") }
    @discardableResult public func add(_ tool: String, _ what: String, _ result: String) -> Act {
        let a = Act(when: Date(), tool: oneLine(tool, 40), what: oneLine(what, 240), result: result)
        lock.lock(); defer { lock.unlock() }
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601
        guard var d = try? e.encode(a) else { return a }
        d.append(10)
        if !FileManager.default.fileExists(atPath: file.path) { FileManager.default.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600]) }
        if let h = try? FileHandle(forWritingTo: file) { _ = try? h.seekToEnd(); try? h.write(contentsOf: d); try? h.close() }
        return a
    }
    /// Newest first.
    public func last(_ n: Int) -> [Act] {
        lock.lock(); defer { lock.unlock() }
        guard let d = try? Data(contentsOf: file) else { return [] }
        let j = JSONDecoder(); j.dateDecodingStrategy = .iso8601
        return d.split(separator: 10).suffix(n).compactMap { try? j.decode(Act.self, from: Data($0)) }.reversed()
    }
}
