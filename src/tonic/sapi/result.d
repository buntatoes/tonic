// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Windows SAPI 5 ISpPhrase and ISpRecoResult COM implementations (-betterC).

module tonic.sapi.result;

import core.stdc.stdlib : calloc, free;
import core.stdc.string : memcpy;
import tonic.com.abi;
import tonic.sapi.state;
import tonic.sapi.winmm;

struct SpRecoResult {
    const(ISpRecoResultVtbl)* lpVtbl = &g_resultVtbl;
    ComRefCount refs;
    void* recoContext = null;
    char[256] phraseText = 0;
    size_t phraseLen = 0;
    char[64] ruleName = 0;
    size_t ruleLen = 0;
    float confidence = 0.9f;

    static SpRecoResult* create(void* ctx, const(char)[] text, const(char)[] rule, float conf) @nogc nothrow {
        auto self = cast(SpRecoResult*) calloc(1, SpRecoResult.sizeof);
        if (self is null) return null;
        *self = SpRecoResult.init;
        self.refs = ComRefCount(1);
        self.recoContext = ctx;
        if (ctx !is null) (cast(IUnknown*) ctx).lpVtbl.AddRef(ctx);

        self.phraseLen = (text.length < 255) ? text.length : 255;
        if (self.phraseLen > 0) memcpy(self.phraseText.ptr, text.ptr, self.phraseLen);
        self.ruleLen = (rule.length < 63) ? rule.length : 63;
        if (self.ruleLen > 0) memcpy(self.ruleName.ptr, rule.ptr, self.ruleLen);
        self.confidence = conf;
        objectCreated();
        return self;
    }

    static void destroy(SpRecoResult* self) @nogc nothrow {
        if (self is null) return;
        if (self.recoContext !is null) (cast(IUnknown*) self.recoContext).lpVtbl.Release(self.recoContext);
        objectDestroyed();
        free(self);
    }
}

private byte confidenceTier(float conf) @nogc nothrow pure @safe {
    if (conf >= 0.72f) return SP_HIGH_CONFIDENCE;
    if (conf >= 0.42f) return SP_NORMAL_CONFIDENCE;
    return SP_LOW_CONFIDENCE;
}

private extern (Windows) @nogc nothrow {
    int resQI(void* raw, const Guid* riid, void** ppv) {
        if (ppv is null || riid is null) return HResult.E_POINTER;
        *ppv = null;
        if (riid.eql(IID.IUnknown) || riid.eql(IID.ISpPhrase) || riid.eql(IID.ISpRecoResult)) {
            *ppv = raw;
            resAddRef(raw);
            return HResult.S_OK;
        }
        return HResult.E_NOINTERFACE;
    }
    uint resAddRef(void* raw) { return (cast(SpRecoResult*) raw).refs.addRef(); }
    uint resRelease(void* raw) {
        auto self = cast(SpRecoResult*) raw;
        const uint r = self.refs.release();
        if (r == 0) SpRecoResult.destroy(self);
        return r;
    }
    int resGetPhrase(void* raw, SPPHRASE** ppCoMemPhrase) {
        if (raw is null || ppCoMemPhrase is null) return HResult.E_POINTER;
        *ppCoMemPhrase = null;
        auto self = cast(SpRecoResult*) raw;

        const size_t hdrSize = SPPHRASE.sizeof + SPPHRASEELEMENT.sizeof;
        const size_t ruleBytes = (self.ruleLen + 1) * wchar.sizeof;
        const size_t textBytes = (self.phraseLen + 1) * wchar.sizeof;
        auto block = cast(ubyte*) coTaskMemAlloc(hdrSize + ruleBytes + textBytes);
        if (block is null) return HResult.E_OUTOFMEMORY;

        auto ph = cast(SPPHRASE*) block;
        *ph = SPPHRASE.init;
        auto el = cast(SPPHRASEELEMENT*)(block + SPPHRASE.sizeof);
        *el = SPPHRASEELEMENT.init;
        auto ruleW = cast(wchar*)(block + hdrSize);
        auto textW = cast(wchar*)(block + hdrSize + ruleBytes);

        for (size_t i = 0; i < self.ruleLen; i++) ruleW[i] = cast(wchar) cast(ubyte) self.ruleName[i];
        ruleW[self.ruleLen] = 0;
        for (size_t i = 0; i < self.phraseLen; i++) textW[i] = cast(wchar) cast(ubyte) self.phraseText[i];
        textW[self.phraseLen] = 0;

        el.pszDisplayText = textW;
        el.pszLexicalForm = textW;
        el.ActualConfidence = confidenceTier(self.confidence);
        el.SREngineConfidence = self.confidence;

        ph.Rule.pszName = ruleW;
        ph.Rule.ulId = 1;
        ph.Rule.ulCountOfElements = 1;
        ph.Rule.Confidence = el.ActualConfidence;
        ph.Rule.SREngineConfidence = self.confidence;
        ph.pElements = el;
        *ppCoMemPhrase = ph;
        return HResult.S_OK;
    }
    int resGetSerPhrase(void*, void** pp) {
        if (pp !is null) *pp = null;
        return HResult.E_NOTIMPL;
    }
    int resGetText(void* raw, uint, uint, DllBool, wchar** ppszCoMemText, ubyte* pbAttr) {
        if (raw is null || ppszCoMemText is null) return HResult.E_POINTER;
        auto self = cast(SpRecoResult*) raw;
        *ppszCoMemText = coTaskMemAllocUtf16z(self.phraseText[0 .. self.phraseLen]);
        if (pbAttr !is null) *pbAttr = 0x02;
        return (*ppszCoMemText !is null) ? HResult.S_OK : HResult.E_OUTOFMEMORY;
    }
    int resDiscard(void*, uint) { return HResult.S_OK; }
    int resGetTimes(void*, SPRECORESULTTIMES* pTimes) {
        if (pTimes is null) return HResult.E_POINTER;
        *pTimes = SPRECORESULTTIMES.init;
        return HResult.S_OK;
    }
    int resGetAlts(void*, uint, uint, uint, void**, uint* pcRet) {
        if (pcRet !is null) *pcRet = 0;
        return HResult.S_FALSE;
    }
    int resGetAudio(void*, uint, uint, void** ppStream) {
        if (ppStream !is null) *ppStream = null;
        return HResult.E_NOTIMPL;
    }
    int resSpeakAudio(void*, uint, uint, uint, uint* pStreamNum) {
        if (pStreamNum !is null) *pStreamNum = 0;
        return HResult.E_NOTIMPL;
    }
    int resSerialize(void*, void** pp) {
        if (pp !is null) *pp = null;
        return HResult.E_NOTIMPL;
    }
    int resScaleAudio(void*, const Guid*, const WAVEFORMATEX*) { return HResult.E_NOTIMPL; }
    int resGetRecoContext(void* raw, void** ppCtx) {
        if (raw is null || ppCtx is null) return HResult.E_POINTER;
        auto self = cast(SpRecoResult*) raw;
        *ppCtx = self.recoContext;
        if (self.recoContext !is null) (cast(IUnknown*) self.recoContext).lpVtbl.AddRef(self.recoContext);
        return HResult.S_OK;
    }
}

private immutable ISpRecoResultVtbl g_resultVtbl = ISpRecoResultVtbl(
    &resQI, &resAddRef, &resRelease,
    &resGetPhrase, &resGetSerPhrase, &resGetText, &resDiscard,
    &resGetTimes, &resGetAlts, &resGetAudio, &resSpeakAudio,
    &resSerialize, &resScaleAudio, &resGetRecoContext,
);

unittest {
    auto r = SpRecoResult.create(null, "attack", "cmd", 0.92f);
    assert(r !is null);
    wchar* txt = null;
    assert(r.lpVtbl.GetText(r, 0, SP_GETWHOLEPHRASE, DLL_TRUE, &txt, null) == HResult.S_OK);
    assert(txt !is null && txt[0] == 'a');
    coTaskMemFree(txt);
    SPPHRASE* ph = null;
    assert(r.lpVtbl.GetPhrase(r, &ph) == HResult.S_OK && ph !is null && ph.Rule.ulCountOfElements == 1);
    coTaskMemFree(ph);
    assert(r.lpVtbl.Release(r) == 0);
    assert(canUnloadNow());
}
