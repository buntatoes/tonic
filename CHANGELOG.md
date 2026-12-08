# Changelog

All notable changes to Tonic will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Added
- From-scratch English G2P and 22050 Hz Klatt 3-formant TTS synthesizer with SSML/SAPI prosody tags and RIFF WAV output.
- Finite-grammar MFCC/DTW speech recognition engine (512-pt Radix-2 FFT, 26-band Mel / 13-dim MFCC, SRGS/SAPI XML grammar parser, Sakoe-Chiba banded DTW).
- Multi-arch Windows SAPI 5 (`sapi.dll` for `x86_64`, `i386`, and `aarch64`) implementing `IClassFactory`, `ISpVoice`, `ISpRecognizer`, `ISpRecoContext`, `ISpRecoGrammar`, `ISpRecoResult`, `ISpObjectToken*`, and `ISpNotifySource` with WinMM audio I/O.
- Optional Linux `libspeechd.so.2` host speech bridge (`TONIC_NO_HOST_SPEECH=1` override) and `tonic` CLI.
- 3-tier `Game -> Engine -> Core` compatibility profile parity with Pisco, Vodka, and Bitters, including DARK SOULS III (`374320`).

### Changed
- Rewrote Tonic completely from D (`-betterC`) to native `--no-gc` H (`src/tonic/*.hln`), orchestrated via `build.zig` (`hlc` + Zig linker) for `libtonic.so`, the `tonic` CLI, and multi-arch Windows `sapi.dll` (`x86_64`, `i386`, `aarch64`), removing the D/LDC toolchain dependency.
- Defaulted `x86_64` release builds to the portable `x86_64_v2` baseline (`glibc 2.31`) with hidden ELF symbol visibility.
- Standardized repository licensing, trademark notices, and static `README.md`.
- Relicensed Tonic from `Apache-2.0` to `BSD-3-Clause` across `LICENSE`, `NOTICE`, badges, CLI output, documentation, and source SPDX headers.

### Fixed
- Cross-language interop and build fixes across toolchain migrations.
