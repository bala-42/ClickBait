# Third-party notices

## Sentient OS

Parts of ClickBait's notch window, hotkey handling and permission guide are adapted from Sentient OS (https://github.com/Sentient-OS-Labs/sentient-os, commit 16e871a), licensed under the GNU Affero General Public License v3.0 (the same licence as ClickBait; full text in [LICENSE](LICENSE)). Copyright (c) Sentient OS Labs and the Sentient OS contributors. Adapted code is marked "adapted from Sentient OS" where it appears and was modified by the ClickBait contributors from 2026-10-21.

## PermissionFlow

ClickBait's permission guide (`PermissionGuide`, `SettingsWindowTracker`) is adapted, through Sentient OS, from PermissionFlow (https://github.com/jaywcjlove/PermissionFlow).

```
MIT License

Copyright (c) 2026 小弟调调

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## Notch panel look

ClickBait's notch panel adapts a palette, cards, header tabs, player controls, sizes and motion from MIT-licensed code by Louis Raillé.

```
MIT License

Copyright (c) 2026 Louis Raillé

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

```

## Vorssaint

`ClickBait/Agents/agent-prices.json` is Vorssaint's list of the providers' published API prices
(https://github.com/vorssaint/vorssaint-utils, `Resources/agent-prices.json`, updated 2026-10-30),
copied unchanged. Vorssaint is © 2026 Vorssaint, licensed under the GNU General Public License,
version 3 or later; ClickBait is AGPL-3.0, which GPL-3.0 code may be combined with. ClickBait's
AI Agents page, notch bubbles, gallery, timer and Claude Code / Codex usage reading follow
Vorssaint's design and approach (the `get_usage` control request, `codex app-server`'s
`account/read`, reading session logs for counters only), written anew for ClickBait.
The volume mixer follows Vorssaint's (a process tap per app, no driver), written anew for ClickBait.

## Veylit

Toolbox's Undo (`FileMoves`, `UndoHistory`) and Devices (`BluetoothDevices`) are adapted from Veylit (https://github.com/code-savan/veylit, commit 53af959), and changed: Undo is off until turned on and kept in memory only; devices are read only while their card is open.

```
MIT License

Copyright (c) 2026 Veylit contributors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## FluidAudio and Parakeet

Speech-to-text with Parakeet runs through FluidAudio (https://github.com/FluidInference/FluidAudio, 0.18.8), licensed under
the Apache License 2.0. The model, downloaded only when the user clicks Download, is FluidInference/parakeet-ultra-coreml: a
Core ML conversion of moondream/parakeet-ultra, itself trained from NVIDIA's parakeet-tdt-0.6b-v3 (CC BY 4.0,
https://creativecommons.org/licenses/by/4.0/).

## PocketTTS and the crew's voices

The crew speak with PocketTTS by Kyutai (https://huggingface.co/kyutai/pocket-tts), licensed under CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/), converted to Core ML by FluidInference and downloaded only when you click Download. The voice files in `ClickBait/Crew` were made with its voice encoder: fifteen from clips generated with Qwen3-TTS VoiceDesign (Alibaba Cloud, Apache License 2.0) out of written descriptions, and Imogen's from clips spoken by Kokoro's stock voice Isabella (`bf_isabella`, https://huggingface.co/hexgrad/Kokoro-82M, Apache License 2.0).

## Card, note and page sounds

`ClickBait/Sounds` holds recordings from Kenney's Casino Audio and RPG Audio packs (https://www.kenney.nl), public domain under
CC0 1.0 (https://creativecommons.org/publicdomain/zero/1.0/), trimmed, softened and mixed with a low tap made for Deckhand. The bubble sounds are made in Deckhand's own code.

## Typewriter sound

`ClickBait/Sounds/typewriter-1.wav` to `typewriter-4.wav` are cut from "WWS Typewriter" by Work With Sounds / Konrad Gutkowski
(https://commons.wikimedia.org/wiki/File:WWS_Typewriter.ogg), licensed CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/). Changed: four key strikes cut out, faded at the ends, made mono and equally loud.

## Keyboard sound

`ClickBait/Sounds/thock-1.wav` to `thock-5.wav`, `thock-big.wav` and `paper-feed.wav` are cut from "Keyboard Typing 8 (HHKB, Topre)" by grcekh
(https://freesound.org/people/grcekh/sounds/546165/), public domain under CC0 1.0. Changed: single keys cut out of its preview, slowed, deepened and made mono.

## Hairline

The isometric drawing maths and the way the keys sink in Units (`Isometric`, `UnitsMachine`, `CalculatorPage`, `KeyCap`, `FluxStopwatch`) are adapted from Hairline (https://github.com/lucasmarkes/hairline, commit 034f4bf), moved to Swift and changed by the ClickBait contributors from 2026-12-28.

```
MIT License

Copyright (c) 2026 Lucas Marques

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```
