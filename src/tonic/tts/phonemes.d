// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Rule-based English text normalizer & grapheme-to-phoneme inventory (-betterC compatible).

module tonic.tts.phonemes;

enum Phoneme : ubyte {
    sil,
    aa,
    ae,
    ah,
    ao,
    aw,
    ay,
    eh,
    er,
    ey,
    ih,
    iy,
    ow,
    oy,
    uh,
    uw,
    b,
    ch,
    d,
    dh,
    f,
    g,
    hh,
    jh,
    k,
    l,
    m,
    n,
    ng,
    p,
    r,
    s,
    sh,
    t,
    th,
    v,
    w,
    y,
    z,
}

struct FormantTarget {
    float f1;
    float f2;
    float f3;
    float bw1;
    float bw2;
    float bw3;
    float voicedAmp;
    float noiseAmp;
    float durationMs;
}

FormantTarget getFormantTarget(Phoneme ph) @nogc nothrow pure @safe {
    final switch (ph) {
        case Phoneme.sil: return FormantTarget(400, 1200, 2500, 100, 150, 200, 0.0f, 0.0f, 75.0f);
        case Phoneme.aa:  return FormantTarget(730, 1090, 2440, 80, 110, 160, 0.90f, 0.02f, 110.0f);
        case Phoneme.ae:  return FormantTarget(660, 1720, 2410, 80, 110, 160, 0.90f, 0.02f, 105.0f);
        case Phoneme.ah:  return FormantTarget(620, 1220, 2550, 80, 110, 160, 0.86f, 0.02f, 85.0f);
        case Phoneme.ao:  return FormantTarget(570,  840, 2410, 80, 100, 160, 0.90f, 0.02f, 110.0f);
        case Phoneme.aw:  return FormantTarget(700, 1000, 2400, 80, 110, 160, 0.88f, 0.02f, 130.0f);
        case Phoneme.ay:  return FormantTarget(680, 1450, 2450, 80, 110, 160, 0.88f, 0.02f, 130.0f);
        case Phoneme.eh:  return FormantTarget(530, 1840, 2480, 75, 110, 160, 0.88f, 0.02f, 95.0f);
        case Phoneme.er:  return FormantTarget(490, 1350, 1690, 75, 105, 150, 0.84f, 0.02f, 105.0f);
        case Phoneme.ey:  return FormantTarget(440, 2080, 2700, 75, 110, 160, 0.88f, 0.02f, 120.0f);
        case Phoneme.ih:  return FormantTarget(390, 1990, 2550, 70, 110, 160, 0.85f, 0.02f, 80.0f);
        case Phoneme.iy:  return FormantTarget(270, 2290, 3010, 65, 105, 160, 0.86f, 0.02f, 105.0f);
        case Phoneme.ow:  return FormantTarget(450,  880, 2400, 75, 100, 160, 0.88f, 0.02f, 120.0f);
        case Phoneme.oy:  return FormantTarget(500, 1100, 2450, 75, 105, 160, 0.88f, 0.02f, 130.0f);
        case Phoneme.uh:  return FormantTarget(440, 1020, 2240, 75, 105, 160, 0.84f, 0.02f, 85.0f);
        case Phoneme.uw:  return FormantTarget(300,  870, 2240, 65, 100, 160, 0.86f, 0.02f, 105.0f);
        case Phoneme.b:   return FormantTarget(220,  900, 2100, 90, 130, 180, 0.35f, 0.10f, 45.0f);
        case Phoneme.ch:  return FormantTarget(350, 2100, 2900, 140, 220, 320, 0.0f, 0.55f, 70.0f);
        case Phoneme.d:   return FormantTarget(250, 1750, 2600, 90, 130, 180, 0.38f, 0.12f, 45.0f);
        case Phoneme.dh:  return FormantTarget(320, 1600, 2500, 110, 170, 240, 0.48f, 0.25f, 55.0f);
        case Phoneme.f:   return FormantTarget(450, 1350, 2500, 150, 240, 340, 0.0f, 0.42f, 75.0f);
        case Phoneme.g:   return FormantTarget(240, 1450, 2200, 90, 130, 180, 0.36f, 0.10f, 48.0f);
        case Phoneme.hh:  return FormantTarget(550, 1500, 2500, 140, 200, 260, 0.08f, 0.38f, 60.0f);
        case Phoneme.jh:  return FormantTarget(320, 2000, 2800, 120, 180, 260, 0.42f, 0.40f, 68.0f);
        case Phoneme.k:   return FormantTarget(300, 1500, 2300, 120, 180, 240, 0.0f, 0.32f, 55.0f);
        case Phoneme.l:   return FormantTarget(360, 1050, 2650, 75, 110, 160, 0.72f, 0.02f, 68.0f);
        case Phoneme.m:   return FormantTarget(280,  950, 2250, 75, 120, 170, 0.68f, 0.01f, 70.0f);
        case Phoneme.n:   return FormantTarget(280, 1550, 2550, 75, 120, 170, 0.68f, 0.01f, 68.0f);
        case Phoneme.ng:  return FormantTarget(280, 1300, 2300, 80, 125, 175, 0.66f, 0.01f, 72.0f);
        case Phoneme.p:   return FormantTarget(250, 1000, 2200, 120, 180, 240, 0.0f, 0.28f, 52.0f);
        case Phoneme.r:   return FormantTarget(380, 1200, 1650, 80, 110, 150, 0.74f, 0.02f, 68.0f);
        case Phoneme.s:   return FormantTarget(400, 2400, 3200, 160, 260, 360, 0.0f, 0.62f, 82.0f);
        case Phoneme.sh:  return FormantTarget(360, 1950, 2750, 150, 240, 340, 0.0f, 0.58f, 82.0f);
        case Phoneme.t:   return FormantTarget(280, 1800, 2700, 120, 180, 240, 0.0f, 0.35f, 52.0f);
        case Phoneme.th:  return FormantTarget(420, 1650, 2600, 150, 230, 320, 0.0f, 0.38f, 72.0f);
        case Phoneme.v:   return FormantTarget(340, 1250, 2400, 110, 170, 240, 0.46f, 0.28f, 65.0f);
        case Phoneme.w:   return FormantTarget(310,  760, 2200, 75, 105, 160, 0.78f, 0.02f, 68.0f);
        case Phoneme.y:   return FormantTarget(290, 2150, 2950, 75, 105, 160, 0.78f, 0.02f, 65.0f);
        case Phoneme.z:   return FormantTarget(340, 2150, 2950, 120, 180, 260, 0.48f, 0.45f, 75.0f);
    }
}

private char toLowerAscii(char c) @nogc nothrow pure @safe {
    return (c >= 'A' && c <= 'Z') ? cast(char)(c + 32) : c;
}

private bool isAlpha(char c) @nogc nothrow pure @safe {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z');
}

/// Converts UTF-8/ASCII English text into a sequence of phonemes in `outBuf`.
/// Returns number of phonemes written (capped at `outCap`).
size_t textToPhonemes(const(char)[] text, Phoneme* outBuf, size_t outCap) @nogc nothrow {
    if (outBuf is null || outCap == 0) return 0;
    size_t count = 0;

    void push(Phoneme p) @nogc nothrow {
        if (count < outCap) {
            outBuf[count++] = p;
        }
    }

    size_t i = 0;
    while (i < text.length && count < outCap) {
        const char ch = text[i];
        if (ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r') {
            if (count > 0 && outBuf[count - 1] != Phoneme.sil) {
                push(Phoneme.sil);
            }
            i++;
            continue;
        }
        if (ch == '.' || ch == ',' || ch == '!' || ch == '?' || ch == ';' || ch == ':') {
            push(Phoneme.sil);
            i++;
            continue;
        }
        if (ch >= '0' && ch <= '9') {
            final switch (ch - '0') {
                case 0: push(Phoneme.z); push(Phoneme.iy); push(Phoneme.r); push(Phoneme.ow); break;
                case 1: push(Phoneme.w); push(Phoneme.ah); push(Phoneme.n); break;
                case 2: push(Phoneme.t); push(Phoneme.uw); break;
                case 3: push(Phoneme.th); push(Phoneme.r); push(Phoneme.iy); break;
                case 4: push(Phoneme.f); push(Phoneme.ao); push(Phoneme.r); break;
                case 5: push(Phoneme.f); push(Phoneme.ay); push(Phoneme.v); break;
                case 6: push(Phoneme.s); push(Phoneme.ih); push(Phoneme.k); push(Phoneme.s); break;
                case 7: push(Phoneme.s); push(Phoneme.eh); push(Phoneme.v); push(Phoneme.eh); push(Phoneme.n); break;
                case 8: push(Phoneme.ey); push(Phoneme.t); break;
                case 9: push(Phoneme.n); push(Phoneme.ay); push(Phoneme.n); break;
            }
            i++;
            continue;
        }
        if (!isAlpha(ch)) {
            i++;
            continue;
        }

        const char c0 = toLowerAscii(ch);
        const char c1 = (i + 1 < text.length) ? toLowerAscii(text[i + 1]) : '\0';

        // Two-letter digraphs
        if (c0 == 's' && c1 == 'h') { push(Phoneme.sh); i += 2; continue; }
        if (c0 == 'c' && c1 == 'h') { push(Phoneme.ch); i += 2; continue; }
        if (c0 == 't' && c1 == 'h') { push(Phoneme.th); i += 2; continue; }
        if (c0 == 'p' && c1 == 'h') { push(Phoneme.f);  i += 2; continue; }
        if (c0 == 'n' && c1 == 'g') { push(Phoneme.ng); i += 2; continue; }
        if (c0 == 'e' && c1 == 'e') { push(Phoneme.iy); i += 2; continue; }
        if (c0 == 'o' && c1 == 'o') { push(Phoneme.uw); i += 2; continue; }
        if (c0 == 'o' && c1 == 'u') { push(Phoneme.aw); i += 2; continue; }
        if (c0 == 'a' && c1 == 'i') { push(Phoneme.ey); i += 2; continue; }
        if (c0 == 'a' && c1 == 'y') { push(Phoneme.ey); i += 2; continue; }

        switch (c0) {
            case 'a': push(Phoneme.ae); break;
            case 'b': push(Phoneme.b); break;
            case 'c': push((c1 == 'e' || c1 == 'i' || c1 == 'y') ? Phoneme.s : Phoneme.k); break;
            case 'd': push(Phoneme.d); break;
            case 'e': push(Phoneme.eh); break;
            case 'f': push(Phoneme.f); break;
            case 'g': push((c1 == 'e' || c1 == 'i' || c1 == 'y') ? Phoneme.jh : Phoneme.g); break;
            case 'h': push(Phoneme.hh); break;
            case 'i': push(Phoneme.ih); break;
            case 'j': push(Phoneme.jh); break;
            case 'k': push(Phoneme.k); break;
            case 'l': push(Phoneme.l); break;
            case 'm': push(Phoneme.m); break;
            case 'n': push(Phoneme.n); break;
            case 'o': push(Phoneme.aa); break;
            case 'p': push(Phoneme.p); break;
            case 'q': push(Phoneme.k); push(Phoneme.w); break;
            case 'r': push(Phoneme.r); break;
            case 's': push(Phoneme.s); break;
            case 't': push(Phoneme.t); break;
            case 'u': push(Phoneme.ah); break;
            case 'v': push(Phoneme.v); break;
            case 'w': push(Phoneme.w); break;
            case 'x': push(Phoneme.k); push(Phoneme.s); break;
            case 'y': push(Phoneme.y); break;
            case 'z': push(Phoneme.z); break;
            default: break;
        }
        i++;
    }
    return count;
}

unittest {
    Phoneme[64] buf;
    auto n = textToPhonemes("Hello 42!", buf.ptr, buf.length);
    assert(n > 5);
    assert(buf[0] == Phoneme.hh);
}
