// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Native C ABI exports for libtonic.so (-betterC compatible).

module tonic.root;

import core.stdc.stdlib : malloc, free;
import core.stdc.string : memcpy, strlen;
import tonic.tts.synth;
import tonic.tts.ssml;

immutable char[10] TONIC_VERSION_Z = "0.1.0-dev\0";

extern (C) export @nogc nothrow {
    const(char)* tonic_version() {
        return TONIC_VERSION_Z.ptr;
    }

    uint tonic_sample_rate() {
        return SAMPLE_RATE;
    }

    int tonic_synthesize_pcm16(const(char)* textPtr, int rate, ushort volume,
                               short** outSamples, size_t* outCount) {
        if (outSamples is null || outCount is null) return -1;
        *outSamples = null;
        *outCount = 0;
        if (textPtr is null) return -1;

        const size_t textLen = strlen(textPtr);
        PcmBuffer buf;
        SynthConfig cfg;
        cfg.rate = rate;
        cfg.volume = volume;
        if (!synthesizeSsmlOrTextPcm16(textPtr[0 .. textLen], cfg, buf)) {
            buf.release();
            return -2;
        }
        if (buf.len == 0) {
            buf.release();
            return 0;
        }
        *outSamples = buf.ptr;
        *outCount = buf.len;
        return 0;
    }

    void tonic_free_pcm16(short* ptr, size_t count) {
        if (ptr !is null && count > 0) {
            free(ptr);
        }
    }
}

unittest {
    assert(tonic_sample_rate() == 22050);
    short* samples = null;
    size_t count = 0;
    assert(tonic_synthesize_pcm16("Hello Tonic\0".ptr, 0, 100, &samples, &count) == 0);
    assert(samples !is null && count > 2000);
    tonic_free_pcm16(samples, count);
}
