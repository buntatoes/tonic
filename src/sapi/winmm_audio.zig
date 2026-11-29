// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Dynamic Windows multimedia audio (winmm.dll), window notification (user32.dll),
// COM task memory (ole32.dll), and kernel32 synchronization/threading bridge.
// On non-Windows host targets, provides clean deterministic fallbacks so all
// SAPI 5 and audio pipeline unit tests run natively without Windows DLLs.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("../com/abi.zig");
const types = @import("types.zig");

pub const is_windows = (builtin.os.tag == .windows);

pub const WAVE_MAPPER: u32 = 0xFFFF_FFFF;
pub const CALLBACK_NULL: u32 = 0x0000_0000;
pub const CALLBACK_EVENT: u32 = 0x0005_0000;
pub const WHDR_DONE: u32 = 0x0000_0001;
pub const WHDR_PREPARED: u32 = 0x0000_0002;
pub const MMSYSERR_NOERROR: u32 = 0;

pub const WAIT_OBJECT_0: u32 = 0x0000_0000;
pub const WAIT_TIMEOUT: u32 = 0x0000_0102;
pub const INFINITE: u32 = 0xFFFF_FFFF;

pub const WAVE_OUT_SAMPLE_RATE: u32 = 22050;
pub const WAVE_IN_SAMPLE_RATE: u32 = 16000;

/// Exact Windows Win32 WAVEHDR structure (32-bit and 64-bit ABI compliant).
pub const WAVEHDR = extern struct {
    lpData: ?[*]u8 = null,
    dwBufferLength: u32 = 0,
    dwBytesRecorded: u32 = 0,
    dwUser: usize = 0,
    dwFlags: u32 = 0,
    dwLoops: u32 = 0,
    lpNext: ?*WAVEHDR = null,
    reserved: usize = 0,
};

/// Extern-layout-safe lightweight atomic spinlock usable inside COM structs.
pub const SpinLock = extern struct {
    state: u32 = 0,

    pub fn lock(self: *SpinLock) void {
        while (@cmpxchgWeak(u32, &self.state, 0, 1, .acquire, .monotonic) != null) {
            std.atomic.spinLoopHint();
        }
    }

    pub fn unlock(self: *SpinLock) void {
        @atomicStore(u32, &self.state, 0, .release);
    }
};

// ---------------------------------------------------------------------------
// Kernel32 minimal imports and lazy dynamic Win32 API resolution (Windows PE)
// ---------------------------------------------------------------------------

const Win32 = if (is_windows) struct {
    const GENERIC_READ: u32 = 0x8000_0000;
    const FILE_SHARE_READ: u32 = 0x0000_0001;
    const OPEN_EXISTING: u32 = 3;
    const FILE_ATTRIBUTE_NORMAL: u32 = 0x0000_0080;

    extern "kernel32" fn LoadLibraryA(lpLibFileName: [*:0]const u8) callconv(.winapi) ?*anyopaque;
    extern "kernel32" fn GetProcAddress(hModule: *anyopaque, lpProcName: [*:0]const u8) callconv(.winapi) ?*anyopaque;
    extern "kernel32" fn CreateEventW(
        lpEventAttributes: ?*anyopaque,
        bManualReset: abi.DllBool,
        bInitialState: abi.DllBool,
        lpName: ?[*:0]const u16,
    ) callconv(.winapi) ?*anyopaque;
    extern "kernel32" fn SetEvent(hEvent: ?*anyopaque) callconv(.winapi) abi.DllBool;
    extern "kernel32" fn ResetEvent(hEvent: ?*anyopaque) callconv(.winapi) abi.DllBool;
    extern "kernel32" fn WaitForSingleObject(hHandle: ?*anyopaque, dwMilliseconds: u32) callconv(.winapi) u32;
    extern "kernel32" fn CloseHandle(hObject: ?*anyopaque) callconv(.winapi) abi.DllBool;
    extern "kernel32" fn CreateThread(
        lpThreadAttributes: ?*anyopaque,
        dwStackSize: usize,
        lpStartAddress: *const fn (?*anyopaque) callconv(.winapi) u32,
        lpParameter: ?*anyopaque,
        dwCreationFlags: u32,
        lpThreadId: ?*u32,
    ) callconv(.winapi) ?*anyopaque;
    extern "kernel32" fn Sleep(dwMilliseconds: u32) callconv(.winapi) void;
    extern "kernel32" fn GetEnvironmentVariableA(lpName: [*:0]const u8, lpBuffer: ?[*]u8, nSize: u32) callconv(.winapi) u32;
    extern "kernel32" fn CreateFileW(
        lpFileName: [*:0]const u16,
        dwDesiredAccess: u32,
        dwShareMode: u32,
        lpSecurityAttributes: ?*anyopaque,
        dwCreationDisposition: u32,
        dwFlagsAndAttributes: u32,
        hTemplateFile: ?*anyopaque,
    ) callconv(.winapi) ?*anyopaque;
    extern "kernel32" fn ReadFile(
        hFile: ?*anyopaque,
        lpBuffer: [*]u8,
        nNumberOfBytesToRead: u32,
        lpNumberOfBytesRead: *u32,
        lpOverlapped: ?*anyopaque,
    ) callconv(.winapi) abi.DllBool;

    const FnWaveOutOpen = *const fn (*?*anyopaque, u32, *const types.WAVEFORMATEX, usize, usize, u32) callconv(.winapi) u32;
    const FnWaveOutHdr = *const fn (?*anyopaque, *WAVEHDR, u32) callconv(.winapi) u32;
    const FnWaveOutCtrl = *const fn (?*anyopaque) callconv(.winapi) u32;
    const FnWaveInOpen = *const fn (*?*anyopaque, u32, *const types.WAVEFORMATEX, usize, usize, u32) callconv(.winapi) u32;
    const FnWaveInHdr = *const fn (?*anyopaque, *WAVEHDR, u32) callconv(.winapi) u32;
    const FnWaveInCtrl = *const fn (?*anyopaque) callconv(.winapi) u32;

    const FnPostMessageW = *const fn (?*anyopaque, u32, usize, isize) callconv(.winapi) abi.DllBool;
    const FnCoTaskMemAlloc = *const fn (usize) callconv(.winapi) ?*anyopaque;
    const FnCoTaskMemFree = *const fn (?*anyopaque) callconv(.winapi) void;

    const WinmmApi = struct {
        loaded: bool = false,
        waveOutOpen: ?FnWaveOutOpen = null,
        waveOutPrepareHeader: ?FnWaveOutHdr = null,
        waveOutWrite: ?FnWaveOutHdr = null,
        waveOutUnprepareHeader: ?FnWaveOutHdr = null,
        waveOutReset: ?FnWaveOutCtrl = null,
        waveOutClose: ?FnWaveOutCtrl = null,
        waveOutPause: ?FnWaveOutCtrl = null,
        waveOutRestart: ?FnWaveOutCtrl = null,
        waveInOpen: ?FnWaveInOpen = null,
        waveInPrepareHeader: ?FnWaveInHdr = null,
        waveInAddBuffer: ?FnWaveInHdr = null,
        waveInStart: ?FnWaveInCtrl = null,
        waveInStop: ?FnWaveInCtrl = null,
        waveInReset: ?FnWaveInCtrl = null,
        waveInUnprepareHeader: ?FnWaveInHdr = null,
        waveInClose: ?FnWaveInCtrl = null,
    };

    const User32Api = struct {
        loaded: bool = false,
        postMessageW: ?FnPostMessageW = null,
    };

    const Ole32Api = struct {
        loaded: bool = false,
        coTaskMemAlloc: ?FnCoTaskMemAlloc = null,
        coTaskMemFree: ?FnCoTaskMemFree = null,
    };

    var api_lock = SpinLock{};
    var winmm = WinmmApi{};
    var user32 = User32Api{};
    var ole32 = Ole32Api{};

    fn resolveProc(comptime FnT: type, mod: *anyopaque, name: [*:0]const u8) ?FnT {
        const raw = GetProcAddress(mod, name) orelse return null;
        return @ptrCast(@alignCast(raw));
    }

    fn getWinmm() *const WinmmApi {
        api_lock.lock();
        defer api_lock.unlock();
        if (!winmm.loaded) {
            winmm.loaded = true;
            if (LoadLibraryA("winmm.dll")) |mod| {
                winmm.waveOutOpen = resolveProc(FnWaveOutOpen, mod, "waveOutOpen");
                winmm.waveOutPrepareHeader = resolveProc(FnWaveOutHdr, mod, "waveOutPrepareHeader");
                winmm.waveOutWrite = resolveProc(FnWaveOutHdr, mod, "waveOutWrite");
                winmm.waveOutUnprepareHeader = resolveProc(FnWaveOutHdr, mod, "waveOutUnprepareHeader");
                winmm.waveOutReset = resolveProc(FnWaveOutCtrl, mod, "waveOutReset");
                winmm.waveOutClose = resolveProc(FnWaveOutCtrl, mod, "waveOutClose");
                winmm.waveOutPause = resolveProc(FnWaveOutCtrl, mod, "waveOutPause");
                winmm.waveOutRestart = resolveProc(FnWaveOutCtrl, mod, "waveOutRestart");
                winmm.waveInOpen = resolveProc(FnWaveInOpen, mod, "waveInOpen");
                winmm.waveInPrepareHeader = resolveProc(FnWaveInHdr, mod, "waveInPrepareHeader");
                winmm.waveInAddBuffer = resolveProc(FnWaveInHdr, mod, "waveInAddBuffer");
                winmm.waveInStart = resolveProc(FnWaveInCtrl, mod, "waveInStart");
                winmm.waveInStop = resolveProc(FnWaveInCtrl, mod, "waveInStop");
                winmm.waveInReset = resolveProc(FnWaveInCtrl, mod, "waveInReset");
                winmm.waveInUnprepareHeader = resolveProc(FnWaveInHdr, mod, "waveInUnprepareHeader");
                winmm.waveInClose = resolveProc(FnWaveInCtrl, mod, "waveInClose");
            }
        }
        return &winmm;
    }

    fn getUser32() *const User32Api {
        api_lock.lock();
        defer api_lock.unlock();
        if (!user32.loaded) {
            user32.loaded = true;
            if (LoadLibraryA("user32.dll")) |mod| {
                user32.postMessageW = resolveProc(FnPostMessageW, mod, "PostMessageW");
            }
        }
        return &user32;
    }

    fn getOle32() *const Ole32Api {
        api_lock.lock();
        defer api_lock.unlock();
        if (!ole32.loaded) {
            ole32.loaded = true;
            if (LoadLibraryA("ole32.dll")) |mod| {
                ole32.coTaskMemAlloc = resolveProc(FnCoTaskMemAlloc, mod, "CoTaskMemAlloc");
                ole32.coTaskMemFree = resolveProc(FnCoTaskMemFree, mod, "CoTaskMemFree");
            }
        }
        return &ole32;
    }
} else struct {};

const PosixC = if (!is_windows and builtin.link_libc) struct {
    extern "c" fn getenv(name: [*:0]const u8) ?[*:0]const u8;
    extern "c" fn open(pathname: [*:0]const u8, flags: c_int, mode: c_uint) c_int;
    extern "c" fn read(fd: c_int, buf: [*]u8, count: usize) isize;
    extern "c" fn close(fd: c_int) c_int;
    const O_RDONLY: c_int = 0;
} else struct {};

// ---------------------------------------------------------------------------
// Cross-platform Win32 helpers: CoTaskMem, Events, PostMessage, Env, File I/O
// ---------------------------------------------------------------------------

const HOST_COTASK_HEADER_SIZE: usize = 16;

/// Allocates COM task memory using `ole32.dll!CoTaskMemAlloc` on Windows PE
/// or size-prefixed `types.comAllocator()` on non-Windows host builds.
pub fn coTaskMemAlloc(byte_len: usize) ?[*]u8 {
    if (byte_len == 0) return null;
    if (is_windows) {
        if (Win32.getOle32().coTaskMemAlloc) |alloc_fn| {
            const raw = alloc_fn(byte_len) orelse return null;
            return @ptrCast(raw);
        }
    }
    const total = HOST_COTASK_HEADER_SIZE + byte_len;
    const buf = types.comAllocator().alloc(u8, total) catch return null;
    const hdr: *usize = @ptrCast(@alignCast(buf.ptr));
    hdr.* = total;
    return buf.ptr + HOST_COTASK_HEADER_SIZE;
}

/// Frees memory allocated by `coTaskMemAlloc`.
pub fn coTaskMemFree(ptr: ?*anyopaque) void {
    const p = ptr orelse return;
    if (is_windows) {
        if (Win32.getOle32().coTaskMemFree) |free_fn| {
            free_fn(p);
            return;
        }
    }
    const payload: [*]u8 = @ptrCast(p);
    const base = payload - HOST_COTASK_HEADER_SIZE;
    const hdr: *const usize = @ptrCast(@alignCast(base));
    const total = hdr.*;
    if (total >= HOST_COTASK_HEADER_SIZE) {
        types.comAllocator().free(base[0..total]);
    }
}

/// Allocates a null-terminated UTF-16LE string in COM task memory.
pub fn coTaskMemAllocUtf16z(text: []const u8) ?[*:0]u16 {
    // Count UTF-16 code units first.
    var unit_count: usize = 0;
    var view = std.unicode.Utf8View.initUnchecked(text);
    var it = view.iterator();
    while (it.nextCodepoint()) |cp| {
        unit_count += if (cp <= 0xFFFF) 1 else 2;
    }

    const byte_len = (unit_count + 1) * @sizeOf(u16);
    const raw = coTaskMemAlloc(byte_len) orelse return null;
    const out: [*]u16 = @ptrCast(@alignCast(raw));

    var idx: usize = 0;
    var it2 = view.iterator();
    while (it2.nextCodepoint()) |cp| {
        if (cp <= 0xFFFF) {
            out[idx] = @intCast(cp);
            idx += 1;
        } else {
            const adj = cp - 0x10000;
            out[idx] = @intCast(0xD800 + (adj >> 10));
            out[idx + 1] = @intCast(0xDC00 + (adj & 0x3FF));
            idx += 2;
        }
    }
    out[idx] = 0;
    return @ptrCast(out);
}

/// Portable Win32 Event wrapper (real Win32 HANDLE on Windows PE, atomic flag on host).
pub const WinEvent = extern struct {
    handle_raw: ?*anyopaque = null,
    signaled: u32 = 0,
    manual_reset: u32 = 0,
    initialized: u32 = 0,

    pub fn init(self: *WinEvent, manual_reset: bool, initial_state: bool) bool {
        self.deinit();
        self.manual_reset = if (manual_reset) 1 else 0;
        if (is_windows) {
            const h = Win32.CreateEventW(
                null,
                if (manual_reset) abi.DLL_TRUE else abi.DLL_FALSE,
                if (initial_state) abi.DLL_TRUE else abi.DLL_FALSE,
                null,
            ) orelse return false;
            self.handle_raw = h;
            self.initialized = 1;
            return true;
        } else {
            @atomicStore(u32, &self.signaled, if (initial_state) 1 else 0, .release);
            self.initialized = 1;
            return true;
        }
    }

    pub fn deinit(self: *WinEvent) void {
        if (self.initialized == 0) return;
        if (is_windows) {
            if (self.handle_raw) |h| {
                _ = Win32.CloseHandle(h);
                self.handle_raw = null;
            }
        }
        @atomicStore(u32, &self.signaled, 0, .release);
        self.initialized = 0;
    }

    pub fn set(self: *WinEvent) void {
        if (self.initialized == 0) return;
        if (is_windows) {
            if (self.handle_raw) |h| _ = Win32.SetEvent(h);
        } else {
            @atomicStore(u32, &self.signaled, 1, .release);
        }
    }

    pub fn reset(self: *WinEvent) void {
        if (self.initialized == 0) return;
        if (is_windows) {
            if (self.handle_raw) |h| _ = Win32.ResetEvent(h);
        } else {
            @atomicStore(u32, &self.signaled, 0, .release);
        }
    }

    /// Returns true if signaled within `timeout_ms`, false on timeout.
    pub fn wait(self: *WinEvent, timeout_ms: u32) bool {
        if (self.initialized == 0) return true;
        if (is_windows) {
            const h = self.handle_raw orelse return true;
            return Win32.WaitForSingleObject(h, timeout_ms) == WAIT_OBJECT_0;
        } else {
            if (self.manual_reset != 0) {
                return @atomicLoad(u32, &self.signaled, .acquire) != 0;
            } else {
                const prev = @atomicRmw(u32, &self.signaled, .Xchg, 0, .acq_rel);
                return prev != 0;
            }
        }
    }

    pub fn handle(self: *WinEvent) ?*anyopaque {
        if (self.initialized == 0) return null;
        if (is_windows) return self.handle_raw;
        return @ptrCast(&self.signaled);
    }
};

/// Posts a Windows window message via `user32.dll!PostMessageW` on Windows PE.
pub fn postWindowMessage(hwnd: ?*anyopaque, msg: u32, wparam: usize, lparam: isize) bool {
    if (is_windows) {
        const pm = Win32.getUser32().postMessageW orelse return false;
        return pm(hwnd, msg, wparam, lparam) != abi.DLL_FALSE;
    }
    return true;
}

/// Checks whether an environment variable is set to a non-empty, non-"0" value.
pub fn isEnvFlagSet(name: [*:0]const u8) bool {
    if (is_windows) {
        var buf: [32]u8 = undefined;
        const n = Win32.GetEnvironmentVariableA(name, &buf, buf.len);
        if (n == 0 or n >= buf.len) return false;
        const val = buf[0..n];
        return val.len > 0 and !std.mem.eql(u8, val, "0");
    } else if (builtin.link_libc) {
        const raw = PosixC.getenv(name) orelse return false;
        const val = std.mem.span(raw);
        return val.len > 0 and !std.mem.eql(u8, val, "0");
    }
    return false;
}

pub const ThreadFn = *const fn (?*anyopaque) callconv(abi.win_cc) u32;

/// Spawns a background Win32 thread on Windows PE (returns null on non-Windows).
pub fn spawnWinThread(entry: ThreadFn, param: ?*anyopaque) ?*anyopaque {
    if (is_windows) {
        return Win32.CreateThread(null, 0, entry, param, 0, null);
    }
    return null;
}

pub fn closeWinHandle(h: ?*anyopaque) void {
    if (is_windows) {
        if (h) |handle| _ = Win32.CloseHandle(handle);
    }
}

pub fn waitWinHandle(h: ?*anyopaque, timeout_ms: u32) bool {
    if (is_windows) {
        if (h) |handle| return Win32.WaitForSingleObject(handle, timeout_ms) == WAIT_OBJECT_0;
    }
    return true;
}

pub fn sleepMs(ms: u32) void {
    if (is_windows) {
        Win32.Sleep(ms);
    }
}

/// Reads an entire file up to `max_bytes` into an owned buffer on both Windows PE and POSIX/Linux.
pub fn readFileAlloc(allocator: std.mem.Allocator, path_utf8: []const u8, max_bytes: usize) ![]u8 {
    if (path_utf8.len == 0) return error.FileNotFound;
    if (is_windows) {
        const wpath = try types.utf8ToUtf16zAlloc(allocator, path_utf8);
        defer allocator.free(wpath);
        const h = Win32.CreateFileW(
            wpath.ptr,
            Win32.GENERIC_READ,
            Win32.FILE_SHARE_READ,
            null,
            Win32.OPEN_EXISTING,
            Win32.FILE_ATTRIBUTE_NORMAL,
            null,
        );
        const invalid_ptr: ?*anyopaque = @ptrFromInt(std.math.maxInt(usize));
        if (h == null or h == invalid_ptr) return error.FileNotFound;
        defer _ = Win32.CloseHandle(h);

        var out: std.ArrayList(u8) = .empty;
        errdefer out.deinit(allocator);
        var chunk: [4096]u8 = undefined;
        while (out.items.len < max_bytes) {
            var got: u32 = 0;
            const ok = Win32.ReadFile(h, &chunk, chunk.len, &got, null);
            if (ok == abi.DLL_FALSE or got == 0) break;
            const take = @min(@as(usize, got), max_bytes - out.items.len);
            try out.appendSlice(allocator, chunk[0..take]);
        }
        return out.toOwnedSlice(allocator);
    } else if (builtin.link_libc) {
        const zpath = try allocator.allocSentinel(u8, path_utf8.len, 0);
        defer allocator.free(zpath);
        @memcpy(zpath, path_utf8);
        const fd = PosixC.open(zpath.ptr, PosixC.O_RDONLY, 0);
        if (fd < 0) return error.FileNotFound;
        defer _ = PosixC.close(fd);

        var out: std.ArrayList(u8) = .empty;
        errdefer out.deinit(allocator);
        var chunk: [4096]u8 = undefined;
        while (out.items.len < max_bytes) {
            const n = PosixC.read(fd, &chunk, chunk.len);
            if (n <= 0) break;
            const take = @min(@as(usize, @intCast(n)), max_bytes - out.items.len);
            try out.appendSlice(allocator, chunk[0..take]);
        }
        return out.toOwnedSlice(allocator);
    } else {
        return error.Unsupported;
    }
}

// ---------------------------------------------------------------------------
// WaveOutPlayer (22050 Hz 16-bit mono PCM playback)
// ---------------------------------------------------------------------------

pub const WaveOutPlayer = extern struct {
    hwo: ?*anyopaque = null,
    done_ev: WinEvent = .{},
    lock: SpinLock = .{},
    is_open: u32 = 0,
    buffers_played: u32 = 0,
    samples_played: usize = 0,
    purge_count: u32 = 0,

    pub fn openIfNeeded(self: *WaveOutPlayer) bool {
        if (self.is_open != 0) return true;
        if (!is_windows) {
            self.is_open = 1;
            return true;
        }

        const api = Win32.getWinmm();
        const open_fn = api.waveOutOpen orelse return false;
        if (!self.done_ev.init(false, false)) return false;

        var wf = types.WAVEFORMATEX{
            .wFormatTag = 1,
            .nChannels = 1,
            .nSamplesPerSec = WAVE_OUT_SAMPLE_RATE,
            .nAvgBytesPerSec = WAVE_OUT_SAMPLE_RATE * 2,
            .nBlockAlign = 2,
            .wBitsPerSample = 16,
            .cbSize = 0,
        };

        var hwo: ?*anyopaque = null;
        const ev_val: usize = @intFromPtr(self.done_ev.handle());
        const res = open_fn(&hwo, WAVE_MAPPER, &wf, ev_val, 0, CALLBACK_EVENT);
        if (res != MMSYSERR_NOERROR or hwo == null) {
            self.done_ev.deinit();
            return false;
        }

        self.hwo = hwo;
        self.is_open = 1;
        return true;
    }

    /// Plays a 22050 Hz 16-bit mono PCM buffer in responsive chunks.
    /// Respects optional atomic `cancel_flag` and `paused_count`.
    pub fn playPcm16(
        self: *WaveOutPlayer,
        pcm: []const i16,
        cancel_flag: ?*const u32,
        paused_count: ?*const u32,
    ) bool {
        if (pcm.len == 0) return true;

        self.lock.lock();
        defer self.lock.unlock();

        if (!self.openIfNeeded()) return false;

        if (!is_windows) {
            if (cancel_flag) |cf| {
                if (@atomicLoad(u32, cf, .acquire) != 0) return false;
            }
            self.buffers_played += 1;
            self.samples_played += pcm.len;
            return true;
        }

        const api = Win32.getWinmm();
        const prep_fn = api.waveOutPrepareHeader orelse return false;
        const write_fn = api.waveOutWrite orelse return false;
        const unprep_fn = api.waveOutUnprepareHeader orelse return false;
        const hwo = self.hwo orelse return false;

        // Play in ~100 ms chunks so cancellation and pause respond promptly.
        const chunk_samples: usize = WAVE_OUT_SAMPLE_RATE / 10;
        var offset: usize = 0;

        while (offset < pcm.len) {
            if (cancel_flag) |cf| {
                if (@atomicLoad(u32, cf, .acquire) != 0) {
                    if (api.waveOutReset) |reset_fn| _ = reset_fn(hwo);
                    return false;
                }
            }
            if (paused_count) |pc| {
                while (@atomicLoad(u32, pc, .acquire) != 0) {
                    if (cancel_flag) |cf| {
                        if (@atomicLoad(u32, cf, .acquire) != 0) return false;
                    }
                    sleepMs(15);
                }
            }

            const count = @min(chunk_samples, pcm.len - offset);
            const slice_bytes = std.mem.sliceAsBytes(pcm[offset .. offset + count]);

            var hdr = WAVEHDR{
                .lpData = @constCast(slice_bytes.ptr),
                .dwBufferLength = @intCast(slice_bytes.len),
            };

            if (prep_fn(hwo, &hdr, @sizeOf(WAVEHDR)) != MMSYSERR_NOERROR) {
                return false;
            }
            self.done_ev.reset();
            if (write_fn(hwo, &hdr, @sizeOf(WAVEHDR)) != MMSYSERR_NOERROR) {
                _ = unprep_fn(hwo, &hdr, @sizeOf(WAVEHDR));
                return false;
            }

            var wait_iters: u32 = 0;
            while ((hdr.dwFlags & WHDR_DONE) == 0 and wait_iters < 200) : (wait_iters += 1) {
                if (cancel_flag) |cf| {
                    if (@atomicLoad(u32, cf, .acquire) != 0) {
                        if (api.waveOutReset) |reset_fn| _ = reset_fn(hwo);
                        break;
                    }
                }
                _ = self.done_ev.wait(25);
            }

            _ = unprep_fn(hwo, &hdr, @sizeOf(WAVEHDR));
            offset += count;
            self.samples_played += count;
        }

        self.buffers_played += 1;
        return true;
    }

    pub fn pause(self: *WaveOutPlayer) void {
        if (is_windows and self.is_open != 0) {
            if (self.hwo) |hwo| {
                if (Win32.getWinmm().waveOutPause) |pause_fn| _ = pause_fn(hwo);
            }
        }
    }

    pub fn resumePlayback(self: *WaveOutPlayer) void {
        if (is_windows and self.is_open != 0) {
            if (self.hwo) |hwo| {
                if (Win32.getWinmm().waveOutRestart) |restart_fn| _ = restart_fn(hwo);
            }
        }
    }

    pub fn purge(self: *WaveOutPlayer) void {
        self.purge_count += 1;
        if (is_windows and self.is_open != 0) {
            if (self.hwo) |hwo| {
                if (Win32.getWinmm().waveOutReset) |reset_fn| _ = reset_fn(hwo);
            }
            self.done_ev.set();
        }
    }

    pub fn close(self: *WaveOutPlayer) void {
        self.lock.lock();
        defer self.lock.unlock();

        if (is_windows and self.is_open != 0) {
            const api = Win32.getWinmm();
            if (self.hwo) |hwo| {
                if (api.waveOutReset) |reset_fn| _ = reset_fn(hwo);
                if (api.waveOutClose) |close_fn| _ = close_fn(hwo);
                self.hwo = null;
            }
            self.done_ev.deinit();
        }
        self.is_open = 0;
    }
};

// ---------------------------------------------------------------------------
// WaveInCapture (16000 Hz 16-bit mono PCM capture with rotating buffers)
// ---------------------------------------------------------------------------

pub const CaptureCallback = *const fn (ctx: ?*anyopaque, samples: []const i16, sample_rate: u32) void;

pub const CAPTURE_BUFFER_COUNT: usize = 4;
pub const CAPTURE_BLOCK_SAMPLES: usize = 1600; // 100 ms @ 16000 Hz

const CaptureBuffers = struct {
    headers: [CAPTURE_BUFFER_COUNT]WAVEHDR = @splat(.{}),
    pcm: [CAPTURE_BUFFER_COUNT][CAPTURE_BLOCK_SAMPLES]i16 = @splat(@splat(0)),
};

pub const WaveInCapture = extern struct {
    hwi: ?*anyopaque = null,
    thread_handle: ?*anyopaque = null,
    event: WinEvent = .{},
    running: u32 = 0,
    stop_requested: u32 = 0,
    callback: ?CaptureCallback = null,
    callback_ctx: ?*anyopaque = null,
    buffers_ptr: ?*anyopaque = null,
    blocks_delivered: u32 = 0,

    pub fn start(self: *WaveInCapture, cb: CaptureCallback, ctx: ?*anyopaque) bool {
        if (@atomicLoad(u32, &self.running, .acquire) != 0) return true;

        self.callback = cb;
        self.callback_ctx = ctx;
        @atomicStore(u32, &self.stop_requested, 0, .release);

        if (!is_windows) {
            @atomicStore(u32, &self.running, 1, .release);
            return true;
        }

        const api = Win32.getWinmm();
        const open_fn = api.waveInOpen orelse return false;
        const prep_fn = api.waveInPrepareHeader orelse return false;
        const add_fn = api.waveInAddBuffer orelse return false;
        const start_fn = api.waveInStart orelse return false;

        if (!self.event.init(false, false)) return false;

        var wf = types.WAVEFORMATEX{
            .wFormatTag = 1,
            .nChannels = 1,
            .nSamplesPerSec = WAVE_IN_SAMPLE_RATE,
            .nAvgBytesPerSec = WAVE_IN_SAMPLE_RATE * 2,
            .nBlockAlign = 2,
            .wBitsPerSample = 16,
            .cbSize = 0,
        };

        var hwi: ?*anyopaque = null;
        const ev_val: usize = @intFromPtr(self.event.handle());
        if (open_fn(&hwi, WAVE_MAPPER, &wf, ev_val, 0, CALLBACK_EVENT) != MMSYSERR_NOERROR or hwi == null) {
            self.event.deinit();
            return false;
        }

        const bufs = types.comAllocator().create(CaptureBuffers) catch {
            if (api.waveInClose) |close_fn| _ = close_fn(hwi);
            self.event.deinit();
            return false;
        };
        bufs.* = .{};

        for (0..CAPTURE_BUFFER_COUNT) |i| {
            const raw_bytes = std.mem.sliceAsBytes(bufs.pcm[i][0..]);
            bufs.headers[i] = .{
                .lpData = raw_bytes.ptr,
                .dwBufferLength = @intCast(raw_bytes.len),
            };
            if (prep_fn(hwi, &bufs.headers[i], @sizeOf(WAVEHDR)) != MMSYSERR_NOERROR or
                add_fn(hwi, &bufs.headers[i], @sizeOf(WAVEHDR)) != MMSYSERR_NOERROR)
            {
                if (api.waveInReset) |reset_fn| _ = reset_fn(hwi);
                if (api.waveInClose) |close_fn| _ = close_fn(hwi);
                types.comAllocator().destroy(bufs);
                self.event.deinit();
                return false;
            }
        }

        self.hwi = hwi;
        self.buffers_ptr = @ptrCast(bufs);
        @atomicStore(u32, &self.running, 1, .release);

        if (start_fn(hwi) != MMSYSERR_NOERROR) {
            self.stop();
            return false;
        }

        self.thread_handle = spawnWinThread(&captureThreadProc, self);
        if (self.thread_handle == null) {
            self.stop();
            return false;
        }
        return true;
    }

    pub fn stop(self: *WaveInCapture) void {
        if (@atomicLoad(u32, &self.running, .acquire) == 0 and self.hwi == null) return;

        @atomicStore(u32, &self.stop_requested, 1, .release);
        self.event.set();

        if (is_windows) {
            const api = Win32.getWinmm();
            if (self.hwi) |hwi| {
                if (api.waveInStop) |stop_fn| _ = stop_fn(hwi);
                if (api.waveInReset) |reset_fn| _ = reset_fn(hwi);
            }
            if (self.thread_handle) |th| {
                _ = waitWinHandle(th, 1500);
                closeWinHandle(th);
                self.thread_handle = null;
            }
            if (self.hwi) |hwi| {
                if (self.buffers_ptr) |bp| {
                    const bufs: *CaptureBuffers = @ptrCast(@alignCast(bp));
                    if (api.waveInUnprepareHeader) |unprep_fn| {
                        for (0..CAPTURE_BUFFER_COUNT) |i| {
                            _ = unprep_fn(hwi, &bufs.headers[i], @sizeOf(WAVEHDR));
                        }
                    }
                    types.comAllocator().destroy(bufs);
                    self.buffers_ptr = null;
                }
                if (api.waveInClose) |close_fn| _ = close_fn(hwi);
                self.hwi = null;
            }
            self.event.deinit();
        }

        @atomicStore(u32, &self.running, 0, .release);
    }

    pub fn isRunning(self: *const WaveInCapture) bool {
        return @atomicLoad(u32, &self.running, .acquire) != 0;
    }

    /// Host-testable helper to inject a captured PCM16 block through the live callback.
    pub fn simulateBlock(self: *WaveInCapture, samples: []const i16) void {
        if (@atomicLoad(u32, &self.running, .acquire) == 0) return;
        if (self.callback) |cb| {
            self.blocks_delivered += 1;
            cb(self.callback_ctx, samples, WAVE_IN_SAMPLE_RATE);
        }
    }

    fn captureThreadProc(param: ?*anyopaque) callconv(abi.win_cc) u32 {
        const self: *WaveInCapture = @ptrCast(@alignCast(param orelse return 0));
        if (!is_windows) return 0;

        const api = Win32.getWinmm();
        const add_fn = api.waveInAddBuffer orelse return 0;
        const hwi = self.hwi orelse return 0;
        const bufs: *CaptureBuffers = @ptrCast(@alignCast(self.buffers_ptr orelse return 0));

        while (@atomicLoad(u32, &self.stop_requested, .acquire) == 0) {
            _ = self.event.wait(100);
            if (@atomicLoad(u32, &self.stop_requested, .acquire) != 0) break;

            for (0..CAPTURE_BUFFER_COUNT) |i| {
                var hdr = &bufs.headers[i];
                if ((hdr.dwFlags & WHDR_DONE) != 0) {
                    const sample_count = @min(CAPTURE_BLOCK_SAMPLES, @as(usize, hdr.dwBytesRecorded) / @sizeOf(i16));
                    if (sample_count > 0) {
                        if (self.callback) |cb| {
                            self.blocks_delivered += 1;
                            cb(self.callback_ctx, bufs.pcm[i][0..sample_count], WAVE_IN_SAMPLE_RATE);
                        }
                    }
                    hdr.dwBytesRecorded = 0;
                    hdr.dwFlags &= ~WHDR_DONE;
                    if (@atomicLoad(u32, &self.stop_requested, .acquire) == 0) {
                        _ = add_fn(hwi, hdr, @sizeOf(WAVEHDR));
                    }
                }
            }
        }
        return 0;
    }
};

// ---------------------------------------------------------------------------
// Unit tests
// ---------------------------------------------------------------------------

test "CoTaskMemAlloc / CoTaskMemFree and UTF-16 allocation round-trip" {
    const raw = coTaskMemAlloc(64) orelse return error.OutOfMemory;
    @memset(raw[0..64], 0x5A);
    coTaskMemFree(raw);

    const wide = coTaskMemAllocUtf16z("Tonic SAPI 5") orelse return error.OutOfMemory;
    defer coTaskMemFree(wide);

    const utf8 = try types.utf16zToUtf8Alloc(std.testing.allocator, wide);
    defer std.testing.allocator.free(utf8);
    try std.testing.expectEqualStrings("Tonic SAPI 5", utf8);
}

test "WinEvent, WaveOutPlayer, and WaveInCapture host fallback behavior" {
    var ev = WinEvent{};
    try std.testing.expect(ev.init(false, false));
    defer ev.deinit();
    try std.testing.expect(ev.handle() != null);
    try std.testing.expect(!ev.wait(0));
    ev.set();
    try std.testing.expect(ev.wait(0));
    // Auto-reset clears signal after wait.
    try std.testing.expect(!ev.wait(0));

    var player = WaveOutPlayer{};
    defer player.close();
    const samples = [_]i16{ 0, 1000, -1000, 500 };
    try std.testing.expect(player.playPcm16(&samples, null, null));
    try std.testing.expectEqual(@as(u32, 1), player.buffers_played);
    try std.testing.expectEqual(@as(usize, 4), player.samples_played);
    player.purge();
    try std.testing.expectEqual(@as(u32, 1), player.purge_count);

    const Ctx = struct {
        total_samples: usize = 0,
        last_rate: u32 = 0,
        fn onBlock(raw_ctx: ?*anyopaque, pcm: []const i16, sr: u32) void {
            const c: *@This() = @ptrCast(@alignCast(raw_ctx.?));
            c.total_samples += pcm.len;
            c.last_rate = sr;
        }
    };
    var cap_ctx = Ctx{};
    var cap = WaveInCapture{};
    try std.testing.expect(cap.start(&Ctx.onBlock, &cap_ctx));
    try std.testing.expect(cap.isRunning());
    cap.simulateBlock(&samples);
    try std.testing.expectEqual(@as(usize, 4), cap_ctx.total_samples);
    try std.testing.expectEqual(WAVE_IN_SAMPLE_RATE, cap_ctx.last_rate);
    cap.stop();
    try std.testing.expect(!cap.isRunning());
}
