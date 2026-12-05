// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Lightweight W3C SSML / SAPI 5 XML prosody and break segment parser (-betterC compatible).

module tonic.tts.ssml;

import core.stdc.stdlib : atoi;
import tonic.tts.synth;

private bool startsWith(const(char)[] s, const(char)[] prefix) @nogc nothrow pure @safe {
    if (s.length < prefix.length) return false;
    for (size_t i = 0; i < prefix.length; i++) {
        char a = s[i];
        char b = prefix[i];
        if (a >= 'A' && a <= 'Z') a = cast(char)(a + 32);
        if (b >= 'A' && b <= 'Z') b = cast(char)(b + 32);
        if (a != b) return false;
    }
    return true;
}

private int findSubstr(const(char)[] hay, const(char)[] needle) @nogc nothrow pure @safe {
    if (needle.length == 0 || hay.length < needle.length) return -1;
    for (size_t i = 0; i <= hay.length - needle.length; i++) {
        if (startsWith(hay[i .. hay.length], needle)) return cast(int) i;
    }
    return -1;
}

private uint parseTimeMs(const(char)[] tag) @nogc nothrow {
    int pos = findSubstr(tag, "time=");
    if (pos < 0) pos = findSubstr(tag, "msec=");
    if (pos < 0) return 200;
    size_t i = cast(size_t) pos + 5;
    if (i < tag.length && (tag[i] == '"' || tag[i] == '\'')) i++;
    char[16] num = 0;
    size_t k = 0;
    while (i < tag.length && tag[i] >= '0' && tag[i] <= '9' && k < 15) {
        num[k++] = tag[i++];
    }
    if (k == 0) return 200;
    int val = atoi(num.ptr);
    if (val < 0) val = 0;
    return cast(uint) val;
}

/// Synthesizes plain text or SSML/SAPI XML markup into `outBuf`.
bool synthesizeSsmlOrTextPcm16(const(char)[] input, SynthConfig baseCfg, ref PcmBuffer outBuf) @nogc nothrow {
    SynthConfig cfg = baseCfg;
    size_t i = 0;
    size_t textStart = 0;

    while (i < input.length) {
        if (input[i] == '<') {
            if (i > textStart) {
                if (!synthesizeTextPcm16(input[textStart .. i], cfg, outBuf)) return false;
            }
            size_t end = i + 1;
            while (end < input.length && input[end] != '>') end++;
            if (end >= input.length) {
                textStart = i;
                break;
            }
            const tag = input[i + 1 .. end];
            if (startsWith(tag, "break") || startsWith(tag, "silence")) {
                if (!outBuf.appendSilenceMs(parseTimeMs(tag))) return false;
            } else if (startsWith(tag, "prosody")) {
                if (findSubstr(tag, "pitch=\"high\"") >= 0 || findSubstr(tag, "pitch='high'") >= 0) {
                    cfg.pitchScale = 1.25f;
                } else if (findSubstr(tag, "pitch=\"low\"") >= 0 || findSubstr(tag, "pitch='low'") >= 0) {
                    cfg.pitchScale = 0.80f;
                }
            } else if (startsWith(tag, "/prosody")) {
                cfg.pitchScale = baseCfg.pitchScale;
            }
            i = end + 1;
            textStart = i;
            continue;
        }
        i++;
    }

    if (textStart < input.length) {
        if (!synthesizeTextPcm16(input[textStart .. input.length], cfg, outBuf)) return false;
    }
    return true;
}

unittest {
    PcmBuffer buf;
    scope (exit) buf.release();
    SynthConfig cfg;
    assert(synthesizeSsmlOrTextPcm16(`<speak>Shields <break time="150ms"/> <prosody pitch="high">online</prosody></speak>`, cfg, buf));
    assert(buf.len > 4000);
}
