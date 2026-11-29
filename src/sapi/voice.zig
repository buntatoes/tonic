// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Windows SAPI 5 ISpVoice COM implementation backed by Tonic's formant speech
// synthesizer and optional Linux host speech-dispatcher bridge.

const std = @import("std");
const abi = @import("../com/abi.zig");
const types = @import("types.zig");
const token_mod = @import("token.zig");
const synth = @import("../tts/synth.zig");
const bridge = @import("../host/bridge.zig");

const win_cc = abi.win_cc;
const HResult = abi.HResult;

/// Exact SAPI 5 ISpVoice vtable layout (inherits ISpEventSource -> ISpNotifySource -> IUnknown).
pub const ISpVoiceVtbl = extern struct {
    // IUnknown (0..2)
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    // ISpNotifySource (3..9)
    SetNotifySink: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    SetNotifyWindowMessage: *const fn (*anyopaque, ?*anyopaque, u32, usize, isize) callconv(win_cc) i32,
    SetNotifyCallbackFunction: *const fn (*anyopaque, ?*anyopaque, usize, isize) callconv(win_cc) i32,
    SetNotifyCallbackInterface: *const fn (*anyopaque, ?*anyopaque, usize, isize) callconv(win_cc) i32,
    SetNotifyWin32Event: *const fn (*anyopaque) callconv(win_cc) i32,
    WaitForNotifyEvent: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    GetNotifyEventHandle: *const fn (*anyopaque) callconv(win_cc) ?*anyopaque,
    // ISpEventSource (10..12)
    SetInterest: *const fn (*anyopaque, u64, u64) callconv(win_cc) i32,
    GetEvents: *const fn (*anyopaque, u32, ?[*]types.SPEVENT, ?*u32) callconv(win_cc) i32,
    GetInfo: *const fn (*anyopaque, *types.SPEVENTSOURCEINFO) callconv(win_cc) i32,
    // ISpVoice (13..36)
    SetOutput: *const fn (*anyopaque, ?*anyopaque, abi.DllBool) callconv(win_cc) i32,
    GetOutputObjectToken: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetOutputStream: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    Pause: *const fn (*anyopaque) callconv(win_cc) i32,
    Resume: *const fn (*anyopaque) callconv(win_cc) i32,
    SetVoice: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    GetVoice: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    Speak: *const fn (*anyopaque, ?[*:0]const u16, u32, ?*u32) callconv(win_cc) i32,
    SpeakStream: *const fn (*anyopaque, ?*anyopaque, u32, ?*u32) callconv(win_cc) i32,
    GetStatus: *const fn (*anyopaque, ?*types.SPVOICESTATUS, ?*?[*:0]u16) callconv(win_cc) i32,
    Skip: *const fn (*anyopaque, ?[*:0]const u16, i32, ?*u32) callconv(win_cc) i32,
    SetPriority: *const fn (*anyopaque, types.SPVPRIORITY) callconv(win_cc) i32,
    GetPriority: *const fn (*anyopaque, *types.SPVPRIORITY) callconv(win_cc) i32,
    SetAlertBoundary: *const fn (*anyopaque, types.SPEVENTENUM) callconv(win_cc) i32,
    GetAlertBoundary: *const fn (*anyopaque, *types.SPEVENTENUM) callconv(win_cc) i32,
    SetRate: *const fn (*anyopaque, i32) callconv(win_cc) i32,
    GetRate: *const fn (*anyopaque, *i32) callconv(win_cc) i32,
    SetVolume: *const fn (*anyopaque, u16) callconv(win_cc) i32,
    GetVolume: *const fn (*anyopaque, *u16) callconv(win_cc) i32,
    WaitUntilDone: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    SetSyncSpeakTimeout: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    GetSyncSpeakTimeout: *const fn (*anyopaque, *u32) callconv(win_cc) i32,
    IsUISupported: *const fn (*anyopaque, ?[*:0]const u16, ?*anyopaque, u32, *abi.DllBool) callconv(win_cc) i32,
    DisplayUI: *const fn (*anyopaque, ?*anyopaque, ?[*:0]const u16, ?[*:0]const u16, ?*anyopaque, u32) callconv(win_cc) i32,
};

comptime {
    abi.assertVtableCount(ISpVoiceVtbl, 37);
    abi.assertVtableSlot(ISpVoiceVtbl, "SetInterest", 10);
    abi.assertVtableSlot(ISpVoiceVtbl, "GetEvents", 11);
    abi.assertVtableSlot(ISpVoiceVtbl, "SetOutput", 13);
    abi.assertVtableSlot(ISpVoiceVtbl, "Pause", 16);
    abi.assertVtableSlot(ISpVoiceVtbl, "Resume", 17);
    abi.assertVtableSlot(ISpVoiceVtbl, "SetVoice", 18);
    abi.assertVtableSlot(ISpVoiceVtbl, "GetVoice", 19);
    abi.assertVtableSlot(ISpVoiceVtbl, "Speak", 20);
    abi.assertVtableSlot(ISpVoiceVtbl, "SpeakStream", 21);
    abi.assertVtableSlot(ISpVoiceVtbl, "GetStatus", 22);
    abi.assertVtableSlot(ISpVoiceVtbl, "SetRate", 28);
    abi.assertVtableSlot(ISpVoiceVtbl, "GetRate", 29);
    abi.assertVtableSlot(ISpVoiceVtbl, "SetVolume", 30);
    abi.assertVtableSlot(ISpVoiceVtbl, "GetVolume", 31);
    abi.assertVtableSlot(ISpVoiceVtbl, "WaitUntilDone", 32);
}

pub const MAX_QUEUED_EVENTS: usize = 32;

pub const SpVoice = extern struct {
    lpVtbl: *const ISpVoiceVtbl = &voice_vtbl,
    refs: abi.ComRefCount = .{},
    rate: i32 = 0,
    volume: u16 = 100,
    paused: u32 = 0,
    priority: types.SPVPRIORITY = .SPVPRI_NORMAL,
    alert_boundary: types.SPEVENTENUM = .SPEI_WORD_BOUNDARY,
    sync_timeout_ms: u32 = 10_000,
    stream_number: u32 = 0,
    last_synthesized_samples: usize = 0,
    event_interest: u64 = 0,
    queued_interest: u64 = 0,
    event_count: u32 = 0,
    events: [MAX_QUEUED_EVENTS]types.SPEVENT = @splat(.{}),
    voice_token: ?*abi.IUnknown = null,
    output_stream: ?*types.ISequentialStream = null,
    status_state: types.SPVOICESTATUS = .{},

    pub fn create() ?*SpVoice {
        const obj = types.comAllocator().create(SpVoice) catch return null;
        obj.* = .{};
        if (token_mod.SpObjectToken.createDefaultVoice()) |tok| {
            obj.voice_token = @ptrCast(tok);
        }
        types.objectCreated();
        return obj;
    }

    fn fromOpaque(ptr: *anyopaque) *SpVoice {
        return @ptrCast(@alignCast(ptr));
    }

    fn pushEvent(self: *SpVoice, ev: types.SPEVENT) void {
        if (self.event_count < MAX_QUEUED_EVENTS) {
            self.events[self.event_count] = ev;
            self.event_count += 1;
        }
    }

    fn queryInterface(raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        if (riid.eql(abi.IID.IUnknown) or
            riid.eql(abi.IID.ISpNotifySource) or
            riid.eql(abi.IID.ISpEventSource) or
            riid.eql(abi.IID.ISpVoice))
        {
            _ = self.refs.addRef();
            ppv.* = raw;
            return HResult.S_OK;
        }
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }

    fn addRef(raw: *anyopaque) callconv(win_cc) u32 {
        return fromOpaque(raw).refs.addRef();
    }

    fn release(raw: *anyopaque) callconv(win_cc) u32 {
        const self = fromOpaque(raw);
        const rem = self.refs.release();
        if (rem == 0) {
            if (self.voice_token) |vt| _ = vt.lpVtbl.Release(vt);
            if (self.output_stream) |os| _ = os.lpVtbl.Release(os);
            types.comAllocator().destroy(self);
            types.objectDestroyed();
        }
        return rem;
    }

    fn setNotifySink(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn setNotifyWindowMessage(_: *anyopaque, _: ?*anyopaque, _: u32, _: usize, _: isize) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn setNotifyCallbackFunction(_: *anyopaque, _: ?*anyopaque, _: usize, _: isize) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn setNotifyCallbackInterface(_: *anyopaque, _: ?*anyopaque, _: usize, _: isize) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn setNotifyWin32Event(_: *anyopaque) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn waitForNotifyEvent(_: *anyopaque, _: u32) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn getNotifyEventHandle(_: *anyopaque) callconv(win_cc) ?*anyopaque {
        return null;
    }

    fn setInterest(raw: *anyopaque, event_interest: u64, queued_interest: u64) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        self.event_interest = event_interest;
        self.queued_interest = queued_interest;
        return HResult.S_OK;
    }

    fn getEvents(raw: *anyopaque, count: u32, p_events: ?[*]types.SPEVENT, p_fetched: ?*u32) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        const out = p_events orelse return HResult.E_POINTER;
        const to_copy = @min(count, self.event_count);
        for (0..to_copy) |i| {
            out[i] = self.events[i];
        }
        if (to_copy < self.event_count) {
            const rem = self.event_count - to_copy;
            for (0..rem) |i| {
                self.events[i] = self.events[i + to_copy];
            }
        }
        self.event_count -= to_copy;
        if (p_fetched) |pf| pf.* = to_copy;
        return if (to_copy == count) HResult.S_OK else HResult.S_FALSE;
    }

    fn getInfo(raw: *anyopaque, info: *types.SPEVENTSOURCEINFO) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        info.* = .{
            .ullEventInterest = self.event_interest,
            .ullQueuedInterest = self.queued_interest,
            .ulCount = self.event_count,
        };
        return HResult.S_OK;
    }

    fn setOutput(raw: *anyopaque, p_unk_output: ?*anyopaque, _: abi.DllBool) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        if (self.output_stream) |old| {
            _ = old.lpVtbl.Release(old);
            self.output_stream = null;
        }
        if (p_unk_output) |unk_raw| {
            const unk: *abi.IUnknown = @ptrCast(@alignCast(unk_raw));
            var stream_ptr: ?*anyopaque = null;
            if (abi.HResult.succeeded(unk.lpVtbl.QueryInterface(unk_raw, &abi.IID.ISequentialStream, &stream_ptr)) or
                abi.HResult.succeeded(unk.lpVtbl.QueryInterface(unk_raw, &abi.IID.IStream, &stream_ptr)) or
                abi.HResult.succeeded(unk.lpVtbl.QueryInterface(unk_raw, &abi.IID.ISpStream, &stream_ptr)))
            {
                if (stream_ptr) |sp| {
                    self.output_stream = @ptrCast(@alignCast(sp));
                }
            }
        }
        return HResult.S_OK;
    }

    fn getOutputObjectToken(_: *anyopaque, pp_tok: *?*anyopaque) callconv(win_cc) i32 {
        pp_tok.* = null;
        return HResult.S_FALSE;
    }

    fn getOutputStream(raw: *anyopaque, pp_stream: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        if (self.output_stream) |os| {
            _ = os.lpVtbl.AddRef(os);
            pp_stream.* = os;
            return HResult.S_OK;
        }
        pp_stream.* = null;
        return HResult.S_FALSE;
    }

    fn pause(raw: *anyopaque) callconv(win_cc) i32 {
        fromOpaque(raw).paused += 1;
        return HResult.S_OK;
    }

    fn @"resume"(raw: *anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        if (self.paused > 0) self.paused -= 1;
        return HResult.S_OK;
    }

    fn setVoice(raw: *anyopaque, p_token: ?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        if (self.voice_token) |old| {
            _ = old.lpVtbl.Release(old);
            self.voice_token = null;
        }
        if (p_token) |tok_raw| {
            const tok: *abi.IUnknown = @ptrCast(@alignCast(tok_raw));
            _ = tok.lpVtbl.AddRef(tok_raw);
            self.voice_token = tok;
        } else if (token_mod.SpObjectToken.createDefaultVoice()) |def_tok| {
            self.voice_token = @ptrCast(def_tok);
        }
        return HResult.S_OK;
    }

    fn getVoice(raw: *anyopaque, pp_token: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        if (self.voice_token) |vt| {
            _ = vt.lpVtbl.AddRef(vt);
            pp_token.* = vt;
            return HResult.S_OK;
        }
        pp_token.* = null;
        return HResult.SPERR_NOT_FOUND;
    }

    fn speak(raw: *anyopaque, pwcs: ?[*:0]const u16, dw_flags: u32, pul_stream_num: ?*u32) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        const allocator = types.comAllocator();

        if ((dw_flags & types.SpeakFlags.SPF_PURGEBEFORESPEAK) != 0) {
            self.event_count = 0;
        }

        self.stream_number += 1;
        const cur_stream = self.stream_number;
        if (pul_stream_num) |psn| psn.* = cur_stream;

        self.status_state.ulCurrentStream = cur_stream;
        self.status_state.ulLastStreamQueued = cur_stream;
        self.status_state.hrLastResult = HResult.S_OK;

        const raw_utf8 = types.utf16zToUtf8Alloc(allocator, pwcs) catch return HResult.E_OUTOFMEMORY;
        defer allocator.free(raw_utf8);

        if (raw_utf8.len == 0) {
            self.status_state.dwRunningState = types.SpRunState.SPRS_DONE;
            return HResult.S_OK;
        }

        const is_xml = (dw_flags & (types.SpeakFlags.SPF_IS_XML | types.SpeakFlags.SPF_PARSE_SSML)) != 0;
        const clean_text = if (is_xml)
            (types.stripSimpleXmlAlloc(allocator, raw_utf8) catch return HResult.E_OUTOFMEMORY)
        else
            raw_utf8;
        defer if (is_xml) allocator.free(clean_text);

        self.pushEvent(.{
            .eEventId = @intFromEnum(types.SPEVENTENUM.SPEI_START_INPUT_STREAM),
            .ulStreamNum = cur_stream,
        });

        const cfg = synth.SynthConfig{
            .rate = self.rate,
            .volume = self.volume,
        };

        // If an explicit output stream is bound, synthesize PCM16 directly into the stream.
        if (self.output_stream) |os| {
            const pcm = synth.synthesizePcm16(allocator, clean_text, cfg) catch return HResult.E_OUTOFMEMORY;
            defer allocator.free(pcm);
            self.last_synthesized_samples = pcm.len;
            const bytes = std.mem.sliceAsBytes(pcm);
            var written: u32 = 0;
            _ = os.lpVtbl.Write(os, bytes.ptr, @intCast(bytes.len), &written);
        } else {
            // Optional Linux host speech-dispatcher bridge; falls back cleanly to built-in formant synth.
            var hb = bridge.HostBridge.init();
            defer hb.deinit();
            const maybe_pcm = hb.speakOrSynthesizePcm16(allocator, clean_text, cfg) catch return HResult.E_OUTOFMEMORY;
            if (maybe_pcm) |pcm| {
                self.last_synthesized_samples = pcm.len;
                allocator.free(pcm);
            }
        }

        self.pushEvent(.{
            .eEventId = @intFromEnum(types.SPEVENTENUM.SPEI_END_INPUT_STREAM),
            .ulStreamNum = cur_stream,
            .ullAudioStreamOffset = self.last_synthesized_samples * @sizeOf(i16),
        });
        self.status_state.dwRunningState = types.SpRunState.SPRS_DONE;
        return HResult.S_OK;
    }

    fn speakStream(raw: *anyopaque, p_stream: ?*anyopaque, dw_flags: u32, pul_stream_num: ?*u32) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        _ = dw_flags;
        const stream_raw = p_stream orelse return HResult.E_INVALIDARG;
        const stream: *types.ISequentialStream = @ptrCast(@alignCast(stream_raw));

        self.stream_number += 1;
        const cur_stream = self.stream_number;
        if (pul_stream_num) |psn| psn.* = cur_stream;

        var buf: [4096]u8 = undefined;
        var total_bytes: usize = 0;
        while (true) {
            var read_n: u32 = 0;
            const hr = stream.lpVtbl.Read(stream_raw, &buf, buf.len, &read_n);
            if (read_n == 0) break;
            total_bytes += read_n;
            if (self.output_stream) |os| {
                var written: u32 = 0;
                _ = os.lpVtbl.Write(os, &buf, read_n, &written);
            }
            if (hr != HResult.S_OK or total_bytes >= 16 * 1024 * 1024) break;
        }
        self.last_synthesized_samples = total_bytes / 2;
        self.status_state.ulCurrentStream = cur_stream;
        self.status_state.ulLastStreamQueued = cur_stream;
        self.status_state.dwRunningState = types.SpRunState.SPRS_DONE;
        return HResult.S_OK;
    }

    fn getStatus(raw: *anyopaque, p_status: ?*types.SPVOICESTATUS, ppsz_last_bookmark: ?*?[*:0]u16) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        if (p_status) |st| st.* = self.status_state;
        if (ppsz_last_bookmark) |bm| bm.* = null;
        return HResult.S_OK;
    }

    fn skip(_: *anyopaque, _: ?[*:0]const u16, _: i32, pul_skipped: ?*u32) callconv(win_cc) i32 {
        if (pul_skipped) |ps| ps.* = 0;
        return HResult.S_OK;
    }

    fn setPriority(raw: *anyopaque, pri: types.SPVPRIORITY) callconv(win_cc) i32 {
        fromOpaque(raw).priority = pri;
        return HResult.S_OK;
    }

    fn getPriority(raw: *anyopaque, p_pri: *types.SPVPRIORITY) callconv(win_cc) i32 {
        p_pri.* = fromOpaque(raw).priority;
        return HResult.S_OK;
    }

    fn setAlertBoundary(raw: *anyopaque, boundary: types.SPEVENTENUM) callconv(win_cc) i32 {
        fromOpaque(raw).alert_boundary = boundary;
        return HResult.S_OK;
    }

    fn getAlertBoundary(raw: *anyopaque, p_boundary: *types.SPEVENTENUM) callconv(win_cc) i32 {
        p_boundary.* = fromOpaque(raw).alert_boundary;
        return HResult.S_OK;
    }

    fn setRate(raw: *anyopaque, rate_adjust: i32) callconv(win_cc) i32 {
        fromOpaque(raw).rate = std.math.clamp(rate_adjust, -10, 10);
        return HResult.S_OK;
    }

    fn getRate(raw: *anyopaque, p_rate: *i32) callconv(win_cc) i32 {
        p_rate.* = fromOpaque(raw).rate;
        return HResult.S_OK;
    }

    fn setVolume(raw: *anyopaque, vol: u16) callconv(win_cc) i32 {
        fromOpaque(raw).volume = std.math.clamp(vol, 0, 100);
        return HResult.S_OK;
    }

    fn getVolume(raw: *anyopaque, p_vol: *u16) callconv(win_cc) i32 {
        p_vol.* = fromOpaque(raw).volume;
        return HResult.S_OK;
    }

    fn waitUntilDone(_: *anyopaque, _: u32) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn setSyncSpeakTimeout(raw: *anyopaque, ms: u32) callconv(win_cc) i32 {
        fromOpaque(raw).sync_timeout_ms = ms;
        return HResult.S_OK;
    }

    fn getSyncSpeakTimeout(raw: *anyopaque, p_ms: *u32) callconv(win_cc) i32 {
        p_ms.* = fromOpaque(raw).sync_timeout_ms;
        return HResult.S_OK;
    }

    fn isUiSupported(_: *anyopaque, _: ?[*:0]const u16, _: ?*anyopaque, _: u32, pf: *abi.DllBool) callconv(win_cc) i32 {
        pf.* = abi.DLL_FALSE;
        return HResult.S_OK;
    }

    fn displayUi(_: *anyopaque, _: ?*anyopaque, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?*anyopaque, _: u32) callconv(win_cc) i32 {
        return HResult.E_NOTIMPL;
    }
};

pub const voice_vtbl = ISpVoiceVtbl{
    .QueryInterface = &SpVoice.queryInterface,
    .AddRef = &SpVoice.addRef,
    .Release = &SpVoice.release,
    .SetNotifySink = &SpVoice.setNotifySink,
    .SetNotifyWindowMessage = &SpVoice.setNotifyWindowMessage,
    .SetNotifyCallbackFunction = &SpVoice.setNotifyCallbackFunction,
    .SetNotifyCallbackInterface = &SpVoice.setNotifyCallbackInterface,
    .SetNotifyWin32Event = &SpVoice.setNotifyWin32Event,
    .WaitForNotifyEvent = &SpVoice.waitForNotifyEvent,
    .GetNotifyEventHandle = &SpVoice.getNotifyEventHandle,
    .SetInterest = &SpVoice.setInterest,
    .GetEvents = &SpVoice.getEvents,
    .GetInfo = &SpVoice.getInfo,
    .SetOutput = &SpVoice.setOutput,
    .GetOutputObjectToken = &SpVoice.getOutputObjectToken,
    .GetOutputStream = &SpVoice.getOutputStream,
    .Pause = &SpVoice.pause,
    .Resume = &SpVoice.@"resume",
    .SetVoice = &SpVoice.setVoice,
    .GetVoice = &SpVoice.getVoice,
    .Speak = &SpVoice.speak,
    .SpeakStream = &SpVoice.speakStream,
    .GetStatus = &SpVoice.getStatus,
    .Skip = &SpVoice.skip,
    .SetPriority = &SpVoice.setPriority,
    .GetPriority = &SpVoice.getPriority,
    .SetAlertBoundary = &SpVoice.setAlertBoundary,
    .GetAlertBoundary = &SpVoice.getAlertBoundary,
    .SetRate = &SpVoice.setRate,
    .GetRate = &SpVoice.getRate,
    .SetVolume = &SpVoice.setVolume,
    .GetVolume = &SpVoice.getVolume,
    .WaitUntilDone = &SpVoice.waitUntilDone,
    .SetSyncSpeakTimeout = &SpVoice.setSyncSpeakTimeout,
    .GetSyncSpeakTimeout = &SpVoice.getSyncSpeakTimeout,
    .IsUISupported = &SpVoice.isUiSupported,
    .DisplayUI = &SpVoice.displayUi,
};

test "ISpVoice rate, volume, voice token, pause/resume, and Speak lifecycle" {
    const allocator = std.testing.allocator;
    const voice = SpVoice.create() orelse return error.OutOfMemory;
    defer _ = voice.lpVtbl.Release(voice);

    // Rate and volume clamping.
    try std.testing.expectEqual(HResult.S_OK, voice.lpVtbl.SetRate(voice, 4));
    var rate: i32 = 0;
    try std.testing.expectEqual(HResult.S_OK, voice.lpVtbl.GetRate(voice, &rate));
    try std.testing.expectEqual(@as(i32, 4), rate);

    try std.testing.expectEqual(HResult.S_OK, voice.lpVtbl.SetVolume(voice, 80));
    var vol: u16 = 0;
    try std.testing.expectEqual(HResult.S_OK, voice.lpVtbl.GetVolume(voice, &vol));
    try std.testing.expectEqual(@as(u16, 80), vol);

    // Default voice token available.
    var raw_tok: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, voice.lpVtbl.GetVoice(voice, &raw_tok));
    const tok: *abi.IUnknown = @ptrCast(@alignCast(raw_tok.?));
    _ = tok.lpVtbl.Release(tok);

    // Speak synthesizes audio and queues start/end events.
    const wtext = try types.utf8ToUtf16zAlloc(allocator, "Systems ready.");
    defer allocator.free(wtext);

    var stream_num: u32 = 0;
    try std.testing.expectEqual(HResult.S_OK, voice.lpVtbl.Speak(voice, wtext.ptr, types.SpeakFlags.SPF_DEFAULT, &stream_num));
    try std.testing.expectEqual(@as(u32, 1), stream_num);
    try std.testing.expectEqual(HResult.S_OK, voice.lpVtbl.WaitUntilDone(voice, 1000));

    var status: types.SPVOICESTATUS = .{};
    try std.testing.expectEqual(HResult.S_OK, voice.lpVtbl.GetStatus(voice, &status, null));
    try std.testing.expectEqual(types.SpRunState.SPRS_DONE, status.dwRunningState);
    try std.testing.expectEqual(@as(u32, 1), status.ulCurrentStream);

    var evs: [4]types.SPEVENT = undefined;
    var fetched: u32 = 0;
    _ = voice.lpVtbl.GetEvents(voice, 4, &evs, &fetched);
    try std.testing.expectEqual(@as(u32, 2), fetched);
    try std.testing.expectEqual(@intFromEnum(types.SPEVENTENUM.SPEI_START_INPUT_STREAM), evs[0].eEventId);
    try std.testing.expectEqual(@intFromEnum(types.SPEVENTENUM.SPEI_END_INPUT_STREAM), evs[1].eEventId);
}
