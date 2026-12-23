// Finder through Apple Events, so it can stay in the background.
import Cocoa
import ApplicationServices
import Core

/// Values travel as arguments, never inside the script text, so a file name can't become code.
func finder(_ body: String, _ args: [String] = []) throws -> String {
    let pr = Process(), out = Pipe(), err = Pipe(), ended = DispatchSemaphore(value: 0)
    pr.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    pr.arguments = ["-e", "on run argv\ntell application \"Finder\"\n\(body)\nend tell\nend run", "--"] + args  // "--": a name such as "-e..." is never read as an option
    pr.standardOutput = out; pr.standardError = err; pr.standardInput = FileHandle.nullDevice
    pr.terminationHandler = { _ in ended.signal() }
    guard (try? pr.run()) != nil else { throw Failure("Could not reach Finder.") }
    if ended.wait(timeout: .now() + 35) == .timedOut { throw Failure("WAITING: macOS is probably asking the owner to let OkayFirst manage Finder. Make exactly the same call again.") }
    let text = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
    let e = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
    guard pr.terminationStatus == 0 else {
        if e.contains("-1743") { throw Failure("macOS does not let OkayFirst manage Finder. The owner can turn it on in System Settings > Privacy & Security > Automation.") }
        if e.contains("-48") { throw Failure("Something with that name is already there.") }
        throw Failure("Finder refused: \(oneLine(e, 160))")
    }
    return text.hasSuffix("\n") ? String(text.dropLast()) : text
}
func same(_ a: String, _ b: String) -> Bool { a.precomposedStringWithCanonicalMapping == b.precomposedStringWithCanonicalMapping }

/// The folder a Finder window shows. Accessibility does not say, so match the window by title and frame.
func folderShown(_ w: AXUIElement) throws -> String {
    var pos = CGPoint.zero, size = CGSize.zero
    guard let pv = ax(w, kAXPositionAttribute), let sv = ax(w, kAXSizeAttribute), let title = axStr(w, kAXTitleAttribute),
          AXValueGetValue(pv as! AXValue, .cgPoint, &pos), AXValueGetValue(sv as! AXValue, .cgSize, &size) else { throw Failure("Could not tell which folder that window shows.") }
    let args = [title] + [pos.x, pos.y, pos.x + size.width, pos.y + size.height].map { String(Int($0.rounded())) }
    let found = try finder("""
    set hits to {}
    repeat with w in (get every Finder window)
      set b to bounds of w
      if name of w is (item 1 of argv) and (item 1 of b as text) is (item 2 of argv) and (item 2 of b as text) is (item 3 of argv) and (item 3 of b as text) is (item 4 of argv) and (item 4 of b as text) is (item 5 of argv) then set end of hits to POSIX path of (target of w as alias)
    end repeat
    if (count of hits) is not 1 then return ""
    return item 1 of hits
    """, args)
    guard found.hasPrefix("/") else { throw Failure("Could not tell which folder that window shows. It must be a normal folder, not a search, tag or Recents.") }
    return trimSlash(found)
}
/// The path with every link followed, or nil when there is no folder there.
func realFolder(_ said: String) -> String? {
    guard let r = realpath((said as NSString).expandingTildeInPath, nil) else { return nil }
    defer { free(r) }
    var dir: ObjCBool = false; let p = String(cString: r)
    return FileManager.default.fileExists(atPath: p, isDirectory: &dir) && dir.boolValue ? p : nil
}
/// The Finder window that shows this folder. Opens a new one in the background if none does; windows elsewhere stay put.
func finderWindow(_ run: NSRunningApplication, _ folder: String) throws -> AXUIElement {
    let appEl = AXUIElementCreateApplication(run.processIdentifier), want = try workScreen()
    func look() throws -> AXUIElement? {
        for w in normalWindows(appEl) where want == nil || screenOf(w)?.id == want?.id {
            do { if same(try folderShown(w), folder) { return w } } catch let f as Failure { if !f.text.hasPrefix("Could not tell") { throw f } }
        }
        return nil
    }
    if let w = try look() { return w }
    guard let r = (want ?? screensNow().first { $0.isMain })?.rect else { throw Failure("No screen found.") }
    let x = Int(r.minX) + 80, y = Int(r.minY) + 80
    // Finder also knows its windows on other desktops. One that shows this folder on the right screen is used again.
    _ = try finder("""
    set f to ((POSIX file (item 1 of argv)) as alias)
    repeat with w in (get every Finder window)
      try
        set b to bounds of w
        set mx to ((item 1 of b) + (item 3 of b)) / 2
        set my_ to ((item 2 of b) + (item 4 of b)) / 2
        if (target of w as alias) is f and not (collapsed of w) and (item 6 of argv is "any" or (mx ≥ (item 7 of argv as integer) and mx < (item 8 of argv as integer) and my_ ≥ (item 9 of argv as integer) and my_ < (item 10 of argv as integer))) then
          set index of w to 1
          return "used"
        end if
      end try
    end repeat
    set w to make new Finder window to f
    set bounds of w to {(item 2 of argv) as integer, (item 3 of argv) as integer, (item 4 of argv) as integer, (item 5 of argv) as integer}
    return "new"
    """, [folder, String(x), String(y), String(x + min(920, Int(r.width) - 120)), String(y + min(560, Int(r.height) - 160)),
          want == nil ? "any" : "one", String(Int(r.minX)), String(Int(r.maxX)), String(Int(r.minY)), String(Int(r.maxY))])
    for _ in 0..<4 { if let w = try look() { return w }; usleep(250_000) }
    if let w = try showBriefly(run, look) { return w }
    throw Failure("Finder opened that folder, but its window can't be reached. Ask the owner to show it on their screen, then call start_task again.")
}
/// The approved folder, as long as the approved window still shows it and the owner still allows it.
@discardableResult func approvedFolder(_ t: Task) throws -> String {
    guard let f = t.folder else { throw Failure("That works in Finder only.") }
    guard t.allowed(try store.read()) else { endTask("folder no longer allowed"); throw Failure("The owner no longer allows that folder, so the task has ended.") }
    guard same(try folderShown(t.window), f) else { throw Failure("The window now shows a different folder from the one the owner approved. Start a new task for it.") }
    return f
}
func selectedInFinder(_ f: String) throws -> [String] {
    let raw = try finder("""
    set out to ""
    repeat with x in (selection as alias list)
      set out to out & POSIX path of x & (ASCII character 0)
    end repeat
    return out
    """)
    let all = raw.split(separator: "\0").map { trimSlash(String($0)) }
    guard all.allSatisfy({ same(parentFolder($0), f) }) else { throw Failure("Something outside the approved folder is selected, so nothing was done.") }
    return all
}
func newFolder(_ t: Task) throws -> String {
    let f = try approvedFolder(t); _ = try liveTask(t.session)
    let made = trimSlash(try finder("set d to (POSIX file (item 1 of argv)) as alias\nset f to make new folder at d\nreturn POSIX path of (f as alias)", [f]))
    guard same(parentFolder(made), f) else { throw Failure("Finder answered with an unexpected place. Call read_window to check.") }
    t.made = made; did(t, "made a new folder")
    return "New folder made. To name it, call name_item without from."
}
func nameItem(_ t: Task, _ to: String, from: String?) throws -> String {
    guard isPlainName(to) else { throw Failure("That is not a plain file name.") }
    let f = try approvedFolder(t), path: String
    if let from {
        guard isPlainName(from) else { throw Failure("That is not a plain item name.") }
        func find() throws -> String {
            do {
                let p = trimSlash(try finder("return POSIX path of ((POSIX file (item 1 of argv)) as alias)", [f + "/" + from]))
                if same(parentFolder(p), f), same((p as NSString).lastPathComponent, from) { return p }
            } catch let e as Failure where e.text.hasPrefix("Finder refused") {}
            throw Failure("There is no item with exactly that name in the approved folder.")
        }
        _ = try find()
        try askRisky(t, "Let \(t.who) rename “\(from)” to “\(to)”?", "In Finder, folder \((f as NSString).lastPathComponent).\nNow: \(from)\nNew: \(to)", "pencil", full: [f, from, to].joined(separator: "\n"))
        try approvedFolder(t); path = try find()
    } else {
        guard let m = t.made else { throw Failure("There is no new folder waiting for a name. To rename something else, give from.") }
        path = m
    }
    _ = try liveTask(t.session)
    let now = trimSlash(try finder("set x to (POSIX file (item 1 of argv)) as alias\nset name of x to (item 2 of argv)\nreturn POSIX path of ((POSIX file (item 3 of argv)) as alias)", [path, to, f + "/" + to]))
    if path == t.made { t.made = nil }
    t.renamed = to
    did(t, from == nil ? "named the new folder “\(to)”" : "renamed “\(from!)” to “\(to)”")
    guard same(parentFolder(now), f), same((now as NSString).lastPathComponent, to) else { throw Failure("The name may not be as asked. Call read_window to check.") }
    return "Named \"\(to)\"."
}
