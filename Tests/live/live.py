"""Live test: a real MCP client, the real rules, a dummy window. Uses a test-only build that answers its own cards.
Needs Accessibility for the terminal that runs it. Run: python3 Tests/live/live.py [--finder]"""
import json, os, plistlib, re, shutil, subprocess, sys, tempfile, time
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.realpath(__file__))))
tmp = os.path.realpath(tempfile.mkdtemp(prefix="okf-", dir="/tmp")); fails = 0; procs = []
def sh(*a, **k): return subprocess.run(a, check=True, capture_output=True, text=True, **k).stdout
def check(what, ok, got=""):
    global fails; fails += not ok; print(("ok   " if ok else "FAIL ") + what + ("" if ok else f"\n     {got!r}"), flush=True)
class Client:
    def __init__(s):
        s.p = subprocess.Popen([EXE, "--mcp"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, env=ENV); s.n = 0; s.notes = []
        s.init = s.rpc("initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "t", "version": "1"}})
    def rpc(s, m, p):
        s.n += 1; s.p.stdin.write(json.dumps({"jsonrpc": "2.0", "id": s.n, "method": m, "params": p}) + "\n"); s.p.stdin.flush()
        while True:
            r = json.loads(s.p.stdout.readline())
            if r.get("id") == s.n: return r
            s.notes.append(r.get("method"))
    def __call__(s, tool, **a):
        r = s.rpc("tools/call", {"name": tool, "arguments": a})["result"]; return r["content"][0]["text"], r["isError"]
    def start(s, **a):
        t, e = s("start_task", **a); m = re.search(r"task code is (\w+)", t); return (m and m[1]), t
    def quit(s): s.p.stdin.close(); s.p.wait(5)
def app_start(**env):
    p = subprocess.Popen([EXE], stdout=open(tmp + "/cards.txt", "a"), env={**ENV, **env}); procs.append(p); time.sleep(1.5); return p
def settings(f=None):
    path = tmp + "/home/settings.json"; d = json.load(open(path))
    if f: f(d); json.dump(d, open(path, "w"))
    return d
def ident(text, name): return int(re.search(r'\[(\d+)\] \w+ "' + re.escape(name) + '"', text)[1])
try:
    sh("swift", "build", "-Xswiftc", "-DFIXTURE", "--scratch-path", ROOT + "/.build-fixture", "--product", "OkayFirst", cwd=ROOT)
    EXE = os.path.realpath(ROOT + "/.build-fixture/debug/OkayFirst"); ENV = {**os.environ, "OKF_HOME": tmp + "/home"}
    APP = ROOT + "/.build-fixture/Fixture.app"; fx = APP + "/Contents"; shutil.rmtree(APP, ignore_errors=True); os.makedirs(fx + "/MacOS")  # macOS does not look up apps in /tmp
    sh("swiftc", ROOT + "/Tests/live/fixture.swift", "-o", fx + "/MacOS/Fixture")
    plistlib.dump({"CFBundleIdentifier": "local.okftest.fixture", "CFBundleName": "Fixture", "CFBundleExecutable": "Fixture", "CFBundlePackageType": "APPL", "LSUIElement": True}, open(fx + "/Info.plist", "wb"))
    sh("codesign", "--force", "-s", "-", APP); sh("open", "-g", APP); time.sleep(1)

    a = app_start(); c = Client()
    check("handshake", c.init["result"]["serverInfo"]["name"] == "okayfirst", c.init)
    check("seven tools", len(c.rpc("tools/list", {})["result"]["tools"]) == 7)
    t, e = c("list_allowed"); check("a new AI tool is off", e and "not switched on" in t, t)
    c.quit(); a.terminate(); a.wait()
    os.makedirs(tmp + "/ok/In"); os.makedirs(tmp + "/private"); os.symlink(tmp + "/private", tmp + "/ok/link")
    def allow(d):
        d["tools"][0]["on"] = True; d["folders"] = [tmp + "/ok"]
        d["apps"] = [{"id": "local.okftest.fixture", "name": "Fixture", "on": True}, {"id": "com.apple.finder", "name": "Finder", "on": True}, {"id": "com.apple.Terminal", "name": "Terminal", "on": True}, {"id": "com.apple.Notes", "name": "Notes", "on": False}]
    settings(allow); a = app_start(); c = Client(); d = Client()

    for app in ("Notes", "No Such App"): t = c.start(app=app, goal="x")[1]; check(f"{app} is refused", "switched off by the owner" in t, t)
    check("Terminal is refused even if the settings file lists it", "never works in terminals" in c.start(app="Terminal", goal="x")[1])
    for f in ("/", "~", "~/Library", "~/.ssh", "/System"): t = c.start(app="Finder", folder=f, goal="x")[1]; check("folder refused without a card: " + f, "does not open" in t or "no folder at" in t, t)
    check("no card so far", "CARD|" not in open(tmp + "/cards.txt").read())
    check("reading without a task is refused", c("read_window", task="x")[1])
    code, t = c.start(app="Fixture", goal="test\nthe window"); check("task starts", bool(code), t)
    last = open(tmp + "/cards.txt").read().splitlines()[-1]; check("the last card before the yes names the window", "window “Fixture”" in last, last)
    t, e = c("read_window", task=code); check("window is read", not e and "hello" in t, t); check("password is not read", "TOPSECRET" not in t and "never read" in t, t)
    check("another tool can't use the task", d("read_window", task=code)[1]); check("a wrong code is refused", c("read_window", task="bad")[1])
    check("a second task waits its turn", "Only one task" in d.start(app="Fixture", goal="y")[1])
    ids = {n: ident(t, n) for n in ("New Note", "Send", "DENYME", "SLOWME", "Name")}
    n0 = open(tmp + "/cards.txt").read().count("CARD|")
    t, e = c("press", task=code, id=ids["New Note"]); check("safe button, no card", not e and open(tmp + "/cards.txt").read().count("CARD|") == n0, t)
    t, e = c("press", task=code, id=ids["Send"]); check("Send shows a card, then works", not e and "press “Send”" in open(tmp + "/cards.txt").read(), t)
    t, e = c("press", task=code, id=ids["DENYME"]); check("a no is a no", e and "said no" in t, t)
    n1 = open(tmp + "/cards.txt").read().count("CARD|"); t, e = c("press", task=code, id=ids["DENYME"]); check("the same no isn't asked twice", e and open(tmp + "/cards.txt").read().count("CARD|") == n1, t)
    t, _ = c("read_window", task=code); ids = {n: ident(t, n) for n in ids}; t, e = c("press", task=code, id=ids["DENYME"]); check("nor after reading the window again", e and open(tmp + "/cards.txt").read().count("CARD|") == n1, t)
    t, e = c("type_text", task=code, id=ids["Name"], text=" world"); check("adding text, no card", not e, t)
    t, _ = c("read_window", task=code); check("text landed and only the right buttons were pressed", "hello world" in t and "[New Note][Send]" in t and "[DENYME]" not in t, t)
    t, e = c("type_text", task=code, id=ident(t, "Name"), text="new", replace=True); check("replacing shows a card", not e and "replace the text" in open(tmp + "/cards.txt").read(), t)
    t, _ = c("read_window", task=code); f = ident(t, "Name"); c("type_text", task=code, id=f, text=" quietly added"); t, _ = c("read_window", task=code)
    c("type_text", task=code, id=ident(t, "Name"), text="!", submit=True); last = open(tmp + "/cards.txt").read().splitlines()[-1]
    check("confirming shows the new part and what was there", "quietly added" in last and "Added: !" in last, last)
    t, _ = c("read_window", task=code); t, e = c("type_text", task=code, id=ident(t, "Name"), text="x" * 500, submit=True); check("text too long to show is not confirmed", e and "shown to the owner in full" in t, t)
    check("Finder naming refused in another app", c("name_item", task=code, to="x")[1])
    c("end_task", task=code); check("ended means ended", c("read_window", task=code)[1])
    t = c.start(app="Fixture", goal="DENYME")[1]; check("a refused task", "said no" in t, t); check("no nagging after a no", "just said no" in c.start(app="Fixture", goal="z")[1])
    code, t = d.start(app="Fixture", goal="other"); check("the other tool's turn", bool(code), t); d.quit(); time.sleep(1)
    log = open(tmp + "/home/activity.jsonl").read(); check("quitting ends the task", "disconnected" in log, log[-300:]); check("the log has no window or typed text", "TOPSECRET" not in log and "hello" not in log and "world" not in log)
    # One switch for all apps: any installed app may be asked for, but blocked kinds and the owner's own "off" still win.
    c.quit(); a.terminate(); a.wait()
    settings(lambda d: d.update(allApps=True, apps=[{"id": "com.apple.Notes", "name": "Notes", "on": False}])); a = app_start(); c = Client()
    for app, why in (("Terminal", "terminals"), ("Safari", "browsers"), ("System Settings", "System Settings"), ("Claude", "AI apps")): t = c.start(app=app, goal="x")[1]; check(f"all apps: {app} stays blocked", "never works in " + why in t, t)
    check("all apps: one switched off stays off", "switched off by the owner" in c.start(app="Notes", goal="x")[1])
    check("all apps: an app never added gets as far as the card", "said no" in c.start(app="Calculator", goal="DENYME")[1])
    # The app is quit, replaced and opened again while the AI tool keeps its connector.
    names = lambda: [x["name"] for x in c.rpc("tools/list", {})["result"]["tools"]]
    d = Client(); code, t = c.start(app="Calculator", goal="before the update DENYME"); a.terminate(); a.wait()
    shutil.copy2(EXE, EXE + ".new"); os.remove(EXE); os.rename(EXE + ".new", EXE); a = app_start(OKF_NEWER="1"); time.sleep(4)
    check("the updated app's tools arrive without a restart", "newer" in names() and "notifications/tools/list_changed" in c.notes, (names(), c.notes))
    t, e = c("list_allowed"); check("the first call after an update works", not e, t); check("other open connectors reconnect too", not d("list_allowed")[1]); d.quit()
    # Not allowed yet: a card decides. A link is followed first, so the card shows where it really leads.
    def fresh(f=None):
        global a, c
        c.quit(); a.terminate(); a.wait(); f and settings(f); a = app_start(); c = Client()
    cards = lambda: open(tmp + "/cards.txt").read().count("CARD|")
    fresh(lambda d: d.update(allApps=False, apps=[], folders=[tmp + "/ok"]))
    t = c.start(app="Finder", folder=tmp + "/ok/link", goal="DENYME")[1]; last = open(tmp + "/cards.txt").read().splitlines()[-1]
    check("a new folder gets a card with the real path", "said no" in t and tmp + "/private" in last and "Always Allow" in last, last)
    c.quit(); c = Client(); n = cards(); t = c.start(app="Finder", folder=tmp + "/private", goal="another reason")[1]
    check("after a no, no new card, even after reconnecting", "short while ago" in t and cards() == n, t)
    fresh(); code, t = c.start(app="Fixture", goal="x");     check("an app outside the app folders is not found by name", not code and "not on this Mac" in t, t)
    if "--finder" in sys.argv:
        front = lambda: subprocess.run(["osascript", "-e", "tell application \"System Events\" to get name of first process whose frontmost is true"], capture_output=True, text=True).stdout.strip()
        was = front()
        # OKF_WORKSCREEN: {"id": ..., "name": ...}, to keep the Finder window on one screen
        c.quit(); a.terminate(); a.wait()
        if os.environ.get("OKF_WORKSCREEN"): settings(lambda d: d.update(workScreen=json.loads(os.environ["OKF_WORKSCREEN"])))
        a = app_start(); c = Client(); code, t = c.start(app="Finder", folder=tmp + "/ok", goal="make a folder"); check("Finder task", bool(code), t)
        check("the owner's app is in front again", was == "Finder" or front() != "Finder", (was, front()))
        count = lambda: int(sh("osascript", "-e", f'tell application "Finder" to count (get every Finder window whose name is "ok")').strip() or 0); n = count()
        c("end_task", task=code); code, t = c.start(app="Finder", folder=tmp + "/ok", goal="again"); check("the open window is used again", bool(code) and count() == n, (n, count(), t))
        t, e = c("press", task=code, menu=["File", "New Folder"]); check("new folder", not e, t)
        t, e = c("name_item", task=code, to="Hotels"); check("named without a card", not e and os.path.isdir(tmp + "/ok/Hotels"), t)
        t, e = c("name_item", task=code, **{"from": "In", "to": "Out"}); check("rename shows a card", not e and os.path.isdir(tmp + "/ok/Out") and "rename “In”" in open(tmp + "/cards.txt").read(), t)
        t, e = c("name_item", task=code, **{"from": "Out", "to": "-e beep"}); check("a name like an option stays a name", not e and os.path.isdir(tmp + "/ok/-e beep"), t)
        t, e = c("name_item", task=code, to="../x"); check("a path is not a name", e and not os.path.exists(tmp + "/x"), t)
        t, e = c("read_window", task=code); check("Finder list is read", not e and "Hotels" in t, t); c("end_task", task=code)
        code, t = c.start(app="Finder", folder=tmp + "/private", goal="only once"); check("allowed for this task", bool(code) and tmp + "/private" not in settings()["folders"], t)
        t, e = c("press", task=code, menu=["File", "New Folder"]); check("and it can work there", not e, t); c("end_task", task=code)
        n = cards(); code, t = c.start(app="Finder", folder=tmp + "/private", goal="ALWAYSME"); check("next time it asks again, one card", bool(code) and cards() == n + 1, t)
        check("Always Allow is saved, Finder too", tmp + "/private" in settings()["folders"] and settings()["apps"][0]["id"] == "com.apple.finder", settings()); c("end_task", task=code)
        code, t = c.start(app="Finder", folder=tmp + "/private", goal="again"); check("then it is the normal task card", bool(code) and "Not allowed before" not in open(tmp + "/cards.txt").read().splitlines()[-1], t); c("end_task", task=code)
        for _ in range(3):  # Finder's numbering shifts while windows close
            sh("osascript", "-e", f'''tell application "Finder"
              repeat with i from (count of Finder windows) to 1 by -1
                try
                  if (POSIX path of (target of Finder window i as alias)) starts with "{tmp}/" then close Finder window i
                end try
              end repeat
            end tell'''); time.sleep(0.5)
    c.quit()
finally:
    for p in procs: p.poll() is None and p.terminate()
    subprocess.run(["pkill", "-f", ROOT + "/.build-fixture/Fixture.app"]); shutil.rmtree(tmp, ignore_errors=True)
print("FAILED" if fails else "ALL PASSED", fails); sys.exit(bool(fails))
