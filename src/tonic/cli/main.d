// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Native CLI for Tonic D prototype (`tonic info`, `tonic speak`, `tonic recognize`).

module tonic.cli.main;

import core.stdc.stdio : printf, fprintf, stderr, fopen, fread, fwrite, fclose, fseek, ftell, SEEK_END, SEEK_SET;
import core.stdc.stdlib : atoi, malloc, free;
import core.stdc.string : strcmp;
import tonic.root;
import tonic.tts.synth;
import tonic.asr.mfcc;
import tonic.asr.srgs;
import tonic.asr.grammar;
import tonic.host.bridge;

private void printUsage() @nogc nothrow {
    printf("Tonic - From-scratch Apache-2.0 Speech Synthesis & Finite-Grammar ASR Engine (D Prototype)\n\n");
    printf("Usage:\n");
    printf("  tonic info\n");
    printf("  tonic speak \"<text>\" [--wav <out.wav>] [--rate <-10..10>] [--volume <0..100>] [--ssml]\n");
    printf("  tonic recognize <input.wav> [--grammar <file.xml>] [--phrase \"<cmd>\" ...]\n");
    printf("  tonic --version\n");
    printf("  tonic --help\n");
}

private int cmdInfo() @nogc nothrow {
    auto hb = HostBridge.initBridge();
    scope (exit) hb.deinit();
    const st = hb.status();

    printf("Tonic %s\n", tonic_version());
    printf("  License:            Apache-2.0 (D -betterC prototype)\n");
    printf("  TTS Engine:         Klatt-style 3-formant resonator synthesizer (%u Hz, 16-bit PCM) + SSML/SAPI XML\n", SAMPLE_RATE);
    printf("  ASR Engine:         Radix-2 FFT (%zu-pt), %zu-band Mel, %zu-dim MFCC, banded DTW\n", FFT_SIZE, NUM_MEL_BANDS, NUM_CEPSTRAL);
    printf("  Grammar Formats:    W3C SRGS XML, SAPI 5 XML, and plain phrase lists\n");
    printf("  SAPI 5 Frontend:    sapi.dll (ISpVoice, ISpRecognizer, ISpRecoContext, ISpRecoGrammar, ISpRecoResult, ISpObjectToken)\n");
    printf("  Active Host Bridge: %s\n",
        (st.backend == BackendKind.host_speechd)
            ? "host-speech-dispatcher (libspeechd.so.2)".ptr
            : "builtin-formant (D betterC)".ptr);
    printf("  Host Probe Disabled:%s\n", st.hostProbeDisabled ? " yes (TONIC_NO_HOST_SPEECH)".ptr : " no".ptr);
    printf("  speechd Library:    %s\n", st.speechdLibraryFound ? "detected".ptr : "not found (using built-in formant synth)".ptr);
    return 0;
}

private int cmdSpeak(int argc, const(char)** argv) @nogc nothrow {
    if (argc < 3) {
        fprintf(stderr, "tonic: speak requires a text argument\n");
        return 2;
    }
    const(char)* textPtr = null;
    const(char)* wavPath = null;
    int rate = 0;
    ushort volume = 100;

    for (int i = 2; i < argc; i++) {
        if (strcmp(argv[i], "--wav") == 0) {
            if (i + 1 >= argc) {
                fprintf(stderr, "tonic: --wav requires an output file path\n");
                return 2;
            }
            wavPath = argv[++i];
        } else if (strcmp(argv[i], "--rate") == 0) {
            if (i + 1 >= argc) {
                fprintf(stderr, "tonic: --rate requires an integer in -10..10\n");
                return 2;
            }
            rate = atoi(argv[++i]);
        } else if (strcmp(argv[i], "--volume") == 0) {
            if (i + 1 >= argc) {
                fprintf(stderr, "tonic: --volume requires an integer in 0..100\n");
                return 2;
            }
            int v = atoi(argv[++i]);
            if (v < 0) v = 0;
            if (v > 100) v = 100;
            volume = cast(ushort) v;
        } else if (strcmp(argv[i], "--ssml") == 0) {
            // SSML/SAPI tags are parsed automatically when present.
        } else if (textPtr is null) {
            textPtr = argv[i];
        }
    }

    if (textPtr is null) {
        fprintf(stderr, "tonic: missing text argument\n");
        return 2;
    }

    short* samples = null;
    size_t count = 0;
    if (tonic_synthesize_pcm16(textPtr, rate, volume, &samples, &count) != 0) {
        fprintf(stderr, "tonic: synthesis failed\n");
        return 1;
    }
    scope (exit) tonic_free_pcm16(samples, count);

    if (wavPath !is null) {
        size_t wavLen = 0;
        auto wav = encodeWavAlloc(samples, count, SAMPLE_RATE, wavLen);
        if (wav is null) {
            fprintf(stderr, "tonic: out of memory encoding WAV\n");
            return 1;
        }
        scope (exit) free(wav);
        auto f = fopen(wavPath, "wb");
        if (f is null) {
            fprintf(stderr, "tonic: failed to open output WAV\n");
            return 1;
        }
        fwrite(wav, 1, wavLen, f);
        fclose(f);
        printf("Wrote %zu PCM samples (%zu bytes) to %s\n", count, wavLen, wavPath);
    } else {
        printf("Synthesized %zu PCM samples at %u Hz\n", count, SAMPLE_RATE);
    }
    return 0;
}

private int cmdRecognize(int argc, const(char)** argv) @nogc nothrow {
    if (argc < 3) {
        fprintf(stderr, "tonic: recognize requires an input WAV path\n");
        return 2;
    }
    const(char)* wavPath = null;
    const(char)* grammarPath = null;
    auto rec = cast(GrammarRecognizer*) malloc(GrammarRecognizer.sizeof);
    if (rec is null) return 1;
    scope (exit) free(rec);
    *rec = GrammarRecognizer.init;

    for (int i = 2; i < argc; i++) {
        if (strcmp(argv[i], "--grammar") == 0 && i + 1 < argc) {
            grammarPath = argv[++i];
        } else if (strcmp(argv[i], "--phrase") == 0 && i + 1 < argc) {
            const p = argv[++i];
            size_t plen = 0;
            while (p[plen] != 0) plen++;
            rec.grammar.addPhrase(p[0 .. plen]);
        } else if (wavPath is null) {
            wavPath = argv[i];
        }
    }

    if (wavPath is null) {
        fprintf(stderr, "tonic: missing input WAV path\n");
        return 2;
    }

    if (grammarPath !is null) {
        auto gf = fopen(grammarPath, "rb");
        if (gf is null) {
            fprintf(stderr, "tonic: failed to open grammar file\n");
            return 1;
        }
        fseek(gf, 0, SEEK_END);
        long sz = ftell(gf);
        fseek(gf, 0, SEEK_SET);
        if (sz <= 0 || sz > 1024 * 1024) {
            fclose(gf);
            fprintf(stderr, "tonic: invalid grammar file size\n");
            return 1;
        }
        auto gbytes = cast(ubyte*) malloc(cast(size_t) sz);
        if (gbytes is null) {
            fclose(gf);
            return 1;
        }
        const size_t got = fread(gbytes, 1, cast(size_t) sz, gf);
        fclose(gf);
        const bool ok = parseGrammarBytes(gbytes, got, rec.grammar);
        free(gbytes);
        if (!ok) {
            fprintf(stderr, "tonic: failed to parse grammar file\n");
            return 1;
        }
    }

    if (rec.grammar.count == 0) {
        fprintf(stderr, "tonic: no grammar phrases provided\n");
        return 2;
    }
    if (!rec.buildTemplates()) return 1;

    size_t pcmCount = 0;
    uint sr = 16000;
    auto pcm = readWavPcm16Alloc(wavPath, pcmCount, sr);
    if (pcm is null) {
        fprintf(stderr, "tonic: failed to read WAV file\n");
        return 1;
    }
    scope (exit) free(pcm);

    const match = rec.recognizePcm16(pcm, pcmCount, sr, 0.20f);
    if (!match.matched) {
        printf("NO_MATCH (best_confidence=%.3f)\n", match.confidence);
        return 1;
    }
    printf("MATCH \"%s\" (confidence=%.3f)\n", rec.grammar.phrases[match.phraseIdx].text.ptr, match.confidence);
    return 0;
}

extern (C) int main(int argc, const(char)** argv) {
    if (argc < 2) {
        printUsage();
        return 0;
    }
    if (strcmp(argv[1], "--version") == 0) {
        printf("Tonic %s\n", tonic_version());
        return 0;
    }
    if (strcmp(argv[1], "--help") == 0 || strcmp(argv[1], "-h") == 0) {
        printUsage();
        return 0;
    }
    if (strcmp(argv[1], "info") == 0) return cmdInfo();
    if (strcmp(argv[1], "speak") == 0) return cmdSpeak(argc, argv);
    if (strcmp(argv[1], "recognize") == 0) return cmdRecognize(argc, argv);

    printUsage();
    return 1;
}
