# Snips (red)

Circling and snipping (hold ⌥⌘). Part of the project rules (see `CLAUDE.md`).

#### Snips (phase C)
Hold ⌥⌘ for 0.4 s to arm (companion turns red, trackpad tick); only then a transparent layer covers every screen (below the companion, which turns Strawberry Red). Moving traces a red line; click-drag draws a box (the click never reaches the app). Release decides (`SnipTracker`): a box ≥ 12 pt or a trace ≥ 60 pt long is a snip, anything else is a tap → explain highlighted text. The screenshot is cropped around the region (`SnipLayout`) with the shape drawn in red (`SnipRenderer`), sent with `AskRequest.snip`, answered in a chat bubble like an explanation (no pointers, no speech). Failsafe: the layer cancels itself if ⌥⌘ is no longer held or after 60 s. Trade-off: ⌥⌘-click/drag in other apps (e.g. Finder alias drag) is captured while the chord is held.

The companion stays red and spins until the explanation is in (`onSnipAnswering`), then goes back to blue; slow ones finish in the dock, whose card offers "tell me more".

**No parts tour (user's ask, 2027-01-02: "remove parts and picture tours").** Until then a snip's answer also listed the named parts of an unlabelled picture and the red companion flew round them, each place a guess ("~ name"; about two in three right at best with the local models). It went whole: finding and numbering the things in the picture, the second look for parts, "show me the parts" on a done card, the benchmark, and the one lookup nobody asked for (a snip's subject sent to Wikipedia while Internet Mode was on). A snip now sends nothing out. The measurements are in git before this date. `PartOutline` stays: a walkthrough's wide menu items are pointed at from their end with it. `CoordinateScrubber` stays: a small model still writes positions into its words.
