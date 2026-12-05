// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Windows SAPI 5 ISpObjectTokenCategory, ISpObjectToken, and IEnumSpObjectTokens (-betterC).

module tonic.sapi.token;

import core.stdc.stdlib : calloc, free;
import core.stdc.string : memcpy;
import tonic.com.abi;
import tonic.sapi.state;
import tonic.sapi.winmm;

immutable char[] TONIC_VOICE_TOKEN_ID = `HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Speech\Voices\Tokens\TonicEnglish`;
immutable char[] TONIC_RECO_TOKEN_ID = `HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Speech\Recognizers\Tokens\TonicEnglish`;
immutable char[] TONIC_VOICE_CAT_ID = `HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Speech\Voices`;
immutable char[] TONIC_VOICE_NAME = "Tonic English";

private bool eqAsciiIgnoreCase(const(char)[] a, const(char)[] b) @nogc nothrow pure @safe {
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

struct SpObjectToken {
    const(ISpObjectTokenVtbl)* lpVtbl = &g_tokenVtbl;
    ComRefCount refs;
    char[256] idBuf = 0;
    size_t idLen = 0;
    bool isRecognizer = false;

    static SpObjectToken* createDefault(bool reco = false) @nogc nothrow {
        auto self = cast(SpObjectToken*) calloc(1, SpObjectToken.sizeof);
        if (self is null) return null;
        *self = SpObjectToken.init;
        self.refs = ComRefCount(1);
        self.isRecognizer = reco;
        const src = reco ? TONIC_RECO_TOKEN_ID : TONIC_VOICE_TOKEN_ID;
        self.idLen = (src.length < 255) ? src.length : 255;
        memcpy(self.idBuf.ptr, src.ptr, self.idLen);
        objectCreated();
        return self;
    }
}

struct SpObjectTokenEnum {
    const(IEnumSpObjectTokensVtbl)* lpVtbl = &g_enumVtbl;
    ComRefCount refs;
    uint cursor = 0;
    bool isRecognizer = false;

    static SpObjectTokenEnum* create(bool reco = false) @nogc nothrow {
        auto self = cast(SpObjectTokenEnum*) calloc(1, SpObjectTokenEnum.sizeof);
        if (self is null) return null;
        *self = SpObjectTokenEnum.init;
        self.refs = ComRefCount(1);
        self.isRecognizer = reco;
        objectCreated();
        return self;
    }
}

struct SpObjectTokenCategory {
    const(ISpObjectTokenCategoryVtbl)* lpVtbl = &g_categoryVtbl;
    ComRefCount refs;
    char[256] catBuf = 0;
    size_t catLen = 0;

    static SpObjectTokenCategory* create() @nogc nothrow {
        auto self = cast(SpObjectTokenCategory*) calloc(1, SpObjectTokenCategory.sizeof);
        if (self is null) return null;
        *self = SpObjectTokenCategory.init;
        self.refs = ComRefCount(1);
        self.catLen = (TONIC_VOICE_CAT_ID.length < 255) ? TONIC_VOICE_CAT_ID.length : 255;
        memcpy(self.catBuf.ptr, TONIC_VOICE_CAT_ID.ptr, self.catLen);
        objectCreated();
        return self;
    }

    bool isRecoCategory() const @nogc nothrow pure @safe {
        const s = catBuf[0 .. catLen];
        if (s.length < 11) return false;
        for (size_t i = 0; i + 10 <= s.length; i++) {
            if (eqAsciiIgnoreCase(s[i .. i + 10], "Recognizer")) return true;
        }
        return false;
    }
}

private extern (Windows) @nogc nothrow {
    // SpObjectToken
    int tokQI(void* raw, const Guid* riid, void** ppv) {
        if (ppv is null || riid is null) return HResult.E_POINTER;
        *ppv = null;
        if (riid.eql(IID.IUnknown) || riid.eql(IID.ISpDataKey) || riid.eql(IID.ISpObjectToken)) {
            *ppv = raw;
            tokAddRef(raw);
            return HResult.S_OK;
        }
        return HResult.E_NOINTERFACE;
    }
    uint tokAddRef(void* raw) { return (cast(SpObjectToken*) raw).refs.addRef(); }
    uint tokRelease(void* raw) {
        auto self = cast(SpObjectToken*) raw;
        const uint r = self.refs.release();
        if (r == 0) {
            objectDestroyed();
            free(self);
        }
        return r;
    }
    int tokDKNotImpl4(void*, const(wchar)*, uint, const(ubyte)*) { return HResult.E_NOTIMPL; }
    int tokDKNotImpl3g(void*, const(wchar)*, uint*, ubyte*) { return HResult.E_NOTIMPL; }
    int tokDKSetStr(void*, const(wchar)*, const(wchar)*) { return HResult.S_OK; }
    int tokDKGetStr(void* raw, const(wchar)* pszValName, wchar** ppszVal) {
        if (ppszVal is null) return HResult.E_POINTER;
        *ppszVal = null;
        char[128] nameBuf;
        const size_t n = utf16zToUtf8Buf(pszValName, nameBuf.ptr, nameBuf.length);
        const name = nameBuf[0 .. n];
        const(char)[] outStr = TONIC_VOICE_NAME;
        if (n == 0 || eqAsciiIgnoreCase(name, "Name") || eqAsciiIgnoreCase(name, "")) {
            outStr = TONIC_VOICE_NAME;
        } else if (eqAsciiIgnoreCase(name, "Vendor")) {
            outStr = "Tonic";
        } else if (eqAsciiIgnoreCase(name, "Language")) {
            outStr = "409";
        } else if (eqAsciiIgnoreCase(name, "Gender")) {
            outStr = "Neutral";
        } else {
            return HResult.SPERR_NOT_FOUND;
        }
        *ppszVal = coTaskMemAllocUtf16z(outStr);
        return (*ppszVal !is null) ? HResult.S_OK : HResult.E_OUTOFMEMORY;
    }
    int tokDKSetDW(void*, const(wchar)*, uint) { return HResult.S_OK; }
    int tokDKGetDW(void*, const(wchar)*, uint* p) {
        if (p !is null) *p = 0;
        return HResult.SPERR_NOT_FOUND;
    }
    int tokDKOpenKey(void* raw, const(wchar)*, void** ppSubKey) {
        if (ppSubKey is null) return HResult.E_POINTER;
        *ppSubKey = raw;
        tokAddRef(raw);
        return HResult.S_OK;
    }
    int tokDKDelKey(void*, const(wchar)*) { return HResult.E_NOTIMPL; }
    int tokDKEnum(void*, uint, wchar** ppName) {
        if (ppName !is null) *ppName = null;
        return HResult.SPERR_NO_MORE_ITEMS;
    }
    int tokSetId(void* raw, const(wchar)*, const(wchar)* pszTokenId, DllBool) {
        if (raw is null || pszTokenId is null) return HResult.E_INVALIDARG;
        auto self = cast(SpObjectToken*) raw;
        self.idLen = utf16zToUtf8Buf(pszTokenId, self.idBuf.ptr, self.idBuf.length);
        return HResult.S_OK;
    }
    int tokGetId(void* raw, wchar** ppszCoMemTokenId) {
        if (raw is null || ppszCoMemTokenId is null) return HResult.E_POINTER;
        auto self = cast(SpObjectToken*) raw;
        *ppszCoMemTokenId = coTaskMemAllocUtf16z(self.idBuf[0 .. self.idLen]);
        return (*ppszCoMemTokenId !is null) ? HResult.S_OK : HResult.E_OUTOFMEMORY;
    }
    int tokGetCat(void*, void** pp) {
        if (pp is null) return HResult.E_POINTER;
        auto cat = SpObjectTokenCategory.create();
        *pp = cat;
        return (cat !is null) ? HResult.S_OK : HResult.E_OUTOFMEMORY;
    }
    int tokCreateInst(void*, void*, uint, const Guid*, void** ppv) {
        if (ppv !is null) *ppv = null;
        return HResult.E_NOTIMPL;
    }
    int tokGetStorage(void*, const Guid*, const(wchar)*, const(wchar)*, uint, wchar** pp) {
        if (pp !is null) *pp = null;
        return HResult.E_NOTIMPL;
    }
    int tokRmStorage(void*, const Guid*, const(wchar)*, DllBool) { return HResult.S_OK; }
    int tokRemove(void*, const Guid*) { return HResult.S_OK; }
    int tokIsUISup(void*, const(wchar)*, void*, uint, void*, DllBool* pf) {
        if (pf !is null) *pf = DLL_FALSE;
        return HResult.S_OK;
    }
    int tokDispUI(void*, void*, const(wchar)*, const(wchar)*, void*, uint, void*) { return HResult.E_NOTIMPL; }
    int tokMatchesAttr(void*, const(wchar)*, DllBool* pf) {
        if (pf is null) return HResult.E_POINTER;
        *pf = DLL_TRUE;
        return HResult.S_OK;
    }

    // IEnumSpObjectTokens
    int enumQI(void* raw, const Guid* riid, void** ppv) {
        if (ppv is null || riid is null) return HResult.E_POINTER;
        *ppv = null;
        if (riid.eql(IID.IUnknown) || riid.eql(IID.IEnumSpObjectTokens)) {
            *ppv = raw;
            enumAddRef(raw);
            return HResult.S_OK;
        }
        return HResult.E_NOINTERFACE;
    }
    uint enumAddRef(void* raw) { return (cast(SpObjectTokenEnum*) raw).refs.addRef(); }
    uint enumRelease(void* raw) {
        auto self = cast(SpObjectTokenEnum*) raw;
        const uint r = self.refs.release();
        if (r == 0) {
            objectDestroyed();
            free(self);
        }
        return r;
    }
    int enumNext(void* raw, uint celt, void** rgelt, uint* pceltFetched) {
        if (pceltFetched !is null) *pceltFetched = 0;
        if (celt == 0) return HResult.S_OK;
        if (rgelt is null) return HResult.E_POINTER;
        auto self = cast(SpObjectTokenEnum*) raw;
        if (self.cursor == 0) {
            auto tok = SpObjectToken.createDefault(self.isRecognizer);
            if (tok is null) return HResult.E_OUTOFMEMORY;
            rgelt[0] = tok;
            self.cursor = 1;
            if (pceltFetched !is null) *pceltFetched = 1;
            return (celt == 1) ? HResult.S_OK : HResult.S_FALSE;
        }
        return HResult.S_FALSE;
    }
    int enumSkip(void* raw, uint celt) {
        auto self = cast(SpObjectTokenEnum*) raw;
        if (celt > 0) self.cursor = 1;
        return (self.cursor <= 1) ? HResult.S_OK : HResult.S_FALSE;
    }
    int enumReset(void* raw) {
        (cast(SpObjectTokenEnum*) raw).cursor = 0;
        return HResult.S_OK;
    }
    int enumClone(void* raw, void** ppEnum) {
        if (ppEnum is null) return HResult.E_POINTER;
        auto self = cast(SpObjectTokenEnum*) raw;
        auto copy = SpObjectTokenEnum.create(self.isRecognizer);
        if (copy is null) return HResult.E_OUTOFMEMORY;
        copy.cursor = self.cursor;
        *ppEnum = copy;
        return HResult.S_OK;
    }
    int enumItem(void* raw, uint index, void** ppToken) {
        if (ppToken is null) return HResult.E_POINTER;
        *ppToken = null;
        if (index != 0) return HResult.SPERR_NO_MORE_ITEMS;
        auto tok = SpObjectToken.createDefault((cast(SpObjectTokenEnum*) raw).isRecognizer);
        *ppToken = tok;
        return (tok !is null) ? HResult.S_OK : HResult.E_OUTOFMEMORY;
    }
    int enumGetCount(void*, uint* pCount) {
        if (pCount is null) return HResult.E_POINTER;
        *pCount = 1;
        return HResult.S_OK;
    }

    // SpObjectTokenCategory
    int catQI(void* raw, const Guid* riid, void** ppv) {
        if (ppv is null || riid is null) return HResult.E_POINTER;
        *ppv = null;
        if (riid.eql(IID.IUnknown) || riid.eql(IID.ISpDataKey) || riid.eql(IID.ISpObjectTokenCategory)) {
            *ppv = raw;
            catAddRef(raw);
            return HResult.S_OK;
        }
        return HResult.E_NOINTERFACE;
    }
    uint catAddRef(void* raw) { return (cast(SpObjectTokenCategory*) raw).refs.addRef(); }
    uint catRelease(void* raw) {
        auto self = cast(SpObjectTokenCategory*) raw;
        const uint r = self.refs.release();
        if (r == 0) {
            objectDestroyed();
            free(self);
        }
        return r;
    }
    int catSetId(void* raw, const(wchar)* pszCategoryId, DllBool) {
        if (raw is null || pszCategoryId is null) return HResult.E_INVALIDARG;
        auto self = cast(SpObjectTokenCategory*) raw;
        self.catLen = utf16zToUtf8Buf(pszCategoryId, self.catBuf.ptr, self.catBuf.length);
        return HResult.S_OK;
    }
    int catGetId(void* raw, wchar** ppszCoMemId) {
        if (raw is null || ppszCoMemId is null) return HResult.E_POINTER;
        auto self = cast(SpObjectTokenCategory*) raw;
        *ppszCoMemId = coTaskMemAllocUtf16z(self.catBuf[0 .. self.catLen]);
        return (*ppszCoMemId !is null) ? HResult.S_OK : HResult.E_OUTOFMEMORY;
    }
    int catGetDataKey(void* raw, int, void** ppDK) {
        if (ppDK is null) return HResult.E_POINTER;
        *ppDK = raw;
        catAddRef(raw);
        return HResult.S_OK;
    }
    int catEnumTokens(void* raw, const(wchar)*, const(wchar)*, void** ppEnum) {
        if (ppEnum is null) return HResult.E_POINTER;
        auto self = cast(SpObjectTokenCategory*) raw;
        auto en = SpObjectTokenEnum.create(self.isRecoCategory());
        *ppEnum = en;
        return (en !is null) ? HResult.S_OK : HResult.E_OUTOFMEMORY;
    }
    int catSetDefToken(void*, const(wchar)*) { return HResult.S_OK; }
    int catGetDefToken(void* raw, wchar** ppszId) {
        if (ppszId is null) return HResult.E_POINTER;
        auto self = cast(SpObjectTokenCategory*) raw;
        *ppszId = coTaskMemAllocUtf16z(self.isRecoCategory() ? TONIC_RECO_TOKEN_ID : TONIC_VOICE_TOKEN_ID);
        return (*ppszId !is null) ? HResult.S_OK : HResult.E_OUTOFMEMORY;
    }
}

private immutable ISpObjectTokenVtbl g_tokenVtbl = ISpObjectTokenVtbl(
    &tokQI, &tokAddRef, &tokRelease,
    &tokDKNotImpl4, &tokDKNotImpl3g, &tokDKSetStr, &tokDKGetStr,
    &tokDKSetDW, &tokDKGetDW, &tokDKOpenKey, &tokDKOpenKey,
    &tokDKDelKey, &tokDKDelKey, &tokDKEnum, &tokDKEnum,
    &tokSetId, &tokGetId, &tokGetCat, &tokCreateInst,
    &tokGetStorage, &tokRmStorage, &tokRemove, &tokIsUISup,
    &tokDispUI, &tokMatchesAttr,
);

private immutable IEnumSpObjectTokensVtbl g_enumVtbl = IEnumSpObjectTokensVtbl(
    &enumQI, &enumAddRef, &enumRelease,
    &enumNext, &enumSkip, &enumReset, &enumClone, &enumItem, &enumGetCount,
);

private immutable ISpObjectTokenCategoryVtbl g_categoryVtbl = ISpObjectTokenCategoryVtbl(
    &catQI, &catAddRef, &catRelease,
    &tokDKNotImpl4, &tokDKNotImpl3g, &tokDKSetStr, &tokDKGetStr,
    &tokDKSetDW, &tokDKGetDW, &tokDKOpenKey, &tokDKOpenKey,
    &tokDKDelKey, &tokDKDelKey, &tokDKEnum, &tokDKEnum,
    &catSetId, &catGetId, &catGetDataKey, &catEnumTokens,
    &catSetDefToken, &catGetDefToken,
);

unittest {
    auto cat = SpObjectTokenCategory.create();
    assert(cat !is null);
    void* enumPtr = null;
    assert(cat.lpVtbl.EnumTokens(cat, null, null, &enumPtr) == HResult.S_OK);
    auto en = cast(SpObjectTokenEnum*) enumPtr;
    uint count = 0;
    assert(en.lpVtbl.GetCount(en, &count) == HResult.S_OK && count == 1);
    void* tokPtr = null;
    uint fetched = 0;
    assert(en.lpVtbl.Next(en, 1, &tokPtr, &fetched) == HResult.S_OK && fetched == 1);
    auto tok = cast(SpObjectToken*) tokPtr;
    wchar* idStr = null;
    assert(tok.lpVtbl.GetId(tok, &idStr) == HResult.S_OK && idStr !is null);
    coTaskMemFree(idStr);
    tok.lpVtbl.Release(tok);
    en.lpVtbl.Release(en);
    cat.lpVtbl.Release(cat);
    assert(canUnloadNow());
}
