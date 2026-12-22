// What the owner has allowed. Only the app window changes it; no MCP tool can.
import Foundation

public struct AITool: Codable, Equatable, Identifiable {
    public var id: String       // who signed it, or its path: see Clients.swift
    public var name: String
    public var path: String
    public var on: Bool
    public var lastSeen: Date?
    public init(id: String, name: String, path: String, on: Bool, lastSeen: Date? = nil) { self.id = id; self.name = name; self.path = path; self.on = on; self.lastSeen = lastSeen }
}
public struct AllowedApp: Codable, Equatable, Identifiable {
    public var id: String       // bundle identifier
    public var name: String
    public var on: Bool
    public init(id: String, name: String, on: Bool) { self.id = id; self.name = name; self.on = on }
}
public struct WorkScreen: Codable, Equatable { public let id: String; public let name: String
    public init(id: String, name: String) { self.id = id; self.name = name } }

public struct Choices: Codable, Equatable {
    public var tools: [AITool] = []
    public var apps: [AllowedApp] = []
    public var folders: [String] = []
    public var allApps: Bool?   // every app except the blocked kinds; optional so older settings files still open
    public var workScreen: WorkScreen?
    public init() {}
    /// The owner's own switch for an app wins; otherwise "all apps" decides. Blocked kinds are checked separately, always.
    public func allows(_ bundle: String) -> Bool { apps.first { $0.id == bundle }?.on ?? (allApps == true) }
    public var anyApp: Bool { allApps == true || apps.contains(where: \.on) }
}

/// Thread safe. An unreadable file refuses everything; it is never treated as "no limits" and never overwritten.
public final class Store: @unchecked Sendable {
    public let file: URL
    private let lock = NSLock()
    private var held = Choices()
    private var broken = false
    public init(_ folder: URL) {
        file = folder.appendingPathComponent("settings.json")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if (try? FileManager.default.attributesOfItem(atPath: file.path)) == nil { return }
        if let d = try? Data(contentsOf: file), let s = try? JSONDecoder().decode(Choices.self, from: d) { held = s } else { broken = true }
    }
    public var isBroken: Bool { lock.lock(); defer { lock.unlock() }; return broken }
    public func read() throws -> Choices {
        lock.lock(); defer { lock.unlock() }
        if broken { throw Failure("OkayFirst can't read its settings, so nothing was done. Ask the owner to open OkayFirst.") }
        return held
    }
    public func change(_ f: (inout Choices) -> Void) throws {
        lock.lock(); defer { lock.unlock() }
        if broken { throw Failure("The settings file can't be read.") }
        var s = held; f(&s)
        guard s != held else { return }
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        try e.encode(s).write(to: file, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        held = s
    }
}
