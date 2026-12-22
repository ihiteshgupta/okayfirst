// A dummy window for the live test. It opens behind everything and never takes the keyboard.
import Cocoa
let app = NSApplication.shared; app.setActivationPolicy(.accessory)
let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 260), styleMask: [.titled, .closable], backing: .buffered, defer: false)
w.title = "Fixture"; w.isReleasedWhenClosed = false
final class T: NSObject { @objc func hit(_ b: NSButton) { said.stringValue += "[" + b.title + "]" } }
let t = T(), said = NSTextField(labelWithString: "pressed:")
let name = NSTextField(string: "hello"), secret = NSSecureTextField(string: "TOPSECRET"), box = NSStackView()
name.setAccessibilityLabel("Name")
box.orientation = .vertical; box.addArrangedSubview(said); box.addArrangedSubview(name); box.addArrangedSubview(secret)
for s in ["New Note", "Send", "DENYME", "SLOWME"] { box.addArrangedSubview(NSButton(title: s, target: t, action: #selector(T.hit(_:)))) }
w.contentView = box
if let s = NSScreen.screens.first(where: { "\($0.frame.origin.x),\($0.frame.origin.y)" == ProcessInfo.processInfo.environment["AT"] }) { w.setFrameOrigin(NSPoint(x: s.frame.midX, y: s.frame.midY)) }
w.orderBack(nil); app.run()
