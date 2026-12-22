// Adds OkayFirst to an AI tool's own MCP settings, only when the owner presses Connect. Keeps a backup of the file.
import Foundation

public struct KnownTool: Identifiable { public let name: String; public let bundle: String; public let config: String; public let key: String
    public var id: String { bundle }
    public init(name: String, bundle: String, config: String, key: String) { self.name = name; self.bundle = bundle; self.config = config; self.key = key } }
public let knownTools = [
    KnownTool(name: "Claude", bundle: "com.anthropic.claudefordesktop", config: "Library/Application Support/Claude/claude_desktop_config.json", key: "mcpServers"),
    KnownTool(name: "Cursor", bundle: "com.todesktop.230313mzl4w4u92", config: ".cursor/mcp.json", key: "mcpServers"),
    KnownTool(name: "VS Code", bundle: "com.microsoft.VSCode", config: "Library/Application Support/Code/User/mcp.json", key: "servers"),
]
public let entryName = "okayfirst"

public func setupText(_ exe: String, key: String = "mcpServers") -> String {
    let o: [String: Any] = [key: [entryName: ["command": exe, "args": ["--mcp"]] as [String: Any]]]
    let d = try! JSONSerialization.data(withJSONObject: o, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    return String(data: d, encoding: .utf8)!
}
public func isConnected(_ file: URL, key: String, exe: String) -> Bool {
    guard let d = try? Data(contentsOf: file), let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
          let all = o[key] as? [String: Any], let mine = all[entryName] as? [String: Any] else { return false }
    return mine["command"] as? String == exe
}
/// Returns the backup's place, if there was a file. Refuses a file it can't read as plain JSON, so nothing is lost.
@discardableResult public func connect(_ file: URL, key: String, exe: String, now: Date = Date()) throws -> URL? {
    let fm = FileManager.default
    var o: [String: Any] = [:], backup: URL?
    let file = file.resolvingSymlinksInPath()
    if fm.fileExists(atPath: file.path) {
        let d = try Data(contentsOf: file)
        if !d.isEmpty {
            guard let r = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any], r[key] == nil || r[key] is [String: Any] else {
                throw Failure("That app's settings file has comments or a shape OkayFirst doesn't know, so it was left alone. Use Copy Setup Text instead.")
            }
            o = r
        }
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyyMMdd-HHmmss"
        let b = file.appendingPathExtension("before-okayfirst-\(f.string(from: now))")
        try fm.copyItem(at: file, to: b); backup = b
    } else { try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true) }
    var all = o[key] as? [String: Any] ?? [:]
    all[entryName] = ["command": exe, "args": ["--mcp"]] as [String: Any]
    o[key] = all
    try JSONSerialization.data(withJSONObject: o, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]).write(to: file, options: .atomic)
    return backup
}
