// The approval cards. This is the only place a yes can come from.
import Cocoa
import SwiftUI
import Core

enum Answer { case no, once, always }
struct Card: Equatable { let tool: String; let icon: String; let risky: Bool; let title: String; let detail: String; let ok: String
    var full = ""   // everything the yes covers, also the part too long to show
    var always = false  // also offer Always Allow
    var key: String { [title, detail, full].joined(separator: "\n") } }

enum Cards {
    static let wait = 40.0, limit = 300.0   // AI tools may give up on a call after about 60 seconds
    private final class Ask {
        let card: Card; let session: Session; let done = DispatchSemaphore(value: 0)
        var answer: Answer?; var at = Date.distantPast
        init(_ c: Card, _ s: Session) { card = c; session = s }
    }
    private static let lock = NSLock()
    private static var open: Ask?
    private static var panel: CardPanel?

    /// "no" is also what no answer gives. Throws WAITING while the card is still open; the same call picks it up again.
    /// An answer is used once and goes stale after 60 seconds.
    static func ask(_ c: Card, _ s: Session) throws -> Answer {
        lock.lock()
        if let o = open, o.answer != nil, o.card != c || o.session !== s || Date().timeIntervalSince(o.at) > 60 { open = nil }
        let a: Ask
        if let o = open {
            guard o.card == c, o.session === s else { lock.unlock(); throw Failure("Another question is still open on the owner's screen. Wait for that answer first.") }
            a = o
        } else {
            a = Ask(c, s); open = a
            DispatchQueue.main.async { show(a) }
        }
        lock.unlock()
        if a.done.wait(timeout: .now() + wait) == .timedOut { throw Failure("WAITING: the owner has not answered the card yet. Make exactly the same call again to keep waiting.") }
        lock.lock(); defer { lock.unlock() }
        if open === a { open = nil }
        return a.answer ?? .no
    }
    private static func finish(_ a: Ask, _ yes: Answer, _ how: String) {
        lock.lock()
        guard a.answer == nil else { lock.unlock(); return }
        a.answer = yes; a.at = Date(); lock.unlock()
        activity.add(a.card.tool, a.card.title, how)
        a.done.signal()
        DispatchQueue.main.async { if panel?.owner === a { panel?.orderOut(nil); panel = nil }; refresh() }
    }
    /// The tool quit, the task was stopped, or the tool was switched off.
    static func drop(_ s: Session?) {
        lock.lock(); let o = open; lock.unlock()
        if let o, s == nil || o.session === s { finish(o, .no, "Stopped") }
    }
    static var current: Card? { lock.lock(); defer { lock.unlock() }; return open?.answer == nil ? open?.card : nil }

    private static func show(_ a: Ask) {
        guard a.answer == nil else { return }
        #if FIXTURE
        // Tests only, never in the real app: this build answers by itself.
        print("CARD|\(a.card.title)|\(a.card.detail.replacingOccurrences(of: "\n", with: " / "))")
        let no = a.card.title.contains("DENYME") || a.card.detail.contains("DENYME")
        if a.card.detail.contains("SLOWME") { return }
        let always = a.card.always && a.card.detail.contains("ALWAYSME")
        finish(a, no ? .no : always ? .always : .once, no ? "You refused" : always ? "Always allowed" : "You allowed")
        #else
        let p = CardPanel(owner: a)
        let view = CardView(card: a.card) { yes in
            guard yes != .no else { finish(a, .no, "You refused"); return }
            guard p.realClick else { NSSound.beep(); return }
            finish(a, yes, yes == .always ? "Always allowed" : "You allowed")
        }
        p.contentView = FirstClickView(rootView: AnyView(view))
        p.setContentSize(p.contentView!.fittingSize)
        let want = (try? store.read())?.workScreen?.id
        let scr = NSScreen.screens.first { s in
            guard let want, let n = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID, let u = CGDisplayCreateUUIDFromDisplayID(n)?.takeRetainedValue() else { return false }
            return CFUUIDCreateString(nil, u) as String == want
        } ?? NSScreen.main ?? NSScreen.screens[0]
        let v = scr.visibleFrame
        p.setFrameTopLeftPoint(NSPoint(x: v.maxX - p.frame.width - 14, y: v.maxY - 12))
        panel?.orderOut(nil); panel = p
        p.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + limit) { finish(a, .no, "No answer") }
        refresh()
        #endif
    }
    static func bringUp() { panel?.orderFrontRegardless() }

    /// Never takes the keyboard. An Allow counts only from a real mouse or trackpad click, not one another program makes.
    private final class CardPanel: NSPanel {
        weak var owner: Ask?
        private let born = Date(); private var clicked = Date.distantPast
        init(owner: Ask) {
            self.owner = owner
            super.init(contentRect: NSRect(x: 0, y: 0, width: 320, height: 200), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            level = .statusBar; isOpaque = false; backgroundColor = .clear; hasShadow = true; hidesOnDeactivate = false; isReleasedWhenClosed = false
            collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        }
        override var canBecomeKey: Bool { false }
        override func sendEvent(_ e: NSEvent) {
            if e.type == .leftMouseDown || e.type == .leftMouseUp {
                // 0 means the hardware; a click made by a program carries that program's id.
                let human = e.cgEvent.map { $0.getIntegerValueField(.eventSourceUnixProcessID) == 0 } ?? false
                clicked = human ? Date() : .distantPast
            }
            super.sendEvent(e)
        }
        // Half a second on screen first, so a click meant for something else can't land on Allow. VoiceOver presses without a mouse.
        var realClick: Bool { Date().timeIntervalSince(born) > 0.6 && (Date().timeIntervalSince(clicked) < 0.5 || NSWorkspace.shared.isVoiceOverEnabled) }
    }
    private final class FirstClickView: NSHostingView<AnyView> { override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true } }
}

struct CardView: View {
    let card: Card; let answer: (Answer) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Image(systemName: card.icon).font(.system(size: 21, weight: .medium)).foregroundStyle(.white)
                .frame(width: 44, height: 44).background(card.risky ? Color.red : Color.blue, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .accessibilityHidden(true)
            Text(verbatim: card.title).font(.system(size: 14, weight: .bold)).fixedSize(horizontal: false, vertical: true).padding(.top, 14)
            Text(verbatim: card.detail).font(.system(size: 12)).foregroundStyle(.secondary).lineSpacing(2).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
            HStack(spacing: 8) {
                Button("Don’t Allow") { answer(.no) }.buttonStyle(Pill(fill: Color.primary.opacity(0.1), ink: .primary))
                Button(card.ok) { answer(.once) }.buttonStyle(Pill(fill: .accentColor, ink: .white))
            }.padding(.top, 16)
            if card.always { Button("Always Allow") { answer(.always) }.buttonStyle(Pill(fill: Color.primary.opacity(0.1), ink: .primary)).padding(.top, 8) }
        }
        .padding(18).frame(width: 310, alignment: .leading)
        .modifier(Glass(radius: 24))
    }
}
struct Pill: ButtonStyle { let fill: Color; let ink: Color
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 13, weight: .medium)).foregroundStyle(ink).frame(maxWidth: .infinity, minHeight: 32)
            .background(fill, in: Capsule()).contentShape(Capsule()).opacity(c.isPressed ? 0.7 : 1)
    } }
struct Glass: ViewModifier { let radius: CGFloat
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content.background(Color(nsColor: .windowBackgroundColor).opacity(0.94), in: shape).overlay(shape.strokeBorder(Color.primary.opacity(0.12)))
    } }
