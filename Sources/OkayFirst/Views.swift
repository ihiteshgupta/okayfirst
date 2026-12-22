import SwiftUI
import Core

struct MainView: View {
    @EnvironmentObject var m: Model
    var body: some View {
        NavigationSplitView {
            List(Page.allCases, selection: $m.page) { p in Label { Text(p.rawValue) } icon: { SideIcon(name: p.icon) }.badge(p == .tools ? m.waiting : 0).tag(p) }
                .toolbar(removing: .sidebarToggle).navigationSplitViewColumnWidth(min: 212, ideal: 212, max: 260).frame(minWidth: 212)
        } detail: {
            Group {
                switch m.page ?? .now {
                case .now: NowPage()
                case .tools: ToolsPage()
                case .apps: AppsPage()
                case .activity: ActivityPage()
                case .setup: SetupPage()
                }
            }.padding(.top, [.now, .tools, .apps].contains(m.page ?? .now) && (m.page != .now || m.running != nil) ? -14 : 0)  // these start with a card, not a heading
            .navigationTitle((m.page ?? .now).rawValue).modifier(PageTitle(text: (m.page ?? .now).rawValue))
        }
        .buttonBorderShape(.capsule)
        .alert(m.message ?? "", isPresented: Binding(get: { m.message != nil }, set: { if !$0 { m.message = nil } })) { Button("OK") { m.message = nil } }
    }
}
/// Blue on the grey row, white on the blue one.
struct SideIcon: View { let name: String; @Environment(\.backgroundProminence) private var row
    var body: some View { Image(systemName: name).foregroundStyle(row == .increased ? Color.white : Color.accentColor) } }
/// The system's own title is grey and lighter here than in the design. On older systems it stays.
struct PageTitle: ViewModifier { let text: String
    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.toolbar(removing: .title).toolbar { ToolbarItem(placement: .navigation) { Text(verbatim: text).font(.system(size: 17, weight: .bold)).foregroundStyle(.primary).fixedSize().padding(.leading, 14) }.sharedBackgroundVisibility(.hidden); ToolbarSpacer(.flexible) }
        } else { content.toolbar { SteadyBar() } }
    } }
/// An unseen item, so the title bar keeps one height on every page.
struct SteadyBar: ToolbarContent {
    var body: some ToolbarContent {
        if #available(macOS 26, *) { ToolbarItem { blank }.sharedBackgroundVisibility(.hidden) } else { ToolbarItem { blank } }
    }
    private var blank: some View { Color.clear.frame(width: 1, height: 28).accessibilityHidden(true) }
}
struct Row<Trailing: View>: View {
    let icon: AnyView?; let title: String; var sub = ""; @ViewBuilder let trailing: Trailing
    var body: some View {
        HStack(spacing: 12) {
            if let icon { icon.accessibilityHidden(true) }
            VStack(alignment: .leading, spacing: 2) { Text(verbatim: title); if !sub.isEmpty { Text(verbatim: sub).font(.callout).foregroundStyle(.secondary).lineLimit(2) } }
            Spacer(minLength: 12)
            trailing
        }.padding(.vertical, 2)
    }
}
func tile(_ s: String, _ c: Color, _ size: CGFloat = 28) -> AnyView {
    AnyView(Image(systemName: s).font(.system(size: size * 0.5, weight: .medium)).foregroundStyle(.white).frame(width: size, height: size).background(c, in: RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)))
}
func fileIcon(_ path: String, _ size: CGFloat = 28) -> AnyView { AnyView(Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: size, height: size)) }
func appIcon(_ bundle: String, _ size: CGFloat = 28) -> AnyView { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle).map { fileIcon($0.path, size) } ?? tile("app.dashed", .gray, size) }
func foot(_ s: String) -> some View { Text(verbatim: s).font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading) }
func gray(_ s: String) -> Text { Text(verbatim: s).foregroundStyle(.secondary) }
func ago(_ d: Date?) -> String { d.map { Date().timeIntervalSince($0) < 60 ? "Last seen just now" : "Last seen " + $0.formatted(.relative(presentation: .named)) } ?? "" }

struct NowPage: View {
    @EnvironmentObject var m: Model
    var body: some View {
        if let r = m.running {
            Form {
                Section {
                    HStack(spacing: 16) {
                        appIcon(r.bundle, 52)
                        VStack(alignment: .leading, spacing: 3) { Text(verbatim: "\(r.who) is working in \(r.app)").font(.title2.bold()); gray(r.goal) }
                        Spacer()
                        Button { endTask("the owner pressed Stop") } label: { Text("Stop").fontWeight(.semibold).foregroundStyle(.red).padding(.horizontal, 20).frame(height: 32).background(Color.red.opacity(0.14), in: Capsule()).contentShape(Capsule()) }.buttonStyle(.plain)
                    }.padding(.vertical, 6)
                }
                Section {
                    LabeledContent(r.folder == nil ? "Window" : "Folder") { gray(r.folder.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? r.window) }
                    LabeledContent("Screen") { gray(m.settings.workScreen.map { "\($0.name) only" } ?? "Any") }
                    LabeledContent("Time") { TimelineView(.periodic(from: .now, by: 15)) { t in gray("\(max(0, Int(t.date.timeIntervalSince(r.started) / 60))) min, ends by itself at 30") } }
                } header: { Text("What it can use") } footer: { foot("It cannot see any other window through OkayFirst.") }
                Section("Steps") {
                    if m.card == nil && !m.acts.contains(where: { $0.when >= r.started && $0.tool == r.who }) { gray("Nothing yet") }
                    if let c = m.card { Row(icon: AnyView(Image(systemName: "clock").foregroundStyle(.secondary)), title: c.title, sub: "Waiting for your answer") { Button("Show") { Cards.bringUp() } } }
                    ForEach(m.acts.filter { $0.when >= r.started && $0.tool == r.who }.prefix(12)) { a in
                        Row(icon: AnyView(Image(systemName: a.result == "You refused" ? "xmark" : "checkmark").foregroundStyle(a.result == "You refused" ? .red : .green)), title: a.what) { gray(a.when.formatted(date: .omitted, time: .shortened)) }
                    }
                }
            }.formStyle(.grouped)
        } else {
            ContentUnavailableView {
                Label(m.trusted ? "Nothing is running" : "One step left", systemImage: "hand.raised")
            } description: {
                Text(m.trusted ? "When an AI tool asks to work on your Mac, a small card appears for you to answer." : "Give OkayFirst its Accessibility permission in Setup.")
            } actions: {
                if !m.trusted { Button("Open Setup") { m.page = .setup } }
            }
        }
    }
}
struct ToolsPage: View {
    @EnvironmentObject var m: Model
    private var offers: [(KnownTool, URL)] {
        knownTools.compactMap { k in
            guard let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: k.bundle) else { return nil }
            let file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(k.config)
            return isConnected(file, key: k.key, exe: exePath) ? nil : (k, u)
        }
    }
    var body: some View {
        Form {
            Section {
                if m.settings.tools.isEmpty { gray("No AI tool has connected yet.") }
                ForEach(m.settings.tools) { t in
                    Row(icon: fileIcon(t.path), title: t.name, sub: t.on ? (t.lastSeen == nil ? "Restart \(t.name) to finish connecting" : ago(t.lastSeen)) : "Wants to connect. " + (t.path as NSString).abbreviatingWithTildeInPath) {
                        Toggle("Allow \(t.name)", isOn: Binding(get: { t.on }, set: { on in m.change { s in if let i = s.tools.firstIndex(where: { $0.id == t.id }) { s.tools[i].on = on } } })).labelsHidden().toggleStyle(.switch)
                    }.contextMenu { Button("Remove from List") { m.change { $0.tools.removeAll { $0.id == t.id } } } }
                }
            } footer: { foot("Tools that are off cannot start a task.") }
            Section("Connect a tool") {
                ForEach(offers, id: \.0.id) { k, u in Row(icon: fileIcon(u.path), title: k.name, sub: "Found on this Mac") { Button("Connect…") { m.connectTool(k, u) } } }
                Row(icon: tile("plus", .gray), title: "Another tool", sub: "For any app that runs local MCP servers") { Button("Copy Setup Text") { m.copySetup() } }
            }
            Section("The same rules for every tool") {
                LabeledContent("Start a task") { gray("Asks every time") }
                Row(icon: nil, title: "Risky steps", sub: "Send, delete, pay, replace, rename, unknown buttons") { gray("Asks every time") }
                LabeledContent("Everyday steps in a task") { gray("No question") }
            }
        }.formStyle(.grouped)
    }
}
struct AppsPage: View {
    @EnvironmentObject var m: Model
    private let suggested = [("com.apple.finder", "/System/Library/CoreServices/Finder.app"), ("com.apple.Notes", "/System/Applications/Notes.app")]
    var body: some View {
        Form {
            Section {
                Row(icon: tile("square.grid.2x2.fill", .blue), title: "Allow all apps", sub: "Approve once, not one by one. Blocked kinds stay blocked.") {
                    Toggle("Allow all apps", isOn: Binding(get: { m.settings.allApps == true }, set: { on in m.change { $0.allApps = on } })).labelsHidden().toggleStyle(.switch)
                }
            }
            if m.settings.allApps != true || !m.settings.apps.isEmpty { Section(m.settings.allApps == true ? "Your own choices" : "Allowed apps") {
                ForEach(m.settings.apps) { a in
                    Row(icon: appIcon(a.id), title: a.name, sub: a.id == finderID ? "Only the folders below" : "One window at a time") {
                        Toggle("Allow \(a.name)", isOn: Binding(get: { a.on }, set: { on in m.change { s in if let i = s.apps.firstIndex(where: { $0.id == a.id }) { s.apps[i].on = on } } })).labelsHidden().toggleStyle(.switch)
                    }.contextMenu { Button("Remove from List") { m.change { $0.apps.removeAll { $0.id == a.id } } } }
                }
                ForEach(suggested.filter { s in m.settings.allApps != true && !m.settings.apps.contains { $0.id == s.0 } }, id: \.0) { s in
                    Row(icon: fileIcon(s.1), title: s.0 == finderID ? "Finder" : "Notes", sub: "Not allowed yet") { Button("Allow") { m.add(URL(fileURLWithPath: s.1)) } }
                }
            } }
            Section("Allowed Finder folders") {
                ForEach(m.settings.folders, id: \.self) { f in
                    Row(icon: fileIcon(f, 22), title: (f as NSString).lastPathComponent, sub: (parentFolder(f) as NSString).abbreviatingWithTildeInPath) { Button("Remove") { m.change { $0.folders.removeAll { $0 == f } } } }
                }
                HStack { gray("Includes the folders inside them. Others ask first."); Spacer(); Button("Add Folder…") { m.addFolder() } }
            }
            Section { Row(icon: AnyView(Image(systemName: "lock").foregroundStyle(.secondary)), title: "Password fields and apps, browsers, terminals, code editors, AI apps, system tools") { gray("Always blocked") } }
        }.formStyle(.grouped).toolbar { ToolbarItem(placement: .primaryAction) { Button("Add App…") { m.addApp() } } }
    }
}
struct ActivityPage: View {
    @EnvironmentObject var m: Model
    @State private var find = ""
    private var shown: [Act] { find.isEmpty ? m.acts : m.acts.filter { "\($0.tool) \($0.what) \($0.result)".localizedCaseInsensitiveContains(find) } }
    var body: some View {
        VStack(spacing: 0) {
            Table(shown) {
                TableColumn("When") { a in gray(a.when.formatted(.dateTime.day().month(.abbreviated).hour().minute())) }.width(min: 130, ideal: 140, max: 160)
                TableColumn("AI tool") { a in Text(verbatim: a.tool) }.width(min: 60, ideal: 70, max: 140)
                TableColumn("What was done") { a in Text(verbatim: a.what).help(a.what) }.width(min: 200, ideal: 250)
                TableColumn("Result") { a in Text(verbatim: a.result).foregroundStyle(["You allowed", "Always allowed"].contains(a.result) ? .green : a.result == "You refused" ? .red : .secondary) }.width(min: 80, ideal: 90, max: 110)
            }
            Text("Kept on this Mac. Item names appear here, but never what a window said or what was typed.").font(.callout).foregroundStyle(.secondary).padding(8)
        }.searchable(text: $find).toolbar { ToolbarItem(placement: .primaryAction) { Button("Export…") { m.export() } } }
    }
}
struct SetupPage: View {
    @EnvironmentObject var m: Model
    var body: some View {
        Form {
            if m.broken { Section { Row(icon: tile("exclamationmark", .red), title: "The settings file can’t be read", sub: "Everything is refused until it is fixed or removed.") { Button("Show File") { NSWorkspace.shared.activateFileViewerSelecting([store.file]) } } } }
            Section("Mac permissions") {
                Row(icon: tile("figure.arms.open", .blue), title: "Accessibility", sub: "Read and press buttons in a window you allow") { if m.trusted { Label("On", systemImage: "checkmark").foregroundStyle(.green) } else { Button("Open System Settings…") { m.openAccessibility() } } }
                Row(icon: tile("folder", .blue), title: "Finder control", sub: "macOS asks the first time a task uses Finder") { Button("Open System Settings…") { m.openAutomation() } }
                Row(icon: tile("display", .gray), title: "Screen Recording", sub: "No screenshots are ever taken") { gray("Not needed") }
            }
            Section("General") {
                Picker(selection: Binding(get: { m.settings.workScreen?.id ?? "" }, set: { id in
                    let s = screensNow().first { $0.id == id }
                    if id.isEmpty { m.change { $0.workScreen = nil } } else if let s { m.change { $0.workScreen = WorkScreen(id: id, name: s.name) } }
                })) {
                    Text("Any screen").tag("")
                    ForEach(screensNow().filter { $0.id != nil }, id: \.id) { s in Text(verbatim: s.shown.prefix(1).uppercased() + s.shown.dropFirst()).tag(s.id!) }
                    if let w = m.settings.workScreen, !screensNow().contains(where: { $0.id == w.id }) { Text(verbatim: "\(w.name) (not connected)").tag(w.id) }
                } label: { Text("Work screen"); Text("AI tools can only use windows on this screen").font(.callout) }
                Toggle("Open at login", isOn: Binding(get: { m.loginOn }, set: { m.setLogin($0) })).toggleStyle(.switch)
            }
            Section("Safety") { LabeledContent("If you don’t answer a card") { gray("The step doesn’t happen") } }
        }.formStyle(.grouped)
    }
}
