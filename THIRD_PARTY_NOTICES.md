# Third-party notices (Softly for Mac)

Softly for Omarchy lists its own in Linux/plugin/THIRD_PARTY_NOTICES.md.

## T3 Code

Instant's streaming gate (Sources/DictationCore/SpeechGate.swift) follows T3
Code's speech worker, and its cleanup pass runs T3 Code's cleanup code
(apps/server/src/speech/cleanup, commit 4686cc9c), ported in
Linux/plugin/speech/cleanup and bundled into Resources/Cleanup/cleanup.js:
https://github.com/pingdotgg/t3code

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

## Hex

The cleanup model's store, archive unpacking and config
(Sources/Softly/Cleanup), and the Core ML call in T3Cleanup.swift, are from
Hex, https://github.com/anomalyco/hex:

```
MIT License

Copyright (c) 2026 Christopher Langton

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

Instant's engine: TranscribeCpp.xcframework v0.6.0 and its Swift wrapper
(Sources/TranscribeCpp), https://github.com/handy-computer/transcribe.cpp:

```
MIT License

Copyright (c) 2026 The transcribe.cpp authors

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

## Also used

- whisper.cpp (MIT), https://github.com/ggml-org/whisper.cpp, for Fast, Balanced and Accurate.
- FluidAudio (Apache-2.0), https://github.com/FluidInference/FluidAudio, for Parakeet.
- Pausing Now Playing from /usr/bin/perl follows mediaremote-adapter's
  approach, https://github.com/ungive/mediaremote-adapter; no code is copied.

## Models

Downloaded when picked, checked by SHA-256, kept in
~/Library/Application Support/Softly/Models, not shipped with the app:

- Parakeet Unified English 0.6B (gguf, handy-computer), from NVIDIA's Parakeet; CC BY 4.0.
- Silero VAD v6.2 (gguf, handy-computer); MIT.
- Hex cleanup tagger 3 (Core ML), fine-tuned from ModernBERT-base; Apache-2.0.
- Whisper models (ggerganov/whisper.cpp on Hugging Face); MIT. Parakeet TDT v3; CC BY 4.0.
