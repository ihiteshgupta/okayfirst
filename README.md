<p align="center"><img src="assets/icon.svg" width="128" alt="OkayFirst icon: a window with a green tick"></p>

<h1 align="center">OkayFirst</h1>

<p align="center"><strong>AI works in your apps. Your okay comes first.</strong></p>

<p align="center"><img src="assets/card.png" width="310" alt="A card asking: Let Claude work in the Finder folder Trip? Buttons: Don't Allow, Allow This Task, Always Allow"></p>

Let an AI tool work in **one window you approve, for one task**. OkayFirst holds the approval itself, so the rules are the same for every AI tool.

Works with any tool that can run a local MCP server. Text only: no screenshots, no mouse control, no network.

## How it works

1. An AI tool asks to work in a window. A small card shows who, where and what for.
2. You allow the task. Everyday steps then run without more questions.
3. Risky steps (send, delete, pay, replace, rename, or any button it doesn't know) show a card each time. No answer means no.
4. Stop at any time from the hand in the menu bar.

<img src="assets/window.png" width="880" alt="The Now page: which AI tool is working, in which folder, its steps, and a Stop button">

## Install

Needs macOS 14 or later. Built for Apple silicon and Intel; it has only been tried on Apple silicon so far.

1. Download `OkayFirst-<version>.dmg` from **Releases**, open it, and drag OkayFirst onto Applications.
2. Open OkayFirst from Applications. macOS blocks it the first time, because this early version is not notarised by Apple. Go to System Settings > Privacy & Security and choose **Open Anyway**. If you'd rather not, build it yourself.

Or build it yourself, with Xcode 26 or later:

```bash
./scripts/build-app.sh
```

The app is then in `build/OkayFirst.app`.

## Set up

1. Open OkayFirst and turn on Accessibility in **Setup**.
2. In **Apps & Folders**, turn on **Allow all apps** once, or choose apps one by one. This is optional: a task in an app or folder that is not allowed yet shows a card where you can allow it for that task, or always.
3. In **AI Tools**, press Connect, or copy the setup text into your tool. A tool stays off until you switch it on.

## Tools offered over MCP

`list_allowed`, `start_task`, `read_window`, `press`, `type_text`, `name_item`, `end_task`

## What it does not protect against

- **It is not a sandbox.** An AI tool that also has a terminal or full computer control can act outside OkayFirst, or change its settings file.
- **The window's text goes to the AI tool** while a task runs, and so to that tool's provider.
- Tools that run through a shared program such as `node` or `python` are recognised by that program, not by the script.
- An update from Releases may need Accessibility turned on again, until the app is signed with an Apple developer certificate.
- "Safe" buttons are a short list of English names. Anything else asks.

## Tests

```bash
swift test
```

```bash
python3 Tests/live/live.py
```

The live test uses a separate build that answers its own cards, and a dummy window. The terminal needs Accessibility.

## Contributing

Issues and pull requests are welcome. Please keep the approval rules strict: a change that lets something run without a card needs a test and a reason. For security problems, see [SECURITY.md](SECURITY.md).

## Licence

[MIT](LICENSE)
