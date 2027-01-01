# Finish my sentence

Approved in conversation, 2026-12-31. The idea comes from Cotypist; designed and written from scratch here.

**Why:** Deckhand should help while you write, not only when asked.

**What:** pause while typing in a text area and the next few words appear in grey at the caret. ⇥ takes the next word,
→ (or the key above ⇥) takes them all, Esc hides them, typing on keeps what still fits. Works in any app that tells
Accessibility where the caret is.

**Rules**
- Off until switched on in Settings; can pause on battery; can be off per app.
- Never in password fields, blocked apps, code editors, terminals or Deckhand's own fields.
- Only at the end of a line, in a text area (a form's one-line fields keep their ⇥).
- Reads up to 1,200 characters before the caret. Nothing is saved or logged, no screenshot, no network but Ollama here.

**Approaches**
1. The model Deckhand already keeps loaded, continuing the text as is (chosen): no extra memory, 0.14–0.4 s on qwen3.5:9b.
2. Gemma beside it (0.09–0.15 s): a second 9.5 GB model on a 24 GB Mac pushed it into swapping before (`OllamaProvider`).
3. A chat instruction ("continue this"): answered with nothing for most sentences when tried.

**Not now:** mid-line completion, typo fixes, emoji, learning from what you write.

**Build order:** `SentenceCompletion` in Core with its tests; `OllamaProvider.complete`; `AXInspector.typingSpot`;
`SentenceFinisher` (panel, timing, keys) with a hosted test; the interceptor's keys; Settings; `docs/features/finish-sentence.md`.
