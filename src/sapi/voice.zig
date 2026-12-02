// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Windows SAPI 5 ISpVoice COM implementation backed by Tonic's formant speech
// synthesizer, SSML/SAPI-XML segment parser, WinMM audio playback on Windows PE,
// optional Linux host speech-dispatcher bridge, and real ISpNotifySource delivery.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("../com/abi.zig");
const types = @import("types.zig");
const token_mod = @import("token.zig");
const notify_mod = @import("notify.zig");
const winmm_audio = @import("winmm_audio.zig");
const synth = @import("../tts/synth.zig");
const ssml = @import("../tts/ssml.zig");
const bridge = @import("../host/bridge.zig");

const win_cc = abi.win_cc;
const HResult = abi.HResult;

/// Exact SAPI 5 ISpVoice vtable layout (inherits ISpEventSource -> ISpNotifySource -> IUnknown).
// Twenty-something COM vtable slots just to make a computer say "hello" — Microsoft really looked at text-to-speech in 1998 and said "fuck it, let's build a cathedral of pointers."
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

pub const MAX_QUEUED_EVENTS: usize = 64;

const AsyncSpeakJob = struct {
    voice: *SpVoice,
    text: []u8,
    dw_flags: u32,
    stream_num: u32,
    cfg: synth.SynthConfig,
    generation: u32,
};

inline fn eventBit(ev_id: types.SPEVENTENUM) u64 {
    return @as(u64, 1) << @intCast(@intFromEnum(ev_id));
}

pub const SpVoice = extern struct {
    lpVtbl: *const ISpVoiceVtbl = &voice_vtbl,
    refs: abi.ComRefCount = .{},
    rate: i32 = 0,
    volume: u16 = 100,
    paused: u32 = 0,
    cancel_flag: u32 = 0,
    purge_generation: u32 = 0,
    active_async_jobs: u32 = 0,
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
    notify: notify_mod.NotifyState = .{},
    wave_out: winmm_audio.WaveOutPlayer = .{},
    done_event: winmm_audio.WinEvent = .{},
    state_lock: winmm_audio.SpinLock = .{},

    pub fn create() ?*SpVoice {
        const obj = types.comAllocator().create(SpVoice) catch return null;
        obj.* = .{};
        _ = obj.done_event.init(true, true); // Manual-reset, initially signaled (idle)
        if (token_mod.SpObjectToken.createDefaultVoice()) |tok| {
            obj.voice_token = @ptrCast(tok);
        }
        types.objectCreated();
        return obj;
    }

    fn fromOpaque(ptr: *anyopaque) *SpVoice {
        return @ptrCast(@alignCast(ptr));
    }

    fn wantsQueuedEvent(self: *const SpVoice, ev_id: types.SPEVENTENUM) bool {
        const bit = eventBit(ev_id);
        if (self.queued_interest == 0) {
            // Default queue includes stream start/end (word boundaries are opt-in via SetInterest).
            return ev_id == .SPEI_START_INPUT_STREAM or ev_id == .SPEI_END_INPUT_STREAM;
        }
        return (self.queued_interest & bit) != 0;
    }

    fn wantsNotifyEvent(self: *const SpVoice, ev_id: types.SPEVENTENUM) bool {
        if (self.event_interest == 0) return true;
        return (self.event_interest & eventBit(ev_id)) != 0;
    }

    fn pushEvent(self: *SpVoice, ev: types.SPEVENT, ev_enum: types.SPEVENTENUM) void {
        var should_notify = false;
        self.state_lock.lock();
        if (self.wantsQueuedEvent(ev_enum)) {
            if (self.event_count < MAX_QUEUED_EVENTS) {
                self.events[self.event_count] = ev;
                self.event_count += 1;
            }
            should_notify = self.wantsNotifyEvent(ev_enum);
        } else if (self.wantsNotifyEvent(ev_enum)) {
            should_notify = true;
        }
        self.state_lock.unlock();

        if (should_notify) {
            self.notify.trigger();
        }
    }

    fn emitWordBoundaries(self: *SpVoice, text: []const u8, cur_stream: u32, total_bytes: usize) void {
        self.state_lock.lock();
        const want_words = (self.queued_interest & eventBit(.SPEI_WORD_BOUNDARY)) != 0 or
            (self.event_interest & eventBit(.SPEI_WORD_BOUNDARY)) != 0;
        self.state_lock.unlock();
        if (!want_words or text.len == 0) return;

        // First count words so we can estimate audio stream offset per word.
        var word_count: usize = 0;
        var i: usize = 0;
        while (i < text.len) {
            while (i < text.len and isWordDelim(text[i])) : (i += 1) {}
            if (i >= text.len) break;
            while (i < text.len and !isWordDelim(text[i])) : (i += 1) {}
            word_count += 1;
        }
        if (word_count == 0) return;

        var word_idx: usize = 0;
        i = 0;
        while (i < text.len) {
            while (i < text.len and isWordDelim(text[i])) : (i += 1) {}
            if (i >= text.len) break;
            const start = i;
            while (i < text.len and !isWordDelim(text[i])) : (i += 1) {}
            const wlen = i - start;

            const audio_off: u64 = (@as(u64, total_bytes) * @as(u64, word_idx)) / @as(u64, word_count);
            self.state_lock.lock();
            self.status_state.ulInputWordPos = @intCast(start);
            self.status_state.ulInputWordLen = @intCast(wlen);
            self.state_lock.unlock();

            self.pushEvent(.{
                .eEventId = @intFromEnum(types.SPEVENTENUM.SPEI_WORD_BOUNDARY),
                .elParamType = types.SpEventParamType.SPET_LPARAM_IS_UNDEFINED,
                .ulStreamNum = cur_stream,
                .ullAudioStreamOffset = audio_off,
                .wParam = wlen,
                .lParam = @intCast(start),
            }, .SPEI_WORD_BOUNDARY);

            word_idx += 1;
        }
    }

    fn isWordDelim(c: u8) bool {
        return c == ' ' or c == '\t' or c == '\r' or c == '\n' or c == ',' or c == '.' or c == '!' or c == '?';
    }

    fn executeSpeakJob(
        self: *SpVoice,
        raw_utf8: []const u8,
        dw_flags: u32,
        cur_stream: u32,
        cfg: synth.SynthConfig,
        generation: u32,
    ) void {
        const allocator = types.comAllocator();

        // Abort early if purged before our turn began.
        if (@atomicLoad(u32, &self.purge_generation, .acquire) != generation) {
            return;
        }

        const is_not_xml = (dw_flags & types.SpeakFlags.SPF_IS_NOT_XML) != 0;
        const explicit_xml = (dw_flags & (types.SpeakFlags.SPF_IS_XML | types.SpeakFlags.SPF_PARSE_SSML | types.SpeakFlags.SPF_PARSE_SAPI)) != 0;
        const use_ssml = !is_not_xml and (explicit_xml or ssml.looksLikeXml(raw_utf8));

        const word_text = if (use_ssml)
            (types.stripSimpleXmlAlloc(allocator, raw_utf8) catch raw_utf8)
        else
            raw_utf8;
        defer if (use_ssml and word_text.ptr != raw_utf8.ptr) allocator.free(word_text);

        self.state_lock.lock();
        self.status_state.ulCurrentStream = cur_stream;
        self.status_state.dwRunningState = types.SpRunState.SPRS_IS_SPEAKING;
        self.state_lock.unlock();

        self.pushEvent(.{
            .eEventId = @intFromEnum(types.SPEVENTENUM.SPEI_START_INPUT_STREAM),
            .ulStreamNum = cur_stream,
        }, .SPEI_START_INPUT_STREAM);

        var total_samples: usize = 0;

        // Grab an AddRef'd snapshot of output_stream if bound.
        self.state_lock.lock();
        const out_stream = self.output_stream;
        if (out_stream) |os| _ = os.lpVtbl.AddRef(os);
        self.state_lock.unlock();
        defer if (out_stream) |os| {
            _ = os.lpVtbl.Release(os);
        };

        if (out_stream) |os| {
            const pcm_opt: ?[]i16 = if (use_ssml)
                (ssml.synthesizeSsmlPcm16(allocator, raw_utf8, cfg) catch null)
            else
                (synth.synthesizePcm16(allocator, raw_utf8, cfg) catch null);

            if (pcm_opt) |pcm| {
                defer allocator.free(pcm);
                total_samples = pcm.len;
                const bytes = std.mem.sliceAsBytes(pcm);
                var written: u32 = 0;
                _ = os.lpVtbl.Write(os, bytes.ptr, @intCast(bytes.len), &written);
            }
        } else if (builtin.os.tag == .windows) {
            const pcm_opt: ?[]i16 = if (use_ssml)
                (ssml.synthesizeSsmlPcm16(allocator, raw_utf8, cfg) catch null)
            else
                (synth.synthesizePcm16(allocator, raw_utf8, cfg) catch null);

            if (pcm_opt) |pcm| {
                defer allocator.free(pcm);
                total_samples = pcm.len;
                if (!winmm_audio.isEnvFlagSet("TONIC_NO_AUDIO_PLAYBACK")) {
                    _ = self.wave_out.playPcm16(pcm, &self.cancel_flag, &self.paused);
                }
            }
        } else {
            // Native Linux host: use SSML synth directly when XML markup is present,
            // otherwise probe optional host speech-dispatcher with built-in formant fallback.
            if (use_ssml) {
                if (ssml.synthesizeSsmlPcm16(allocator, raw_utf8, cfg)) |pcm| {
                    total_samples = pcm.len;
                    allocator.free(pcm);
                } else |_| {}
            } else {
                var hb = bridge.HostBridge.init();
                defer hb.deinit();
                if (hb.speakOrSynthesizePcm16(allocator, raw_utf8, cfg)) |maybe_pcm| {
                    if (maybe_pcm) |pcm| {
                        total_samples = pcm.len;
                        allocator.free(pcm);
                    }
                } else |_| {}
            }
        }

        const total_bytes = total_samples * @sizeOf(i16);
        self.emitWordBoundaries(word_text, cur_stream, total_bytes);

        self.state_lock.lock();
        self.last_synthesized_samples = total_samples;
        self.state_lock.unlock();

        self.pushEvent(.{
            .eEventId = @intFromEnum(types.SPEVENTENUM.SPEI_END_INPUT_STREAM),
            .ulStreamNum = cur_stream,
            .ullAudioStreamOffset = total_bytes,
        }, .SPEI_END_INPUT_STREAM);
    }

    fn asyncWorkerProc(param: ?*anyopaque) callconv(win_cc) u32 {
        const job: *AsyncSpeakJob = @ptrCast(@alignCast(param orelse return 0));
        const allocator = types.comAllocator();
        const self = job.voice;

        self.executeSpeakJob(job.text, job.dw_flags, job.stream_num, job.cfg, job.generation);

        allocator.free(job.text);
        allocator.destroy(job);

        const prev = @atomicRmw(u32, &self.active_async_jobs, .Sub, 1, .acq_rel);
        if (prev == 1) {
            self.state_lock.lock();
            self.status_state.dwRunningState = types.SpRunState.SPRS_DONE;
            self.state_lock.unlock();
            self.done_event.set();
        }

        _ = self.lpVtbl.Release(self);
        return 0;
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
            @atomicStore(u32, &self.cancel_flag, 1, .release);
            self.wave_out.close();
            self.notify.deinit();
            self.done_event.deinit();
            if (self.voice_token) |vt| _ = vt.lpVtbl.Release(vt);
            if (self.output_stream) |os| _ = os.lpVtbl.Release(os);
            types.comAllocator().destroy(self);
            types.objectDestroyed();
        }
        return rem;
    }

    fn setNotifySink(raw: *anyopaque, p_sink: ?*anyopaque) callconv(win_cc) i32 {
        return fromOpaque(raw).notify.setNotifySink(p_sink);
    }

    fn setNotifyWindowMessage(raw: *anyopaque, hwnd: ?*anyopaque, msg: u32, wparam: usize, lparam: isize) callconv(win_cc) i32 {
        return fromOpaque(raw).notify.setNotifyWindowMessage(hwnd, msg, wparam, lparam);
    }

    fn setNotifyCallbackFunction(raw: *anyopaque, pfn: ?*anyopaque, wparam: usize, lparam: isize) callconv(win_cc) i32 {
        return fromOpaque(raw).notify.setNotifyCallbackFunction(pfn, wparam, lparam);
    }

    fn setNotifyCallbackInterface(raw: *anyopaque, p_cb: ?*anyopaque, wparam: usize, lparam: isize) callconv(win_cc) i32 {
        return fromOpaque(raw).notify.setNotifyCallbackInterface(p_cb, wparam, lparam);
    }

    fn setNotifyWin32Event(raw: *anyopaque) callconv(win_cc) i32 {
        return fromOpaque(raw).notify.setNotifyWin32Event();
    }

    fn waitForNotifyEvent(raw: *anyopaque, ms: u32) callconv(win_cc) i32 {
        return fromOpaque(raw).notify.waitForNotifyEvent(ms);
    }

    fn getNotifyEventHandle(raw: *anyopaque) callconv(win_cc) ?*anyopaque {
        return fromOpaque(raw).notify.getNotifyEventHandle();
    }

    fn setInterest(raw: *anyopaque, event_interest: u64, queued_interest: u64) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        self.state_lock.lock();
        self.event_interest = event_interest;
        self.queued_interest = queued_interest;
        self.state_lock.unlock();
        return HResult.S_OK;
    }

    fn getEvents(raw: *anyopaque, count: u32, p_events: ?[*]types.SPEVENT, p_fetched: ?*u32) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        const out = p_events orelse return HResult.E_POINTER;

        self.state_lock.lock();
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
        const now_empty = (self.event_count == 0);
        self.state_lock.unlock();

        if (now_empty) self.notify.resetEventIfEmpty();
        if (p_fetched) |pf| pf.* = to_copy;
        return if (to_copy == count) HResult.S_OK else HResult.S_FALSE;
    }

    fn getInfo(raw: *anyopaque, info: *types.SPEVENTSOURCEINFO) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        self.state_lock.lock();
        info.* = .{
            .ullEventInterest = self.event_interest,
            .ullQueuedInterest = self.queued_interest,
            .ulCount = self.event_count,
        };
        self.state_lock.unlock();
        return HResult.S_OK;
    }

    fn setOutput(raw: *anyopaque, p_unk_output: ?*anyopaque, _: abi.DllBool) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        var new_stream: ?*types.ISequentialStream = null;
        if (p_unk_output) |unk_raw| {
            const unk: *abi.IUnknown = @ptrCast(@alignCast(unk_raw));
            var stream_ptr: ?*anyopaque = null;
            if (abi.HResult.succeeded(unk.lpVtbl.QueryInterface(unk_raw, &abi.IID.ISequentialStream, &stream_ptr)) or
                abi.HResult.succeeded(unk.lpVtbl.QueryInterface(unk_raw, &abi.IID.IStream, &stream_ptr)) or
                abi.HResult.succeeded(unk.lpVtbl.QueryInterface(unk_raw, &abi.IID.ISpStream, &stream_ptr)))
            {
                if (stream_ptr) |sp| {
                    new_stream = @ptrCast(@alignCast(sp));
                }
            }
        }

        self.state_lock.lock();
        const old = self.output_stream;
        self.output_stream = new_stream;
        self.state_lock.unlock();

        if (old) |o| _ = o.lpVtbl.Release(o);
        return HResult.S_OK;
    }

    fn getOutputObjectToken(_: *anyopaque, pp_tok: *?*anyopaque) callconv(win_cc) i32 {
        pp_tok.* = null;
        return HResult.S_FALSE;
    }

    fn getOutputStream(raw: *anyopaque, pp_stream: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        self.state_lock.lock();
        const os = self.output_stream;
        if (os) |s| _ = s.lpVtbl.AddRef(s);
        self.state_lock.unlock();

        if (os) |s| {
            pp_stream.* = s;
            return HResult.S_OK;
        }
        pp_stream.* = null;
        return HResult.S_FALSE;
    }

    fn pause(raw: *anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        const prev = @atomicRmw(u32, &self.paused, .Add, 1, .acq_rel);
        if (prev == 0) {
            self.wave_out.pause();
        }
        return HResult.S_OK;
    }

    fn @"resume"(raw: *anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        const cur = @atomicLoad(u32, &self.paused, .acquire);
        if (cur > 0) {
            const prev = @atomicRmw(u32, &self.paused, .Sub, 1, .acq_rel);
            if (prev == 1) {
                self.wave_out.resumePlayback();
            }
        }
        return HResult.S_OK;
    }

    fn setVoice(raw: *anyopaque, p_token: ?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        var next_tok: ?*abi.IUnknown = null;
        if (p_token) |tok_raw| {
            const tok: *abi.IUnknown = @ptrCast(@alignCast(tok_raw));
            _ = tok.lpVtbl.AddRef(tok_raw);
            next_tok = tok;
        } else if (token_mod.SpObjectToken.createDefaultVoice()) |def_tok| {
            next_tok = @ptrCast(def_tok);
        }

        self.state_lock.lock();
        const old = self.voice_token;
        self.voice_token = next_tok;
        self.state_lock.unlock();

        if (old) |o| _ = o.lpVtbl.Release(o);
        return HResult.S_OK;
    }

    fn getVoice(raw: *anyopaque, pp_token: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        self.state_lock.lock();
        const vt = self.voice_token;
        if (vt) |v| _ = v.lpVtbl.AddRef(v);
        self.state_lock.unlock();

        if (vt) |v| {
            pp_token.* = v;
            return HResult.S_OK;
        }
        pp_token.* = null;
        return HResult.SPERR_NOT_FOUND;
    }

    fn speak(raw: *anyopaque, pwcs: ?[*:0]const u16, dw_flags: u32, pul_stream_num: ?*u32) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        const allocator = types.comAllocator();

        if ((dw_flags & types.SpeakFlags.SPF_PURGEBEFORESPEAK) != 0) {
            _ = @atomicRmw(u32, &self.purge_generation, .Add, 1, .acq_rel);
            @atomicStore(u32, &self.cancel_flag, 1, .release);
            self.wave_out.purge();
            if (@atomicLoad(u32, &self.active_async_jobs, .acquire) > 0) {
                _ = self.done_event.wait(500);
            }
            @atomicStore(u32, &self.cancel_flag, 0, .release);
            self.state_lock.lock();
            self.event_count = 0;
            self.state_lock.unlock();
        }

        const generation = @atomicLoad(u32, &self.purge_generation, .acquire);

        self.state_lock.lock();
        self.stream_number += 1;
        const cur_stream = self.stream_number;
        const cfg = synth.SynthConfig{
            .rate = self.rate,
            .volume = self.volume,
        };
        self.status_state.ulLastStreamQueued = cur_stream;
        self.status_state.hrLastResult = HResult.S_OK;
        self.state_lock.unlock();

        if (pul_stream_num) |psn| psn.* = cur_stream;

        const raw_utf8 = types.utf16zToUtf8Alloc(allocator, pwcs) catch return HResult.E_OUTOFMEMORY;

        if (raw_utf8.len == 0) {
            allocator.free(raw_utf8);
            self.state_lock.lock();
            self.status_state.ulCurrentStream = cur_stream;
            self.status_state.dwRunningState = types.SpRunState.SPRS_DONE;
            self.state_lock.unlock();
            self.done_event.set();
            return HResult.S_OK;
        }

        const is_async = (dw_flags & types.SpeakFlags.SPF_ASYNC) != 0;

        if (is_async and builtin.os.tag == .windows) {
            const job = allocator.create(AsyncSpeakJob) catch {
                allocator.free(raw_utf8);
                return HResult.E_OUTOFMEMORY;
            };
            _ = self.refs.addRef();
            job.* = .{
                .voice = self,
                .text = raw_utf8,
                .dw_flags = dw_flags,
                .stream_num = cur_stream,
                .cfg = cfg,
                .generation = generation,
            };

            self.done_event.reset();
            _ = @atomicRmw(u32, &self.active_async_jobs, .Add, 1, .acq_rel);
            self.state_lock.lock();
            self.status_state.dwRunningState = types.SpRunState.SPRS_IS_SPEAKING;
            self.state_lock.unlock();

            if (winmm_audio.spawnWinThread(&asyncWorkerProc, job)) |th| {
                winmm_audio.closeWinHandle(th);
                return HResult.S_OK;
            }

            // Fallback if thread creation fails: execute inline cleanly.
            _ = @atomicRmw(u32, &self.active_async_jobs, .Sub, 1, .acq_rel);
            _ = self.refs.release();
            allocator.destroy(job);
        }

        defer allocator.free(raw_utf8);
        self.done_event.reset();
        self.executeSpeakJob(raw_utf8, dw_flags, cur_stream, cfg, generation);
        self.state_lock.lock();
        self.status_state.dwRunningState = types.SpRunState.SPRS_DONE;
        self.state_lock.unlock();
        self.done_event.set();
        return HResult.S_OK;
    }

    fn speakStream(raw: *anyopaque, p_stream: ?*anyopaque, dw_flags: u32, pul_stream_num: ?*u32) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        _ = dw_flags;
        const stream_raw = p_stream orelse return HResult.E_INVALIDARG;
        const stream: *types.ISequentialStream = @ptrCast(@alignCast(stream_raw));

        self.state_lock.lock();
        self.stream_number += 1;
        const cur_stream = self.stream_number;
        const out_stream = self.output_stream;
        if (out_stream) |os| _ = os.lpVtbl.AddRef(os);
        self.state_lock.unlock();
        defer if (out_stream) |os| {
            _ = os.lpVtbl.Release(os);
        };

        if (pul_stream_num) |psn| psn.* = cur_stream;

        var buf: [4096]u8 = undefined;
        var total_bytes: usize = 0;
        while (true) {
            var read_n: u32 = 0;
            const hr = stream.lpVtbl.Read(stream_raw, &buf, buf.len, &read_n);
            if (read_n == 0) break;
            total_bytes += read_n;
            if (out_stream) |os| {
                var written: u32 = 0;
                _ = os.lpVtbl.Write(os, &buf, read_n, &written);
            }
            if (hr != HResult.S_OK or total_bytes >= 16 * 1024 * 1024) break;
        }
        self.state_lock.lock();
        self.last_synthesized_samples = total_bytes / 2;
        self.status_state.ulCurrentStream = cur_stream;
        self.status_state.ulLastStreamQueued = cur_stream;
        self.status_state.dwRunningState = types.SpRunState.SPRS_DONE;
        self.state_lock.unlock();
        return HResult.S_OK;
    }

    fn getStatus(raw: *anyopaque, p_status: ?*types.SPVOICESTATUS, ppsz_last_bookmark: ?*?[*:0]u16) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        self.state_lock.lock();
        if (p_status) |st| st.* = self.status_state;
        self.state_lock.unlock();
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

    fn waitUntilDone(raw: *anyopaque, ms_timeout: u32) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        return if (self.done_event.wait(ms_timeout)) HResult.S_OK else HResult.S_FALSE;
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

test "ISpVoice SSML synthesis, word boundary events, and ISpNotifySource callback delivery" {
    const allocator = std.testing.allocator;
    const voice = SpVoice.create() orelse return error.OutOfMemory;
    defer _ = voice.lpVtbl.Release(voice);

    const CbState = struct {
        var hits: u32 = 0;
        fn onNotify(_: usize, _: isize) callconv(win_cc) void {
            hits += 1;
        }
    };
    CbState.hits = 0;
    try std.testing.expectEqual(HResult.S_OK, voice.lpVtbl.SetNotifyCallbackFunction(voice, @constCast(@ptrCast(&CbState.onNotify)), 1, 2));

    const interest = eventBit(.SPEI_START_INPUT_STREAM) |
        eventBit(.SPEI_WORD_BOUNDARY) |
        eventBit(.SPEI_END_INPUT_STREAM);
    try std.testing.expectEqual(HResult.S_OK, voice.lpVtbl.SetInterest(voice, interest, interest));

    const wxml = try types.utf8ToUtf16zAlloc(
        allocator,
        "<speak>Alpha <break time=\"200ms\"/> <prosody pitch=\"high\">Bravo</prosody></speak>",
    );
    defer allocator.free(wxml);

    var stream_num: u32 = 0;
    try std.testing.expectEqual(
        HResult.S_OK,
        voice.lpVtbl.Speak(voice, wxml.ptr, types.SpeakFlags.SPF_ASYNC | types.SpeakFlags.SPF_PARSE_SSML, &stream_num),
    );
    try std.testing.expectEqual(HResult.S_OK, voice.lpVtbl.WaitUntilDone(voice, 1000));
    try std.testing.expect(voice.last_synthesized_samples > synth.SAMPLE_RATE / 5);

    var evs: [8]types.SPEVENT = undefined;
    var fetched: u32 = 0;
    _ = voice.lpVtbl.GetEvents(voice, 8, &evs, &fetched);
    // START + 2 words (Alpha, Bravo) + END = 4 events
    try std.testing.expectEqual(@as(u32, 4), fetched);
    try std.testing.expectEqual(@intFromEnum(types.SPEVENTENUM.SPEI_START_INPUT_STREAM), evs[0].eEventId);
    try std.testing.expectEqual(@intFromEnum(types.SPEVENTENUM.SPEI_WORD_BOUNDARY), evs[1].eEventId);
    try std.testing.expectEqual(@intFromEnum(types.SPEVENTENUM.SPEI_WORD_BOUNDARY), evs[2].eEventId);
    try std.testing.expectEqual(@intFromEnum(types.SPEVENTENUM.SPEI_END_INPUT_STREAM), evs[3].eEventId);
    try std.testing.expect(CbState.hits >= 4);

    // Verify Win32 event notification, Pause/Resume, and SPF_PURGEBEFORESPEAK.
    try std.testing.expectEqual(HResult.S_OK, voice.lpVtbl.SetNotifyWin32Event(voice));
    try std.testing.expect(voice.lpVtbl.GetNotifyEventHandle(voice) != null);
    try std.testing.expectEqual(HResult.S_OK, voice.lpVtbl.Pause(voice));
    try std.testing.expectEqual(@as(u32, 1), voice.paused);
    try std.testing.expectEqual(HResult.S_OK, voice.lpVtbl.Resume(voice));
    try std.testing.expectEqual(@as(u32, 0), voice.paused);

    const w2 = try types.utf8ToUtf16zAlloc(allocator, "Ready");
    defer allocator.free(w2);
    try std.testing.expectEqual(HResult.S_OK, voice.lpVtbl.Speak(voice, w2.ptr, types.SpeakFlags.SPF_PURGEBEFORESPEAK, null));
    try std.testing.expectEqual(HResult.S_OK, voice.lpVtbl.WaitForNotifyEvent(voice, 0));
    try std.testing.expectEqual(@as(u32, 1), voice.wave_out.purge_count);
}
