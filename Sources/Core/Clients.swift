// Which AI tool is calling? Worked out from the running process, never from what the tool says about itself.
import Foundation
import Security

public struct Caller: Equatable { public let id: String; public let name: String; public let path: String }

private let passThrough: Set<String> = ["sh", "zsh", "bash", "dash", "fish", "env", "login", "sudo", "npm", "npx"]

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
/// The first parent that is not a shell, as the app it belongs to.
public func toolPath(from pid: pid_t, path: (pid_t) -> String? = processPath, parent: (pid_t) -> pid_t = parentOf) -> String? {
    var p = parent(pid)
    for _ in 0..<12 where p > 1 {
        guard let s = path(p) else { return nil }
        if let app = outerApp(s) { return app }
        if !passThrough.contains((s as NSString).lastPathComponent) { return s }
        p = parent(p)
    }
    return nil
}
/// Signed by a known developer: team and identifier, so updates keep the owner's choice. Otherwise the exact path.
public func signer(_ path: String) -> String? {
    var code: SecStaticCode?, info: CFDictionary?, req: SecRequirement?
    guard SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, [], &code) == errSecSuccess, let code,
          SecRequirementCreateWithString("anchor apple generic" as CFString, [], &req) == errSecSuccess, let req,
          SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSDoNotValidateResources), req) == errSecSuccess,
          SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
          let d = info as? [String: Any], let id = d[kSecCodeInfoIdentifier as String] as? String else { return nil }
    guard let team = d[kSecCodeInfoTeamIdentifier as String] as? String else { return id.hasPrefix("com.apple.") ? "apple:\(id)" : nil }
    return "\(team):\(id)"
}
public func caller(_ pid: pid_t) -> Caller? {
    guard let path = toolPath(from: pid) else { return nil }
    let file = (path as NSString).lastPathComponent
    let sign = signer(path)
    var name = file.hasSuffix(".app") ? String(file.dropLast(4)) : file
    // Command-line Claude runs from a file named after its version.
    if name.first?.isNumber == true, let s = sign { name = s.split(separator: ":").last?.split(separator: ".").last.map(String.init) ?? name }
    return Caller(id: sign ?? "path:\(path)", name: oneLine(name, 40), path: path)
}
