// Which AI tool is calling? Worked out from the running process, never from what the tool says about itself.
import Foundation
import Security

public struct Caller: Equatable { public let id: String; public let name: String; public let path: String }

/// Only the system's own shells are looked through. One anywhere else counts as the caller itself.
private let passThrough: Set<String> = Set(["sh", "zsh", "bash", "dash", "env", "login"].flatMap { ["/bin/" + $0, "/usr/bin/" + $0] })

public func processPath(_ pid: pid_t) -> String? {
    var buf = [CChar](repeating: 0, count: 4096)
    return proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 ? String(cString: buf) : nil
}
public func parentOf(_ pid: pid_t) -> pid_t {
    var i = proc_bsdinfo(); let n = Int32(MemoryLayout<proc_bsdinfo>.size)
    return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &i, n) == n ? pid_t(i.pbi_ppid) : 0
}
/// "/Applications/X.app/Contents/Helpers/y" belongs to "/Applications/X.app".
public func outerApp(_ path: String) -> String? {
    var out = ""
    for part in path.split(separator: "/") { out += "/" + part; if part.hasSuffix(".app") { return out } }
    return nil
}
/// The first parent that is not a system shell.
public func callingProcess(of pid: pid_t, path: (pid_t) -> String? = processPath, parent: (pid_t) -> pid_t = parentOf) -> pid_t? {
    var p = parent(pid)
    for _ in 0..<12 where p > 1 {
        guard let s = path(p) else { return nil }
        if !passThrough.contains(s) { return p }
        p = parent(p)
    }
    return nil
}
private let apple: SecRequirement? = { var r: SecRequirement?; SecRequirementCreateWithString("anchor apple generic" as CFString, [], &r); return r }()
/// "TEAM:identifier", so updates keep the owner's choice, or nil when no known developer signed it.
private func name(of code: SecStaticCode) -> String? {
    var info: CFDictionary?
    guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
          let d = info as? [String: Any], let id = d[kSecCodeInfoIdentifier as String] as? String else { return nil }
    guard let team = d[kSecCodeInfoTeamIdentifier as String] as? String else { return id.hasPrefix("com.apple.") ? "apple:\(id)" : nil }
    return "\(team):\(id)"
}
/// Who signed an app on disk.
public func signer(_ path: String) -> String? {
    var code: SecStaticCode?
    guard let apple, SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, [], &code) == errSecSuccess, let code,
          SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSDoNotValidateResources), apple) == errSecSuccess else { return nil }
    return name(of: code)
}
/// Who signed the program that is really running, checked by the system on the live process.
public func signer(running pid: pid_t) -> String? {
    var code: SecCode?, file: SecStaticCode?
    guard let apple, SecCodeCopyGuestWithAttributes(nil, [kSecGuestAttributePid: pid] as CFDictionary, [], &code) == errSecSuccess, let code,
          SecCodeCheckValidity(code, [], apple) == errSecSuccess, SecCodeCopyStaticCode(code, [], &file) == errSecSuccess, let file else { return nil }
    return name(of: file)
}
/// A helper counts as its app only when the same developer signed both. A stray program put inside a copy of an app does not.
public func attribute(path: String, signedBy mine: String?, app: String?, appSignedBy: String?) -> Caller {
    func team(_ s: String) -> Substring { s.prefix { $0 != ":" } }
    func shown(_ p: String) -> String { let f = (p as NSString).lastPathComponent; return f.hasSuffix(".app") ? String(f.dropLast(4)) : f }
    if let mine, let app, let theirs = appSignedBy, team(mine) == team(theirs) { return Caller(id: theirs, name: oneLine(shown(app), 40), path: app) }
    var n = shown(path)
    // Command-line Claude runs from a file named after its version.
    if n.first?.isNumber == true, let mine { n = mine.split(separator: ":").last?.split(separator: ".").last.map(String.init) ?? n }
    return Caller(id: mine ?? "path:\(path)", name: oneLine(n, 40), path: path)
}
public func caller(_ pid: pid_t) -> Caller? {
    guard let p = callingProcess(of: pid), let path = processPath(p) else { return nil }
    let app = outerApp(path)
    return attribute(path: path, signedBy: signer(running: p), app: app, appSignedBy: app.flatMap { signer($0) })
}
