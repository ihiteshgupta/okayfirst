// What is never allowed, whatever the owner's settings say.
import Foundation

/// Buttons and menu items a task's Allow covers. Anything else, in any language, gets its own card.
public let safeLabels: Set<String> = ["new note", "new folder", "search", "cancel",
    "list view", "icon view", "column view", "gallery view",
    "as list", "as icons", "as columns", "as gallery", "show sidebar", "hide sidebar"]

private let blockedApps: [(String, String)] = [   // start of the bundle id, why
    ("com.apple.terminal", "terminals"), ("com.googlecode.iterm2", "terminals"), ("dev.warp", "terminals"), ("net.kovidgoyal.kitty", "terminals"),
    ("com.mitchellh.ghostty", "terminals"), ("org.alacritty", "terminals"), ("io.alacritty", "terminals"), ("com.github.wez.wezterm", "terminals"), ("co.zeit.hyper", "terminals"), ("org.tabby", "terminals"),
    ("com.microsoft.vscode", "apps with a terminal inside"), ("com.todesktop.", "apps with a terminal inside"), ("com.jetbrains.", "apps with a terminal inside"),
    ("com.apple.dt.xcode", "apps with a terminal inside"), ("dev.zed.", "apps with a terminal inside"), ("com.exafunction.windsurf", "apps with a terminal inside"),
    ("com.apple.scripteditor", "apps that run scripts"), ("com.apple.automator", "apps that run scripts"), ("com.apple.shortcuts", "apps that run scripts"),
    ("com.apple.keychainaccess", "password apps"), ("com.apple.passwords", "password apps"), ("com.1password.", "password apps"), ("com.agilebits.", "password apps"),
    ("com.bitwarden.", "password apps"), ("com.lastpass.", "password apps"), ("com.dashlane.", "password apps"), ("org.keepassxc.", "password apps"),
    ("com.apple.systempreferences", "System Settings"), ("com.apple.systemsettings", "System Settings"), ("com.apple.securityagent", "System Settings"),
    ("com.apple.activitymonitor", "system tools"), ("com.apple.diskutility", "system tools"),
    ("com.apple.systemevents", "system tools"), ("com.apple.installer", "system tools"), ("com.apple.migrateassistant", "system tools"),
    ("com.raycast.", "apps that run scripts"), ("com.runningwithcrayons.", "apps that run scripts"), ("com.docker.", "apps that run scripts"), ("com.hegenberg.bettertouchtool", "apps that run scripts"), ("com.stairways.keyboardmaestro", "apps that run scripts"),
    ("com.sublimetext.", "apps with a terminal inside"), ("com.google.android.studio", "apps with a terminal inside"), ("com.google.antigravity", "apps with a terminal inside"), ("com.panic.nova", "apps with a terminal inside"), ("org.gnu.emacs", "apps with a terminal inside"), ("org.vim.", "apps with a terminal inside"),
    ("com.apple.screensharing", "apps that control another computer"), ("com.apple.remotedesktop", "apps that control another computer"), ("com.parallels.", "apps that control another computer"), ("com.vmware.", "apps that control another computer"), ("com.utmapp.", "apps that control another computer"),
    ("com.teamviewer.", "apps that control another computer"), ("com.microsoft.rdc", "apps that control another computer"), ("com.philandro.anydesk", "apps that control another computer"),
    ("com.anthropic.", "AI apps"), ("com.openai.", "AI apps"), ("local.okayfirst", "OkayFirst itself"),
]
/// Why an app can never be used, or nil. `schemes` are the link types the app says it opens; anything that opens web pages is a browser.
public func whyBlocked(bundle: String, schemes: [String]) -> String? {
    let b = bundle.lowercased()
    if b.isEmpty { return "apps with no identifier" }
    if let hit = blockedApps.first(where: { b.hasPrefix($0.0) }) { return hit.1 }
    if schemes.contains(where: { ["http", "https"].contains($0.lowercased()) }) { return "browsers" }
    return nil
}
public func schemes(ofAppAt url: URL) -> [String] {
    let types = Bundle(url: url)?.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]] ?? []
    return types.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }
}

/// Folders a card may never offer, and why. The owner can still add a normal folder inside one, or add folders by hand.
public func tooBroad(_ path: String, home: String) -> String? {
    let p = path.split(separator: "/").map { $0.lowercased() }, h = home.split(separator: "/").map { $0.lowercased() }
    if p.isEmpty { return "the whole disk" }
    if p.count <= h.count, Array(h.prefix(p.count)) == p { return "the whole home folder" }
    if p.contains(where: { $0.hasPrefix(".") }) { return "a hidden folder" }
    if p.contains(where: { $0.hasSuffix(".app") }) { return "the inside of an app" }
    if ["system", "library", "usr", "bin", "sbin", "opt", "dev", "cores", "applications", "etc", "var"].contains(p[0]) || p == ["volumes"] { return "a system folder" }
    if p[0] == "private", p.count < 3 || p[1] != "tmp" { return "a system folder" }
    if p.count > h.count, Array(p.prefix(h.count)) == h, p[h.count] == "library" {
        let cloud = p.count > h.count + 2 && ["mobile documents", "cloudstorage"].contains(p[h.count + 1])
        if !cloud { return "the Library folder, where apps keep their data" }
    }
    return nil
}
/// Big enough that a card offers it for one task only: straight in the home folder (Documents, Desktop), a whole drive or a whole cloud drive.
public func onlyForOneTask(_ path: String, home: String) -> Bool {
    let up = parentFolder(path).lowercased(), h = trimSlash(home).lowercased()
    return [h, "/volumes", h + "/library/mobile documents", h + "/library/cloudstorage"].contains(up)
}

/// Remembers a no, so the same AI tool can't bring the same card back, also after reconnecting.
public struct Refusals {
    public static let hold = 3600.0, most = 3
    private var all: [(tool: String, what: String, at: Date)] = []
    public init() {}
    public mutating func add(_ tool: String, _ what: String, now: Date = Date()) { all.append((tool, what.lowercased(), now)) }
    /// True when this was refused in the last hour, or the tool has collected several different refusals.
    public mutating func blocks(_ tool: String, _ what: String, now: Date = Date()) -> Bool {
        all.removeAll { now.timeIntervalSince($0.at) > Refusals.hold }
        let mine = all.filter { $0.tool == tool }
        return mine.contains { $0.what == what.lowercased() } || mine.count >= Refusals.most
    }
}

/// True when the folder is an allowed one or inside one. Give real paths, with links already followed.
public func folderAllowed(_ path: String, _ allowed: [String]) -> Bool {
    func parts(_ s: String) -> [String] { trimSlash(s).precomposedStringWithCanonicalMapping.lowercased().split(separator: "/").map(String.init) }
    let p = parts(path)
    guard path.hasPrefix("/"), !p.contains("..") else { return false }
    return allowed.contains { let a = parts($0); return !a.isEmpty && p.count >= a.count && Array(p.prefix(a.count)) == a }
}
