// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// SAPI 5 ISpNotifySource & ISpEventSource queue shared by SpVoice and SpRecoContext (-betterC).

module tonic.sapi.notify;

import tonic.com.abi;
import tonic.sapi.winmm;

enum NotifyMode : uint {
    none = 0,
    win32_event = 1,
    window_message = 2,
    callback_fn = 3,
    callback_interface = 4,
    notify_sink = 5,
}

struct NotifyState {
    NotifyMode mode = NotifyMode.none;
    ISpNotifySink* sink = null;
    ISpNotifyCallback* callbackIface = null;
    FnNotifyCallbackFn callbackFn = null;
    void* hwnd = null;
    uint msg = 0;
    size_t wparam = 0;
    ptrdiff_t lparam = 0;
    WinEvent win32Event;
    uint triggerCount = 0;
    SpinLock lock;

    private ISpNotifySink* clearLocked() @nogc nothrow {
        auto old = sink;
        sink = null;
        callbackIface = null;
        callbackFn = null;
        hwnd = null;
        msg = 0;
        wparam = 0;
        lparam = 0;
        win32Event.deinit();
        mode = NotifyMode.none;
        return old;
    }

    void deinit() @nogc nothrow {
        lock.lock();
        auto old = clearLocked();
        lock.unlock();
        if (old !is null) old.lpVtbl.Release(old);
    }

    int setNotifySink(void* pSink) @nogc nothrow {
        ISpNotifySink* newSink = null;
        if (pSink !is null) {
            auto unk = cast(IUnknown*) pSink;
            void* queried = null;
            if (unk.lpVtbl.QueryInterface(unk, &IID.ISpNotifySink, &queried) == HResult.S_OK && queried !is null) {
                newSink = cast(ISpNotifySink*) queried;
            } else {
                newSink = cast(ISpNotifySink*) pSink;
                newSink.lpVtbl.AddRef(newSink);
            }
        }
        lock.lock();
        auto old = clearLocked();
        sink = newSink;
        mode = (newSink !is null) ? NotifyMode.notify_sink : NotifyMode.none;
        lock.unlock();
        if (old !is null) old.lpVtbl.Release(old);
        return HResult.S_OK;
    }

    int setNotifyWindowMessage(void* hWnd, uint Msg, size_t wp, ptrdiff_t lp) @nogc nothrow {
        if (hWnd is null) return HResult.E_INVALIDARG;
        lock.lock();
        auto old = clearLocked();
        hwnd = hWnd;
        msg = Msg;
        wparam = wp;
        lparam = lp;
        mode = NotifyMode.window_message;
        lock.unlock();
        if (old !is null) old.lpVtbl.Release(old);
        return HResult.S_OK;
    }

    int setNotifyCallbackFunction(void* pfn, size_t wp, ptrdiff_t lp) @nogc nothrow {
        if (pfn is null) return HResult.E_INVALIDARG;
        lock.lock();
        auto old = clearLocked();
        callbackFn = cast(FnNotifyCallbackFn) pfn;
        wparam = wp;
        lparam = lp;
        mode = NotifyMode.callback_fn;
        lock.unlock();
        if (old !is null) old.lpVtbl.Release(old);
        return HResult.S_OK;
    }

    int setNotifyCallbackInterface(void* pCb, size_t wp, ptrdiff_t lp) @nogc nothrow {
        if (pCb is null) return HResult.E_INVALIDARG;
        lock.lock();
        auto old = clearLocked();
        callbackIface = cast(ISpNotifyCallback*) pCb;
        wparam = wp;
        lparam = lp;
        mode = NotifyMode.callback_interface;
        lock.unlock();
        if (old !is null) old.lpVtbl.Release(old);
        return HResult.S_OK;
    }

    int setNotifyWin32Event() @nogc nothrow {
        lock.lock();
        if (mode == NotifyMode.win32_event && win32Event.initialized != 0) {
            lock.unlock();
            return HResult.S_OK;
        }
        auto old = clearLocked();
        const bool ok = win32Event.init(false, false);
        if (ok) mode = NotifyMode.win32_event;
        lock.unlock();
        if (old !is null) old.lpVtbl.Release(old);
        return ok ? HResult.S_OK : HResult.E_FAIL;
    }

    int waitForNotifyEvent(uint ms) @nogc nothrow {
        if (mode != NotifyMode.win32_event || win32Event.initialized == 0) return HResult.S_OK;
        return win32Event.wait(ms) ? HResult.S_OK : HResult.S_FALSE;
    }

    void* getNotifyEventHandle() @nogc nothrow {
        if (mode != NotifyMode.win32_event || win32Event.initialized == 0) return null;
        return win32Event.handle();
    }

    void trigger() @nogc nothrow {
        lock.lock();
        triggerCount++;
        const m = mode;
        auto s = sink;
        if (s !is null) s.lpVtbl.AddRef(s);
        auto cbIface = callbackIface;
        auto cbFn = callbackFn;
        auto h = hwnd;
        const msgId = msg;
        const wp = wparam;
        const lp = lparam;
        if (m == NotifyMode.win32_event) win32Event.set();
        lock.unlock();

        if (m == NotifyMode.window_message && h !is null) {
            postWindowMessage(h, msgId, wp, lp);
        } else if (m == NotifyMode.callback_fn && cbFn !is null) {
            cbFn(wp, lp);
        } else if (m == NotifyMode.callback_interface && cbIface !is null) {
            cbIface.lpVtbl.NotifyCallback(cbIface, wp, lp);
        } else if (m == NotifyMode.notify_sink && s !is null) {
            s.lpVtbl.Notify(s);
        }
        if (s !is null) s.lpVtbl.Release(s);
    }
}

enum size_t MAX_EVENTS = 64;

struct EventQueue {
    SPEVENT[MAX_EVENTS] events;
    size_t head = 0;
    size_t count = 0;
    ulong interestMask = ~0UL;
    ulong queuedInterestMask = ~0UL;
    SpinLock lock;

    void setInterest(ulong evInterest, ulong qInterest) @nogc nothrow {
        lock.lock();
        interestMask = evInterest;
        queuedInterestMask = qInterest;
        lock.unlock();
    }

    static ulong eventBit(SPEVENTENUM id) @nogc nothrow pure @safe {
        return 1UL << (cast(uint) id & 63);
    }

    void push(SPEVENT ev, ref NotifyState notify) @nogc nothrow {
        const ulong bit = 1UL << (ev.eEventId & 63);
        bool shouldTrigger = false;
        lock.lock();
        if ((queuedInterestMask & bit) != 0) {
            if (count == MAX_EVENTS) {
                head = (head + 1) % MAX_EVENTS;
                count--;
            }
            const size_t idx = (head + count) % MAX_EVENTS;
            events[idx] = ev;
            count++;
        }
        shouldTrigger = (interestMask & bit) != 0;
        lock.unlock();
        if (shouldTrigger) notify.trigger();
    }

    int getEvents(uint maxOut, SPEVENT* outArr, uint* pulFetched) @nogc nothrow {
        if (pulFetched !is null) *pulFetched = 0;
        if (maxOut > 0 && outArr is null) return HResult.E_POINTER;

        lock.lock();
        const uint take = (maxOut < cast(uint) count) ? maxOut : cast(uint) count;
        for (uint i = 0; i < take; i++) {
            outArr[i] = events[head];
            head = (head + 1) % MAX_EVENTS;
            count--;
        }
        const bool more = (count > 0);
        lock.unlock();

        if (pulFetched !is null) *pulFetched = take;
        if (take == 0) return HResult.S_FALSE;
        return more ? HResult.S_OK : HResult.S_FALSE;
    }

    int getInfo(SPEVENTSOURCEINFO* pInfo) @nogc nothrow {
        if (pInfo is null) return HResult.E_POINTER;
        lock.lock();
        pInfo.ullEventInterest = interestMask;
        pInfo.ullQueuedInterest = queuedInterestMask;
        pInfo.ulCount = cast(uint) count;
        lock.unlock();
        return HResult.S_OK;
    }
}

unittest {
    NotifyState ns;
    assert(ns.setNotifyWin32Event() == HResult.S_OK);
    EventQueue eq;
    SPEVENT ev;
    ev.eEventId = SPEVENTENUM.SPEI_END_INPUT_STREAM;
    eq.push(ev, ns);
    assert(ns.waitForNotifyEvent(0) == HResult.S_OK);
    SPEVENT outEv;
    uint got = 0;
    eq.getEvents(1, &outEv, &got);
    assert(got == 1 && outEv.eEventId == SPEVENTENUM.SPEI_END_INPUT_STREAM);
    ns.deinit();
}
