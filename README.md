<p align="center">
  <img src="assets/tonic-logo.png" alt="Tonic Logo" width="128" />
</p>

<h1 align="center">Tonic</h1>

<p align="center">
  <strong>From-scratch Apache-2.0 speech synthesis (TTS), finite-grammar MFCC/DTW ASR, and Windows SAPI 5 (<code>sapi.dll</code>) engine in D (<code>-betterC</code>) for <a href="https://github.com/buntatoes/pisco">Pisco</a> and <a href="https://github.com/buntatoes/vodka">Vodka</a>.</strong>
</p>

<p align="center">
  <a href="LICENSE"><img alt="License: Apache-2.0" src="assets/badges/license-apache2.svg" /></a>
  <img alt="Frontend: SAPI 5" src="assets/badges/api-sapi5.svg" />
  <img alt="Status: Alpha" src="assets/badges/status-alpha.svg" />
</p>

> [!NOTE]
> **Developer's Note:** I am currently in college for Computer Science and learning programming, with an understanding of the core concepts behind low-level languages and other programming languages. I personally designed this project and bounced ideas off of AI (Google Gemini / Antigravity), which assisted in its development.

## Overview

Written in `@nogc nothrow` **`-betterC` D** (zero GC, zero Phobos runtime dependencies in target binaries) and orchestrated via `build.zig` (`ldc2` + `zig cc`):

- **TTS (`src/tonic/tts/`):** English G2P, 22050 Hz Klatt 3-formant synthesizer, SSML/SAPI prosody tags, and RIFF WAV output.
- **ASR (`src/tonic/asr/`):** 512-pt Radix-2 FFT, 26-band Mel / 13-dim MFCC, SRGS/SAPI XML & phrase-list parser, and Sakoe-Chiba banded DTW matcher.
- **SAPI 5 (`src/tonic/sapi/`):** Multi-arch PE `sapi.dll` (`x86_64`, `i386`, `aarch64`) implementing `IClassFactory` (all 5 CLSIDs), `ISpVoice` (`winmm.dll` `waveOut*`), `ISpRecognizer` (`waveIn*` + VAD + `EmulateRecognition`), `ISpRecoContext`, `ISpRecoGrammar`, `ISpRecoResult`, `ISpObjectToken*`, and `ISpNotifySource`.
- **Host & Routing:** Optional Linux `dlopen("libspeechd.so.2")` bridge (`TONIC_NO_HOST_SPEECH=1` to disable) and 3-tier `Game -> Engine -> Core` profiles (`src/tonic/engines/`, `src/tonic/games/`).

## Building & Testing

Requires **Zig 0.17.1+** and **LDC2 (`ldc2`)**:

```bash
# Unit tests (16 modules) + libtonic.so C-ABI parity
zig build test --summary all

# Release build (glibc 2.31, x86_64_v2, hidden ELF visibility, 3-arch PE sapi.dll)
zig build -Doptimize=ReleaseSafe -Dglibc-compat=true
```

Outputs under `zig-out/`: `bin/tonic`, `lib/libtonic.so`, and `lib/tonic/{x86_64,i386,aarch64}-windows/sapi.dll`.

```bash
./zig-out/bin/tonic info
./zig-out/bin/tonic speak "Systems online." --wav out.wav
./zig-out/bin/tonic recognize out.wav --phrase "Systems online." --phrase "Stand down."
```

## License & Non-Affiliation

Source code is `Apache-2.0` (`Copyright (c) 2026 buntatoes`; [LICENSE](LICENSE)). The Tonic name and logo are `All rights reserved`. Independent open-source project; not affiliated with Microsoft or Valve.
