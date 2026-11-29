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

## Overview

**Tonic** is a self-contained, patent-free speech engine written completely from scratch in **Zig** under the **Apache License 2.0 (Apache-2.0)**. It provides both a native Linux CLI/library (`tonic` and `libtonic.so`) and multi-architecture Windows PE **`sapi.dll`** binaries (`x86_64-windows`, `i386-windows`, and `aarch64-windows`) built to integrate directly into **Pisco** and **Vodka**.

Tonic ships **zero GPLv3 dependencies** and **zero prebuilt binary blobs** — every component (text normalizer, grapheme-to-phoneme converter, Klatt-style formant synthesizer, Radix-2 FFT, Mel filterbank, MFCC extractor, VAD, banded DTW recognizer, and SAPI 5 COM vtables) is authored directly in pure Zig.

---

## Architecture

| Module | Path | Responsibility |
| :--- | :--- | :--- |
| **COM ABI** | `src/com/abi.zig` | Windows COM `IUnknown`, `IClassFactory`, `Guid`, `HResult`, atomic `ComRefCount`, comptime vtable slot verification, and public SAPI 5 CLSIDs/IIDs. |
| **Text & G2P** | `src/tts/phonemes.zig` | English text normalizer (integers `0..999`, common abbreviations, punctuation pauses) and rule-based grapheme-to-phoneme converter targeting an ARPAbet-style inventory with acoustic formant tables. |
| **Formant TTS** | `src/tts/synth.zig` | 22050 Hz Klatt-style formant synthesizer: Rosenberg-style glottal pulse with pitch declination & question rise, LFSR fricative noise source, 3-stage cascaded biquad resonators (`F1`, `F2`, `F3`) with smooth frame interpolation, SAPI rate/volume controls, and RIFF WAV writer. |
| **MFCC Frontend** | `src/asr/mfcc.zig` | Pure-Zig Radix-2 Cooley-Tukey FFT (512-point), pre-emphasis, Hamming window, 26-band triangular Mel filterbank, log energy, DCT-II (13 MFCCs per 10 ms frame), and Cepstral Mean Normalization. |
| **Grammar ASR** | `src/asr/grammar.zig` | Finite-grammar command recognizer (`GrammarRecognizer`): generates synthetic reference templates (or accepts user audio templates), applies energy-based VAD, and scores incoming audio via Sakoe-Chiba banded DTW with confidence `[0.0, 1.0]`. |
| **Linux Host Bridge** | `src/host/bridge.zig` | Optional runtime `dlopen` probe for host `libspeechd.so.2` (`speech-dispatcher`) when `TONIC_NO_HOST_SPEECH` is unset, falling back cleanly to Tonic's built-in formant synthesizer whenever unavailable. |
| **SAPI 5 Frontend** | `src/sapi/` | Windows PE `sapi.dll` exporting `DllMain`, `DllGetClassObject`, `DllCanUnloadNow`, `DllRegisterServer`, and `DllUnregisterServer`, implementing `IClassFactory`, `ISpVoice`, `ISpRecognizer`, `ISpRecoContext`, `ISpRecoGrammar`, `ISpObjectTokenCategory`, `ISpObjectToken`, and `IEnumSpObjectTokens`. |

---

## Current Capabilities & Honest Tradeoffs

- **Intelligible, Lightweight Formant TTS**: Tonic's built-in formant synthesizer is compact, deterministic, and dependency-free, producing classic robotic formant speech suitable for accessibility prompts, HUD callouts, and headless testing. On Linux hosts with `speech-dispatcher` installed, Tonic can optionally delegate voice playback to host voices at runtime without bundling any copyleft code.
- **Finite-Grammar Voice Commands (Not Open Dictation)**: `GrammarRecognizer` is designed for closed-vocabulary command grammars typical of Windows games using `ISpRecoGrammar` (e.g., tactical squad or cockpit voice commands). It does not attempt unconstrained continuous dictation or large neural acoustic models.
- **SAPI 5 Coverage**: Core SAPI 5 COM creation, voice token enumeration, rate/volume/pause/resume/status controls, synchronous/stream synthesis, and grammar rule registration are implemented and verified with comptime vtable checks. Binary CFG/SRGS grammar blob parsing and live Win32 microphone capture plumbing are planned for future milestones.

---

## Building & Testing

Requires **Zig 0.17+**:

```bash
git clone https://github.com/buntatoes/tonic.git
cd tonic

# Run full unit test suite across all modules
zig build test --summary all

# Build native Linux CLI, libtonic.so, and multi-arch Windows PE sapi.dll
zig build -Doptimize=ReleaseSafe
```

Installed build artifacts under `zig-out/`:
- `zig-out/bin/tonic` — Native Linux CLI
- `zig-out/lib/libtonic.so` — Native Linux shared library
- `zig-out/lib/tonic/x86_64-windows/sapi.dll` — 64-bit x86 Windows PE SAPI 5 DLL
- `zig-out/lib/tonic/i386-windows/sapi.dll` — 32-bit x86 Windows PE SAPI 5 DLL
- `zig-out/lib/tonic/aarch64-windows/sapi.dll` — 64-bit ARM Windows PE SAPI 5 DLL

### CLI Examples

```bash
# Display engine configuration and runtime host speech bridge status
./zig-out/bin/tonic info

# Synthesize speech to a 22050 Hz 16-bit mono WAV file
./zig-out/bin/tonic speak "Systems online. All 42 sensors ready." --wav output.wav

# Force built-in formant synthesizer (skip host speech-dispatcher probe)
TONIC_NO_HOST_SPEECH=1 ./zig-out/bin/tonic speak "Hello from Tonic." --rate 2 --volume 90
```

---

## Licensing & Attribution

- **Source Code (Apache-2.0)**: All source code in this repository is `Copyright (c) 2026 buntatoes` and licensed under the **Apache License, Version 2.0** — see [LICENSE](LICENSE).
- **Trademarks**: Windows and SAPI are trademarks or registered trademarks of Microsoft Corporation. Tonic is an independent open-source project and is not affiliated with, endorsed by, or sponsored by Microsoft Corporation.
