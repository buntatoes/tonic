// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Bounded W3C SRGS XML, SAPI 5 XML, and plain phrase-list grammar parser (-betterC).

module tonic.asr.srgs;

import core.stdc.stdlib : malloc, free;
import core.stdc.string : memcpy;

enum size_t MAX_GRAMMAR_PHRASES = 64;
enum size_t MAX_PHRASE_LEN = 128;

struct GrammarPhrase {
    char[MAX_PHRASE_LEN] text = 0;
    size_t len = 0;

    const(char)[] slice() const return @nogc nothrow pure @safe {
        return text[0 .. len];
    }
}

struct ParsedGrammar {
    GrammarPhrase[MAX_GRAMMAR_PHRASES] phrases;
    size_t count = 0;

    bool addPhrase(const(char)[] raw) @nogc nothrow {
        size_t s = 0;
        size_t e = raw.length;
        while (s < e && (raw[s] == ' ' || raw[s] == '\t' || raw[s] == '\r' || raw[s] == '\n')) s++;
        while (e > s && (raw[e - 1] == ' ' || raw[e - 1] == '\t' || raw[e - 1] == '\r' || raw[e - 1] == '\n')) e--;
        if (s >= e || count >= MAX_GRAMMAR_PHRASES) return false;

        const trimmed = raw[s .. e];
        for (size_t i = 0; i < count; i++) {
            if (phrases[i].len == trimmed.length) {
                bool same = true;
                for (size_t k = 0; k < trimmed.length; k++) {
                    if (phrases[i].text[k] != trimmed[k]) {
                        same = false;
                        break;
                    }
                }
                if (same) return true;
            }
        }

        const size_t n = (trimmed.length < MAX_PHRASE_LEN - 1) ? trimmed.length : MAX_PHRASE_LEN - 1;
        memcpy(phrases[count].text.ptr, trimmed.ptr, n);
        phrases[count].text[n] = 0;
        phrases[count].len = n;
        count++;
        return true;
    }
}

private bool eqIgnoreCase(const(char)[] a, const(char)[] b) @nogc nothrow pure @safe {
    if (a.length != b.length) return false;
    for (size_t i = 0; i < a.length; i++) {
        char ca = a[i];
        char cb = b[i];
        if (ca >= 'A' && ca <= 'Z') ca = cast(char)(ca + 32);
        if (cb >= 'A' && cb <= 'Z') cb = cast(char)(cb + 32);
        if (ca != cb) return false;
    }
    return true;
}

private bool containsIgnoreCase(const(char)[] hay, const(char)[] needle) @nogc nothrow pure @safe {
    if (needle.length == 0 || hay.length < needle.length) return false;
    for (size_t i = 0; i <= hay.length - needle.length; i++) {
        if (eqIgnoreCase(hay[i .. i + needle.length], needle)) return true;
    }
    return false;
}

/// Parses UTF-8 or UTF-16LE XML (W3C SRGS or SAPI 5 XML) or plain line-separated phrases.
/// Rejects compiled binary CFG blobs cleanly (returns false).
bool parseGrammarBytes(const(ubyte)* data, size_t len, ref ParsedGrammar outGram) @nogc nothrow {
    if (data is null || len == 0) return false;

    // Normalize UTF-16LE (BOM FF FE or interleaved null bytes) to ASCII/UTF-8 scratch buffer.
    const(char)* utf8Ptr = cast(const(char)*) data;
    size_t utf8Len = len;
    char* scratch = null;
    scope (exit) {
        if (scratch !is null) free(scratch);
    }

    const bool hasBom16 = (len >= 2 && data[0] == 0xFF && data[1] == 0xFE);
    const bool looksAscii16 = (len >= 4 && data[1] == 0 && data[3] == 0 &&
                               (data[0] == '<' || (data[0] >= 0x20 && data[0] < 0x7F && data[2] >= 0x20 && data[2] < 0x7F)));
    const bool isUtf16Le = hasBom16 || looksAscii16;
    if (isUtf16Le) {
        size_t start = hasBom16 ? 2 : 0;
        const size_t maxUnits = (len - start) / 2;
        scratch = cast(char*) malloc(maxUnits + 1);
        if (scratch is null) return false;
        size_t k = 0;
        for (size_t p = start; p + 1 < len; p += 2) {
            const ushort u = cast(ushort)(data[p] | (data[p + 1] << 8));
            if (u == 0) continue;
            if (u < 0x20 && u != '\t' && u != '\r' && u != '\n') return false;
            scratch[k++] = (u < 128) ? cast(char) u : '?';
        }
        scratch[k] = 0;
        utf8Ptr = scratch;
        utf8Len = k;
    } else {
        // Reject compiled binary SAPI CFG blobs (control bytes).
        const size_t sample = (len < 64) ? len : 64;
        for (size_t i = 0; i < sample; i++) {
            const ubyte b = data[i];
            if (b < 0x20 && b != '\t' && b != '\r' && b != '\n') return false;
        }
    }

    const text = utf8Ptr[0 .. utf8Len];
    const bool looksXml = containsIgnoreCase(text, "<grammar") ||
                          containsIgnoreCase(text, "<rule") ||
                          containsIgnoreCase(text, "<item") ||
                          containsIgnoreCase(text, "<p>");

    if (!looksXml) {
        size_t lineStart = 0;
        for (size_t i = 0; i <= text.length; i++) {
            if (i == text.length || text[i] == '\n' || text[i] == ';') {
                if (i > lineStart) outGram.addPhrase(text[lineStart .. i]);
                lineStart = i + 1;
            }
        }
        return outGram.count > 0;
    }

    // Extract text inside <item>...</item> or SAPI <P>...</P>.
    size_t i = 0;
    while (i < text.length) {
        if (text[i] == '<') {
            size_t end = i + 1;
            while (end < text.length && text[end] != '>') end++;
            if (end >= text.length) break;
            const tag = text[i + 1 .. end];
            if (tag.length > 0 && tag[0] != '/' && tag[0] != '?' && tag[0] != '!' &&
                (eqIgnoreCase(tag.length >= 4 ? tag[0 .. 4] : tag, "item") ||
                 eqIgnoreCase(tag, "p") ||
                 (tag.length >= 2 && eqIgnoreCase(tag[0 .. 2], "p ")))) {
                const bool selfClosing = (tag.length > 0 && tag[tag.length - 1] == '/');
                if (!selfClosing) {
                    size_t bodyStart = end + 1;
                    size_t j = bodyStart;
                    char[MAX_PHRASE_LEN] phraseBuf = 0;
                    size_t pLen = 0;
                    int depth = 1;
                    while (j < text.length && depth > 0) {
                        if (text[j] == '<') {
                            size_t te = j + 1;
                            while (te < text.length && text[te] != '>') te++;
                            if (te >= text.length) break;
                            const inner = text[j + 1 .. te];
                            if (inner.length > 0 && inner[0] == '/') {
                                if (containsIgnoreCase(inner, "item") || eqIgnoreCase(inner, "/p")) {
                                    depth--;
                                    if (depth == 0) {
                                        j = te + 1;
                                        break;
                                    }
                                }
                            } else if (containsIgnoreCase(inner, "item")) {
                                depth++;
                            }
                            if (pLen > 0 && pLen + 1 < MAX_PHRASE_LEN && phraseBuf[pLen - 1] != ' ') {
                                phraseBuf[pLen++] = ' ';
                            }
                            j = te + 1;
                            continue;
                        }
                        if (pLen + 1 < MAX_PHRASE_LEN) {
                            const char c = (text[j] == '\n' || text[j] == '\r' || text[j] == '\t') ? ' ' : text[j];
                            if (!(c == ' ' && (pLen == 0 || phraseBuf[pLen - 1] == ' '))) {
                                phraseBuf[pLen++] = c;
                            }
                        }
                        j++;
                    }
                    if (pLen > 0) outGram.addPhrase(phraseBuf[0 .. pLen]);
                    i = j;
                    continue;
                }
            }
            i = end + 1;
        } else {
            i++;
        }
    }
    return outGram.count > 0;
}

unittest {
    const srgs = `<grammar><rule id="cmd"><one-of><item>attack</item><item>hold position</item></one-of></rule></grammar>`;
    ParsedGrammar g;
    assert(parseGrammarBytes(cast(const(ubyte)*) srgs.ptr, srgs.length, g));
    assert(g.count == 2);

    const sapi = `<GRAMMAR><RULE NAME="main"><L><P>reload</P><P>extract</P></L></RULE></GRAMMAR>`;
    ParsedGrammar g2;
    assert(parseGrammarBytes(cast(const(ubyte)*) sapi.ptr, sapi.length, g2));
    assert(g2.count == 2);

    const ubyte[8] binBlob = [0x01, 0x00, 0x04, 0x00, 0x10, 0x00, 0x02, 0x03];
    ParsedGrammar g3;
    assert(!parseGrammarBytes(binBlob.ptr, binBlob.length, g3));
}
