// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Windows SAPI 5 ISpRecognizer, ISpRecoContext, and ISpRecoGrammar COM classes (-betterC).

module tonic.sapi.recognizer;

import core.atomic : atomicLoad, atomicStore, cas;
import core.stdc.stdlib : calloc, malloc, free;
import core.stdc.string : memcpy;
import tonic.com.abi;
import tonic.asr.srgs;
import tonic.asr.grammar;
import tonic.sapi.state;
import tonic.sapi.winmm;
import tonic.sapi.notify;
import tonic.sapi.result;
import tonic.sapi.token;

struct SpRecoGrammar {
    const(ISpRecoGrammarVtbl)* lpVtbl = &g_grammarVtbl;
    ComRefCount refs;
    void* context = null;
    ulong grammarId = 0;
    SPGRAMMARSTATE grammarState = SPGRAMMARSTATE.SPGS_ENABLED;
    bool ruleActive = false;
    GrammarRecognizer engine;

    static SpRecoGrammar* create(void* ctx, ulong id) @nogc nothrow {
        auto self = cast(SpRecoGrammar*) calloc(1, SpRecoGrammar.sizeof);
        if (self is null) return null;
        *self = SpRecoGrammar.init;
        self.refs = ComRefCount(1);
        self.context = ctx;
        self.grammarId = id;
        objectCreated();
        return self;
    }
}

struct SpRecoContext {
    const(ISpRecoContextVtbl)* lpVtbl = &g_contextVtbl;
    ComRefCount refs;
    void* recognizer = null;
    NotifyState notify;
    EventQueue events;
    SPCONTEXTSTATE state = SPCONTEXTSTATE.SPCS_ENABLED;
    uint maxAlternates = 1;
    SpRecoGrammar* activeGrammar = null;

    static SpRecoContext* create(void* reco) @nogc nothrow {
        auto self = cast(SpRecoContext*) calloc(1, SpRecoContext.sizeof);
        if (self is null) return null;
        *self = SpRecoContext.init;
        self.refs = ComRefCount(1);
        self.recognizer = reco;
        if (reco !is null) (cast(IUnknown*) reco).lpVtbl.AddRef(reco);
        objectCreated();
        return self;
    }

    void pushRecognition(const(char)[] text, float conf) @nogc nothrow {
        auto res = SpRecoResult.create(&this, text, "cmd", conf);
        if (res is null) return;
        SPEVENT ev;
        ev.eEventId = SPEVENTENUM.SPEI_RECOGNITION;
        ev.elParamType = SpEventParamType.SPET_LPARAM_IS_OBJECT;
        ev.ulStreamNum = 1;
        ev.lParam = cast(ptrdiff_t) res;
        events.push(ev, notify);
    }
}

struct SpRecognizer {
    const(ISpRecognizerVtbl)* lpVtbl = &g_recognizerVtbl;
    ComRefCount refs;
    bool sharedInstance = false;
    SPRECOSTATE recoState = SPRECOSTATE.SPRST_ACTIVE;
    SpRecoContext* lastContext = null;
    WaveInCapture capture;
    shared uint captureStop = 0;
    shared uint captureThreadActive = 0;

    static SpRecognizer* create(bool isShared) @nogc nothrow {
        auto self = cast(SpRecognizer*) calloc(1, SpRecognizer.sizeof);
        if (self is null) return null;
        *self = SpRecognizer.init;
        self.refs = ComRefCount(1);
        self.sharedInstance = isShared;
        objectCreated();
        return self;
    }

    void startCaptureIfNeeded() @nogc nothrow {
        version (Windows) {
            if (!cas(&captureThreadActive, 0u, 1u)) return;
            atomicStore(captureStop, 0u);
            refs.addRef();
            if (!spawnThread(&captureWorker, &this)) {
                refs.release();
                atomicStore(captureThreadActive, 0u);
            }
        }
    }

    void stopCapture() @nogc nothrow {
        atomicStore(captureStop, 1u);
        capture.stop();
    }
}

private extern (Windows) @nogc nothrow uint captureWorker(void* param) {
    auto self = cast(SpRecognizer*) param;
    if (self is null) return 0;
    scope (exit) {
        self.capture.stop();
        atomicStore(self.captureThreadActive, 0u);
        self.lpVtbl.Release(self);
    }

    if (!self.capture.start()) return 0;

    enum size_t MAX_UTT_SAMPLES = WAVE_IN_SAMPLE_RATE * 3;
    auto utt = cast(short*) malloc(MAX_UTT_SAMPLES * short.sizeof);
    if (utt is null) return 0;
    scope (exit) free(utt);

    short[WaveInCapture.CHUNK_SAMPLES] chunk;
    size_t uttLen = 0;
    bool inSpeech = false;
    uint silenceChunks = 0;
    float noiseFloor = 300.0f;

    while (atomicLoad(self.captureStop) == 0) {
        const size_t got = self.capture.readChunk(chunk.ptr, chunk.length, 120);
        if (got == 0) continue;

        double sumAbs = 0.0;
        for (size_t i = 0; i < got; i++) {
            const int v = chunk[i];
            sumAbs += (v < 0) ? -v : v;
        }
        const float avgAbs = cast(float)(sumAbs / cast(double) got);
        const float thresh = (noiseFloor * 2.4f > 500.0f) ? (noiseFloor * 2.4f) : 500.0f;

        if (avgAbs >= thresh) {
            inSpeech = true;
            silenceChunks = 0;
            const size_t take = (uttLen + got <= MAX_UTT_SAMPLES) ? got : (MAX_UTT_SAMPLES - uttLen);
            if (take > 0) {
                memcpy(utt + uttLen, chunk.ptr, take * short.sizeof);
                uttLen += take;
            }
        } else if (inSpeech) {
            silenceChunks++;
            if (silenceChunks >= 4 || uttLen >= MAX_UTT_SAMPLES) {
                if (uttLen >= 3200 && self.lastContext !is null) {
                    auto ctx = self.lastContext;
                    auto gram = ctx.activeGrammar;
                    if (ctx.state == SPCONTEXTSTATE.SPCS_ENABLED && gram !is null &&
                        gram.ruleActive && gram.grammarState != SPGRAMMARSTATE.SPGS_DISABLED &&
                        gram.engine.grammar.count > 0) {
                        const m = gram.engine.recognizePcm16(utt, uttLen, WAVE_IN_SAMPLE_RATE, 0.30f);
                        if (m.matched) {
                            ctx.pushRecognition(gram.engine.grammar.phrases[m.phraseIdx].slice(), m.confidence);
                        }
                    }
                }
                uttLen = 0;
                inSpeech = false;
                silenceChunks = 0;
            }
        } else {
            noiseFloor = noiseFloor * 0.92f + avgAbs * 0.08f;
        }
    }
    return 0;
}

private extern (Windows) @nogc nothrow {
    // ISpRecoGrammar
    int gramQI(void* raw, const Guid* riid, void** ppv) {
        if (ppv is null || riid is null) return HResult.E_POINTER;
        *ppv = null;
        if (riid.eql(IID.IUnknown) || riid.eql(IID.ISpGrammarBuilder) || riid.eql(IID.ISpRecoGrammar)) {
            *ppv = raw;
            gramAddRef(raw);
            return HResult.S_OK;
        }
        return HResult.E_NOINTERFACE;
    }
    uint gramAddRef(void* raw) { return (cast(SpRecoGrammar*) raw).refs.addRef(); }
    uint gramRelease(void* raw) {
        auto self = cast(SpRecoGrammar*) raw;
        const uint r = self.refs.release();
        if (r == 0) {
            objectDestroyed();
            free(self);
        }
        return r;
    }
    int gramReset(void* raw, ushort) {
        auto self = cast(SpRecoGrammar*) raw;
        self.engine.grammar.count = 0;
        return HResult.S_OK;
    }
    int gramGetRule(void*, const(wchar)*, uint, uint, DllBool, void** phState) {
        if (phState !is null) *phState = cast(void*) 1;
        return HResult.S_OK;
    }
    int gramClearRule(void*, void*) { return HResult.S_OK; }
    int gramCreateState(void*, void*, void** phState) {
        if (phState !is null) *phState = cast(void*) 2;
        return HResult.S_OK;
    }
    int gramAddWord(void* raw, void*, void*, const(wchar)* psz, const(wchar)*, int, float, const void*) {
        if (raw is null || psz is null) return HResult.S_OK;
        auto self = cast(SpRecoGrammar*) raw;
        char[MAX_PHRASE_LEN] buf;
        const size_t n = utf16zToUtf8Buf(psz, buf.ptr, buf.length);
        if (n > 0) self.engine.grammar.addPhrase(buf[0 .. n]);
        return HResult.S_OK;
    }
    int gramAddRuleTrans(void*, void*, void*, void*, float, const void*) { return HResult.S_OK; }
    int gramAddRes(void*, void*, const(wchar)*, const(wchar)*) { return HResult.S_OK; }
    int gramCommit(void* raw, uint) {
        auto self = cast(SpRecoGrammar*) raw;
        if (self.engine.grammar.count > 0) self.engine.buildTemplates();
        return HResult.S_OK;
    }
    int gramGetId(void* raw, ulong* pId) {
        if (pId is null) return HResult.E_POINTER;
        *pId = (cast(SpRecoGrammar*) raw).grammarId;
        return HResult.S_OK;
    }
    int gramGetCtx(void* raw, void** ppCtx) {
        if (ppCtx is null) return HResult.E_POINTER;
        auto self = cast(SpRecoGrammar*) raw;
        *ppCtx = self.context;
        if (self.context !is null) (cast(IUnknown*) self.context).lpVtbl.AddRef(self.context);
        return HResult.S_OK;
    }
    int gramLoadFile(void* raw, const(wchar)* pathW, int) {
        if (raw is null || pathW is null) return HResult.E_INVALIDARG;
        size_t len = 0;
        auto bytes = readFileUtf16Alloc(pathW, 1024 * 1024, len);
        if (bytes is null) return HResult.E_FAIL;
        scope (exit) free(bytes);
        auto self = cast(SpRecoGrammar*) raw;
        if (!parseGrammarBytes(bytes, len, self.engine.grammar)) return HResult.E_FAIL;
        self.engine.buildTemplates();
        return HResult.S_OK;
    }
    int gramLoadObj(void*, const Guid*, const(wchar)*, int) { return HResult.E_NOTIMPL; }
    int gramLoadRes(void*, void*, const(wchar)*, const(wchar)*, ushort, int) { return HResult.E_NOTIMPL; }
    int gramLoadMem(void* raw, const void* pGram, int) {
        if (raw is null || pGram is null) return HResult.E_INVALIDARG;
        const char* p = cast(const char*) pGram;
        size_t len = 0;
        while (len < 256 * 1024 && p[len] != 0) len++;
        auto self = cast(SpRecoGrammar*) raw;
        if (!parseGrammarBytes(cast(const(ubyte)*) pGram, len, self.engine.grammar)) return HResult.E_FAIL;
        self.engine.buildTemplates();
        return HResult.S_OK;
    }
    int gramLoadProp(void*, const Guid*, const(wchar)*, const void*, uint, int) { return HResult.E_NOTIMPL; }
    int gramSetRuleState(void* raw, const(wchar)*, void*, SPRULESTATE st) {
        (cast(SpRecoGrammar*) raw).ruleActive = (st != SPRULESTATE.SPRS_INACTIVE);
        return HResult.S_OK;
    }
    int gramSetRuleIdState(void* raw, uint, SPRULESTATE st) {
        (cast(SpRecoGrammar*) raw).ruleActive = (st != SPRULESTATE.SPRS_INACTIVE);
        return HResult.S_OK;
    }
    int gramLoadDict(void*, const(wchar)*, int) { return HResult.S_OK; }
    int gramUnloadDict(void*) { return HResult.S_OK; }
    int gramSetDictState(void*, SPRULESTATE) { return HResult.S_OK; }
    int gramSetWordSeq(void*, const(wchar)*, uint, const void*) { return HResult.S_OK; }
    int gramSetTextSel(void*, const void*) { return HResult.S_OK; }
    int gramIsPron(void*, const(wchar)*, int* pOut) {
        if (pOut !is null) *pOut = 1;
        return HResult.S_OK;
    }
    int gramSetState(void* raw, SPGRAMMARSTATE st) {
        (cast(SpRecoGrammar*) raw).grammarState = st;
        return HResult.S_OK;
    }
    int gramSaveCmd(void*, void*, wchar**) { return HResult.E_NOTIMPL; }
    int gramGetState(void* raw, SPGRAMMARSTATE* pSt) {
        if (pSt is null) return HResult.E_POINTER;
        *pSt = (cast(SpRecoGrammar*) raw).grammarState;
        return HResult.S_OK;
    }

    // ISpRecoContext
    int ctxQI(void* raw, const Guid* riid, void** ppv) {
        if (ppv is null || riid is null) return HResult.E_POINTER;
        *ppv = null;
        if (riid.eql(IID.IUnknown) || riid.eql(IID.ISpNotifySource) ||
            riid.eql(IID.ISpEventSource) || riid.eql(IID.ISpRecoContext)) {
            *ppv = raw;
            ctxAddRef(raw);
            return HResult.S_OK;
        }
        return HResult.E_NOINTERFACE;
    }
    uint ctxAddRef(void* raw) { return (cast(SpRecoContext*) raw).refs.addRef(); }
    uint ctxRelease(void* raw) {
        auto self = cast(SpRecoContext*) raw;
        const uint r = self.refs.release();
        if (r == 0) {
            self.notify.deinit();
            if (self.recognizer !is null) (cast(IUnknown*) self.recognizer).lpVtbl.Release(self.recognizer);
            objectDestroyed();
            free(self);
        }
        return r;
    }
    int ctxSetNotifySink(void* raw, void* s) { return (cast(SpRecoContext*) raw).notify.setNotifySink(s); }
    int ctxSetNotifyWinMsg(void* raw, void* h, uint m, size_t wp, ptrdiff_t lp) { return (cast(SpRecoContext*) raw).notify.setNotifyWindowMessage(h, m, wp, lp); }
    int ctxSetNotifyCbFn(void* raw, void* fn, size_t wp, ptrdiff_t lp) { return (cast(SpRecoContext*) raw).notify.setNotifyCallbackFunction(fn, wp, lp); }
    int ctxSetNotifyCbIf(void* raw, void* cb, size_t wp, ptrdiff_t lp) { return (cast(SpRecoContext*) raw).notify.setNotifyCallbackInterface(cb, wp, lp); }
    int ctxSetNotifyWin32Ev(void* raw) { return (cast(SpRecoContext*) raw).notify.setNotifyWin32Event(); }
    int ctxWaitNotify(void* raw, uint ms) { return (cast(SpRecoContext*) raw).notify.waitForNotifyEvent(ms); }
    void* ctxGetNotifyHandle(void* raw) { return (cast(SpRecoContext*) raw).notify.getNotifyEventHandle(); }
    int ctxSetInterest(void* raw, ulong evI, ulong qI) { (cast(SpRecoContext*) raw).events.setInterest(evI, qI); return HResult.S_OK; }
    int ctxGetEvents(void* raw, uint c, SPEVENT* arr, uint* pGot) { return (cast(SpRecoContext*) raw).events.getEvents(c, arr, pGot); }
    int ctxGetInfo(void* raw, SPEVENTSOURCEINFO* pInfo) { return (cast(SpRecoContext*) raw).events.getInfo(pInfo); }
    int ctxGetRecognizer(void* raw, void** ppReco) {
        if (ppReco is null) return HResult.E_POINTER;
        auto self = cast(SpRecoContext*) raw;
        *ppReco = self.recognizer;
        if (self.recognizer !is null) (cast(IUnknown*) self.recognizer).lpVtbl.AddRef(self.recognizer);
        return HResult.S_OK;
    }
    int ctxCreateGrammar(void* raw, ulong id, void** ppGram) {
        if (ppGram is null) return HResult.E_POINTER;
        auto g = SpRecoGrammar.create(raw, id);
        if (g !is null) (cast(SpRecoContext*) raw).activeGrammar = g;
        *ppGram = g;
        return (g !is null) ? HResult.S_OK : HResult.E_OUTOFMEMORY;
    }
    int ctxGetStatus(void*, SPRECOCONTEXTSTATUS* pSt) {
        if (pSt is null) return HResult.E_POINTER;
        *pSt = SPRECOCONTEXTSTATUS.init;
        return HResult.S_OK;
    }
    int ctxGetMaxAlt(void* raw, uint* p) {
        if (p is null) return HResult.E_POINTER;
        *p = (cast(SpRecoContext*) raw).maxAlternates;
        return HResult.S_OK;
    }
    int ctxSetMaxAlt(void* raw, uint c) { (cast(SpRecoContext*) raw).maxAlternates = c; return HResult.S_OK; }
    int ctxSetAudioOpts(void*, int, const Guid*, const WAVEFORMATEX*) { return HResult.S_OK; }
    int ctxGetAudioOpts(void*, int* pO, Guid*, WAVEFORMATEX**) {
        if (pO !is null) *pO = 0;
        return HResult.S_OK;
    }
    int ctxDeserRes(void*, const void*, void** pp) {
        if (pp !is null) *pp = null;
        return HResult.E_NOTIMPL;
    }
    int ctxBookmark(void*, int, ulong, ptrdiff_t) { return HResult.S_OK; }
    int ctxSetAdapt(void*, const(wchar)*, uint) { return HResult.S_OK; }
    int ctxPauseResume(void*, uint) { return HResult.S_OK; }
    int ctxSetVoice(void*, void*, DllBool) { return HResult.S_OK; }
    int ctxGetVoice(void*, void** pp) {
        if (pp !is null) *pp = null;
        return HResult.E_NOTIMPL;
    }
    int ctxSetPurge(void*, ulong) { return HResult.S_OK; }
    int ctxGetPurge(void*, ulong* p) { if (p !is null) *p = 0; return HResult.S_OK; }
    int ctxSetState(void* raw, SPCONTEXTSTATE st) { (cast(SpRecoContext*) raw).state = st; return HResult.S_OK; }
    int ctxGetState(void* raw, SPCONTEXTSTATE* pSt) {
        if (pSt is null) return HResult.E_POINTER;
        *pSt = (cast(SpRecoContext*) raw).state;
        return HResult.S_OK;
    }

    // ISpRecognizer
    int recQI(void* raw, const Guid* riid, void** ppv) {
        if (ppv is null || riid is null) return HResult.E_POINTER;
        *ppv = null;
        if (riid.eql(IID.IUnknown) || riid.eql(IID.ISpProperties) || riid.eql(IID.ISpRecognizer)) {
            *ppv = raw;
            recAddRef(raw);
            return HResult.S_OK;
        }
        return HResult.E_NOINTERFACE;
    }
    uint recAddRef(void* raw) { return (cast(SpRecognizer*) raw).refs.addRef(); }
    uint recRelease(void* raw) {
        auto self = cast(SpRecognizer*) raw;
        const uint r = self.refs.release();
        if (r == 0) {
            self.stopCapture();
            objectDestroyed();
            free(self);
        }
        return r;
    }
    int recSetPropNum(void*, const(wchar)*, int) { return HResult.S_OK; }
    int recGetPropNum(void*, const(wchar)*, int* p) { if (p !is null) *p = 0; return HResult.S_OK; }
    int recSetPropStr(void*, const(wchar)*, const(wchar)*) { return HResult.S_OK; }
    int recGetPropStr(void*, const(wchar)*, wchar** pp) { if (pp !is null) *pp = null; return HResult.SPERR_NOT_FOUND; }
    int recSetReco(void*, void*) { return HResult.S_OK; }
    int recGetReco(void* raw, void** pp) {
        if (pp is null) return HResult.E_POINTER;
        *pp = SpObjectToken.createDefault(true);
        return (*pp !is null) ? HResult.S_OK : HResult.E_OUTOFMEMORY;
    }
    int recSetInput(void*, void*, DllBool) { return HResult.S_OK; }
    int recGetOutToken(void*, void** pp) {
        if (pp !is null) *pp = null;
        return HResult.E_NOTIMPL;
    }
    int recCreateContext(void* raw, void** ppCtx) {
        if (ppCtx is null) return HResult.E_POINTER;
        auto self = cast(SpRecognizer*) raw;
        auto ctx = SpRecoContext.create(raw);
        if (ctx is null) return HResult.E_OUTOFMEMORY;
        self.lastContext = ctx;
        *ppCtx = ctx;
        return HResult.S_OK;
    }
    int recSetProfile(void*, void*) { return HResult.S_OK; }
    int recIsShared(void* raw) {
        return (cast(SpRecognizer*) raw).sharedInstance ? HResult.S_OK : HResult.S_FALSE;
    }
    int recGetState(void* raw, SPRECOSTATE* pSt) {
        if (pSt is null) return HResult.E_POINTER;
        *pSt = (cast(SpRecognizer*) raw).recoState;
        return HResult.S_OK;
    }
    int recSetState(void* raw, SPRECOSTATE st) {
        auto self = cast(SpRecognizer*) raw;
        self.recoState = st;
        if (st == SPRECOSTATE.SPRST_ACTIVE || st == SPRECOSTATE.SPRST_ACTIVE_ALWAYS) {
            self.startCaptureIfNeeded();
        } else {
            self.stopCapture();
        }
        return HResult.S_OK;
    }
    int recGetStatus(void*, SPRECOGNIZERSTATUS* pSt) {
        if (pSt is null) return HResult.E_POINTER;
        *pSt = SPRECOGNIZERSTATUS.init;
        return HResult.S_OK;
    }
    int recGetFormat(void*, int, Guid* pId, WAVEFORMATEX** ppWf) {
        if (pId !is null) *pId = Guid.init;
        if (ppWf !is null) *ppWf = null;
        return HResult.E_NOTIMPL;
    }
    int recIsUISup(void*, const(wchar)*, void*, uint, DllBool* pf) {
        if (pf !is null) *pf = DLL_FALSE;
        return HResult.S_OK;
    }
    int recDispUI(void*, void*, const(wchar)*, const(wchar)*, void*, uint) { return HResult.E_NOTIMPL; }
    int recEmulate(void* raw, void* pPhrase) {
        if (raw is null || pPhrase is null) return HResult.E_INVALIDARG;
        auto self = cast(SpRecognizer*) raw;
        if (self.lastContext is null) return HResult.SPERR_UNINITIALIZED;
        auto ph = cast(IUnknown*) pPhrase;
        void* phraseObj = null;
        if (ph.lpVtbl.QueryInterface(ph, &IID.ISpPhrase, &phraseObj) != HResult.S_OK || phraseObj is null) {
            return HResult.E_NOINTERFACE;
        }
        auto spPhrase = cast(SpRecoResult*) phraseObj;
        wchar* txt = null;
        spPhrase.lpVtbl.GetText(spPhrase, 0, SP_GETWHOLEPHRASE, DLL_TRUE, &txt, null);
        spPhrase.lpVtbl.Release(spPhrase);
        if (txt is null) return HResult.E_FAIL;
        scope (exit) coTaskMemFree(txt);
        char[256] buf;
        const size_t n = utf16zToUtf8Buf(txt, buf.ptr, buf.length);
        self.lastContext.pushRecognition(buf[0 .. n], 0.99f);
        return HResult.S_OK;
    }
}

private immutable ISpRecoGrammarVtbl g_grammarVtbl = ISpRecoGrammarVtbl(
    &gramQI, &gramAddRef, &gramRelease,
    &gramReset, &gramGetRule, &gramClearRule, &gramCreateState,
    &gramAddWord, &gramAddRuleTrans, &gramAddRes, &gramCommit,
    &gramGetId, &gramGetCtx, &gramLoadFile, &gramLoadObj,
    &gramLoadRes, &gramLoadMem, &gramLoadProp, &gramSetRuleState,
    &gramSetRuleIdState, &gramLoadDict, &gramUnloadDict, &gramSetDictState,
    &gramSetWordSeq, &gramSetTextSel, &gramIsPron, &gramSetState,
    &gramSaveCmd, &gramGetState,
);

private immutable ISpRecoContextVtbl g_contextVtbl = ISpRecoContextVtbl(
    &ctxQI, &ctxAddRef, &ctxRelease,
    &ctxSetNotifySink, &ctxSetNotifyWinMsg, &ctxSetNotifyCbFn, &ctxSetNotifyCbIf,
    &ctxSetNotifyWin32Ev, &ctxWaitNotify, &ctxGetNotifyHandle,
    &ctxSetInterest, &ctxGetEvents, &ctxGetInfo,
    &ctxGetRecognizer, &ctxCreateGrammar, &ctxGetStatus,
    &ctxGetMaxAlt, &ctxSetMaxAlt, &ctxSetAudioOpts, &ctxGetAudioOpts,
    &ctxDeserRes, &ctxBookmark, &ctxSetAdapt, &ctxPauseResume,
    &ctxPauseResume, &ctxSetVoice, &ctxGetOutPtr, &ctxSetPurge,
    &ctxGetPurge, &ctxSetState, &ctxGetState,
);

private extern (Windows) @nogc nothrow int ctxGetOutPtr(void*, void** pp) {
    if (pp !is null) *pp = null;
    return HResult.E_NOTIMPL;
}

private immutable ISpRecognizerVtbl g_recognizerVtbl = ISpRecognizerVtbl(
    &recQI, &recAddRef, &recRelease,
    &recSetPropNum, &recGetPropNum, &recSetPropStr, &recGetPropStr,
    &recSetReco, &recGetReco, &recSetInput, &recGetOutToken,
    &recGetOutToken, &recCreateContext, &recGetReco, &recSetProfile,
    &recIsShared, &recGetState, &recSetState, &recGetStatus,
    &recGetFormat, &recIsUISup, &recDispUI, &recEmulate,
);

unittest {
    auto rec = SpRecognizer.create(false);
    assert(rec !is null);
    assert(rec.lpVtbl.IsSharedInstance(rec) == HResult.S_FALSE);
    void* ctxPtr = null;
    assert(rec.lpVtbl.CreateRecoContext(rec, &ctxPtr) == HResult.S_OK);
    auto ctx = cast(SpRecoContext*) ctxPtr;
    assert(ctx.lpVtbl.SetNotifyWin32Event(ctx) == HResult.S_OK);

    void* gramPtr = null;
    assert(ctx.lpVtbl.CreateGrammar(ctx, 1, &gramPtr) == HResult.S_OK);
    auto gram = cast(SpRecoGrammar*) gramPtr;
    wchar[7] word = ['a', 't', 't', 'a', 'c', 'k', 0];
    assert(gram.lpVtbl.AddWordTransition(gram, null, null, word.ptr, null, 0, 1.0f, null) == HResult.S_OK);
    assert(gram.lpVtbl.Commit(gram, 0) == HResult.S_OK);

    auto emu = SpRecoResult.create(ctx, "attack", "cmd", 1.0f);
    assert(rec.lpVtbl.EmulateRecognition(rec, emu) == HResult.S_OK);
    emu.lpVtbl.Release(emu);

    SPEVENT ev;
    uint got = 0;
    assert(ctx.lpVtbl.GetEvents(ctx, 1, &ev, &got) == HResult.S_FALSE || got == 1);
    assert(got == 1 && ev.eEventId == SPEVENTENUM.SPEI_RECOGNITION);
    auto gotRes = cast(SpRecoResult*) ev.lParam;
    gotRes.lpVtbl.Release(gotRes);

    gram.lpVtbl.Release(gram);
    ctx.lpVtbl.Release(ctx);
    rec.lpVtbl.Release(rec);
    assert(canUnloadNow());
}
