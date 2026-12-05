<p align="center">
  <img src="assets/tonic-logo.png" alt="Tonic Logo" width="160" />
</p>

<h1 align="center">Tonic (D Language Prototype)</h1>

<p align="center">
  <strong>Drop-in D (`-betterC` / LDC2) prototype of Tonic: from-scratch Apache-2.0 speech synthesis (TTS), finite-grammar MFCC/DTW ASR, and Windows SAPI 5 (<code>sapi.dll</code>) frontend for <a href="https://github.com/buntatoes/pisco">Pisco</a> and <a href="https://github.com/buntatoes/vodka">Vodka</a>.</strong>
</p>

<p align="center">
  <a href="LICENSE"><img alt="License: Apache-2.0" src="assets/badges/license-apache2.svg" /></a>
  <img alt="Frontend: SAPI 5" src="assets/badges/api-sapi5.svg" />
  <img alt="Status: Alpha" src="assets/badges/status-alpha.svg" />
</p>

---

> [!NOTE]
> **Prototype Branch (`proto/d-lang`):** Swaps Tonic's Zig implementation with **`-betterC` D (`ldc2`)** orchestrated via `build.zig` (and `Makefile`). The primary Zig implementation remains on `unstable` and `stable`.

## Overview

This prototype compiles the same `-betterC` D modules (`@nogc nothrow`, zero GC and zero Phobos runtime dependencies) into:
- **Native Linux shared library** (`libtonic.so`, `glibc 2.31` ABI) exporting `tonic_version`, `tonic_sample_rate`, `tonic_synthesize_pcm16`, and `tonic_free_pcm16`
- **Native Linux CLI** (`tonic`) supporting `info`, `speak` (`--wav`, `--rate`, `--volume`, `--ssml`), and `recognize` (`--grammar`, `--phrase`)
- **Multi-architecture Windows PE `sapi.dll`** (`x86_64-windows`, `i386-windows` with `.def` unmangled exports, and `aarch64-windows`)

A drop-in `build.zig` matches `pisco/Makefile.in`'s `zig build -Doptimize=ReleaseSafe -Dglibc-compat=true` contract and installs directly into `zig-out/`.

## Architecture

| Module | Path | Responsibility |
| :--- | :--- | :--- |
| **COM ABI** | `src/tonic/com/abi.d` | Windows COM `IUnknown`, `IClassFactory`, `Guid`, `HResult`, atomic `ComRefCount`, `static assert`-verified vtable slot counts, SAPI 5 CLSIDs/IIDs, and SAPI structs (`SPEVENT`, `SPPHRASE`, `SPVOICESTATUS`, `SPRECOGNIZERSTATUS`). |
| **Text & G2P** | `src/tonic/tts/phonemes.d` | English text normalizer & rule-based grapheme-to-phoneme converter with ARPAbet-style acoustic formant tables. |
| **Formant TTS** | `src/tonic/tts/synth.d` | 22050 Hz Klatt-style formant synthesizer (glottal pulse, LFSR noise, 3-stage cascaded biquad resonators, SAPI rate/volume controls, RIFF WAV writer). |
| **SSML / Prosody** | `src/tonic/tts/ssml.d` | Bounded SSML / SAPI XML prosody parser (`<prosody pitch="...">`, `<break>`, `<silence>`). |
| **MFCC & ASR** | `src/tonic/asr/mfcc.d`, `srgs.d`, `grammar.d` | 512-pt Radix-2 FFT, 26-band Mel filterbank, 13-dim MFCC, W3C SRGS / SAPI 5 XML / plain phrase parser (UTF-8 & UTF-16LE, rejecting binary CFG blobs), synthetic template builder, banded DTW scorer, and WAV reader. |
| **Host Bridge** | `src/tonic/host/bridge.d` | Optional runtime `dlopen("libspeechd.so.2")` probe on Linux (`TONIC_NO_HOST_SPEECH` opt-out) with clean fallback to Klatt synthesis. |
| **3-Tier Router** | `src/tonic/game_fixes.d` | Layered `Game -> Engine -> Core` policy router (`CorePolicy`, `EngineKind`, registered AppID profiles). |
| **SAPI 5 Frontend** | `src/tonic/sapi/` | `DllMain`, `DllGetClassObject`, `DllCanUnloadNow`, `DllRegisterServer`, `DllUnregisterServer`, `ClassFactory` (all 5 CLSIDs), `SpVoice` (`SPF_ASYNC`, `SPF_PURGEBEFORESPEAK`, `winmm.dll` playback), `SpRecognizer`, `SpRecoContext`, `SpRecoGrammar`, `SpRecoResult` (`ISpPhrase`), `SpObjectTokenCategory`, `SpObjectToken`, `IEnumSpObjectTokens`, and `NotifyState`/`EventQueue`. |
| **C ABI & CLI** | `src/tonic/root.d`, `src/tonic/cli/main.d` | `libtonic.so` C ABI exports and `tonic` CLI (`info`, `speak`, `recognize`). |

### Remaining Prototype Tradeoffs vs Main Zig Branch

- `ISpRecognizer` implements `CreateRecoContext`, `SetInput`, `GetStatus`, `IsSharedInstance`, grammar loading, and `EmulateRecognition`, while live `winmm.dll` microphone capture (`waveIn*`) and `pisco-regress` cross-repo parity harness registration remain scoped to the primary Zig branch.

## Building & Testing

Requires **Zig 0.17.1+** and **LDC2 (`ldc2`)**:

```bash
# Run D unit tests across all 16 modules + C-ABI parity check
zig build test --summary all

# Drop-in Pisco-compatible ReleaseSafe build (libtonic.so, tonic CLI, 3-arch PE sapi.dll)
zig build -Doptimize=ReleaseSafe -Dglibc-compat=true

# Alternative direct Makefile workflow (also runs CLI WAV speak + recognize smoke test)
make test
```

Installed artifacts under `zig-out/`:
- `zig-out/bin/tonic` — Native Linux CLI
- `zig-out/lib/libtonic.so` — Native Linux shared library
- `zig-out/lib/tonic/x86_64-windows/sapi.dll` — 64-bit x86 Windows PE SAPI 5 DLL
- `zig-out/lib/tonic/i386-windows/sapi.dll` — 32-bit x86 Windows PE SAPI 5 DLL
- `zig-out/lib/tonic/aarch64-windows/sapi.dll` — 64-bit ARM Windows PE SAPI 5 DLL

## Licensing & Attribution

- **Source Code (Apache-2.0):** All source code in this repository is `Copyright (c) 2026 buntatoes` and licensed under the **Apache License, Version 2.0** — see [LICENSE](LICENSE).
- **Name & Logo (All Rights Reserved):** The **Tonic** name, wordmark, and logo (`assets/tonic-logo.png`) are `Copyright (c) 2026 buntatoes. All rights reserved.`

## Trademarks & Non-Affiliation

Windows and SAPI are trademarks or registered trademarks of Microsoft Corporation. Steam, Steam Play, and Proton are trademarks or registered trademarks of Valve Corporation. Tonic is an independent open-source project by `buntatoes` and is not affiliated with, endorsed by, or sponsored by Microsoft Corporation or Valve Corporation.
