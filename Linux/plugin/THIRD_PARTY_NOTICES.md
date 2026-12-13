# Third-party notices

## ascii-diorama

The ASCII FX glow looks (glow/glow.frag modes 25 to 34) adapt techniques from
ascii-diorama, https://github.com/JDhruv14/ascii-diorama (commit 3d3278a):
edge-direction glyphs, the grass rule and colour grading constants. None of its
assets are included. The Glow Lab page on Softly's site (https://denonmaryland.github.io/softly/glow-lab/)
carries the same shader modes and the same notice.

```
MIT License

Copyright (c) 2026 JDhruv14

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

## Instrument Serif

fonts/InstrumentSerif-Regular.ttf, used for look names in the settings panel.
Copyright 2022 The Instrument Serif Project Authors, SIL Open Font License 1.1;
the full license is in fonts/InstrumentSerif-OFL.txt.

## Programs Softly runs but does not include

Nothing from these is bundled; they are named here because Softly starts them.

- `pw-record`, part of PipeWire (https://pipewire.org, MIT). Run by
  `bin/softly-glow-watch` only while the glow follows a Superwhisper
  recording: it opens the microphone a second time and writes raw sound to a
  pipe, which the helper reduces to a loudness number in memory. No audio is
  written to a file, kept or sent. The README's "A second microphone stream"
  section says when this happens and how to avoid it.
- Superwhisper's local control socket is asked whether it is recording; only
  that answer is read.

## T3 Code

The Instant model's speech pipeline (speech/softly-speech.mjs) follows T3 Code's
native speech worker, https://github.com/pingdotgg/t3code (commit 4686cc9c):
Silero-gated streaming into Parakeet, the replay without Silero when it fails,
the offline fallback and its split on over-long input, the kernel warm-up and
the filler-word list. speech/speechAudio.mjs is its apps/server/src/speech/audio.ts
with the TypeScript types removed and the logic unchanged. speech/cleanup/*.mjs
is its apps/server/src/speech/cleanup (tokenizer, CRF and decode, number and
code formatting, safety checks, the ONNX worker) with the types removed and
effect/Schema replaced by plain checks of the same rules, marked SOFTLY.

```
MIT License

Copyright (c) 2026 T3 Tools Inc.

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

## transcribe.cpp

The engine Instant runs, installed by npm into ~/.local/share/softly/speech
(not shipped with the plugin): https://github.com/handy-computer/transcribe.cpp,
MIT. Its native package carries its own notices for ggml, miniz and Silero VAD.

## Hex cleanup tagger

The cleanup pass after transcription runs Hex's cleanup tagger 3,
https://github.com/anomalyco/hex (release model-cleanup-tagger-3), whose
decoding T3 Code's code follows. Hex is MIT, Copyright (c) 2026 Christopher
Langton (the same terms as above). The model, fine-tuned from ModernBERT-base,
is Apache-2.0; it is downloaded, checked by SHA-256, into
~/.local/share/softly/models/cleanup-tagger-3, not shipped with the plugin.
It runs on ONNX Runtime (onnxruntime-node, MIT, installed by npm next to
transcribe.cpp).

## Models

Downloaded on first use of Instant into ~/.local/share/softly/models, pinned by
revision and SHA-256, not shipped with the plugin:

- parakeet-unified-en-0.6b-Q8_0.gguf, https://huggingface.co/handy-computer/parakeet-unified-en-0.6b-gguf,
  converted from NVIDIA's Parakeet; CC BY 4.0.
- silero-vad-v6.2-F32.gguf, https://huggingface.co/handy-computer/silero-vad-v6.2-gguf,
  converted from Silero VAD; MIT.
