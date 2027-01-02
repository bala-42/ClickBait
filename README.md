# Deckhand

**A free, private AI companion for your Mac.** It lives in the notch and next to your cursor, and it runs on your own machine.

![Deckhand open on Toolbox, with the other cards fanned out on either side](docs/images/toolbox.png)

Hold **Control+Option**, ask out loud and let go. Deckhand looks at your screen, answers, and **points at exactly what to click**. Rest the pointer on the notch and a deck of cards opens: your day, your music, your files, a private chat and 24 small tools.

- **Private.** Answers come from a local model through [Ollama](https://ollama.com), and speech is recognised on your Mac. No account, no telemetry, and Deckhand has no server. [What can go online](#privacy)
- **Free, for good.** Open source, with nothing to pay for. Once the models are downloaded, it works offline.
- **Honest about speed.** Pointing at a button it can name is near-instant. Anything the model has to look at and think about takes several seconds.

> **Status:** in active development, with no release yet, so for now you [build it yourself](#install). The code still uses the project's first name, **ClickBait**: that's what the repository, the Xcode scheme and the built app file are called.

## The cards

Rest the pointer on the notch until the circle fills, or click it. On a screen without a notch, use the same spot at the top centre. Swipe sideways to move between cards.

| Card | What's on it |
|---|---|
| **Toolbox** | 24 tools in four groups (below) |
| **Playback** | What's playing in Music, Spotify or a YouTube tab, with its controls and volume |
| **Inventory** | A shelf for up to 10 files, AirDrop, and a notepad |
| **Home** | The time, a month calendar, today's events, reminders and public holidays |
| **Lookup** | A chat with the local model, and search across your Mac. Type `/` for skills like `/likeiam5` and `/socrates`, or make your own with `/createaskill`, which asks a few questions and shows a real example before you keep it |
| **Studio** | A camera mirror, and a teleprompter that scrolls as you speak |
| **Manager** | How your Mac is doing, what fills its storage, one window to keep an eye on, and keep-awake |

Longer jobs get a card of their own while they run, so you can carry on working.

### Toolbox

Each group opens into six paper notes. Point at one to see what it does, and click to use it.

![Toolbox's six Capture notes, one with its yellow page of steps showing](docs/images/toolbox-notes.png)

| Group | Tools |
|---|---|
| **Capture** | Screenshot, record screen, copy text from anything on screen, mark up, QR code, pick a colour |
| **Desk** | Clipboard history, a notepad with pages, AI agents, clocks (timer, pomodoro and stopwatch), unit and currency converter, scientific calculator that prints on paper |
| **Controls** | Displays (each screen's brightness, a monitor's input, Night Shift, True Tone), volume, mute mic, switches, windows, devices & Wi-Fi |
| **Upkeep** | Undo, quit apps, cleaning mode, uninstall an app, cleaner, ports |

**Windows** snaps the front window into halves, thirds, quarters or sixths, on any screen:

<img src="docs/images/windows.png" width="560" alt="The Windows tool, choosing the top middle sixth of a screen">

### Lookup

Ask anything, drop in a file or picture, or type "find…" to search your Mac. The answers are written on your Mac. Tick **Think harder** for maths, logic or planning. Under a fact it answered offline, it offers to turn on Internet Mode and look it up. A small globe under a looked-up answer lists the pages it came from.

![A Lookup chat answering with a Swift code block](docs/images/lookup.png)

### Inventory

Drop files on the shelf now and drag them out later, or send them by AirDrop. Clearing the shelf never deletes your files.

![Inventory, with files on the shelf beside a lined notepad](docs/images/inventory.png)

## Shake to drop

Shake while you drag something, and a ring of actions opens round the pointer: ask about it, keep it on the shelf, AirDrop, copy, move, zip, shrink, convert or copy its text. Only the actions that suit what you're holding appear. Let go outside the ring and nothing happens.

<img src="docs/images/drop-ring.png" width="380" alt="The drop ring, moving a file to Documents, shown over a white and a black background">

## By your cursor

| Do this | Deckhand |
|---|---|
| Hold **⌃⌥**, ask, let go | Answers, points at what to click, or offers a walkthrough |
| Tap **⌥⌘** with text highlighted | Explains it in plain words |
| Hold **⌥⌘** and circle or box something | Explains what you circled |
| Double-tap **⌥⌘** | Turns the companion into a new chat to type into; again, and it folds back |
| Hold **fn+⌃** and speak | Types what you say where you're typing, or writes it for you if you ask ("reply to this email") |
| Hold **⌃⇧**, move to an app, let go | Opens your own ring of apps, files, folders and links, with folders of more inside. Tap ⌃⇧ and it stays for a click (can be turned off) |
| Press **⌘⇥** | Switches between windows, not just apps (can be turned off) |
| Point at a Dock app, a folder or a file and hold **⌘** | Shows its windows, its files or its content, in the Dock, Finder and on the desktop (can be turned off) |
| Press **Esc** | Stops whatever it's doing |

The small triangle by your cursor changes colour with what it's doing: blue when idle or pointing, orange while it listens and thinks, green for actions on your Mac, red for snips, lavender for walkthroughs.

- **Walkthroughs.** Ask "how do I clear my Safari history?" and it flies to each step on your own screen. It only points; you do the clicking.
- **Actions.** Open and quit apps, change the volume, make notes and reminders, run your Shortcuts, and zip, convert, shrink, rename or move files. It never overwrites a file, and risky actions ask first.

## Install

You need:

- An Apple silicon Mac on macOS 15 or later. 16 GB of memory is recommended; 8 GB runs a smaller model.
- About 15 GB of free space for the models.
- [Ollama](https://ollama.com/download), Xcode 27 or later, and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

### 1. Get the models

```sh
ollama pull gemma4:e4b-mlx     # the default. With 8 GB of memory, use gemma4:e2b instead
ollama pull nomic-embed-text   # for searching your Mac
ollama pull qwen3.5:9b         # optional: better at saying what's in a picture
```

You can change the model in **Settings → AI model**.

### 2. Build it

```sh
git clone https://github.com/bala-42/ClickBait.git
cd ClickBait

# Without an Apple certificate, macOS closes the app as it opens unless you do this first:
printf 'ENABLE_HARDENED_RUNTIME = NO\nOTHER_CODE_SIGN_FLAGS =\n' > Config/Local.xcconfig

xcodebuild -downloadComponent MetalToolchain   # once; Xcode ships it separately
xcodegen generate
xcodebuild -scheme ClickBait -configuration Debug -destination 'platform=macOS' \
  -derivedDataPath build/DerivedData -skipPackagePluginValidation -skipMacroValidation build
open build/DerivedData/Build/Products/Debug/ClickBait.app
```

### 3. First launch

Deckhand asks for three permissions:

| Permission | Why |
|---|---|
| Microphone | To hear your question while you hold the keys |
| Screen Recording | To see the screen you're asking about |
| Accessibility | To notice the shortcuts and aim at real buttons |

Others, such as Calendar and Camera, are only needed for the features that use them. All of them are listed in **Settings → Permissions**.

It also offers a speech model: Parakeet with Whisper Large Turbo, about 1.3 GB. Smaller ones are in Settings. It downloads only when you click, or you can import one from a file with no internet.

> **Permissions forgotten after a rebuild?** macOS does that to apps built without a certificate. With a free Apple Development certificate they last: copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig`, set `DEVELOPMENT_TEAM`, and run `xcodegen generate` again.

## Privacy

Your questions, screenshots, voice and chats are handled on your Mac. Deckhand goes online only for:

- **Models**, when you click download.
- **Cover art**, for a song or video that's playing.
- **Something you drag in from a web page**, to fetch that file.
- **Internet Mode**, which is off every time Deckhand starts. You turn it on, from the menu bar or a button under an answer. While it's on and you ask for a fact, news or documentation, or tell it to look something up, it sends short search words, never your screen or voice, to free sources that need no account, and reads the pages it finds: Wikipedia, Wiktionary, Mwmbl (open web search), Stack Overflow, MDN, Apple's developer docs, Open Library (books), Europe PMC (health and science papers), endoflife.date and GitHub (software versions), Open-Meteo (weather) and Frankfurter (exchange rates). Each is asked only when the question suits it.
- **Gemini**, only if you add your own key and switch it on, and only with Internet Mode. Google then gets the search words and the web excerpts to write the answer from, never your screen or chats.

On your own network, other Macs running Deckhand can see yours by name and offer to send it files. Nothing arrives unless you accept.

Password managers are blocked from capture by default, and you can add other apps. **Settings → Privacy → Uninstall** removes Deckhand's data and permissions.

## Development

```sh
swift test --package-path ClickBaitCore   # core tests
xcodebuild -scheme ClickBait -destination 'platform=macOS' test \
  -only-testing:ClickBaitTests TEST_COPY=.tests   # app tests, with their own ID so they leave your permissions alone
```

```
ClickBait/        the Mac app (AppKit and SwiftUI)
ClickBaitCore/    logic with no Mac interface code: models, parsing, geometry
ClickBaitTests/   app tests, which also draw every card
docs/features/    how each feature works, and why
project.yml       the XcodeGen project; edit this, not the .xcodeproj
```

## License

[GNU AGPL v3.0](LICENSE). Versions before 21 October 2026 were under Apache 2.0. Third-party code, sounds and their licences are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
