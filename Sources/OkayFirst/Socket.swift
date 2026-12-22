// A private socket in the owner's own folder. Both ends check that the other is this same program.
import Foundation
import Core

#if FIXTURE
let home = URL(fileURLWithPath: ProcessInfo.processInfo.environment["OKF_HOME"]!)
#else
let home = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/OkayFirst")
#endif
let socketPath = home.appendingPathComponent("mcp.sock").path

func withAddress<T>(_ f: (UnsafePointer<sockaddr>, socklen_t) -> T) -> T? {
    var a = sockaddr_un(); a.sun_family = sa_family_t(AF_UNIX)
    guard socketPath.utf8.count < MemoryLayout.size(ofValue: a.sun_path) else { return nil }
    withUnsafeMutableBytes(of: &a.sun_path) { $0.copyBytes(from: socketPath.utf8) }
    return withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { f($0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
}
func peerPid(_ fd: Int32) -> pid_t {
    var p = pid_t(0), n = socklen_t(MemoryLayout<pid_t>.size)
    return getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &p, &n) == 0 ? p : 0
}
func isSelf(_ pid: pid_t) -> Bool { pid > 1 && processPath(pid) == exePath }

func dial() -> Int32? {
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { return nil }
    if withAddress({ connect(fd, $0, $1) }) == 0, isSelf(peerPid(fd)) { return fd }
    close(fd); return nil
}
/// True when the other end has gone. Nothing unread is expected between calls.
func hungUp(_ fd: Int32) -> Bool {
    var b: UInt8 = 0
    let n = recv(fd, &b, 1, MSG_PEEK | MSG_DONTWAIT)
    return n == 0 || (n < 0 && errno != EAGAIN && errno != EINTR)
}
/// Newline-separated JSON objects.
final class Lines {
    let fd: Int32; private var buf = Data()
    init(_ fd: Int32) { self.fd = fd }
    func next() -> [String: Any]? {
        while true {
            while let nl = buf.firstIndex(of: 10) {
                let line = Data(buf[buf.startIndex..<nl]); buf = Data(buf[buf.index(after: nl)...])
                if let o = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] { return o }
            }
            guard buf.count < 4_000_000 else { return nil }
            var b = [UInt8](repeating: 0, count: 65536)
            let n = read(fd, &b, b.count)
            if n < 0 && errno == EINTR { continue }
            if n <= 0 { return nil }
            buf.append(contentsOf: b[0..<n])
        }
    }
}
@discardableResult func send(_ fd: Int32, _ o: [String: Any]) -> Bool {
    guard var d = try? JSONSerialization.data(withJSONObject: o, options: .withoutEscapingSlashes) else { return false }
    d.append(10)
    return d.withUnsafeBytes { p in
        var at = 0
        while at < p.count { let n = write(fd, p.baseAddress! + at, p.count - at); if n < 0 && errno == EINTR { continue }; if n <= 0 { return false }; at += n }
        return true
    }
}
