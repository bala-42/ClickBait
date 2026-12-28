# Units: a converter in Toolbox

Status: approved by the user and built, 2026-12-28 (saved rates work offline; a date over a week old stands out).

## Why
Convert a measurement or a currency without opening a browser, on a page worth looking at. After Notch Pocket's Units (the user's video, `units.webm`), in Deckhand's own look.

## Decided by the user (2026-12-28)
- Units takes Stopwatch's place under **Desk**. The stopwatch stays as a tab on the Timer page.
- The machine is drawn natively, with Hairline's (github.com/lucasmarkes/hairline, MIT) isometric maths and key springs moved to Swift.

## Approaches
1. **Redraw natively (picked):** fits the paper, the card motion and Reduce Motion; a little more work.
2. Hairline itself in a web view: closest to the original, but starts a browser engine for one drawing.
3. Plain pills, no machine: quickest, but loses what makes it memorable.

## The page
```
←  Units
╭───────────────────╮  from  km  ▾    ⇄    to  ft  ▾
│   = 16,404.2 ft   │  5 km to ft          16,404.2
│ [len][kg][°c][vol]│
│ [spd][gb][hr][fx] │  also equals
╰───────────────────╯  mm · cm · m · in · yd · mi
try "5 ft to cm", "$20 in eur" or "12*3 kg"   ↵ copy
```
- **Machine (left):** thin dark lines on the card's paper, eight keys and a small screen with the answer. The chosen key stays down in Toolbox's salmon coral. A key sinks under the pointer, its neighbours a little. Reduce Motion: no springs.
- **Typing (right):** one field, wide enough for a whole phrase. It takes a number, a sum (`12*3 kg`), or a phrase with "to", "in" or "as"; a unit it recognises picks the key and both units.
- **Also equals:** up to six other units of the same kind.
- **Copy:** Return copies the main answer; a click on any answer copies that one. "copied to Clipboard" shows by the companion.
- **Keys:** a click on the machine, the kind menu, or ⌘1–⌘8. Plain 1–8 only while the field isn't being typed in.
- **Sound:** a soft click for each key, silenced by the mute button.
- **Note:** Units gets a brush-pen drawing and a lined page like Toolbox's other tools.

## Kinds
Length, weight, temperature, volume, speed, data, time, currency. Numbers follow the Mac's region. Gallons, pints and cups say US or UK. Data offers both MB (1,000) and MiB (1,024).

## Currency
- The free source Deckhand already uses (Frankfurter, central bank reference rates): 30 currencies, no UAE dirham.
- One request fetches the whole table, so neither the amount nor the currencies you look at are sent.
- Fetched only with Internet Mode on, when the currency key is chosen and the saved table isn't from today. Saved on this Mac.
- Offline: the saved table with its date. With none saved, a line says so beside a "turn on Internet Mode" button; only that click turns it on.

## Not in this version
Saved favourites, history, crypto, and units outside the eight kinds. Lookup keeps answering conversions as it does now.

## For the builder
- In `ClickBaitCore`, tested: reading what's typed, sums (own small parser, never `NSExpression` on typed text), conversions from exact factors (Foundation's `Measurement` rounds some), the rates table and the isometric maths. Bad input or division by zero shows no answer, never a crash.
- In the app: the page, the machine, `ToolCard.units` in place of `.stopwatch` (`NotchTimer.Mode.stopwatch` stays), its note and sketch.
- Update `docs/features/notch.md`, the Frankfurter lines in the project's privacy rules, and `THIRD_PARTY_NOTICES.md` with Hairline's MIT notice.
- Checks: Core tests for each kind, phrases, sums and offline rates; test pictures of the page and note; the full app suite.

## Calls made for the user to check
The whole-table fetch, MB beside MiB, US/UK volumes, the click sound, and number keys pausing while typing.
