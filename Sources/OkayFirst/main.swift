// OkayFirst: lets an AI tool use ONE window the owner approved, for one task. Text only: no screenshots, no mouse, no network.
// Run with --mcp it is the connector an AI tool starts; run normally it is the menu bar app that holds every approval.
import Cocoa
import Core

signal(SIGPIPE, SIG_IGN)
let version = "0.1.0"
let exePath = processPath(getpid()) ?? CommandLine.arguments[0]

if CommandLine.arguments.contains("--mcp") { runConnector() }  // never returns

let store = Store(home)
let activity = ActivityLog(home)

#if FIXTURE
setvbuf(stdout, nil, _IONBF, 0)
#endif
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
