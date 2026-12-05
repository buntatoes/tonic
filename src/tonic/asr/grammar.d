// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Finite-grammar acoustic template recognizer (MFCC + banded DTW) & WAV PCM reader (-betterC).

module tonic.asr.grammar;

import core.stdc.math : expf;
import core.stdc.stdlib : malloc, free;
import core.stdc.string : memcpy;
import tonic.asr.mfcc;
import tonic.asr.srgs;
import tonic.tts.synth;

version (Posix) {
    import core.stdc.stdio : fopen, fread, fclose;
}

enum size_t MAX_FRAMES_PER_TEMPLATE = 96;

struct RecoMatch {
    bool matched = false;
    size_t phraseIdx = 0;
    float confidence = 0.0f;
}

struct TemplateEntry {
    float[MAX_FRAMES_PER_TEMPLATE * NUM_CEPSTRAL] feats = 0.0f;
    size_t numFrames = 0;
}

/// Resamples 22050 Hz PCM to ~16000 Hz and extracts up to `MAX_FRAMES_PER_TEMPLATE` MFCC frames.
private size_t extractFrames22kOr16k(const(short)* pcm, size_t len, uint srcRate, float* outFeats) @nogc nothrow {
    if (pcm is null || len < 160 || outFeats is null) return 0;
    enum size_t HOP_16K = 160;
    enum size_t WIN_16K = 400;

    short[16000] mono16k;
    size_t len16 = 0;
    if (srcRate == 16000) {
        len16 = (len < mono16k.length) ? len : mono16k.length;
        memcpy(mono16k.ptr, pcm, len16 * short.sizeof);
    } else {
        const double ratio = cast(double) srcRate / 16000.0;
        const size_t est = cast(size_t)(cast(double) len / ratio);
        len16 = (est < mono16k.length) ? est : mono16k.length;
        for (size_t i = 0; i < len16; i++) {
            const size_t srcIdx = cast(size_t)(cast(double) i * ratio);
            mono16k[i] = (srcIdx < len) ? pcm[srcIdx] : 0;
        }
    }

    size_t frames = 0;
    for (size_t off = 0; off + WIN_16K <= len16 && frames < MAX_FRAMES_PER_TEMPLATE; off += HOP_16K) {
        computeFrameMfcc(mono16k.ptr + off, WIN_16K, 16000.0f, outFeats + frames * NUM_CEPSTRAL);
        frames++;
    }
    return frames;
}

struct GrammarRecognizer {
    ParsedGrammar grammar;
    TemplateEntry[MAX_GRAMMAR_PHRASES] templates;

    bool buildTemplates() @nogc nothrow {
        for (size_t i = 0; i < grammar.count; i++) {
            PcmBuffer pcm;
            scope (exit) pcm.release();
            SynthConfig cfg;
            if (!synthesizeTextPcm16(grammar.phrases[i].slice(), cfg, pcm)) return false;
            templates[i].numFrames = extractFrames22kOr16k(pcm.ptr, pcm.len, SAMPLE_RATE, templates[i].feats.ptr);
        }
        return grammar.count > 0;
    }

    RecoMatch recognizePcm16(const(short)* pcm, size_t len, uint sampleRate, float minConfidence = 0.25f) const @nogc nothrow {
        RecoMatch res;
        if (grammar.count == 0 || pcm is null || len < 160) return res;

        float[MAX_FRAMES_PER_TEMPLATE * NUM_CEPSTRAL] queryFeats = 0.0f;
        const size_t qFrames = extractFrames22kOr16k(pcm, len, sampleRate, queryFeats.ptr);
        if (qFrames == 0) return res;

        float bestDist = 1e9f;
        size_t bestIdx = 0;
        for (size_t i = 0; i < grammar.count; i++) {
            if (templates[i].numFrames == 0) continue;
            const float d = bandedDtwDistance(
                queryFeats.ptr, qFrames,
                templates[i].feats.ptr, templates[i].numFrames,
                NUM_CEPSTRAL, 16,
            );
            if (d < bestDist) {
                bestDist = d;
                bestIdx = i;
            }
        }
        const float conf = expf(-bestDist * 0.06f);
        res.phraseIdx = bestIdx;
        res.confidence = (conf > 1.0f) ? 1.0f : (conf < 0.0f ? 0.0f : conf);
        res.matched = (res.confidence >= minConfidence);
        return res;
    }
}

version (Posix) {
/// Reads an uncompressed 16-bit mono/stereo PCM RIFF WAV file into a newly allocated buffer.
short* readWavPcm16Alloc(const(char)* pathZ, out size_t outCount, out uint outSampleRate) @nogc nothrow {
    outCount = 0;
    outSampleRate = 16000;
    if (pathZ is null) return null;

    auto f = fopen(pathZ, "rb");
    if (f is null) return null;
    scope (exit) fclose(f);

    ubyte[44] hdr;
    if (fread(hdr.ptr, 1, 44, f) != 44) return null;
    if (hdr[0] != 'R' || hdr[1] != 'I' || hdr[2] != 'F' || hdr[3] != 'F') return null;
    if (hdr[8] != 'W' || hdr[9] != 'A' || hdr[10] != 'V' || hdr[11] != 'E') return null;

    const ushort channels = cast(ushort)(hdr[22] | (hdr[23] << 8));
    const uint sr = cast(uint)(hdr[24] | (hdr[25] << 8) | (hdr[26] << 16) | (hdr[27] << 24));
    const ushort bps = cast(ushort)(hdr[34] | (hdr[35] << 8));
    const uint dataBytes = cast(uint)(hdr[40] | (hdr[41] << 8) | (hdr[42] << 16) | (hdr[43] << 24));
    if (bps != 16 || channels == 0 || dataBytes == 0 || dataBytes > 32 * 1024 * 1024) return null;

    auto raw = cast(short*) malloc(dataBytes);
    if (raw is null) return null;
    const size_t got = fread(raw, 1, dataBytes, f);
    if (got < 2) {
        free(raw);
        return null;
    }

    outSampleRate = (sr > 0) ? sr : 16000;
    const size_t totalFrames = got / (2 * channels);
    if (channels == 1) {
        outCount = totalFrames;
        return raw;
    }
    auto mono = cast(short*) malloc(totalFrames * short.sizeof);
    if (mono is null) {
        free(raw);
        return null;
    }
    for (size_t i = 0; i < totalFrames; i++) {
        mono[i] = raw[i * channels];
    }
    free(raw);
    outCount = totalFrames;
    return mono;
}
}

unittest {
    GrammarRecognizer rec;
    assert(rec.grammar.addPhrase("attack"));
    assert(rec.grammar.addPhrase("retreat"));
    assert(rec.buildTemplates());

    PcmBuffer spoken;
    scope (exit) spoken.release();
    SynthConfig cfg;
    assert(synthesizeTextPcm16("attack", cfg, spoken));
    const match = rec.recognizePcm16(spoken.ptr, spoken.len, SAMPLE_RATE, 0.5f);
    assert(match.matched && match.phraseIdx == 0 && match.confidence > 0.9f);
}
