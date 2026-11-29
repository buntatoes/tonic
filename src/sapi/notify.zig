// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Shared Windows SAPI 5 ISpNotifySource notification engine used by both
// ISpVoice and ISpRecoContext. Supports Win32 events, window messages,
// C callback functions, ISpNotifyCallback interfaces, and ISpNotifySink COM objects.

const std = @import("std");
const abi = @import("../com/abi.zig");
const winmm_audio = @import("winmm_audio.zig");

const win_cc = abi.win_cc;
const HResult = abi.HResult;

/// Standard SAPI 5 callback function pointer for SetNotifyCallbackFunction.
pub const NotifyCallbackFn = *const fn (wparam: usize, lparam: isize) callconv(win_cc) void;

/// Exact SAPI 5 ISpNotifySink COM vtable (inherits IUnknown; slot 3 = Notify).
pub const ISpNotifySinkVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    Notify: *const fn (*anyopaque) callconv(win_cc) i32,
};

pub const ISpNotifySink = extern struct {
    lpVtbl: *const ISpNotifySinkVtbl,
};

/// Exact SAPI 5 ISpNotifyCallback vtable (single virtual method NotifyCallback at slot 0).
pub const ISpNotifyCallbackVtbl = extern struct {
    NotifyCallback: *const fn (*anyopaque, usize, isize) callconv(win_cc) i32,
};

pub const ISpNotifyCallback = extern struct {
    lpVtbl: *const ISpNotifyCallbackVtbl,
};

comptime {
    abi.assertVtableCount(ISpNotifySinkVtbl, 4);
    abi.assertVtableSlot(ISpNotifySinkVtbl, "Notify", 3);
    abi.assertVtableCount(ISpNotifyCallbackVtbl, 1);
    abi.assertVtableSlot(ISpNotifyCallbackVtbl, "NotifyCallback", 0);
}

pub const NotifyMode = enum(u32) {
    none = 0,
    win32_event = 1,
    window_message = 2,
    callback_fn = 3,
    callback_interface = 4,
    notify_sink = 5,
};

/// Extern-layout-safe notification state embedded inside SpVoice and SpRecoContext.
pub const NotifyState = extern struct {
    mode: NotifyMode = .none,
    sink: ?*ISpNotifySink = null,
    callback_iface: ?*ISpNotifyCallback = null,
    callback_fn: ?NotifyCallbackFn = null,
    hwnd: ?*anyopaque = null,
    msg: u32 = 0,
    wparam: usize = 0,
    lparam: isize = 0,
    win32_event: winmm_audio.WinEvent = .{},
    window_msg_count: u32 = 0,
    trigger_count: u32 = 0,
    lock: winmm_audio.SpinLock = .{},

    fn clearLocked(self: *NotifyState) ?*ISpNotifySink {
        const old_sink = self.sink;
        self.sink = null;
        self.callback_iface = null;
        self.callback_fn = null;
        self.hwnd = null;
        self.msg = 0;
        self.wparam = 0;
        self.lparam = 0;
        self.win32_event.deinit();
        self.mode = .none;
        return old_sink;
    }

    pub fn deinit(self: *NotifyState) void {
        self.lock.lock();
        const old_sink = self.clearLocked();
        self.lock.unlock();
        if (old_sink) |s| _ = s.lpVtbl.Release(s);
    }

    pub fn setNotifySink(self: *NotifyState, p_sink_raw: ?*anyopaque) i32 {
        var new_sink: ?*ISpNotifySink = null;
        if (p_sink_raw) |raw| {
            const unk: *abi.IUnknown = @ptrCast(@alignCast(raw));
            var queried: ?*anyopaque = null;
            if (HResult.succeeded(unk.lpVtbl.QueryInterface(raw, &abi.IID.ISpNotifySink, &queried)) and queried != null) {
                new_sink = @ptrCast(@alignCast(queried.?));
            } else {
                // Accept direct ISpNotifySink pointer when caller passes a lightweight sink.
                _ = unk.lpVtbl.AddRef(raw);
                new_sink = @ptrCast(@alignCast(raw));
            }
        }

        self.lock.lock();
        const old_sink = self.clearLocked();
        if (new_sink) |s| {
            self.sink = s;
            self.mode = .notify_sink;
        }
        self.lock.unlock();

        if (old_sink) |s| _ = s.lpVtbl.Release(s);
        return HResult.S_OK;
    }

    pub fn setNotifyWindowMessage(
        self: *NotifyState,
        hwnd: ?*anyopaque,
        msg: u32,
        wparam: usize,
        lparam: isize,
    ) i32 {
        self.lock.lock();
        const old_sink = self.clearLocked();
        if (hwnd != null) {
            self.hwnd = hwnd;
            self.msg = msg;
            self.wparam = wparam;
            self.lparam = lparam;
            self.mode = .window_message;
        }
        self.lock.unlock();

        if (old_sink) |s| _ = s.lpVtbl.Release(s);
        return HResult.S_OK;
    }

    pub fn setNotifyCallbackFunction(
        self: *NotifyState,
        pfn_raw: ?*anyopaque,
        wparam: usize,
        lparam: isize,
    ) i32 {
        self.lock.lock();
        const old_sink = self.clearLocked();
        if (pfn_raw) |pfn| {
            self.callback_fn = @ptrCast(@alignCast(pfn));
            self.wparam = wparam;
            self.lparam = lparam;
            self.mode = .callback_fn;
        }
        self.lock.unlock();

        if (old_sink) |s| _ = s.lpVtbl.Release(s);
        return HResult.S_OK;
    }

    pub fn setNotifyCallbackInterface(
        self: *NotifyState,
        p_cb_raw: ?*anyopaque,
        wparam: usize,
        lparam: isize,
    ) i32 {
        self.lock.lock();
        const old_sink = self.clearLocked();
        if (p_cb_raw) |pcb| {
            self.callback_iface = @ptrCast(@alignCast(pcb));
            self.wparam = wparam;
            self.lparam = lparam;
            self.mode = .callback_interface;
        }
        self.lock.unlock();

        if (old_sink) |s| _ = s.lpVtbl.Release(s);
        return HResult.S_OK;
    }

    pub fn setNotifyWin32Event(self: *NotifyState) i32 {
        self.lock.lock();
        const old_sink = self.clearLocked();
        const ok = self.win32_event.init(false, false);
        if (ok) {
            self.mode = .win32_event;
        }
        self.lock.unlock();

        if (old_sink) |s| _ = s.lpVtbl.Release(s);
        return if (ok) HResult.S_OK else HResult.E_FAIL;
    }

    pub fn waitForNotifyEvent(self: *NotifyState, dw_milliseconds: u32) i32 {
        self.lock.lock();
        const is_ev = (self.mode == .win32_event);
        self.lock.unlock();

        if (!is_ev) return HResult.S_OK;
        return if (self.win32_event.wait(dw_milliseconds)) HResult.S_OK else HResult.S_FALSE;
    }

    pub fn getNotifyEventHandle(self: *NotifyState) ?*anyopaque {
        self.lock.lock();
        defer self.lock.unlock();
        if (self.mode != .win32_event) return null;
        return self.win32_event.handle();
    }

    pub fn resetEventIfEmpty(self: *NotifyState) void {
        self.lock.lock();
        defer self.lock.unlock();
        if (self.mode == .win32_event) {
            self.win32_event.reset();
        }
    }

    /// Delivers a notification via whichever mechanism is currently configured.
    /// Releases internal lock before invoking external callbacks to avoid re-entrancy deadlocks.
    pub fn trigger(self: *NotifyState) void {
        self.lock.lock();
        self.trigger_count += 1;
        const mode = self.mode;
        const hwnd = self.hwnd;
        const msg = self.msg;
        const wparam = self.wparam;
        const lparam = self.lparam;
        const cb_fn = self.callback_fn;
        const cb_iface = self.callback_iface;
        const sink = self.sink;
        if (mode == .win32_event) {
            self.win32_event.set();
        } else if (mode == .window_message) {
            self.window_msg_count += 1;
        } else if (mode == .notify_sink) {
            if (sink) |s| _ = s.lpVtbl.AddRef(s);
        }
        self.lock.unlock();

        switch (mode) {
            .none, .win32_event => {},
            .window_message => {
                _ = winmm_audio.postWindowMessage(hwnd, msg, wparam, lparam);
            },
            .callback_fn => {
                if (cb_fn) |f| f(wparam, lparam);
            },
            .callback_interface => {
                if (cb_iface) |iface| _ = iface.lpVtbl.NotifyCallback(iface, wparam, lparam);
            },
            .notify_sink => {
                if (sink) |s| {
                    _ = s.lpVtbl.Notify(s);
                    _ = s.lpVtbl.Release(s);
                }
            },
        }
    }
};

// ---------------------------------------------------------------------------
// Unit tests covering all 5 ISpNotifySource delivery mechanisms
// ---------------------------------------------------------------------------

test "NotifyState delivers Win32 events, window messages, callbacks, and ISpNotifySink" {
    var ns = NotifyState{};
    defer ns.deinit();

    // 1. Win32 event mode
    try std.testing.expectEqual(HResult.S_OK, ns.setNotifyWin32Event());
    try std.testing.expect(ns.getNotifyEventHandle() != null);
    try std.testing.expectEqual(HResult.S_FALSE, ns.waitForNotifyEvent(0));
    ns.trigger();
    try std.testing.expectEqual(HResult.S_OK, ns.waitForNotifyEvent(0));
    try std.testing.expectEqual(HResult.S_FALSE, ns.waitForNotifyEvent(0));

    // 2. Window message mode
    var dummy_hwnd: usize = 0x1234;
    try std.testing.expectEqual(HResult.S_OK, ns.setNotifyWindowMessage(&dummy_hwnd, 0x0401, 7, -9));
    try std.testing.expect(ns.getNotifyEventHandle() == null);
    ns.trigger();
    try std.testing.expectEqual(@as(u32, 1), ns.window_msg_count);

    // 3. Callback function mode
    const FnCapture = struct {
        var calls: u32 = 0;
        var last_w: usize = 0;
        var last_l: isize = 0;
        fn cb(w: usize, l: isize) callconv(win_cc) void {
            calls += 1;
            last_w = w;
            last_l = l;
        }
    };
    FnCapture.calls = 0;
    try std.testing.expectEqual(HResult.S_OK, ns.setNotifyCallbackFunction(@constCast(@ptrCast(&FnCapture.cb)), 42, -11));
    ns.trigger();
    try std.testing.expectEqual(@as(u32, 1), FnCapture.calls);
    try std.testing.expectEqual(@as(usize, 42), FnCapture.last_w);
    try std.testing.expectEqual(@as(isize, -11), FnCapture.last_l);

    // 4. ISpNotifyCallback interface mode
    const MockCb = extern struct {
        lpVtbl: *const ISpNotifyCallbackVtbl = &vtbl,
        hits: u32 = 0,
        last_w: usize = 0,
        last_l: isize = 0,

        const vtbl = ISpNotifyCallbackVtbl{
            .NotifyCallback = &onNotify,
        };

        fn onNotify(raw: *anyopaque, w: usize, l: isize) callconv(win_cc) i32 {
            const self: *@This() = @ptrCast(@alignCast(raw));
            self.hits += 1;
            self.last_w = w;
            self.last_l = l;
            return HResult.S_OK;
        }
    };
    var mock_cb = MockCb{};
    try std.testing.expectEqual(HResult.S_OK, ns.setNotifyCallbackInterface(&mock_cb, 99, 123));
    ns.trigger();
    try std.testing.expectEqual(@as(u32, 1), mock_cb.hits);
    try std.testing.expectEqual(@as(usize, 99), mock_cb.last_w);
    try std.testing.expectEqual(@as(isize, 123), mock_cb.last_l);

    // 5. ISpNotifySink COM object mode (slot 3)
    const MockSink = extern struct {
        lpVtbl: *const ISpNotifySinkVtbl = &vtbl,
        refs: abi.ComRefCount = .{},
        notified: u32 = 0,

        const vtbl = ISpNotifySinkVtbl{
            .QueryInterface = &qi,
            .AddRef = &addRef,
            .Release = &release,
            .Notify = &notify,
        };

        fn qi(raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
            const self: *@This() = @ptrCast(@alignCast(raw));
            if (riid.eql(abi.IID.IUnknown) or riid.eql(abi.IID.ISpNotifySink)) {
                _ = self.refs.addRef();
                ppv.* = raw;
                return HResult.S_OK;
            }
            ppv.* = null;
            return HResult.E_NOINTERFACE;
        }
        fn addRef(raw: *anyopaque) callconv(win_cc) u32 {
            const self: *@This() = @ptrCast(@alignCast(raw));
            return self.refs.addRef();
        }
        fn release(raw: *anyopaque) callconv(win_cc) u32 {
            const self: *@This() = @ptrCast(@alignCast(raw));
            return self.refs.release();
        }
        fn notify(raw: *anyopaque) callconv(win_cc) i32 {
            const self: *@This() = @ptrCast(@alignCast(raw));
            self.notified += 1;
            return HResult.S_OK;
        }
    };
    var sink = MockSink{};
    try std.testing.expectEqual(HResult.S_OK, ns.setNotifySink(&sink));
    try std.testing.expectEqual(@as(u32, 2), sink.refs.load());
    ns.trigger();
    try std.testing.expectEqual(@as(u32, 1), sink.notified);
    ns.deinit();
    try std.testing.expectEqual(@as(u32, 1), sink.refs.load());
}
