<p align="center">
  <img src="assets/tonic-logo.png" alt="Tonic Logo" width="160" />
</p>

<h1 align="center">Tonic</h1>

<p align="center">
  <strong>From-scratch Apache-2.0 speech synthesis (TTS), finite-grammar speech recognition (ASR), and Windows SAPI 5 (<code>sapi.dll</code>) frontend written in Zig for <a href="https://github.com/buntatoes/pisco">Pisco</a> and <a href="https://github.com/buntatoes/vodka">Vodka</a>.</strong>
</p>

<p align="center">
  <a href="LICENSE"><img alt="License: Apache-2.0" src="assets/badges/license-apache2.svg" /></a>
  <img alt="Language: Zig" src="assets/badges/language-zig.svg" />
  <img alt="Frontend: SAPI 5" src="assets/badges/api-sapi5.svg" />
  <img alt="Status: Alpha" src="assets/badges/status-alpha.svg" />
</p>

---

> [!NOTE]
> **Developer's Note:** Generative AI—specifically Google's Gemini—was used to generate portions of the code in this project. Everything generated is heavily audited by me and verified to ensure it works as intended. It won't always be perfect, but it enables a much faster turnaround time than standard manual coding.

## Overview

**Tonic** is a self-contained, patent-free speech engine written completely from scratch in pure **Zig** (zero C/C++ source files) under the **Apache License 2.0 (Apache-2.0)**. Targeting **Linux `x86_64`**, it provides both a native Linux CLI/library (`tonic` and `libtonic.so`) and Windows PE **`sapi.dll`** binaries (`x86_64-windows` and `i386-windows` for Win64/WoW64) built to integrate directly into **Pisco** and **Vodka**.

Tonic ships **zero GPLv3 dependencies** and **zero prebuilt binary blobs** — every component (text normalizer, grapheme-to-phoneme converter, Klatt-style formant synthesizer, SSML/SAPI XML prosody parser, Radix-2 FFT, Mel filterbank, 26-dim CMVN + Delta MFCC extractor, adaptive noise-floor VAD, multi-rate banded DTW recognizer, SRGS/SAPI XML grammar parser, dynamic WinMM audio plumbing, and SAPI 5 COM vtables) is authored directly in pure Zig.

---

## Architecture

| Module | Path | Responsibility |
| :--- | :--- | :--- |
| **COM ABI** | `src/com/abi.zig` | Windows COM `IUnknown`, `IClassFactory`, `Guid`, `HResult`, atomic `ComRefCount`, comptime vtable slot verification, and public SAPI 5 CLSIDs/IIDs. |
| **Text & G2P** | `src/tts/phonemes.zig` | English text normalizer (integers `0..999`, common abbreviations, punctuation pauses) and rule-based grapheme-to-phoneme converter targeting an ARPAbet-style inventory with acoustic formant tables. |
| **Formant TTS** | `src/tts/synth.zig` | 22050 Hz Klatt-style formant synthesizer: Rosenberg-style glottal pulse with pitch declination & question rise, LFSR fricative noise source, 3-stage cascaded biquad resonators (`F1`, `F2`, `F3`) with smooth frame interpolation, SAPI rate/volume/pitch controls, and RIFF WAV writer. |
| **SSML / SAPI XML** | `src/tts/ssml.zig` | Segment parser for W3C SSML and SAPI 5 XML (`<rate>`, `<volume>`, `<pitch>`, `<prosody>`, `<break>`, `<silence>`) applying per-segment prosody and exact silence durations. |
| **MFCC Frontend** | `src/asr/mfcc.zig` | Pure-Zig Radix-2 Cooley-Tukey FFT (512-point), pre-emphasis, Hamming window, 26-band triangular Mel filterbank, log energy, DCT-II, per-utterance CMVN, and first-order temporal Delta (Δ) MFCCs (26-dimensional feature vectors per 10 ms frame). |
| **SRGS / SAPI Grammar** | `src/asr/srgs.zig` | Bounded parser for W3C SRGS XML (`<grammar>`, `<rule>`, `<one-of>`, `<item>`, `<ruleref>`), Microsoft SAPI 5 XML (`<GRAMMAR>`, `<RULE>`, `<L>`, `<P>`, `<O>`, `<RULEREF>`), UTF-8/UTF-16LE text, and plain phrase lists, with safe rejection of compiled binary CFG blobs. |
| **Grammar ASR** | `src/asr/grammar.zig` | Finite-grammar command recognizer (`GrammarRecognizer`): builds multi-rate synthetic acoustic templates (or accepts user audio templates), runs adaptive noise-floor VAD, and scores incoming audio via Sakoe-Chiba banded DTW with confidence `[0.0, 1.0]`. |
| **Linux Host Bridge** | `src/host/bridge.zig` | Optional runtime `dlopen` probe for host `libspeechd.so.2` (`speech-dispatcher`) when `TONIC_NO_HOST_SPEECH` is unset, falling back cleanly to Tonic's built-in formant synthesizer whenever unavailable. |
| **SAPI 5 Frontend** | `src/sapi/` | Windows PE `sapi.dll` exporting `DllMain`, `DllGetClassObject`, `DllCanUnloadNow`, `DllRegisterServer`, and `DllUnregisterServer`, implementing `IClassFactory`, `ISpVoice` (with `SPF_ASYNC`, `WaitUntilDone`, `SPF_PURGEBEFORESPEAK`, `SPEI_WORD_BOUNDARY`, SSML, and dynamic `winmm.dll` playback), `ISpRecognizer` (with live `winmm.dll` 16 kHz capture + VAD loop and `EmulateRecognition`), `ISpRecoContext`, `ISpRecoGrammar`, `ISpRecoResult`, `ISpPhrase`, `ISpNotifySource` (Win32 events, window messages, callback functions/interfaces, and `ISpNotifySink`), and object tokens. |
| **3-Tier Speech Router** | `src/game_fixes.zig`, `src/engines/`, `src/games/` | Layered `Game -> Engine -> Core` compatibility router (`CorePolicy |> Engine.overrides |> Game.overrides` for `force_sync_speak` and `relaxed_asr_threshold`, with `PISCO_ENGINE` hint support) spanning Tier 2 engines (`generic.zig`, `unity.zig`, `ue4.zig`, `ue5.zig`, `sdl_love.zig`) and Tier 3 game profiles (`g2784470_9kings.zig`, `g2379780_balatro.zig`, `g548430_drg.zig`, `g739630_phasmophobia.zig`), enforced in 4-repo parity with Pisco, Vodka, and Bitters by `pisco-regress`. |

---

## Current Capabilities & Honest Tradeoffs

- **Early-Alpha Status**: Tonic is actively evolving. Core synthesis, finite-grammar command recognition, SSML/SRGS parsing, `ISpRecoResult`/`ISpPhrase`, `ISpNotifySource`, and dynamic `winmm.dll` playback/capture plumbing are implemented and unit-tested, while binary compiled SAPI CFG deserialization (`SPBINARYGRAMMAR` rule graphs) and live audio serialization (`ISpRecoResult::Serialize`/`GetAudio`) remain unimplemented.
- **Intelligible, Lightweight Formant TTS**: Tonic's built-in formant synthesizer is compact, deterministic, and dependency-free, producing classic robotic formant speech suitable for accessibility prompts, HUD callouts, and headless testing. On Linux hosts with `speech-dispatcher` installed, Tonic can optionally delegate plain-text playback to host voices at runtime without bundling any copyleft code.
- **Finite-Grammar Voice Commands (Not Open Dictation)**: `GrammarRecognizer` is designed for closed-vocabulary command grammars typical of Windows games using `ISpRecoGrammar` (e.g., tactical squad or cockpit voice commands). Multi-rate synthetic templates, CMVN + Delta MFCCs, and adaptive noise-floor VAD improve robustness across timing, pitch, and ambient noise, though Tonic does not attempt unconstrained continuous dictation or large neural acoustic models.

---

## Building & Testing

Requires **Zig 0.17.1+**:

```bash
git clone https://github.com/buntatoes/tonic.git
cd tonic

# Run full unit test suite across all modules
zig build test --summary all

# Build native Linux CLI, libtonic.so, and Windows PE sapi.dll (x86_64, i386)
# Default x86_64 release builds target portable glibc 2.31 + x86_64_v2 (distro-agnostic Linux: Arch/Manjaro, Pop!_OS/Ubuntu, Debian, Fedora, openSUSE, standalone Solus; Intel 7000+ & AMD CPUs; override with -Dcpu=x86_64_v3 or -Dcpu=native)
zig build -Doptimize=ReleaseSafe
```

Optional `build.zig` flags:
- `-Dglibc-compat=true|false` — target `glibc 2.31` for broad Linux/SteamRT compatibility (default: `true` in Release builds).
- `-Dpe-dlls=false` — build only the native Linux CLI (`tonic`) and `libtonic.so` without cross-compiling Windows PE `sapi.dll`.
- `-Dpe-archs=x86_64,i386` — comma-separated subset of PE target architectures (`x86_64`, `i386`, `aarch64`; default: `all`).

Installed build artifacts under `zig-out/`:
- `zig-out/bin/tonic` — Native Linux CLI
- `zig-out/lib/libtonic.so` — Native Linux shared library
- `zig-out/lib/tonic/x86_64-windows/sapi.dll` — 64-bit x86 Windows PE SAPI 5 DLL
- `zig-out/lib/tonic/i386-windows/sapi.dll` — 32-bit x86 Windows PE SAPI 5 DLL

### CLI Examples

```bash
# Display engine configuration and runtime host speech bridge status
./zig-out/bin/tonic info

# Synthesize speech (plain text or SSML) to a 22050 Hz 16-bit mono WAV file
./zig-out/bin/tonic speak "Systems online. All 42 sensors ready." --wav output.wav
./zig-out/bin/tonic speak '<speak>Shields <break time="200ms"/> <prosody pitch="high">online</prosody></speak>' --wav ssml.wav

# Recognize a WAV recording against an SRGS XML, SAPI 5 XML, or phrase-list grammar
./zig-out/bin/tonic recognize command.wav --grammar commands.xml

# Force built-in formant synthesizer (skip host speech-dispatcher probe)
TONIC_NO_HOST_SPEECH=1 ./zig-out/bin/tonic speak "Hello from Tonic." --rate 2 --volume 90
```

---

## Licensing & Attribution

- **Source Code (Apache-2.0)**: All source code in this repository is `Copyright (c) 2026 buntatoes` and licensed under the **Apache License, Version 2.0** — see [LICENSE](LICENSE).
- **Name & Logo (All Rights Reserved)**: The **Tonic** name, wordmark, and logo (`assets/tonic-logo.png`) are `Copyright (c) 2026 buntatoes. All rights reserved.` The Apache License 2.0 does not grant trademark rights to use the Tonic name or logo except as required for reasonable and customary attribution.

## Trademarks & Non-Affiliation

- Windows and SAPI are trademarks or registered trademarks of Microsoft Corporation. Steam, Steam Play, and Proton are trademarks or registered trademarks of Valve Corporation. All other trademarks and product names are the property of their respective owners.
- Tonic is an independent open-source project by `buntatoes` and is not affiliated with, endorsed by, or sponsored by Microsoft Corporation or Valve Corporation.
