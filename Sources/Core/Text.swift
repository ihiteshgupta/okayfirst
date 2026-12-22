import Foundation

public struct Failure: Error { public let text: String; public init(_ t: String) { text = t } }

/// Compares button and menu names: no ellipsis, no outer spaces, lower case.
public func norm(_ s: String) -> String {
    s.replacingOccurrences(of: "…", with: "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
}
/// One clean line, so text supplied by an AI tool or an app can't fake extra lines on a card or in the log.
public func oneLine(_ s: String, _ n: Int) -> String {
    let t = s.unicodeScalars.map { CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0)
        || $0.properties.generalCategory == .format ? " " : String($0) }.joined()
    return t.count <= n ? t : String(t.prefix(n - 1)) + "…"
}
public func trimSlash(_ p: String) -> String { p.count > 1 && p.hasSuffix("/") ? String(p.dropLast()) : p }
public func parentFolder(_ p: String) -> String { (trimSlash(p) as NSString).deletingLastPathComponent }
/// A name that can't point anywhere but at one item in one folder.
public func isPlainName(_ s: String) -> Bool {
    !s.isEmpty && s.count <= 200 && oneLine(s, 200) == s && !s.contains("/") && !s.contains(":") && !s.hasPrefix(".")
}
