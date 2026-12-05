// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// SAPI 5 COM IClassFactory (all 5 CLSIDs) and ISpVoice backed by Klatt TTS,
// SSML prosody, WinMM waveOut playback, HostBridge, and ISpNotifySource (-betterC).

module tonic.sapi.voice;

import core.atomic : atomicOp, atomicLoad, atomicStore;
import core.stdc.stdlib : calloc, malloc, free;
import core.stdc.string : memcpy;
import tonic.com.abi;
import tonic.tts.synth;
import tonic.tts.ssml;
import tonic.host.bridge;
import tonic.sapi.state;
import tonic.sapi.winmm;
import tonic.sapi.notify;
import tonic.sapi.token;
import tonic.sapi.recognizer;

private struct AsyncSpeakJob {
    SpVoice* voice;
    char* textBuf;
    size_t textLen;
    uint streamNum;
    SynthConfig cfg;
    uint generation;
}

struct SpVoice {
    const(ISpVoiceVtbl)* lpVtbl = &g_spVoiceVtbl;
    ComRefCount refs;
    int rate = 0;
    ushort volume = 100;
    shared uint paused = 0;
    shared uint cancelFlag = 0;
    shared uint purgeGen = 0;
    shared uint activeAsync = 0;
    uint currentStream = 0;
    uint lastStreamQueued = 0;
    uint syncTimeoutMs = 10_000;
    SPVPRIORITY priority = SPVPRIORITY.SPVPRI_NORMAL;
    SPEVENTENUM alertBoundary = SPEVENTENUM.SPEI_WORD_BOUNDARY;
    NotifyState notify;
    EventQueue events;
    WaveOutPlayer player;
    WinEvent doneEv;

    static SpVoice* create() @nogc nothrow {
        auto self = cast(SpVoice*) calloc(1, SpVoice.sizeof);
        if (self is null) return null;
        *self = SpVoice.init;
        self.refs = ComRefCount(1);
        self.doneEv.init(true, true);
        objectCreated();
        return self;
    }

    static void destroy(SpVoice* self) @nogc nothrow {
        if (self is null) return;
        atomicStore(self.cancelFlag, 1u);
        self.player.close();
        self.doneEv.deinit();
        self.notify.deinit();
        objectDestroyed();
        free(self);
    }

    void executeSpeakSync(const(char)[] text, uint streamNum, SynthConfig cfg, uint gen) @nogc nothrow {
        if (atomicLoad(purgeGen) != gen || atomicLoad(cancelFlag) != 0) return;

        SPEVENT startEv;
        startEv.eEventId = SPEVENTENUM.SPEI_START_INPUT_STREAM;
        startEv.ulStreamNum = streamNum;
        events.push(startEv, notify);

        bool playedByHost = false;
        version (linux) {
            if (text.length > 0 && text.length < 2048) {
                char[2048] zbuf;
                memcpy(zbuf.ptr, text.ptr, text.length);
                zbuf[text.length] = 0;
                auto hb = HostBridge.initBridge();
                playedByHost = hb.trySpeak(zbuf.ptr);
                hb.deinit();
            }
        }

        if (!playedByHost) {
            PcmBuffer pcm;
            scope (exit) pcm.release();
            if (synthesizeSsmlOrTextPcm16(text, cfg, pcm) && pcm.len > 0) {
                player.playPcm16(pcm.ptr, pcm.len, &cancelFlag, &paused);
            }
        }

        SPEVENT endEv;
        endEv.eEventId = SPEVENTENUM.SPEI_END_INPUT_STREAM;
        endEv.ulStreamNum = streamNum;
        events.push(endEv, notify);
    }
}

private extern (Windows) @nogc nothrow uint asyncSpeakWorker(void* param) {
    auto job = cast(AsyncSpeakJob*) param;
    if (job is null) return 0;
    auto v = job.voice;
    scope (exit) {
        if (job.textBuf !is null) free(job.textBuf);
        free(job);
        if (v !is null) {
            if (atomicOp!"-="(v.activeAsync, 1) == 0) v.doneEv.set();
            v.lpVtbl.Release(v);
        }
    }
    if (v !is null && job.textBuf !is null) {
        v.executeSpeakSync(job.textBuf[0 .. job.textLen], job.streamNum, job.cfg, job.generation);
    }
    return 0;
}

private extern (Windows) @nogc nothrow {
    int spVoiceQueryInterface(void* raw, const Guid* riid, void** ppv) {
        if (ppv is null || riid is null) return HResult.E_POINTER;
        *ppv = null;
        if (riid.eql(IID.IUnknown) ||
            riid.eql(IID.ISpNotifySource) ||
            riid.eql(IID.ISpEventSource) ||
            riid.eql(IID.ISpVoice)) {
            *ppv = raw;
            spVoiceAddRef(raw);
            return HResult.S_OK;
        }
        return HResult.E_NOINTERFACE;
    }

    uint spVoiceAddRef(void* raw) {
        if (raw is null) return 0;
        return (cast(SpVoice*) raw).refs.addRef();
    }

    uint spVoiceRelease(void* raw) {
        if (raw is null) return 0;
        auto self = cast(SpVoice*) raw;
        const uint rem = self.refs.release();
        if (rem == 0) SpVoice.destroy(self);
        return rem;
    }

    int spVoiceSetNotifySink(void* raw, void* pSink) { return (cast(SpVoice*) raw).notify.setNotifySink(pSink); }
    int spVoiceSetNotifyWindowMessage(void* raw, void* hWnd, uint Msg, size_t wp, ptrdiff_t lp) { return (cast(SpVoice*) raw).notify.setNotifyWindowMessage(hWnd, Msg, wp, lp); }
    int spVoiceSetNotifyCallbackFunction(void* raw, void* fn, size_t wp, ptrdiff_t lp) { return (cast(SpVoice*) raw).notify.setNotifyCallbackFunction(fn, wp, lp); }
    int spVoiceSetNotifyCallbackInterface(void* raw, void* cb, size_t wp, ptrdiff_t lp) { return (cast(SpVoice*) raw).notify.setNotifyCallbackInterface(cb, wp, lp); }
    int spVoiceSetNotifyWin32Event(void* raw) { return (cast(SpVoice*) raw).notify.setNotifyWin32Event(); }
    int spVoiceWaitNotify(void* raw, uint ms) { return (cast(SpVoice*) raw).notify.waitForNotifyEvent(ms); }
    void* spVoiceGetHandle(void* raw) { return (cast(SpVoice*) raw).notify.getNotifyEventHandle(); }
    int spVoiceSetInterest(void* raw, ulong evI, ulong qI) { (cast(SpVoice*) raw).events.setInterest(evI, qI); return HResult.S_OK; }
    int spVoiceGetEvents(void* raw, uint c, SPEVENT* arr, uint* pGot) { return (cast(SpVoice*) raw).events.getEvents(c, arr, pGot); }
    int spVoiceGetInfo(void* raw, SPEVENTSOURCEINFO* pInfo) { return (cast(SpVoice*) raw).events.getInfo(pInfo); }

    int spVoiceSetOutput(void*, void*, DllBool) { return HResult.S_OK; }
    int spVoiceGetOutPtr(void*, void** pp) {
        if (pp is null) return HResult.E_POINTER;
        *pp = null;
        return HResult.E_NOTIMPL;
    }
    int spVoicePause(void* raw) {
        auto self = cast(SpVoice*) raw;
        atomicOp!"+="(self.paused, 1);
        self.player.pause();
        return HResult.S_OK;
    }
    int spVoiceResume(void* raw) {
        auto self = cast(SpVoice*) raw;
        if (atomicLoad(self.paused) > 0) {
            if (atomicOp!"-="(self.paused, 1) == 0) self.player.resumePlayback();
        }
        return HResult.S_OK;
    }
    int spVoiceSetVoice(void*, void*) { return HResult.S_OK; }
    int spVoiceGetVoice(void*, void** ppToken) {
        if (ppToken is null) return HResult.E_POINTER;
        *ppToken = SpObjectToken.createDefault(false);
        return (*ppToken !is null) ? HResult.S_OK : HResult.E_OUTOFMEMORY;
    }
    int spVoiceSpeak(void* raw, const(wchar)* pwcs, uint dwFlags, uint* pulStreamNumber) {
        if (raw is null) return HResult.E_POINTER;
        auto self = cast(SpVoice*) raw;

        if ((dwFlags & SpeakFlags.SPF_PURGEBEFORESPEAK) != 0) {
            atomicOp!"+="(self.purgeGen, 1);
            atomicStore(self.cancelFlag, 1u);
            self.player.purge();
            atomicStore(self.cancelFlag, 0u);
        }

        self.lastStreamQueued++;
        self.currentStream = self.lastStreamQueued;
        if (pulStreamNumber !is null) *pulStreamNumber = self.currentStream;

        if (pwcs is null) return HResult.S_OK;
        char[4096] utf8Buf;
        const size_t n = utf16zToUtf8Buf(pwcs, utf8Buf.ptr, utf8Buf.length);
        if (n == 0) return HResult.S_OK;

        SynthConfig cfg;
        cfg.rate = self.rate;
        cfg.volume = self.volume;
        const uint gen = atomicLoad(self.purgeGen);

        if ((dwFlags & SpeakFlags.SPF_ASYNC) != 0) {
            version (Windows) {
                auto job = cast(AsyncSpeakJob*) calloc(1, AsyncSpeakJob.sizeof);
                auto textCopy = cast(char*) malloc(n + 1);
                if (job !is null && textCopy !is null) {
                    memcpy(textCopy, utf8Buf.ptr, n);
                    textCopy[n] = 0;
                    job.voice = self;
                    job.textBuf = textCopy;
                    job.textLen = n;
                    job.streamNum = self.currentStream;
                    job.cfg = cfg;
                    job.generation = gen;
                    spVoiceAddRef(self);
                    self.doneEv.reset();
                    atomicOp!"+="(self.activeAsync, 1);
                    if (spawnThread(&asyncSpeakWorker, job)) return HResult.S_OK;
                    atomicOp!"-="(self.activeAsync, 1);
                    self.doneEv.set();
                    spVoiceRelease(self);
                }
                if (textCopy !is null) free(textCopy);
                if (job !is null) free(job);
            }
        }

        self.executeSpeakSync(utf8Buf[0 .. n], self.currentStream, cfg, gen);
        return HResult.S_OK;
    }
    int spVoiceSpeakStream(void*, void*, uint, uint* pulStreamNumber) {
        if (pulStreamNumber !is null) *pulStreamNumber = 0;
        return HResult.E_NOTIMPL;
    }
    int spVoiceGetStatus(void* raw, SPVOICESTATUS* pStatus, wchar** ppszLastBookmark) {
        if (raw is null || pStatus is null) return HResult.E_POINTER;
        auto self = cast(SpVoice*) raw;
        *pStatus = SPVOICESTATUS.init;
        pStatus.ulCurrentStream = self.currentStream;
        pStatus.ulLastStreamQueued = self.lastStreamQueued;
        pStatus.hrLastResult = HResult.S_OK;
        pStatus.dwRunningState = (atomicLoad(self.activeAsync) > 0)
            ? SpRunState.SPRS_IS_SPEAKING
            : SpRunState.SPRS_DONE;
        if (ppszLastBookmark !is null) *ppszLastBookmark = null;
        return HResult.S_OK;
    }
    int spVoiceSkip(void*, const(wchar)*, int, uint* pulNumSkipped) {
        if (pulNumSkipped !is null) *pulNumSkipped = 0;
        return HResult.S_OK;
    }
    int spVoiceSetPriority(void* raw, SPVPRIORITY p) { (cast(SpVoice*) raw).priority = p; return HResult.S_OK; }
    int spVoiceGetPriority(void* raw, SPVPRIORITY* p) {
        if (p is null) return HResult.E_POINTER;
        *p = (cast(SpVoice*) raw).priority;
        return HResult.S_OK;
    }
    int spVoiceSetAlertBoundary(void* raw, SPEVENTENUM b) { (cast(SpVoice*) raw).alertBoundary = b; return HResult.S_OK; }
    int spVoiceGetAlertBoundary(void* raw, SPEVENTENUM* b) {
        if (b is null) return HResult.E_POINTER;
        *b = (cast(SpVoice*) raw).alertBoundary;
        return HResult.S_OK;
    }
    int spVoiceSetRate(void* raw, int rateAdjust) {
        if (raw is null) return HResult.E_POINTER;
        if (rateAdjust < -10) rateAdjust = -10;
        if (rateAdjust > 10) rateAdjust = 10;
        (cast(SpVoice*) raw).rate = rateAdjust;
        return HResult.S_OK;
    }
    int spVoiceGetRate(void* raw, int* pRateAdjust) {
        if (raw is null || pRateAdjust is null) return HResult.E_POINTER;
        *pRateAdjust = (cast(SpVoice*) raw).rate;
        return HResult.S_OK;
    }
    int spVoiceSetVolume(void* raw, ushort usVolume) {
        if (raw is null) return HResult.E_POINTER;
        (cast(SpVoice*) raw).volume = (usVolume > 100) ? 100 : usVolume;
        return HResult.S_OK;
    }
    int spVoiceGetVolume(void* raw, ushort* pusVolume) {
        if (raw is null || pusVolume is null) return HResult.E_POINTER;
        *pusVolume = (cast(SpVoice*) raw).volume;
        return HResult.S_OK;
    }
    int spVoiceWaitUntilDone(void* raw, uint msTimeout) {
        auto self = cast(SpVoice*) raw;
        if (atomicLoad(self.activeAsync) == 0) return HResult.S_OK;
        return self.doneEv.wait(msTimeout) ? HResult.S_OK : HResult.S_FALSE;
    }
    int spVoiceSetSyncTimeout(void* raw, uint ms) {
        if (raw is null) return HResult.E_POINTER;
        (cast(SpVoice*) raw).syncTimeoutMs = ms;
        return HResult.S_OK;
    }
    int spVoiceGetSyncTimeout(void* raw, uint* pMs) {
        if (raw is null || pMs is null) return HResult.E_POINTER;
        *pMs = (cast(SpVoice*) raw).syncTimeoutMs;
        return HResult.S_OK;
    }
    int spVoiceIsUISupported(void*, const(wchar)*, void*, uint, DllBool* pfSupported) {
        if (pfSupported is null) return HResult.E_POINTER;
        *pfSupported = DLL_FALSE;
        return HResult.S_OK;
    }
    int spVoiceDisplayUI(void*, void*, const(wchar)*, const(wchar)*, void*, uint) {
        return HResult.E_NOTIMPL;
    }
}

private immutable ISpVoiceVtbl g_spVoiceVtbl = ISpVoiceVtbl(
    &spVoiceQueryInterface,
    &spVoiceAddRef,
    &spVoiceRelease,
    &spVoiceSetNotifySink,
    &spVoiceSetNotifyWindowMessage,
    &spVoiceSetNotifyCallbackFunction,
    &spVoiceSetNotifyCallbackInterface,
    &spVoiceSetNotifyWin32Event,
    &spVoiceWaitNotify,
    &spVoiceGetHandle,
    &spVoiceSetInterest,
    &spVoiceGetEvents,
    &spVoiceGetInfo,
    &spVoiceSetOutput,
    &spVoiceGetOutPtr,
    &spVoiceGetOutPtr,
    &spVoicePause,
    &spVoiceResume,
    &spVoiceSetVoice,
    &spVoiceGetVoice,
    &spVoiceSpeak,
    &spVoiceSpeakStream,
    &spVoiceGetStatus,
    &spVoiceSkip,
    &spVoiceSetPriority,
    &spVoiceGetPriority,
    &spVoiceSetAlertBoundary,
    &spVoiceGetAlertBoundary,
    &spVoiceSetRate,
    &spVoiceGetRate,
    &spVoiceSetVolume,
    &spVoiceGetVolume,
    &spVoiceWaitUntilDone,
    &spVoiceSetSyncTimeout,
    &spVoiceGetSyncTimeout,
    &spVoiceIsUISupported,
    &spVoiceDisplayUI,
);

enum ClassKind : uint {
    sp_voice,
    sp_inproc_recognizer,
    sp_shared_recognizer,
    sp_object_token_category,
    sp_object_token,
}

struct ClassFactory {
    const(IClassFactoryVtbl)* lpVtbl = &g_factoryVtbl;
    ClassKind kind = ClassKind.sp_voice;
}

private extern (Windows) @nogc nothrow {
    int cfQueryInterface(void* raw, const Guid* riid, void** ppv) {
        if (ppv is null || riid is null) return HResult.E_POINTER;
        *ppv = null;
        if (riid.eql(IID.IUnknown) || riid.eql(IID.IClassFactory)) {
            *ppv = raw;
            return HResult.S_OK;
        }
        return HResult.E_NOINTERFACE;
    }

    uint cfAddRef(void*) { return 2; }
    uint cfRelease(void*) { return 1; }

    int cfCreateInstance(void* raw, void* pUnkOuter, const Guid* riid, void** ppv) {
        if (ppv is null || riid is null) return HResult.E_POINTER;
        *ppv = null;
        if (pUnkOuter !is null) return HResult.CLASS_E_NOAGGREGATION;

        auto self = cast(ClassFactory*) raw;
        IUnknown* unk = null;
        final switch (self.kind) {
            case ClassKind.sp_voice: unk = cast(IUnknown*) SpVoice.create(); break;
            case ClassKind.sp_inproc_recognizer: unk = cast(IUnknown*) SpRecognizer.create(false); break;
            case ClassKind.sp_shared_recognizer: unk = cast(IUnknown*) SpRecognizer.create(true); break;
            case ClassKind.sp_object_token_category: unk = cast(IUnknown*) SpObjectTokenCategory.create(); break;
            case ClassKind.sp_object_token: unk = cast(IUnknown*) SpObjectToken.createDefault(false); break;
        }
        if (unk is null) return HResult.E_OUTOFMEMORY;

        const int hr = unk.lpVtbl.QueryInterface(unk, riid, ppv);
        unk.lpVtbl.Release(unk);
        return hr;
    }

    int cfLockServer(void*, DllBool fLock) {
        lockServer(fLock != DLL_FALSE);
        return HResult.S_OK;
    }
}

private immutable IClassFactoryVtbl g_factoryVtbl = IClassFactoryVtbl(
    &cfQueryInterface,
    &cfAddRef,
    &cfRelease,
    &cfCreateInstance,
    &cfLockServer,
);

private __gshared ClassFactory g_cfVoice = ClassFactory(&g_factoryVtbl, ClassKind.sp_voice);
private __gshared ClassFactory g_cfInproc = ClassFactory(&g_factoryVtbl, ClassKind.sp_inproc_recognizer);
private __gshared ClassFactory g_cfShared = ClassFactory(&g_factoryVtbl, ClassKind.sp_shared_recognizer);
private __gshared ClassFactory g_cfCat = ClassFactory(&g_factoryVtbl, ClassKind.sp_object_token_category);
private __gshared ClassFactory g_cfTok = ClassFactory(&g_factoryVtbl, ClassKind.sp_object_token);

int getClassObject(const(Guid)* rclsid, const(Guid)* riid, void** ppv) @nogc nothrow {
    if (ppv is null || rclsid is null || riid is null) return HResult.E_POINTER;
    *ppv = null;

    ClassFactory* f = null;
    if (rclsid.eql(CLSID.SpVoice)) f = &g_cfVoice;
    else if (rclsid.eql(CLSID.SpInprocRecognizer)) f = &g_cfInproc;
    else if (rclsid.eql(CLSID.SpSharedRecognizer)) f = &g_cfShared;
    else if (rclsid.eql(CLSID.SpObjectTokenCategory)) f = &g_cfCat;
    else if (rclsid.eql(CLSID.SpObjectToken)) f = &g_cfTok;
    else return HResult.CLASS_E_CLASSNOTAVAILABLE;

    return f.lpVtbl.QueryInterface(f, riid, ppv);
}

unittest {
    static immutable Guid[5] clsids = [
        CLSID.SpVoice,
        CLSID.SpInprocRecognizer,
        CLSID.SpSharedRecognizer,
        CLSID.SpObjectTokenCategory,
        CLSID.SpObjectToken,
    ];
    foreach (c; clsids) {
        void* fPtr = null;
        assert(getClassObject(&c, &IID.IClassFactory, &fPtr) == HResult.S_OK);
        auto cf = cast(IClassFactory*) fPtr;
        void* obj = null;
        assert(cf.lpVtbl.CreateInstance(cf, null, &IID.IUnknown, &obj) == HResult.S_OK);
        auto unk = cast(IUnknown*) obj;
        assert(unk.lpVtbl.Release(unk) == 0);
    }

    void* vfPtr = null;
    assert(getClassObject(&CLSID.SpVoice, &IID.IClassFactory, &vfPtr) == HResult.S_OK);
    auto vcf = cast(IClassFactory*) vfPtr;
    void* voicePtr = null;
    assert(vcf.lpVtbl.CreateInstance(vcf, null, &IID.ISpVoice, &voicePtr) == HResult.S_OK);
    auto v = cast(SpVoice*) voicePtr;
    assert(v.lpVtbl.SetNotifyWin32Event(v) == HResult.S_OK);
    void* tokPtr = null;
    assert(v.lpVtbl.GetVoice(v, &tokPtr) == HResult.S_OK && tokPtr !is null);
    (cast(IUnknown*) tokPtr).lpVtbl.Release(tokPtr);
    wchar[6] hello = ['H', 'e', 'l', 'l', 'o', 0];
    uint streamNum = 0;
    assert(v.lpVtbl.Speak(v, hello.ptr, 0, &streamNum) == HResult.S_OK && streamNum == 1);
    assert(v.lpVtbl.WaitForNotifyEvent(v, 0) == HResult.S_OK);
    assert(v.lpVtbl.Release(v) == 0);
    assert(canUnloadNow());
}
