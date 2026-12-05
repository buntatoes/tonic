// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Dynamic Win32/WinMM/OLE32/User32 bridge on Windows PE with clean POSIX host fallbacks (-betterC).

module tonic.sapi.winmm;

import core.atomic : atomicLoad, atomicStore, cas;
import core.stdc.stdlib : malloc, free;
import core.stdc.string : memcpy;
import tonic.com.abi;

version (Posix) {
    import core.stdc.stdio : fopen, fread, fclose;
}

enum uint WAVE_MAPPER = 0xFFFF_FFFF;
enum uint CALLBACK_EVENT = 0x0005_0000;
enum uint WHDR_DONE = 0x0000_0001;
enum uint MMSYSERR_NOERROR = 0;
enum uint WAIT_OBJECT_0 = 0x0000_0000;
enum uint WAVE_OUT_SAMPLE_RATE = 22050;
enum uint WAVE_IN_SAMPLE_RATE = 16000;

struct WAVEHDR {
    ubyte* lpData = null;
    uint dwBufferLength = 0;
    uint dwBytesRecorded = 0;
    size_t dwUser = 0;
    uint dwFlags = 0;
    uint dwLoops = 0;
    WAVEHDR* lpNext = null;
    size_t reserved = 0;
}

struct SpinLock {
    shared uint state = 0;

    void lock() @nogc nothrow {
        while (!cas(&state, 0u, 1u)) {}
    }

    void unlock() @nogc nothrow {
        atomicStore(state, 0u);
    }
}

extern (Windows) @nogc nothrow alias FnThreadStart = uint function(void*);

version (Windows) {
    private extern (Windows) @nogc nothrow {
        void* LoadLibraryA(const(char)* lpLibFileName);
        void* GetProcAddress(void* hModule, const(char)* lpProcName);
        void* CreateEventW(void* lpAttr, DllBool bManualReset, DllBool bInitialState, const(wchar)* lpName);
        DllBool SetEvent(void* hEvent);
        DllBool ResetEvent(void* hEvent);
        uint WaitForSingleObject(void* hHandle, uint dwMilliseconds);
        DllBool CloseHandle(void* hObject);
        void* CreateThread(void* lpAttr, size_t stackSize, FnThreadStart startFn, void* param, uint flags, uint* tid);
        void Sleep(uint dwMilliseconds);
        void* CreateFileW(const(wchar)* lpFileName, uint access, uint share, void* sec, uint disp, uint flags, void* tmpl);
        DllBool ReadFile(void* hFile, void* buf, uint toRead, uint* readOut, void* ov);

        alias FnCoTaskMemAlloc = void* function(size_t cb);
        alias FnCoTaskMemFree = void function(void* pv);
        alias FnPostMessageW = DllBool function(void* hWnd, uint Msg, size_t wParam, ptrdiff_t lParam);
        alias FnWaveOutOpen = uint function(void** phwo, uint uDeviceID, const WAVEFORMATEX* pwfx, size_t dwCallback, size_t dwInstance, uint fdwOpen);
        alias FnWaveOutPrepare = uint function(void* hwo, WAVEHDR* pwh, uint cbwh);
        alias FnWaveOutWrite = uint function(void* hwo, WAVEHDR* pwh, uint cbwh);
        alias FnWaveOutUnprepare = uint function(void* hwo, WAVEHDR* pwh, uint cbwh);
        alias FnWaveOutOp = uint function(void* hwo);
        alias FnWaveInOpen = uint function(void** phwi, uint uDeviceID, const WAVEFORMATEX* pwfx, size_t dwCallback, size_t dwInstance, uint fdwOpen);
        alias FnWaveInHdr = uint function(void* hwi, WAVEHDR* pwh, uint cbwh);
        alias FnWaveInOp = uint function(void* hwi);
    }

    private __gshared FnCoTaskMemAlloc g_coAlloc = null;
    private __gshared FnCoTaskMemFree g_coFree = null;
    private __gshared FnPostMessageW g_postMsg = null;
    private __gshared FnWaveOutOpen g_woOpen = null;
    private __gshared FnWaveOutPrepare g_woPrep = null;
    private __gshared FnWaveOutWrite g_woWrite = null;
    private __gshared FnWaveOutUnprepare g_woUnprep = null;
    private __gshared FnWaveOutOp g_woPause = null;
    private __gshared FnWaveOutOp g_woRestart = null;
    private __gshared FnWaveOutOp g_woReset = null;
    private __gshared FnWaveOutOp g_woClose = null;
    private __gshared FnWaveInOpen g_wiOpen = null;
    private __gshared FnWaveInHdr g_wiPrep = null;
    private __gshared FnWaveInHdr g_wiAddBuf = null;
    private __gshared FnWaveInHdr g_wiUnprep = null;
    private __gshared FnWaveInOp g_wiStart = null;
    private __gshared FnWaveInOp g_wiStop = null;
    private __gshared FnWaveInOp g_wiReset = null;
    private __gshared FnWaveInOp g_wiClose = null;
    private shared uint g_winLoaded = 0;

    private void ensureWinApis() @nogc nothrow {
        if (atomicLoad(g_winLoaded) == 2) return;
        if (cas(&g_winLoaded, 0u, 1u)) {
            if (auto ole = LoadLibraryA("ole32.dll")) {
                g_coAlloc = cast(FnCoTaskMemAlloc) GetProcAddress(ole, "CoTaskMemAlloc");
                g_coFree = cast(FnCoTaskMemFree) GetProcAddress(ole, "CoTaskMemFree");
            }
            if (auto u32 = LoadLibraryA("user32.dll")) {
                g_postMsg = cast(FnPostMessageW) GetProcAddress(u32, "PostMessageW");
            }
            if (auto wm = LoadLibraryA("winmm.dll")) {
                g_woOpen = cast(FnWaveOutOpen) GetProcAddress(wm, "waveOutOpen");
                g_woPrep = cast(FnWaveOutPrepare) GetProcAddress(wm, "waveOutPrepareHeader");
                g_woWrite = cast(FnWaveOutWrite) GetProcAddress(wm, "waveOutWrite");
                g_woUnprep = cast(FnWaveOutUnprepare) GetProcAddress(wm, "waveOutUnprepareHeader");
                g_woPause = cast(FnWaveOutOp) GetProcAddress(wm, "waveOutPause");
                g_woRestart = cast(FnWaveOutOp) GetProcAddress(wm, "waveOutRestart");
                g_woReset = cast(FnWaveOutOp) GetProcAddress(wm, "waveOutReset");
                g_woClose = cast(FnWaveOutOp) GetProcAddress(wm, "waveOutClose");
                g_wiOpen = cast(FnWaveInOpen) GetProcAddress(wm, "waveInOpen");
                g_wiPrep = cast(FnWaveInHdr) GetProcAddress(wm, "waveInPrepareHeader");
                g_wiAddBuf = cast(FnWaveInHdr) GetProcAddress(wm, "waveInAddBuffer");
                g_wiUnprep = cast(FnWaveInHdr) GetProcAddress(wm, "waveInUnprepareHeader");
                g_wiStart = cast(FnWaveInOp) GetProcAddress(wm, "waveInStart");
                g_wiStop = cast(FnWaveInOp) GetProcAddress(wm, "waveInStop");
                g_wiReset = cast(FnWaveInOp) GetProcAddress(wm, "waveInReset");
                g_wiClose = cast(FnWaveInOp) GetProcAddress(wm, "waveInClose");
            }
            atomicStore(g_winLoaded, 2u);
        } else {
            while (atomicLoad(g_winLoaded) != 2) {}
        }
    }
}

void sleepMs(uint ms) @nogc nothrow {
    version (Windows) {
        Sleep(ms);
    }
}

bool postWindowMessage(void* hwnd, uint msg, size_t wparam, ptrdiff_t lparam) @nogc nothrow {
    version (Windows) {
        if (hwnd is null) return false;
        ensureWinApis();
        if (g_postMsg is null) return false;
        return g_postMsg(hwnd, msg, wparam, lparam) != DLL_FALSE;
    } else {
        return hwnd !is null;
    }
}

bool spawnThread(FnThreadStart entryFn, void* arg) @nogc nothrow {
    version (Windows) {
        auto h = CreateThread(null, 0, entryFn, arg, 0, null);
        if (h is null) return false;
        CloseHandle(h);
        return true;
    } else {
        return false;
    }
}

void* coTaskMemAlloc(size_t byteLen) @nogc nothrow {
    const size_t n = (byteLen == 0) ? 1 : byteLen;
    version (Windows) {
        ensureWinApis();
        if (g_coAlloc !is null) return g_coAlloc(n);
    }
    return malloc(n);
}

void coTaskMemFree(void* ptr) @nogc nothrow {
    if (ptr is null) return;
    version (Windows) {
        ensureWinApis();
        if (g_coFree !is null) {
            g_coFree(ptr);
            return;
        }
    }
    free(ptr);
}

wchar* coTaskMemAllocUtf16z(const(char)[] text) @nogc nothrow {
    const size_t bytes = (text.length + 1) * wchar.sizeof;
    auto outPtr = cast(wchar*) coTaskMemAlloc(bytes);
    if (outPtr is null) return null;
    for (size_t i = 0; i < text.length; i++) {
        outPtr[i] = cast(wchar) cast(ubyte) text[i];
    }
    outPtr[text.length] = 0;
    return outPtr;
}

size_t utf16zToUtf8Buf(const(wchar)* pwcs, char* outBuf, size_t outCap) @nogc nothrow {
    if (pwcs is null || outBuf is null || outCap == 0) return 0;
    size_t n = 0;
    while (pwcs[n] != 0 && n + 1 < outCap) {
        const ushort ch = cast(ushort) pwcs[n];
        outBuf[n] = (ch < 128) ? cast(char) ch : '?';
        n++;
    }
    outBuf[n] = 0;
    return n;
}

ubyte* readFileUtf16Alloc(const(wchar)* pathW, size_t maxBytes, out size_t outLen) @nogc nothrow {
    outLen = 0;
    if (pathW is null || maxBytes == 0) return null;
    version (Windows) {
        auto h = CreateFileW(pathW, 0x8000_0000, 1, null, 3, 0x80, null);
        if (h is null || h == cast(void*) cast(ptrdiff_t) -1) return null;
        auto buf = cast(ubyte*) malloc(maxBytes);
        if (buf is null) {
            CloseHandle(h);
            return null;
        }
        size_t total = 0;
        while (total < maxBytes) {
            uint chunk = cast(uint)((maxBytes - total > 4096) ? 4096 : (maxBytes - total));
            uint got = 0;
            if (ReadFile(h, buf + total, chunk, &got, null) == DLL_FALSE || got == 0) break;
            total += got;
        }
        CloseHandle(h);
        outLen = total;
        return buf;
    } else {
        char[512] pathBuf;
        utf16zToUtf8Buf(pathW, pathBuf.ptr, pathBuf.length);
        auto f = fopen(pathBuf.ptr, "rb");
        if (f is null) return null;
        auto buf = cast(ubyte*) malloc(maxBytes);
        if (buf is null) {
            fclose(f);
            return null;
        }
        outLen = fread(buf, 1, maxBytes, f);
        fclose(f);
        return buf;
    }
}

struct WinEvent {
    void* handleRaw = null;
    shared uint signaled = 0;
    uint manualReset = 0;
    uint initialized = 0;

    bool init(bool manual, bool initialState) @nogc nothrow {
        deinit();
        manualReset = manual ? 1 : 0;
        version (Windows) {
            handleRaw = CreateEventW(null, manual ? DLL_TRUE : DLL_FALSE, initialState ? DLL_TRUE : DLL_FALSE, null);
            if (handleRaw is null) return false;
            initialized = 1;
            return true;
        } else {
            atomicStore(signaled, initialState ? 1u : 0u);
            initialized = 1;
            return true;
        }
    }

    void deinit() @nogc nothrow {
        if (initialized == 0) return;
        version (Windows) {
            if (handleRaw !is null) {
                CloseHandle(handleRaw);
                handleRaw = null;
            }
        }
        atomicStore(signaled, 0u);
        initialized = 0;
    }

    void set() @nogc nothrow {
        if (initialized == 0) return;
        version (Windows) {
            if (handleRaw !is null) SetEvent(handleRaw);
        } else {
            atomicStore(signaled, 1u);
        }
    }

    void reset() @nogc nothrow {
        if (initialized == 0) return;
        version (Windows) {
            if (handleRaw !is null) ResetEvent(handleRaw);
        } else {
            atomicStore(signaled, 0u);
        }
    }

    bool wait(uint timeoutMs) @nogc nothrow {
        if (initialized == 0) return true;
        version (Windows) {
            if (handleRaw is null) return true;
            return WaitForSingleObject(handleRaw, timeoutMs) == WAIT_OBJECT_0;
        } else {
            if (manualReset != 0) return atomicLoad(signaled) != 0;
            return cas(&signaled, 1u, 0u);
        }
    }

    void* handle() const @nogc nothrow { return cast(void*) handleRaw; }
}

struct WaveOutPlayer {
    void* hwo = null;
    WinEvent doneEv;
    SpinLock lock;
    uint isOpen = 0;
    uint buffersPlayed = 0;
    size_t samplesPlayed = 0;

    bool openIfNeeded() @nogc nothrow {
        if (isOpen != 0) return true;
        version (Windows) {
            ensureWinApis();
            if (g_woOpen is null) return false;
            if (!doneEv.init(false, false)) return false;

            WAVEFORMATEX wf;
            wf.wFormatTag = 1;
            wf.nChannels = 1;
            wf.nSamplesPerSec = WAVE_OUT_SAMPLE_RATE;
            wf.nAvgBytesPerSec = WAVE_OUT_SAMPLE_RATE * 2;
            wf.nBlockAlign = 2;
            wf.wBitsPerSample = 16;

            void* handleOut = null;
            if (g_woOpen(&handleOut, WAVE_MAPPER, &wf, cast(size_t) doneEv.handle(), 0, CALLBACK_EVENT) != MMSYSERR_NOERROR || handleOut is null) {
                doneEv.deinit();
                return false;
            }
            hwo = handleOut;
            isOpen = 1;
            return true;
        } else {
            isOpen = 1;
            return true;
        }
    }

    bool playPcm16(const(short)* pcm, size_t len, const(shared uint)* cancelFlag, const(shared uint)* pausedCount) @nogc nothrow {
        if (pcm is null || len == 0) return true;
        lock.lock();
        scope (exit) lock.unlock();

        if (!openIfNeeded()) return false;

        version (Windows) {
            if (g_woPrep is null || g_woWrite is null || g_woUnprep is null || hwo is null) return false;
            enum size_t CHUNK_SAMPLES = WAVE_OUT_SAMPLE_RATE / 10;
            size_t offset = 0;

            while (offset < len) {
                if (cancelFlag !is null && atomicLoad(*cancelFlag) != 0) {
                    if (g_woReset !is null) g_woReset(hwo);
                    return false;
                }
                if (pausedCount !is null) {
                    while (atomicLoad(*pausedCount) != 0) {
                        if (cancelFlag !is null && atomicLoad(*cancelFlag) != 0) return false;
                        sleepMs(15);
                    }
                }

                const size_t count = (len - offset < CHUNK_SAMPLES) ? (len - offset) : CHUNK_SAMPLES;
                WAVEHDR hdr;
                hdr.lpData = cast(ubyte*)(pcm + offset);
                hdr.dwBufferLength = cast(uint)(count * 2);

                if (g_woPrep(hwo, &hdr, WAVEHDR.sizeof) != MMSYSERR_NOERROR) return false;
                doneEv.reset();
                if (g_woWrite(hwo, &hdr, WAVEHDR.sizeof) != MMSYSERR_NOERROR) {
                    g_woUnprep(hwo, &hdr, WAVEHDR.sizeof);
                    return false;
                }

                uint iters = 0;
                while ((hdr.dwFlags & WHDR_DONE) == 0 && iters < 200) {
                    if (cancelFlag !is null && atomicLoad(*cancelFlag) != 0) {
                        if (g_woReset !is null) g_woReset(hwo);
                        break;
                    }
                    doneEv.wait(25);
                    iters++;
                }

                g_woUnprep(hwo, &hdr, WAVEHDR.sizeof);
                offset += count;
                samplesPlayed += count;
            }
            buffersPlayed++;
            return true;
        } else {
            if (cancelFlag !is null && atomicLoad(*cancelFlag) != 0) return false;
            buffersPlayed++;
            samplesPlayed += len;
            return true;
        }
    }

    void pause() @nogc nothrow {
        version (Windows) {
            if (isOpen != 0 && hwo !is null && g_woPause !is null) g_woPause(hwo);
        }
    }

    void resumePlayback() @nogc nothrow {
        version (Windows) {
            if (isOpen != 0 && hwo !is null && g_woRestart !is null) g_woRestart(hwo);
        }
    }

    void purge() @nogc nothrow {
        version (Windows) {
            if (isOpen != 0 && hwo !is null && g_woReset !is null) g_woReset(hwo);
        }
    }

    void close() @nogc nothrow {
        lock.lock();
        scope (exit) lock.unlock();
        version (Windows) {
            if (isOpen != 0 && hwo !is null) {
                if (g_woReset !is null) g_woReset(hwo);
                if (g_woClose !is null) g_woClose(hwo);
                hwo = null;
            }
        }
        doneEv.deinit();
        isOpen = 0;
    }
}

/// 16 kHz mono PCM microphone capture wrapper via winmm.dll `waveIn*` on Windows PE.
struct WaveInCapture {
    enum size_t BUF_COUNT = 2;
    enum size_t CHUNK_SAMPLES = 1600; // 100 ms at 16 kHz

    void* hwi = null;
    WinEvent dataEv;
    WAVEHDR[BUF_COUNT] hdrs;
    short[CHUNK_SAMPLES][BUF_COUNT] bufs;
    uint isOpen = 0;
    uint isRunning = 0;

    bool start() @nogc nothrow {
        if (isRunning != 0) return true;
        version (Windows) {
            ensureWinApis();
            if (g_wiOpen is null || g_wiPrep is null || g_wiAddBuf is null || g_wiStart is null) return false;
            if (!dataEv.init(false, false)) return false;

            WAVEFORMATEX wf;
            wf.wFormatTag = 1;
            wf.nChannels = 1;
            wf.nSamplesPerSec = WAVE_IN_SAMPLE_RATE;
            wf.nAvgBytesPerSec = WAVE_IN_SAMPLE_RATE * 2;
            wf.nBlockAlign = 2;
            wf.wBitsPerSample = 16;

            void* handleOut = null;
            if (g_wiOpen(&handleOut, WAVE_MAPPER, &wf, cast(size_t) dataEv.handle(), 0, CALLBACK_EVENT) != MMSYSERR_NOERROR || handleOut is null) {
                dataEv.deinit();
                return false;
            }
            hwi = handleOut;
            isOpen = 1;

            for (size_t i = 0; i < BUF_COUNT; i++) {
                hdrs[i] = WAVEHDR.init;
                hdrs[i].lpData = cast(ubyte*) bufs[i].ptr;
                hdrs[i].dwBufferLength = cast(uint)(CHUNK_SAMPLES * short.sizeof);
                if (g_wiPrep(hwi, &hdrs[i], WAVEHDR.sizeof) != MMSYSERR_NOERROR ||
                    g_wiAddBuf(hwi, &hdrs[i], WAVEHDR.sizeof) != MMSYSERR_NOERROR) {
                    stop();
                    return false;
                }
            }
            if (g_wiStart(hwi) != MMSYSERR_NOERROR) {
                stop();
                return false;
            }
            isRunning = 1;
            return true;
        } else {
            isOpen = 1;
            isRunning = 1;
            return true;
        }
    }

    /// Reads the next completed 100 ms 16 kHz PCM chunk into `outBuf`, returning sample count.
    size_t readChunk(short* outBuf, size_t maxSamples, uint timeoutMs) @nogc nothrow {
        if (isRunning == 0 || outBuf is null || maxSamples == 0) return 0;
        version (Windows) {
            if (hwi is null || g_wiAddBuf is null) return 0;
            dataEv.wait(timeoutMs);
            for (size_t i = 0; i < BUF_COUNT; i++) {
                if ((hdrs[i].dwFlags & WHDR_DONE) != 0) {
                    const size_t gotSamples = hdrs[i].dwBytesRecorded / short.sizeof;
                    const size_t copyCount = (gotSamples < maxSamples) ? gotSamples : maxSamples;
                    if (copyCount > 0) memcpy(outBuf, bufs[i].ptr, copyCount * short.sizeof);
                    hdrs[i].dwBytesRecorded = 0;
                    hdrs[i].dwFlags &= ~WHDR_DONE;
                    g_wiAddBuf(hwi, &hdrs[i], WAVEHDR.sizeof);
                    return copyCount;
                }
            }
            return 0;
        } else {
            return 0;
        }
    }

    void stop() @nogc nothrow {
        version (Windows) {
            if (isOpen != 0 && hwi !is null) {
                if (g_wiStop !is null) g_wiStop(hwi);
                if (g_wiReset !is null) g_wiReset(hwi);
                if (g_wiUnprep !is null) {
                    for (size_t i = 0; i < BUF_COUNT; i++) {
                        g_wiUnprep(hwi, &hdrs[i], WAVEHDR.sizeof);
                    }
                }
                if (g_wiClose !is null) g_wiClose(hwi);
                hwi = null;
            }
        }
        dataEv.deinit();
        isRunning = 0;
        isOpen = 0;
    }
}

unittest {
    auto p = coTaskMemAllocUtf16z("Tonic");
    assert(p !is null && p[0] == 'T' && p[5] == 0);
    coTaskMemFree(p);
    WinEvent ev;
    assert(ev.init(false, false));
    ev.set();
    assert(ev.wait(0));
    ev.deinit();
}
