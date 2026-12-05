// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Klatt-style 22050 Hz formant synthesizer & RIFF WAV writer (-betterC compatible).

module tonic.tts.synth;

import core.stdc.math : expf, cosf, powf;
import core.stdc.stdlib : malloc, realloc, free;
import core.stdc.string : memcpy;
import tonic.tts.phonemes;

enum uint SAMPLE_RATE = 22050;
enum float SAMPLE_RATE_F32 = 22050.0f;
enum float PI_F32 = 3.14159265358979323846f;

private T clampVal(T)(T v, T lo, T hi) @nogc nothrow pure @safe {
    return v < lo ? lo : (v > hi ? hi : v);
}

struct SynthConfig {
    int rate = 0;
    ushort volume = 100;
    float basePitchHz = 125.0f;
    float pitchScale = 1.0f;

    float rateMultiplier() const @nogc nothrow {
        const float clamped = cast(float) clampVal(rate, -10, 10);
        return powf(1.10f, clamped);
    }

    float volumeGain() const @nogc nothrow pure @safe {
        const float clamped = cast(float) clampVal(cast(int) volume, 0, 100);
        return clamped / 100.0f;
    }

    float effectivePitchHz() const @nogc nothrow pure @safe {
        const float scaled = basePitchHz * clampVal(pitchScale, 0.45f, 2.5f);
        return clampVal(scaled, 55.0f, 420.0f);
    }
}

struct FormantResonator {
    float b0 = 1.0f;
    float a1 = 0.0f;
    float a2 = 0.0f;
    float z1 = 0.0f;
    float z2 = 0.0f;

    void setCoeffs(float freqHz, float bwHz, float sampleRate) @nogc nothrow {
        const float f = clampVal(freqHz, 80.0f, sampleRate * 0.45f);
        const float bw = clampVal(bwHz, 30.0f, 1200.0f);
        const float r = expf(-PI_F32 * bw / sampleRate);
        const float theta = 2.0f * PI_F32 * f / sampleRate;
        const float ca1 = -2.0f * r * cosf(theta);
        const float ca2 = r * r;
        b0 = 1.0f + ca1 + ca2;
        a1 = ca1;
        a2 = ca2;
    }

    float process(float x) @nogc nothrow pure @safe {
        const float y = b0 * x - a1 * z1 - a2 * z2;
        z2 = z1;
        z1 = y;
        return y;
    }
}

struct LfsrNoise {
    uint state = 0xACE1_BEEF;

    float next() @nogc nothrow pure @safe {
        const uint lsb = state & 1;
        state >>= 1;
        if (lsb != 0) state ^= 0xB400_0001;
        const int signedVal = cast(int)(state & 0xFFFF) - 32768;
        return cast(float) signedVal / 32768.0f;
    }
}

private float glottalPulse(float phase) @nogc nothrow pure @safe {
    const float tOpen = 0.46f;
    const float tClose = 0.62f;
    if (phase < tOpen) {
        const float u = phase / tOpen;
        return 0.5f * (1.0f - cosf_approx(PI_F32 * u));
    }
    if (phase < tClose) {
        const float u = (phase - tOpen) / (tClose - tOpen);
        return cosf_approx(0.5f * PI_F32 * u);
    }
    return 0.0f;
}

// Polynomial cosine approximation usable in pure @safe @nogc contexts.
private float cosf_approx(float x) @nogc nothrow pure @safe {
    const float x2 = x * x;
    return 1.0f - x2 * (0.5f - x2 * (1.0f / 24.0f - x2 / 720.0f));
}

struct PcmBuffer {
    short* ptr = null;
    size_t len = 0;
    size_t cap = 0;

    bool appendSample(short s) @nogc nothrow {
        if (len == cap) {
            const size_t newCap = (cap == 0) ? 4096 : cap * 2;
            auto nextPtr = cast(short*) realloc(ptr, newCap * short.sizeof);
            if (nextPtr is null) return false;
            ptr = nextPtr;
            cap = newCap;
        }
        ptr[len++] = s;
        return true;
    }

    bool appendSilenceMs(uint ms) @nogc nothrow {
        const size_t n = (cast(size_t) ms * SAMPLE_RATE) / 1000;
        for (size_t i = 0; i < n; i++) {
            if (!appendSample(0)) return false;
        }
        return true;
    }

    void release() @nogc nothrow {
        if (ptr !is null) {
            free(ptr);
            ptr = null;
        }
        len = 0;
        cap = 0;
    }
}

bool synthesizePhonemesPcm16(const(Phoneme)* phs, size_t phCount, SynthConfig cfg, ref PcmBuffer outBuf) @nogc nothrow {
    if (phs is null || phCount == 0) return true;

    const float rateMul = cfg.rateMultiplier();
    const float gain = cfg.volumeGain();
    const float f0Base = cfg.effectivePitchHz();

    FormantResonator r1, r2, r3;
    LfsrNoise noise;
    float phase = 0.0f;

    for (size_t idx = 0; idx < phCount; idx++) {
        const FormantTarget cur = getFormantTarget(phs[idx]);
        const FormantTarget nxt = (idx + 1 < phCount) ? getFormantTarget(phs[idx + 1]) : cur;

        const float durSec = (cur.durationMs / 1000.0f) / rateMul;
        const size_t samples = cast(size_t) clampVal(cast(int)(durSec * SAMPLE_RATE_F32), 64, 44100);
        const float decl = 1.0f - 0.14f * (cast(float) idx / cast(float) phCount);

        for (size_t s = 0; s < samples; s++) {
            const float alpha = cast(float) s / cast(float) samples;
            const float f1 = cur.f1 + (nxt.f1 - cur.f1) * alpha * 0.35f;
            const float f2 = cur.f2 + (nxt.f2 - cur.f2) * alpha * 0.35f;
            const float f3 = cur.f3 + (nxt.f3 - cur.f3) * alpha * 0.35f;

            if ((s & 15) == 0) {
                r1.setCoeffs(f1, cur.bw1, SAMPLE_RATE_F32);
                r2.setCoeffs(f2, cur.bw2, SAMPLE_RATE_F32);
                r3.setCoeffs(f3, cur.bw3, SAMPLE_RATE_F32);
            }

            const float f0 = f0Base * decl;
            phase += f0 / SAMPLE_RATE_F32;
            if (phase >= 1.0f) phase -= 1.0f;

            const float voiced = (glottalPulse(phase) - 0.35f) * cur.voicedAmp;
            const float fric = noise.next() * cur.noiseAmp;
            const float exc = voiced + fric;

            float sig = r3.process(r2.process(r1.process(exc)));
            // Smooth 3ms edge envelope per segment.
            const float envIn = (s < 64) ? (cast(float) s / 64.0f) : 1.0f;
            const float envOut = (samples - s < 64) ? (cast(float)(samples - s) / 64.0f) : 1.0f;
            sig *= (envIn < envOut ? envIn : envOut) * gain * 0.55f;

            const int pcm = clampVal(cast(int)(sig * 32767.0f), -32767, 32767);
            if (!outBuf.appendSample(cast(short) pcm)) return false;
        }
    }
    return true;
}

bool synthesizeTextPcm16(const(char)[] text, SynthConfig cfg, ref PcmBuffer outBuf) @nogc nothrow {
    Phoneme[1024] phs;
    const size_t n = textToPhonemes(text, phs.ptr, phs.length);
    return synthesizePhonemesPcm16(phs.ptr, n, cfg, outBuf);
}

/// Allocates and encodes a 44-byte RIFF PCM WAV buffer (`outLen` bytes). Caller frees via `free`.
ubyte* encodeWavAlloc(const(short)* samples, size_t sampleCount, uint sampleRate, out size_t outLen) @nogc nothrow {
    const uint dataBytes = cast(uint)(sampleCount * 2);
    const uint riffSize = 36 + dataBytes;
    outLen = 44 + dataBytes;
    auto buf = cast(ubyte*) malloc(outLen);
    if (buf is null) {
        outLen = 0;
        return null;
    }

    void writeU32(size_t off, uint v) {
        buf[off + 0] = cast(ubyte)(v & 0xFF);
        buf[off + 1] = cast(ubyte)((v >> 8) & 0xFF);
        buf[off + 2] = cast(ubyte)((v >> 16) & 0xFF);
        buf[off + 3] = cast(ubyte)((v >> 24) & 0xFF);
    }

    void writeU16(size_t off, ushort v) {
        buf[off + 0] = cast(ubyte)(v & 0xFF);
        buf[off + 1] = cast(ubyte)((v >> 8) & 0xFF);
    }

    buf[0 .. 4] = cast(ubyte[4]) "RIFF";
    writeU32(4, riffSize);
    buf[8 .. 12] = cast(ubyte[4]) "WAVE";
    buf[12 .. 16] = cast(ubyte[4]) "fmt ";
    writeU32(16, 16);
    writeU16(20, 1);
    writeU16(22, 1);
    writeU32(24, sampleRate);
    writeU32(28, sampleRate * 2);
    writeU16(32, 2);
    writeU16(34, 16);
    buf[36 .. 40] = cast(ubyte[4]) "data";
    writeU32(40, dataBytes);
    if (dataBytes > 0 && samples !is null) {
        memcpy(buf + 44, samples, dataBytes);
    }
    return buf;
}

unittest {
    PcmBuffer buf;
    scope (exit) buf.release();
    SynthConfig cfg;
    assert(synthesizeTextPcm16("Systems online.", cfg, buf));
    assert(buf.len > 2000);
    size_t wavLen = 0;
    auto wav = encodeWavAlloc(buf.ptr, buf.len, SAMPLE_RATE, wavLen);
    assert(wav !is null);
    assert(wavLen == 44 + buf.len * 2);
    assert(wav[0] == 'R' && wav[1] == 'I' && wav[2] == 'F' && wav[3] == 'F');
    free(wav);
}
