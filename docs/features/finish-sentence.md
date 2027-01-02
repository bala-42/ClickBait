# Finish my sentence

The next few words, in grey at the caret, in any app. Part of the project rules (see `CLAUDE.md`). Design:
`docs/superpowers/specs/2026-12-31-finish-my-sentence-design.md` (the idea is Cotypist's; written from scratch, user's rule).

**How it goes (user's ask, 2026-12-31).** `SentenceFinisher` hears each key from `InputInterceptor` (`onTyped`). 150 ms after
the last one it reads the caret (`AXInspector.typingSpot`, off the main thread: up to 1,300 characters before it, its place, the
field's font), asks the model Deckhand already keeps loaded (`OllamaProvider.complete`), and shows the words on a click-through
panel (`WindowLayers.guidance`). `SentenceCompletion` (Core, tested) holds the rules: whole words, one line, to the end of the
sentence, only what fits before the field's edge.

**Keys.** ⇥ takes a word; → takes them all (user's report, 2027-01-01: on a small keyboard the key above ⇥ is Esc), and so does
the key above ⇥ where it's ` or, on European keyboards, §; Esc hides them; typing on keeps what
still fits; a click, a scroll, a shortcut or another app puts them away. The keys are taken only while words show, otherwise the
app gets them. Words go in as typed characters (`CGEvent`, after our own tap), so the clipboard is left alone. With dictation,
this is where Deckhand types for you, and only at your key.

**Browsers.** Chrome and its kin give a page's text, but no letter's place unless something asked for "text metrics" (user's report,
2027-01-01: silent in Gmail; setting `AXEnhancedUserInterface` didn't bring it). They do give each piece of text's box, so `AXInspector.place`
goes by that: a single line's words go at the box's end; under wrapped text, whose last line's end isn't known, they go on a dark strip just
below the paragraph. A plain `<textarea>` may give no box of its own and stay silent. Why a pause got nothing is logged ("Finish:
nothing to go on (…)"), never what's in the field.

**Where.** Text areas only, at the end of a line with two words or more on it. Never: password fields, blocked apps, code editors
and terminals (`Dictation.Style.code`), Deckhand's own fields, keyboards that compose words (Chinese, Japanese), while Deckhand is
busy or answering. Off until switched on in Settings ▸ General; "On battery too" and "Keep it off in these apps" are there (it was "Not in these apps", read as the apps to use it in).

**What it goes by (user's ask, 2026-12-31).** The text before the caret, and before that the window's text around the field
(`AXInspector.textAroundField`: up to 900 characters nearest the field, read once a field and again every 3 minutes, off the main
thread, used from the next pause on; only after 1.5 s without a key, 8 ms between pieces, and stopped by the next key: an app answers on
the thread it draws typing with, and in WhatsApp each message sent starts a new field, user's report, 2027-01-02) and, with "Remember how I write" on, up to 600 characters of what the user wrote before
(`SentenceCompletion.prompt`). "Hi Priya, great, I will book the" gave "meeting with you." alone and "Merlion room and send out
invites" with both; the first words in a field take about 0.4 s longer, the rest don't (Ollama keeps the part that stays the same).

**Remember how I write (user's ask, 2026-12-31: hold on to it, as Cotypist and TypeWhisper do).** Off until switched on in
Settings ▸ General. `WritingMemory` (Core, tested) and `WritingStore` (app): what the user dictates, and what they type while this
feature is on; only their own words, never what was already in the field, what was pasted (the text may only grow by the keys
pressed), someone else's text or what Deckhand wrote for them.
Kept after 8 s without a key or on going to another field: 25 characters or more, 400 texts, 90 days, nothing `Memory.looksSecret`
flags, no blocked apps, and typing in code editors and terminals isn't kept. Used for these words, for the tone of what fn+⌃
writes, and for spelling names. One file, `writing.json` in Deckhand's folder, readable by this account only but not encrypted:
a key in the Keychain would ask for the password at every new build until there's a signing certificate. Settings shows every text,
deletes one or all; Uninstall takes it too.

**Privacy.** No screenshot, and nothing kept but the above; only the time an answer took is logged.

**Measured (qwen3.5:9b, M4 Pro).** 0.14–0.4 s an answer. The bare text is sent, not a chat: asked as a chat, both models answered
most sentences with nothing. Gemma needs its `<bos>` first or it repeats itself. No second model: two loaded pushed this Mac into
swapping. If the model isn't loaded, that pause gets no words and the model is loaded on the side.
