// Which screen is a window on? Asked fresh every time, so plugging a screen in or out just works.
// Coordinates are the global top-left ones that Accessibility and Finder also use.
import Cocoa
import ApplicationServices

public struct Screen { public let name: String; public let isMain: Bool; public let rect: CGRect; public var id: String? = nil
    public var shown: String { isMain && name != "main" ? "\(name) (main)" : name } }

/// Plain names from how the screens are arranged: "left", "top right", "bottom". Numbers if they fit no rows.
public func nameScreens(_ rects: [CGRect], main: Int) -> [Screen] {
    let n = rects.count
    if n == 0 { return [] }
    if n == 1 { return [Screen(name: "main", isMain: true, rect: rects[0])] }
    let across = [1: [""], 2: ["left", "right"], 3: ["left", "middle", "right"]]
    let down = [1: [""], 2: ["top", "bottom"], 3: ["top", "middle", "bottom"]]
    let byX = rects.indices.sorted { rects[$0].midX < rects[$1].midX }
    let numbered = zip(byX, 1...n).map { Screen(name: "screen \($1)", isMain: $0 == main, rect: rects[$0]) }
    // A screen starts a new row when its middle is below everything in the row above.
    var rows: [[Int]] = []
    for i in rects.indices.sorted(by: { rects[$0].midY < rects[$1].midY }) {
        if let r = rows.last, !r.allSatisfy({ rects[i].midY >= rects[$0].maxY }) { rows[rows.count - 1].append(i) } else { rows.append([i]) }
    }
    guard let rowNames = down[rows.count] else { return numbered }
    var out: [Screen] = []
    for (row, rowName) in zip(rows, rowNames) {
        let r = row.sorted { rects[$0].midX < rects[$1].midX }
        guard let cols = across[r.count], zip(r, r.dropFirst()).allSatisfy({ rects[$1].midX >= rects[$0].maxX }) else { return numbered }
        for (i, col) in zip(r, cols) {
            out.append(Screen(name: [rowName, col].filter { !$0.isEmpty }.joined(separator: " "), isMain: i == main, rect: rects[i]))
        }
    }
    return out
}
/// The one screen meant by "top left", "main", or just "left" when only one name has that word.
public func findScreen(_ said: String, _ all: [Screen]) -> Screen? {
    var w = said.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init).filter { $0 != "the" }
    if w.count > 1, w.last == "screen" { w.removeLast() }
    if let s = all.first(where: { $0.name == w.joined(separator: " ") }) { return s }
    if w == ["main"] { return all.first { $0.isMain } }
    let hits = all.filter { s in !w.isEmpty && Set(w).isSubset(of: Set(s.name.split(separator: " ").map(String.init))) }
    return hits.count == 1 ? hits[0] : nil
}
public func screensNow() -> [Screen] {
    var ids = [CGDirectDisplayID](repeating: 0, count: 16), n: UInt32 = 0
    guard CGGetActiveDisplayList(16, &ids, &n) == .success else { return [] }
    let real = ids.prefix(Int(n)).filter { CGDisplayMirrorsDisplay($0) == kCGNullDirectDisplay }
    return nameScreens(real.map { CGDisplayBounds($0) }, main: real.firstIndex(of: CGMainDisplayID()) ?? 0).map { s in
        var s = s
        if let d = real.first(where: { CGDisplayBounds($0) == s.rect }), let u = CGDisplayCreateUUIDFromDisplayID(d)?.takeRetainedValue() {
            s.id = CFUUIDCreateString(nil, u) as String
        }
        return s
    }
}
/// The screen that holds most of this window.
public func screenOf(_ w: AXUIElement) -> Screen? {
    var pv: AnyObject?, sv: AnyObject?, pos = CGPoint.zero, size = CGSize.zero
    guard AXUIElementCopyAttributeValue(w, kAXPositionAttribute as CFString, &pv) == .success,
          AXUIElementCopyAttributeValue(w, kAXSizeAttribute as CFString, &sv) == .success, let pv, let sv,
          AXValueGetValue(pv as! AXValue, .cgPoint, &pos), AXValueGetValue(sv as! AXValue, .cgSize, &size) else { return nil }
    return bestScreen(CGRect(origin: pos, size: size), screensNow())
}
public func bestScreen(_ r: CGRect, _ all: [Screen]) -> Screen? {
    func area(_ s: Screen) -> CGFloat { let i = s.rect.intersection(r); return i.isNull ? 0 : i.width * i.height }
    guard let best = all.max(by: { area($0) < area($1) }), area(best) > 0 else { return nil }
    return best
}
