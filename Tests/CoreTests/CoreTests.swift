import XCTest
@testable import Core

final class CoreTests: XCTestCase {
    var dir: URL!
    override func setUpWithError() throws { dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    func testFolders() {
        let ok = ["/Users/a/Documents/Trip"]
        XCTAssertTrue(folderAllowed("/Users/a/Documents/Trip", ok)); XCTAssertTrue(folderAllowed("/Users/a/Documents/Trip/Hotels", ok))
        XCTAssertFalse(folderAllowed("/Users/a/Documents/Trip2", ok)); XCTAssertFalse(folderAllowed("/Users/a/Documents", ok))
        XCTAssertFalse(folderAllowed("/Users/a/Documents/Trip/../Private", ok)); XCTAssertFalse(folderAllowed("Trip", ok))
        XCTAssertFalse(folderAllowed("/x", [])); XCTAssertFalse(folderAllowed("/x", ["/"])); XCTAssertFalse(folderAllowed("/x", [""]))
    }
    func testBlockedApps() {
        XCTAssertNil(whyBlocked(bundle: "com.apple.Notes", schemes: ["notes"])); XCTAssertNil(whyBlocked(bundle: "com.apple.finder", schemes: []))
        XCTAssertEqual(whyBlocked(bundle: "some.new.browser", schemes: ["HTTPS"]), "browsers"); XCTAssertEqual(whyBlocked(bundle: "com.apple.Terminal", schemes: []), "terminals")
        for b in ["com.anthropic.claudefordesktop", "local.okayfirst.app", "com.microsoft.VSCode", "com.1password.1password", "com.apple.systempreferences", ""] { XCTAssertNotNil(whyBlocked(bundle: b, schemes: []), b) }
    }
    func testAllApps() throws {
        var c = Choices(); XCTAssertFalse(c.allows("a")); c.allApps = true; XCTAssertTrue(c.allows("a"))
        c.apps = [AllowedApp(id: "a", name: "A", on: false)]; XCTAssertFalse(c.allows("a")); XCTAssertTrue(c.allows("b"))
        let old = #"{"tools":[],"apps":[],"folders":["/a"]}"#; XCTAssertEqual(try JSONDecoder().decode(Choices.self, from: Data(old.utf8)).folders, ["/a"])
    }
    func testBroadFolders() {
        let h = "/Users/a"
        for p in ["/", "/Users", "/Users/a", "/Users/A/", "/System/x", "/Library", "/private/etc", "/private/var/x", "/Volumes", "/Users/a/.ssh", "/Users/a/x/.git", "/Users/a/Library/Keychains", "/Users/a/Library/Mobile Documents", "/Users/a/X.app/Contents"] { XCTAssertNotNil(tooBroad(p, home: h), p) }
        for p in ["/Users/a/Documents", "/Users/a/code/x", "/Volumes/USB/x", "/Users/a/Library/Mobile Documents/com~apple~CloudDocs/x", "/Users/ab/x"] { XCTAssertNil(tooBroad(p, home: h), p) }
        for p in ["/Users/a/Documents", "/Volumes/USB", "/Users/a/Library/Mobile Documents/com~apple~CloudDocs"] { XCTAssertTrue(onlyForOneTask(p, home: h), p) }
        XCTAssertFalse(onlyForOneTask("/Users/a/Documents/Trip", home: h))
    }
    func testRefusals() {
        var r = Refusals(); let t = Date(); r.add("A", "/x", now: t)
        XCTAssertTrue(r.blocks("A", "/X", now: t + 60)); XCTAssertFalse(r.blocks("A", "/y", now: t + 60)); XCTAssertFalse(r.blocks("B", "/x", now: t + 60)); XCTAssertFalse(r.blocks("A", "/x", now: t + 3700))
        for w in ["/1", "/2", "/3"] { r.add("C", w, now: t + 3700) }; XCTAssertTrue(r.blocks("C", "/new", now: t + 3701))
    }
    func testNames() {
        XCTAssertTrue(isPlainName("Old copy")); for n in ["", "a/b", "a:b", ".hidden", "a\nb", "a\u{202E}b", String(repeating: "x", count: 201)] { XCTAssertFalse(isPlainName(n), n) }
        XCTAssertEqual(oneLine("a\nb\u{200B}c", 10), "a b c"); XCTAssertEqual(norm(" Move to Trash… "), "move to trash")
    }
    func testRiskyLabelsAreNotSafe() { for l in ["send", "delete", "pay", "move to trash", "rename", "ok", ""] { XCTAssertFalse(safeLabels.contains(l), l) } }
    func testStore() throws {
        let s = Store(dir); try s.change { $0.folders = ["/a"] }
        XCTAssertEqual(try Store(dir).read().folders, ["/a"])
        let mode = try FileManager.default.attributesOfItem(atPath: s.file.path)[.posixPermissions] as? Int; XCTAssertEqual(mode, 0o600)
        try Data("junk".utf8).write(to: s.file); let b = Store(dir)
        XCTAssertTrue(b.isBroken); XCTAssertThrowsError(try b.read()); XCTAssertThrowsError(try b.change { $0.folders = [] })
        XCTAssertEqual(try String(contentsOf: s.file, encoding: .utf8), "junk")
    }
    func testCallerSkipsShellsAndFindsTheOuterApp() {
        let p: [pid_t: (String, pid_t)] = [10: ("/x/OkayFirst", 9), 9: ("/bin/zsh", 8), 8: ("/Applications/Cursor.app/Contents/Frameworks/H.app/Contents/MacOS/H", 7), 20: ("/x/OkayFirst", 19), 19: ("/opt/bin/codex", 1)]
        XCTAssertEqual(toolPath(from: 10, path: { p[$0]?.0 }, parent: { p[$0]?.1 ?? 0 }), "/Applications/Cursor.app")
        XCTAssertEqual(toolPath(from: 20, path: { p[$0]?.0 }, parent: { p[$0]?.1 ?? 0 }), "/opt/bin/codex")
        XCTAssertNil(toolPath(from: 30, path: { p[$0]?.0 }, parent: { p[$0]?.1 ?? 0 }))
    }
    func testConnectKeepsOtherEntriesAndABackup() throws {
        let f = dir.appendingPathComponent("c.json"); let old = #"{"theme":"dark","mcpServers":{"other":{"command":"x"}}}"#
        try old.write(to: f, atomically: true, encoding: .utf8)
        let b = try connect(f, key: "mcpServers", exe: "/M")!
        XCTAssertEqual(try String(contentsOf: b, encoding: .utf8), old); XCTAssertTrue(isConnected(f, key: "mcpServers", exe: "/M"))
        let o = try JSONSerialization.jsonObject(with: Data(contentsOf: f)) as! [String: Any]
        XCTAssertEqual(o["theme"] as? String, "dark"); XCTAssertNotNil((o["mcpServers"] as! [String: Any])["other"])
    }
    func testConnectLeavesOddFilesAlone() throws {
        let f = dir.appendingPathComponent("c.json"); let odd = "{ // note\n \"servers\": {} }"
        try odd.write(to: f, atomically: true, encoding: .utf8); XCTAssertThrowsError(try connect(f, key: "servers", exe: "/M"))
        XCTAssertEqual(try String(contentsOf: f, encoding: .utf8), odd)
    }
    func testActivity() { let l = ActivityLog(dir); l.add("A", "one\ntwo", "Done"); l.add("B", "x", "You refused"); XCTAssertEqual(l.last(5).map(\.what), ["x", "one two"]) }
    func testScreens() {
        let s = nameScreens([CGRect(x: 0, y: 0, width: 100, height: 100), CGRect(x: 0, y: -100, width: 100, height: 100), CGRect(x: 100, y: -100, width: 100, height: 100)], main: 0)
        XCTAssertEqual(Set(s.map(\.name)), ["top left", "top right", "bottom"]); XCTAssertEqual(findScreen("the top right screen", s)?.name, "top right")
        XCTAssertEqual(bestScreen(CGRect(x: 90, y: -50, width: 50, height: 20), s)?.name, "top right")
    }
}
