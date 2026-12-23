// The app's side of the socket: one Session for each connector.
import Cocoa
import Core

final class Session {
    let caller: Caller
    var code: String?                       // one connector can serve several chats, so only the approved one gets this
    var granted: (key: String, at: Date, once: Bool, named: AXUIElement?)?   // allowed, but the window is still being opened
    var window: (key: String, el: AXUIElement)?  // the window named on the open card
    var refusedAt = Date.distantPast
    init(_ c: Caller) { caller = c }
    var isOn: Bool { (try? store.read())?.tools.first { $0.id == caller.id }?.on == true }
}
let engineLock = NSLock()  // requests run one at a time, whichever tool sent them

func startServer() -> Bool {
    if let fd = dial() { close(fd); return false }  // another copy is running
    unlink(socketPath)
    let fd = socket(AF_UNIX, SOCK_STREAM, 0), old = umask(0o077)
    defer { umask(old) }
    guard fd >= 0, withAddress({ bind(fd, $0, $1) }) == 0, listen(fd, 16) == 0 else { return false }
    Thread.detachNewThread {
        while true {
            let c = accept(fd, nil, nil)
            if c < 0 { usleep(100_000); continue }
            Thread.detachNewThread { serve(c) }
        }
    }
    return true
}

private func serve(_ fd: Int32) {
    defer { close(fd) }
    let pid = peerPid(fd)
    guard isSelf(pid), let who = caller(pid) else { return }
    let s = Session(who)
    note(who)
    let lines = Lines(fd)
    // Reading continues while a call waits for an answer, so a tool that quits takes its card away at once.
    let box = Inbox()
    Thread.detachNewThread {
        while let m = lines.next() { box.put(m) }
        box.end(); Cards.drop(s)
        if let t = task, t.session === s { endTask("the AI tool disconnected") }
    }
    while let m = box.take() {
        var r = answer(m, s); r["n"] = m["n"]
        if !send(fd, r) { break }
    }
    shutdown(fd, SHUT_RDWR)
}
private final class Inbox {
    private let c = NSCondition(); private var q: [[String: Any]] = [], done = false
    func put(_ m: [String: Any]) { c.lock(); q.append(m); c.signal(); c.unlock() }
    func end() { c.lock(); done = true; c.signal(); c.unlock() }
    func take() -> [String: Any]? { c.lock(); defer { c.unlock() }; while q.isEmpty && !done { c.wait() }; return done ? nil : q.removeFirst() }
}
/// Puts a tool seen for the first time in the window, switched off.
private func note(_ c: Caller) {
    try? store.change { s in
        if let i = s.tools.firstIndex(where: { $0.id == c.id }) { s.tools[i].lastSeen = Date() }
        else if s.tools.count < 100 { s.tools.append(AITool(id: c.id, name: c.name, path: c.path, on: false, lastSeen: Date())) }
    }
    refresh()
}

private func answer(_ m: [String: Any], _ s: Session) -> [String: Any] {
    if m["tool"] as? String == "_tools" { return ["tools": toolList, "text": "", "error": false] }  // no secrets in it
    do {
        _ = try store.read()
        guard s.isOn else { throw Failure("\(s.caller.name) is not switched on in OkayFirst yet, so nothing was done. Ask the owner to open OkayFirst > AI Tools and switch it on.") }
        guard engineLock.lock(before: Date().addingTimeInterval(3)) else { throw Failure("OkayFirst is busy with another AI tool. Try again in a moment.") }
        defer { engineLock.unlock() }
        return ["text": try run(m["tool"] as? String ?? "", m["args"] as? [String: Any] ?? [:], s), "error": false]
    } catch let f as Failure { return ["text": f.text, "error": true] }
    catch { return ["text": "Failed.", "error": true] }
}
