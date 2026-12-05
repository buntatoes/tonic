// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Radix-2 FFT, Mel filterbank, MFCC feature extractor, and banded DTW (-betterC compatible).

module tonic.asr.mfcc;

import core.stdc.math : cosf, sinf, logf, log10f, powf, fabsf;

enum size_t FFT_SIZE = 512;
enum size_t NUM_MEL_BANDS = 26;
enum size_t NUM_CEPSTRAL = 13;
enum float PI_F32 = 3.14159265358979323846f;

struct Complex {
    float re = 0.0f;
    float im = 0.0f;
}

/// In-place Radix-2 Cooley-Tukey FFT over `FFT_SIZE` samples.
void fftRadix2(Complex* buf) @nogc nothrow {
    if (buf is null) return;

    // Bit-reversal permutation
    size_t j = 0;
    for (size_t i = 0; i < FFT_SIZE; i++) {
        if (i < j) {
            const Complex tmp = buf[i];
            buf[i] = buf[j];
            buf[j] = tmp;
        }
        size_t bit = FFT_SIZE >> 1;
        while (bit != 0 && (j & bit) != 0) {
            j ^= bit;
            bit >>= 1;
        }
        j |= bit;
    }

    for (size_t len = 2; len <= FFT_SIZE; len <<= 1) {
        const float angle = -2.0f * PI_F32 / cast(float) len;
        const Complex wlen = Complex(cosf(angle), sinf(angle));
        const size_t half = len >> 1;
        for (size_t i = 0; i < FFT_SIZE; i += len) {
            Complex w = Complex(1.0f, 0.0f);
            for (size_t k = 0; k < half; k++) {
                const Complex u = buf[i + k];
                const Complex t = buf[i + k + half];
                const Complex v = Complex(w.re * t.re - w.im * t.im, w.re * t.im + w.im * t.re);
                buf[i + k] = Complex(u.re + v.re, u.im + v.im);
                buf[i + k + half] = Complex(u.re - v.re, u.im - v.im);
                w = Complex(w.re * wlen.re - w.im * wlen.im, w.re * wlen.im + w.im * wlen.re);
            }
        }
    }
}

private float hzToMel(float hz) @nogc nothrow {
    return 2595.0f * log10f(1.0f + hz / 700.0f);
}

private float melToHz(float mel) @nogc nothrow {
    return 700.0f * (powf(10.0f, mel / 2595.0f) - 1.0f);
}

/// Computes `NUM_CEPSTRAL` static MFCCs for a single 16 kHz audio frame (`frameLen <= FFT_SIZE`).
void computeFrameMfcc(const(short)* samples, size_t frameLen, float sampleRate, float* outCepstral) @nogc nothrow {
    if (samples is null || outCepstral is null || frameLen == 0) return;
    const size_t n = (frameLen > FFT_SIZE) ? FFT_SIZE : frameLen;

    Complex[FFT_SIZE] spec;
    float prev = 0.0f;
    for (size_t i = 0; i < n; i++) {
        const float cur = cast(float) samples[i] / 32768.0f;
        const float pre = cur - 0.97f * prev;
        prev = cur;
        const float win = 0.54f - 0.46f * cosf(2.0f * PI_F32 * cast(float) i / cast(float)(n > 1 ? n - 1 : 1));
        spec[i] = Complex(pre * win, 0.0f);
    }

    fftRadix2(spec.ptr);

    float[FFT_SIZE / 2 + 1] powSpec;
    for (size_t k = 0; k <= FFT_SIZE / 2; k++) {
        powSpec[k] = (spec[k].re * spec[k].re + spec[k].im * spec[k].im) / cast(float) FFT_SIZE;
    }

    const float melMin = hzToMel(80.0f);
    const float melMax = hzToMel(sampleRate * 0.48f);
    float[NUM_MEL_BANDS + 2] melPts;
    for (size_t m = 0; m < NUM_MEL_BANDS + 2; m++) {
        const float mel = melMin + (melMax - melMin) * cast(float) m / cast(float)(NUM_MEL_BANDS + 1);
        melPts[m] = (melToHz(mel) * cast(float)(FFT_SIZE + 1)) / sampleRate;
    }

    float[NUM_MEL_BANDS] logMel;
    for (size_t m = 0; m < NUM_MEL_BANDS; m++) {
        const float left = melPts[m];
        const float center = melPts[m + 1];
        const float right = melPts[m + 2];
        float energy = 1e-10f;
        for (size_t k = 1; k <= FFT_SIZE / 2; k++) {
            const float fk = cast(float) k;
            float w = 0.0f;
            if (fk >= left && fk <= center && center > left) {
                w = (fk - left) / (center - left);
            } else if (fk > center && fk <= right && right > center) {
                w = (right - fk) / (right - center);
            }
            energy += powSpec[k] * w;
        }
        logMel[m] = logf(energy);
    }

    // DCT-II
    for (size_t c = 0; c < NUM_CEPSTRAL; c++) {
        float sum = 0.0f;
        for (size_t m = 0; m < NUM_MEL_BANDS; m++) {
            sum += logMel[m] * cosf(PI_F32 * cast(float) c * (cast(float) m + 0.5f) / cast(float) NUM_MEL_BANDS);
        }
        outCepstral[c] = sum;
    }
}

/// Sakoe-Chiba banded L1 DTW normalized distance between two cepstral sequences.
float bandedDtwDistance(const(float)* seqA, size_t framesA,
                        const(float)* seqB, size_t framesB,
                        size_t featDim, size_t bandRadius) @nogc nothrow {
    if (framesA == 0 || framesB == 0 || featDim == 0) return 1e9f;
    enum size_t MAX_F = 128;
    if (framesA > MAX_F || framesB > MAX_F) return 1e9f;

    float[MAX_F] prevRow;
    float[MAX_F] curRow;
    for (size_t j = 0; j < framesB; j++) prevRow[j] = 1e9f;
    prevRow[0] = 0.0f;

    for (size_t i = 0; i < framesA; i++) {
        for (size_t j = 0; j < framesB; j++) curRow[j] = 1e9f;
        const size_t jCenter = (i * framesB) / framesA;
        const size_t jLo = (jCenter > bandRadius) ? jCenter - bandRadius : 0;
        const size_t jHi = (jCenter + bandRadius < framesB) ? jCenter + bandRadius : framesB - 1;

        for (size_t j = jLo; j <= jHi; j++) {
            float d = 0.0f;
            const(float)* a = seqA + i * featDim;
            const(float)* b = seqB + j * featDim;
            for (size_t k = 0; k < featDim; k++) d += fabsf(a[k] - b[k]);

            float best = prevRow[j];
            if (j > 0 && curRow[j - 1] < best) best = curRow[j - 1];
            if (j > 0 && prevRow[j - 1] < best) best = prevRow[j - 1];
            curRow[j] = d + best;
        }
        prevRow[0 .. framesB] = curRow[0 .. framesB];
    }
    return prevRow[framesB - 1] / cast(float)(framesA + framesB);
}

unittest {
    short[512] tone;
    for (size_t i = 0; i < tone.length; i++) {
        tone[i] = cast(short)(8000.0f * sinf(2.0f * PI_F32 * 440.0f * cast(float) i / 16000.0f));
    }
    float[NUM_CEPSTRAL] mfccA;
    computeFrameMfcc(tone.ptr, tone.length, 16000.0f, mfccA.ptr);
    assert(bandedDtwDistance(mfccA.ptr, 1, mfccA.ptr, 1, NUM_CEPSTRAL, 2) < 1e-4f);
}
