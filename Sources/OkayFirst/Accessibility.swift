import Cocoa
import ApplicationServices
import Core

func ax(_ el: AXUIElement, _ attr: String) -> AnyObject? { var v: AnyObject?; return AXUIElementCopyAttributeValue(el, attr as CFString, &v) == .success ? v : nil }
func axStr(_ el: AXUIElement, _ attr: String) -> String? { ax(el, attr) as? String }
func axEl(_ el: AXUIElement, _ attr: String) -> AXUIElement? {
    guard let v = ax(el, attr), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
    return (v as! AXUIElement)
}
func axList(_ el: AXUIElement, _ attr: String) -> [AXUIElement] { (ax(el, attr) as? [AXUIElement]) ?? [] }
/// Long lists give only the rows on show.
func axKids(_ el: AXUIElement) -> [AXUIElement] {
    let role = axStr(el, kAXRoleAttribute)
    if role == "AXTable" || role == "AXOutline", let v = ax(el, kAXVisibleRowsAttribute) as? [AXUIElement] { return v }
    return axList(el, kAXChildrenAttribute)
}
func isSecure(_ el: AXUIElement) -> Bool {
    axStr(el, kAXSubroleAttribute) == "AXSecureTextField" || axStr(el, kAXRoleAttribute) == "AXSecureTextField"
}
func label(_ el: AXUIElement) -> String {
    for a in [kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute] { if let s = axStr(el, a), !s.trimmingCharacters(in: .whitespaces).isEmpty { return s } }
    if let t = axEl(el, kAXTitleUIElementAttribute), let s = axStr(t, kAXValueAttribute) { return s }
    return axStr(el, "AXPlaceholderValue") ?? ""
}
func inWindow(_ el: AXUIElement, _ w: AXUIElement) -> Bool {
    var e: AXUIElement? = el, n = 0
    while let x = e, n < 60 { if CFEqual(x, w) { return true }; e = axEl(x, kAXParentAttribute); n += 1 }
    return false
}
func act(_ el: AXUIElement, _ action: String) throws {
    let e = AXUIElementPerformAction(el, action as CFString)
    // A press that opens a dialog can time out although it worked.
    if e == .cannotComplete { throw Failure("The app was slow to answer. It may have worked: call read_window to check before trying again.") }
    guard e == .success else { throw Failure("The app refused that action (error \(e.rawValue)).") }
}
func normalWindows(_ app: AXUIElement) -> [AXUIElement] {
    axList(app, kAXWindowsAttribute).filter { axStr($0, kAXSubroleAttribute) == "AXStandardWindow" && (ax($0, kAXMinimizedAttribute) as? Bool) != true }
}

/// macOS lists only the windows on the desktop that is showing, so with a full-screen app in front the others are missing.
/// Shows the app for a moment until `found` has what it needs, then goes back. A window found once can be used from anywhere.
func showBriefly<T>(_ r: NSRunningApplication, _ found: () throws -> T?) throws -> T? {
    func front(_ a: NSRunningApplication) {
        a.activate(options: [])
        AXUIElementSetAttributeValue(AXUIElementCreateApplication(a.processIdentifier), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    }
    let before = NSWorkspace.shared.frontmostApplication
    defer { if let b = before, b.processIdentifier != r.processIdentifier { front(b) } }
    // Asked again every 1.5 seconds: macOS ignores it while it is still sliding between desktops.
    for n in 0..<24 { if n % 6 == 0 { front(r) }; usleep(250_000); if let t = try found() { return t } }
    return nil
}

// MARK: the work screen
func workScreen() throws -> Screen? {
    guard let w = try store.read().workScreen else { return nil }
    guard let s = screensNow().first(where: { $0.id == w.id }) else {
        throw Failure("The owner's work screen (\(oneLine(w.name, 40))) is not connected, so OkayFirst does nothing. Do not use another screen or another tool; tell the owner.")
    }
    return s
}
func checkScreen(_ w: AXUIElement) throws {
    guard let want = try workScreen() else { return }
    guard let on = screenOf(w) else { throw Failure("Could not tell which screen that window is on, so nothing was done.") }
    guard on.id == want.id else {
        throw Failure("That window is on the \(on.shown) screen. The owner lets OkayFirst work only on the \(want.shown) screen. Ask them to move the window there; do not use another tool instead.")
    }
}
func place(_ w: AXUIElement, _ s: Screen) {
    var p = CGPoint(x: s.rect.minX + 60, y: s.rect.minY + 60)
    if let v = AXValueCreate(.cgPoint, &p) { AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, v) }
}
/// A window that opened because of a press goes to the work screen too. It may show elsewhere for a moment.
func bringNewWindows(_ app: AXUIElement, before: [AXUIElement]) {
    guard let want = try? workScreen() else { return }
    for _ in 0..<4 {
        usleep(150_000)
        for w in axList(app, kAXWindowsAttribute) where !before.contains(where: { CFEqual($0, w) }) {
            if let on = screenOf(w), on.id != want.id { place(w, want) }
        }
    }
}
