import Foundation

public struct Failure: Error { public let text: String; public init(_ t: String) { text = t } }

/// Compares button and menu names: no ellipsis, no outer spaces, lower case.
public func norm(_ s: String) -> String {
    s.replacingOccurrences(of: "…", with: "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
}
/// Text with every line break, control and formatting character turned into a space, and any other character that
/// draws nothing turned into a visible box. Nothing is cut.
public func clean(_ s: String) -> String {
    var out = "", before: Unicode.Scalar?
    for c in s.unicodeScalars {
        if CharacterSet.controlCharacters.contains(c) || CharacterSet.newlines.contains(c) || c.properties.generalCategory == .format { out += " " }
        else if drawsNothing(c, after: before) { out += "\u{25AF}" }
        else { out.unicodeScalars.append(c) }
        before = c
    }
    return out
}
/// Variation selectors, fillers, the blank Braille cell and the like. The one that makes an emoji colourful is fine.
private func drawsNothing(_ c: Unicode.Scalar, after b: Unicode.Scalar?) -> Bool {
    if c.value == 0xFE0F, let b, b.properties.isEmoji { return false }
    return c.properties.isDefaultIgnorableCodePoint || c.value == 0x2800
}
/// One clean line, so text supplied by an AI tool or an app can't fake extra lines on a card or in the log.
public func oneLine(_ s: String, _ n: Int) -> String { let t = clean(s); return t.count <= n ? t : String(t.prefix(n - 1)) + "…" }
/// Long text for a card: both ends, and how much is left out between them, so nothing can hide at the end.
/// Counted in code points after cleaning, because one visible character can hold many.
public func bothEnds(_ s: String, _ n: Int) -> String {
    let t = Array(clean(s).unicodeScalars), half = n / 2
    func text(_ p: ArraySlice<Unicode.Scalar>) -> String { var o = String.UnicodeScalarView(); o.append(contentsOf: p); return String(o) }
    return t.count <= n ? text(t[...]) : "\(text(t.prefix(half))) … [\(t.count - half * 2) characters not shown] … \(text(t.suffix(half)))"
}
/// True when a card can show the whole text as it is, with nothing invisible in it but line breaks and tabs.
public func fitsCard(_ s: String, _ n: Int) -> Bool {
    let plain = String(s.map { $0.isNewline || $0 == "\t" ? " " : $0 })
    return clean(s).unicodeScalars.count <= n && clean(plain) == plain
}
/// Text from an app, as one quoted line: it can't end its own quotes or start a new line.
public func quoted(_ s: String) -> String {
    let d = try? JSONSerialization.data(withJSONObject: [s], options: .withoutEscapingSlashes)
    return d.flatMap { String(data: $0, encoding: .utf8) }.map { String($0.dropFirst().dropLast()) } ?? "\"\""
}
public func trimSlash(_ p: String) -> String { p.count > 1 && p.hasSuffix("/") ? String(p.dropLast()) : p }
public func parentFolder(_ p: String) -> String { (trimSlash(p) as NSString).deletingLastPathComponent }
/// A name that can't point anywhere but at one item in one folder.
public func isPlainName(_ s: String) -> Bool {
    !s.isEmpty && s.count <= 200 && oneLine(s, 200) == s && !s.contains("/") && !s.contains(":") && !s.hasPrefix(".")
}
