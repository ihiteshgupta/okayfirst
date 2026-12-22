// What the window shows. The engine tells it when something changed.
import Cocoa
import SwiftUI
import ServiceManagement
import Core

enum Page: String, CaseIterable, Identifiable { case now = "Now", tools = "AI Tools", apps = "Apps & Folders", activity = "Activity", setup = "Setup"
    var id: String { rawValue }
    var icon: String { switch self { case .now: "play.circle"; case .tools: "powerplug"; case .apps: "square.grid.2x2"; case .activity: "list.bullet"; case .setup: "slider.horizontal.3" } } }

struct Running { let who: String; let app: String; let bundle: String; let goal: String; let window: String; let folder: String?; let started: Date }

final class Model: ObservableObject {
    static let shared = Model()
    @Published var page: Page? = .now
    @Published var settings = Choices()
    @Published var broken = false
    @Published var acts: [Act] = []
    @Published var running: Running?
    @Published var card: Card?
    @Published var trusted = AXIsProcessTrusted()
    @Published var message: String?
    @Published var loginOn = false
    var waiting: Int { settings.tools.filter { !$0.on }.count }

    func load() {
        settings = (try? store.read()) ?? Choices(); broken = store.isBroken
        acts = activity.last(300); card = Cards.current
        trusted = AXIsProcessTrusted()
        #if !FIXTURE
        loginOn = SMAppService.mainApp.status == .enabled
        #endif
        if let t = task { running = Running(who: t.who, app: t.app.name, bundle: t.app.id, goal: t.goal, window: oneLine(axStr(t.window, kAXTitleAttribute) ?? "", 60), folder: t.folder, started: t.started) } else { running = nil }
        MenuBar.shared.update()
    }
    func change(_ f: (inout Choices) -> Void) {
        do { try store.change(f) } catch { message = (error as? Failure)?.text ?? "That could not be saved." }
        // A tool, app or folder that was just switched off loses its task and its card now, not at its next call.
        if let s = try? store.read(), let t = task {
            let ok = s.tools.contains { $0.id == t.session.caller.id && $0.on } && t.allowed(s)
            if !ok { endTask("switched off by the owner") }
        }
        load()
    }

    func addApp() {
        let p = NSOpenPanel(); p.directoryURL = URL(fileURLWithPath: "/Applications"); p.allowedContentTypes = [.applicationBundle]; p.prompt = "Allow App"
        p.message = "AI tools will be able to ask to work in this app."
        guard p.runModal() == .OK, let u = p.url else { return }
        add(u)
    }
    func add(_ u: URL) {
        guard let id = Bundle(url: u)?.bundleIdentifier else { message = "That app has no identifier, so it can't be added."; return }
        if let why = whyBlocked(bundle: id, schemes: schemes(ofAppAt: u)) { message = "OkayFirst never works in \(why)."; return }
        let name = oneLine(FileManager.default.displayName(atPath: u.path).replacingOccurrences(of: ".app", with: ""), 40)
        if settings.apps.contains(where: { $0.id != id && $0.name.lowercased() == name.lowercased() }) { message = "An app with that name is already in the list."; return }
        change { s in if let i = s.apps.firstIndex(where: { $0.id == id }) { s.apps[i].on = true } else { s.apps.append(AllowedApp(id: id, name: name, on: true)) } }
    }
    func addFolder() {
        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.prompt = "Allow Folder"
        p.message = "AI tools will be able to ask to work in this folder and the folders inside it."
        guard p.runModal() == .OK, let u = p.url, let real = realFolder(u.path) else { return }
        guard real != "/", !same(real, NSHomeDirectory()) else { message = "That is too much to open at once. Choose a folder inside it."; return }
        change { s in if !s.folders.contains(real) { s.folders.append(real) } }
    }
    /// macOS runs a freshly downloaded app from a temporary place until it is moved, or it was opened inside the disk image. That path would stop working.
    private var misplaced: Bool {
        guard exePath.contains("/AppTranslocation/") || exePath.hasPrefix("/Volumes/OkayFirst") else { return false }
        message = "Move OkayFirst to your Applications folder first, then open it from there."; return true
    }
    func connectTool(_ k: KnownTool, _ url: URL) {
        if misplaced { return }
        let a = NSAlert(); a.messageText = "Connect \(k.name)?"
        a.informativeText = "OkayFirst adds itself to \(k.name)’s MCP settings and keeps a backup beside the file:\n~/\(k.config)\n\nThen quit \(k.name) and open it again."
        a.addButton(withTitle: "Connect"); a.addButton(withTitle: "Cancel")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        do {
            try connect(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(k.config), key: k.key, exe: exePath)
            if let id = signer(url.path) { change { s in if let i = s.tools.firstIndex(where: { $0.id == id }) { s.tools[i].on = true } else { s.tools.append(AITool(id: id, name: k.name, path: url.path, on: true)) } } }
            message = "\(k.name) is connected. Quit it and open it again to finish."
        } catch { message = (error as? Failure)?.text ?? "That app’s settings could not be changed. Use Copy Setup Text instead." }
        load()
    }
    func setLogin(_ on: Bool) {
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch { message = "macOS did not allow that. Try moving OkayFirst to Applications first." }
        load()
    }
    func export() {
        let p = NSSavePanel(); p.nameFieldStringValue = "OkayFirst activity.csv"
        guard p.runModal() == .OK, let u = p.url else { return }
        // A leading = + - @ would run as a formula in a spreadsheet.
        func q(_ s: String) -> String { "\"" + (("=+-@".contains(s.first ?? " ") ? "'" : "") + s).replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        let f = ISO8601DateFormatter()
        let rows = ["When,AI tool,What was done,Result"] + activity.last(100_000).map { [f.string(from: $0.when), $0.tool, $0.what, $0.result].map(q).joined(separator: ",") }
        do { try rows.joined(separator: "\n").write(to: u, atomically: true, encoding: .utf8) } catch { message = "The file could not be saved." }
    }
    func copySetup() { if misplaced { return }; NSPasteboard.general.clearContents(); NSPasteboard.general.setString(setupText(exePath), forType: .string); message = "Copied. Paste it into the tool’s MCP settings, then restart the tool." }
    func openAccessibility() {
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
    func openAutomation() { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!) }
}
func refresh() { DispatchQueue.main.async { Model.shared.load() } }

final class MenuBar: NSObject {
    static let shared = MenuBar()
    private lazy var item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    func update() {
        #if FIXTURE
        return
        #else
        let m = Model.shared, b = item.button
        b?.image = NSImage(systemSymbolName: m.running == nil ? "hand.raised" : "hand.raised.fill", accessibilityDescription: "OkayFirst")
        b?.imagePosition = .imageLeading
        b?.title = m.running.map { " \($0.who) in \($0.app)" } ?? ""
        let menu = NSMenu()
        func add(_ t: String, _ a: Selector?, _ icon: String? = nil) {
            let i = NSMenuItem(title: t, action: a, keyEquivalent: ""); i.target = self
            if let icon { i.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil) }
            menu.addItem(i)
        }
        if let r = m.running {
            add(r.goal, nil); add("Stop Task", #selector(stop), "stop.circle"); menu.addItem(.separator())
        }
        if m.card != nil { add("Show the Question", #selector(question), "questionmark.circle"); menu.addItem(.separator()) }
        if !m.trusted { add("Finish Setup…", #selector(setup), "exclamationmark.triangle") }
        add("Activity", #selector(activityPage)); add("Open OkayFirst…", #selector(openWindow)); menu.addItem(.separator()); add("Quit OkayFirst", #selector(quit))
        item.menu = menu
        #endif
    }
    @objc func stop() { endTask("the owner pressed Stop") }
    @objc func question() { Cards.bringUp() }
    @objc func setup() { delegate.show(.setup) }
    @objc func activityPage() { delegate.show(.activity) }
    @objc func openWindow() { delegate.show(nil) }
    @objc func quit() { NSApp.terminate(nil) }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSWindow?
    func applicationDidFinishLaunching(_ n: Notification) {
        guard startServer() else { NSApp.terminate(nil); return }
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 5)
        watchTasks(); Model.shared.load()
        #if FIXTURE
        if let dir = ProcessInfo.processInfo.environment["OKF_SNAP"] { snapshots(dir) }
        #else
        buildMenu()
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in if self?.window?.isVisible == true, AXIsProcessTrusted() != Model.shared.trusted { Model.shared.load() } }
        if !CommandLine.arguments.contains("--quiet") { show(AXIsProcessTrusted() ? nil : .setup) }
        #endif
    }
    func applicationWillTerminate(_ n: Notification) { endTask("OkayFirst quit") }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool { show(nil); return false }
    func makeWindow() -> NSWindow {
        #if FIXTURE
        typealias NSWindow = ActiveLook
        #endif
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 880, height: 600), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        w.title = "OkayFirst"; w.isReleasedWhenClosed = false; w.delegate = self; w.toolbarStyle = .unified
        w.contentViewController = NSHostingController(rootView: MainView().environmentObject(Model.shared))
        w.setContentSize(NSSize(width: 880, height: 600)); w.contentMinSize = NSSize(width: 720, height: 480)
        return w
    }
    func show(_ page: Page?) {
        if let page { Model.shared.page = page }
        if window == nil { window = makeWindow(); window?.center(); window?.setFrameAutosaveName("main") }
        Model.shared.load(); NSApp.setActivationPolicy(.regular); NSApp.activate(ignoringOtherApps: true); window?.makeKeyAndOrderFront(nil)
    }
    func windowWillClose(_ n: Notification) { NSApp.setActivationPolicy(.accessory) }
    private func buildMenu() {
        let bar = NSMenu()
        func sub(_ t: String, _ items: [(String, Selector, String)]) { let i = NSMenuItem(), m = NSMenu(title: t); items.forEach { m.addItem(withTitle: $0.0, action: $0.1, keyEquivalent: $0.2) }; i.submenu = m; bar.addItem(i) }
        sub("OkayFirst", [("About OkayFirst", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), ""), ("Hide OkayFirst", #selector(NSApplication.hide(_:)), "h"), ("Quit OkayFirst", #selector(NSApplication.terminate(_:)), "q")])
        sub("Edit", [("Cut", #selector(NSText.cut(_:)), "x"), ("Copy", #selector(NSText.copy(_:)), "c"), ("Paste", #selector(NSText.paste(_:)), "v"), ("Select All", #selector(NSText.selectAll(_:)), "a")])
        sub("Window", [("Close", #selector(NSWindow.performClose(_:)), "w"), ("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m")])
        NSApp.mainMenu = bar
    }
    #if FIXTURE
    /// Draws every page to a file from a window that never reaches the screen's front, for checking the look.
    private func snapshots(_ dir: String) {
        let w = makeWindow()
        // OKF_AT: "x,y" of a screen spot. Always behind every other window, and never active.
        let at = (ProcessInfo.processInfo.environment["OKF_AT"] ?? "0,0").split(separator: ",").compactMap { Double($0) }
        w.setFrameOrigin(NSPoint(x: at[0], y: at[1])); w.level = NSWindow.Level(-1); w.orderBack(nil)
        var jobs: [(Page, Bool)] = Page.allCases.map { ($0, false) } + Page.allCases.map { ($0, true) }
        Model.shared.running = Running(who: "Claude", app: "Finder", bundle: finderID, goal: "Sort the trip papers into folders", window: "Trip", folder: NSHomeDirectory() + "/Documents/Trip", started: Date().addingTimeInterval(-290))
        func next() {
            guard !jobs.isEmpty else { cards(dir); exit(0) }
            let (p, dark) = jobs.removeFirst(); Model.shared.page = p; w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                // The blue selection a person sees when the window is in front.
                func rows(_ v: NSView) { if let r = v as? NSTableRowView, r.isSelected { r.isEmphasized = true }; v.subviews.forEach(rows) }
                rows(w.contentView!)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { shoot(w, "\(dir)/\(p.rawValue)\(dark ? "-dark" : "").png"); next() }
        }
        next()
    }
    private func cards(_ dir: String) {
        for (n, c) in [("new", Card(tool: "Claude", icon: "folder.fill", risky: false, title: "Let Claude work in the Finder folder “Trip”?", detail: "It wants to: make a folder called Hotels\nFolder: ~/Documents/Trip\nNot allowed before. Allow This Task: only this folder, until the task ends.\nAlways Allow: this folder and everything inside it, for every AI tool you switched on.\nClaude will get this window’s text while the task runs. Risky steps will ask again.", ok: "Allow This Task", always: true)), ("start", Card(tool: "Claude", icon: "folder.fill", risky: false, title: "Let Claude work in the Finder folder “Trip”?", detail: "It wants to: sort the trip papers into folders\nFolder: ~/Documents/Trip\nClaude will get this window’s text while the task runs. Risky steps will ask again.", ok: "Allow Task")),
                       ("risky", Card(tool: "Claude", icon: "trash", risky: true, title: "Let Claude choose “File > Move to Trash”?", detail: "In Finder. Selected: “Old copy”.\nThis is a risky step, so OkayFirst asks each time.", ok: "Allow Once"))] {
            let v = NSHostingView(rootView: CardView(card: c) { _ in }); v.frame = NSRect(origin: .zero, size: v.fittingSize); v.appearance = NSAppearance(named: .aqua); v.layoutSubtreeIfNeeded(); save(v, "\(dir)/card-\(n).png")
        }
    }
    #endif
}
#if FIXTURE
/// Drawn as if in front, without taking the keyboard.
private final class ActiveLook: NSWindow { override var isKeyWindow: Bool { true }; override var isMainWindow: Bool { true }
    @objc(_hasActiveAppearance) func a() -> Bool { true }; @objc(_hasActiveControls) func b() -> Bool { true } }
/// An app may picture its own windows without the Screen Recording permission.
private func shoot(_ w: NSWindow, _ path: String) {
    typealias F = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
    guard let p = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"), let i = unsafeBitCast(p, to: F.self)(.null, 8, UInt32(w.windowNumber), 1)?.takeRetainedValue() else { save(w.contentView!.superview!, path); return }
    try? NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
}
private func save(_ v: NSView, _ path: String) {
    guard let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
    v.cacheDisplay(in: v.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
}
#endif
