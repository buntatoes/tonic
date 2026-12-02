// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Windows SAPI 5 ISpRecognizer, ISpRecoContext, and ISpRecoGrammar COM
// implementations wired directly into Tonic's SRGS/SAPI XML parser,
// 26-dim CMVN+Delta MFCC + banded-DTW GrammarRecognizer, real ISpRecoResult
// objects, ISpNotifySource delivery, and live WinMM microphone capture.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("../com/abi.zig");
const types = @import("types.zig");
const notify_mod = @import("notify.zig");
const result_mod = @import("result.zig");
const winmm_audio = @import("winmm_audio.zig");
const grammar_asr = @import("../asr/grammar.zig");
const srgs = @import("../asr/srgs.zig");
const synth = @import("../tts/synth.zig");

const win_cc = abi.win_cc;
const HResult = abi.HResult;

// Live microphone capture piped straight into SAPI 5 grammar matching — now players can yell absolute nonsense at virtual ghosts without Windows speech bloatware shitting the bed.
pub const MAX_CTX_EVENTS: usize = 32;
pub const MAX_CTX_GRAMMARS: usize = 16;
pub const MAX_RECO_CONTEXTS: usize = 16;

// ---------------------------------------------------------------------------
// ISpRecoGrammar (inherits ISpGrammarBuilder -> IUnknown; slots 0..28)
// ---------------------------------------------------------------------------

pub const ISpRecoGrammarVtbl = extern struct {
    // IUnknown (0..2)
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    // ISpGrammarBuilder (3..10)
    ResetGrammar: *const fn (*anyopaque, u16) callconv(win_cc) i32,
    GetRule: *const fn (*anyopaque, ?[*:0]const u16, u32, u32, abi.DllBool, *?*anyopaque) callconv(win_cc) i32,
    ClearRule: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    CreateNewState: *const fn (*anyopaque, ?*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    AddWordTransition: *const fn (*anyopaque, ?*anyopaque, ?*anyopaque, ?[*:0]const u16, ?[*:0]const u16, i32, f32, ?*const anyopaque) callconv(win_cc) i32,
    AddRuleTransition: *const fn (*anyopaque, ?*anyopaque, ?*anyopaque, ?*anyopaque, f32, ?*const anyopaque) callconv(win_cc) i32,
    AddResource: *const fn (*anyopaque, ?*anyopaque, ?[*:0]const u16, ?[*:0]const u16) callconv(win_cc) i32,
    Commit: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    // ISpRecoGrammar (11..28)
    GetGrammarId: *const fn (*anyopaque, *u64) callconv(win_cc) i32,
    GetRecoContext: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    LoadCmdFromFile: *const fn (*anyopaque, ?[*:0]const u16, i32) callconv(win_cc) i32,
    LoadCmdFromObject: *const fn (*anyopaque, *const abi.Guid, ?[*:0]const u16, i32) callconv(win_cc) i32,
    LoadCmdFromResource: *const fn (*anyopaque, ?*anyopaque, ?[*:0]const u16, ?[*:0]const u16, u16, i32) callconv(win_cc) i32,
    LoadCmdFromMemory: *const fn (*anyopaque, ?*const anyopaque, i32) callconv(win_cc) i32,
    LoadCmdFromProprietaryGrammar: *const fn (*anyopaque, *const abi.Guid, ?[*:0]const u16, ?*const anyopaque, u32, i32) callconv(win_cc) i32,
    SetRuleState: *const fn (*anyopaque, ?[*:0]const u16, ?*anyopaque, types.SPRULESTATE) callconv(win_cc) i32,
    SetRuleIdState: *const fn (*anyopaque, u32, types.SPRULESTATE) callconv(win_cc) i32,
    LoadDictation: *const fn (*anyopaque, ?[*:0]const u16, i32) callconv(win_cc) i32,
    UnloadDictation: *const fn (*anyopaque) callconv(win_cc) i32,
    SetDictationState: *const fn (*anyopaque, types.SPRULESTATE) callconv(win_cc) i32,
    SetWordSequenceData: *const fn (*anyopaque, ?[*:0]const u16, u32, ?*const anyopaque) callconv(win_cc) i32,
    SetTextSelection: *const fn (*anyopaque, ?*const anyopaque) callconv(win_cc) i32,
    IsPronounceable: *const fn (*anyopaque, ?[*:0]const u16, *i32) callconv(win_cc) i32,
    SetGrammarState: *const fn (*anyopaque, types.SPGRAMMARSTATE) callconv(win_cc) i32,
    SaveCmd: *const fn (*anyopaque, ?*anyopaque, ?*?[*:0]u16) callconv(win_cc) i32,
    GetGrammarState: *const fn (*anyopaque, *types.SPGRAMMARSTATE) callconv(win_cc) i32,
};

comptime {
    abi.assertVtableCount(ISpRecoGrammarVtbl, 29);
    abi.assertVtableSlot(ISpRecoGrammarVtbl, "AddWordTransition", 7);
    abi.assertVtableSlot(ISpRecoGrammarVtbl, "Commit", 10);
    abi.assertVtableSlot(ISpRecoGrammarVtbl, "LoadCmdFromMemory", 16);
    abi.assertVtableSlot(ISpRecoGrammarVtbl, "SetRuleState", 18);
    abi.assertVtableSlot(ISpRecoGrammarVtbl, "SetGrammarState", 26);
    abi.assertVtableSlot(ISpRecoGrammarVtbl, "GetGrammarState", 28);
}

// ---------------------------------------------------------------------------
// ISpRecoContext (inherits ISpEventSource -> ISpNotifySource -> IUnknown; slots 0..30)
// ---------------------------------------------------------------------------

pub const ISpRecoContextVtbl = extern struct {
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
    // ISpRecoContext (13..30)
    GetRecognizer: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CreateGrammar: *const fn (*anyopaque, u64, *?*anyopaque) callconv(win_cc) i32,
    GetStatus: *const fn (*anyopaque, *types.SPRECOCONTEXTSTATUS) callconv(win_cc) i32,
    GetMaxAlternates: *const fn (*anyopaque, *u32) callconv(win_cc) i32,
    SetMaxAlternates: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    SetAudioOptions: *const fn (*anyopaque, i32, ?*const abi.Guid, ?*const types.WAVEFORMATEX) callconv(win_cc) i32,
    GetAudioOptions: *const fn (*anyopaque, ?*i32, ?*abi.Guid, ?*?*types.WAVEFORMATEX) callconv(win_cc) i32,
    DeserializeResult: *const fn (*anyopaque, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    Bookmark: *const fn (*anyopaque, i32, u64, isize) callconv(win_cc) i32,
    SetAdaptationData: *const fn (*anyopaque, ?[*:0]const u16, u32) callconv(win_cc) i32,
    Pause: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    Resume: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    SetVoice: *const fn (*anyopaque, ?*anyopaque, abi.DllBool) callconv(win_cc) i32,
    GetVoice: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    SetVoicePurgeEvent: *const fn (*anyopaque, u64) callconv(win_cc) i32,
    GetVoicePurgeEvent: *const fn (*anyopaque, *u64) callconv(win_cc) i32,
    SetContextState: *const fn (*anyopaque, types.SPCONTEXTSTATE) callconv(win_cc) i32,
    GetContextState: *const fn (*anyopaque, *types.SPCONTEXTSTATE) callconv(win_cc) i32,
};

comptime {
    abi.assertVtableCount(ISpRecoContextVtbl, 31);
    abi.assertVtableSlot(ISpRecoContextVtbl, "SetNotifyWin32Event", 7);
    abi.assertVtableSlot(ISpRecoContextVtbl, "GetEvents", 11);
    abi.assertVtableSlot(ISpRecoContextVtbl, "GetRecognizer", 13);
    abi.assertVtableSlot(ISpRecoContextVtbl, "CreateGrammar", 14);
    abi.assertVtableSlot(ISpRecoContextVtbl, "SetContextState", 29);
    abi.assertVtableSlot(ISpRecoContextVtbl, "GetContextState", 30);
}

// ---------------------------------------------------------------------------
// ISpRecognizer (inherits ISpProperties -> IUnknown; slots 0..22)
// ---------------------------------------------------------------------------

pub const ISpRecognizerVtbl = extern struct {
    // IUnknown (0..2)
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    // ISpProperties (3..6)
    SetPropertyNum: *const fn (*anyopaque, ?[*:0]const u16, i32) callconv(win_cc) i32,
    GetPropertyNum: *const fn (*anyopaque, ?[*:0]const u16, *i32) callconv(win_cc) i32,
    SetPropertyString: *const fn (*anyopaque, ?[*:0]const u16, ?[*:0]const u16) callconv(win_cc) i32,
    GetPropertyString: *const fn (*anyopaque, ?[*:0]const u16, *?[*:0]u16) callconv(win_cc) i32,
    // ISpRecognizer (7..22)
    SetRecognizer: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    GetRecognizer: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    SetInput: *const fn (*anyopaque, ?*anyopaque, abi.DllBool) callconv(win_cc) i32,
    GetInputObjectToken: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetInputStream: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CreateRecoContext: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetRecoProfile: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    SetRecoProfile: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    IsSharedInstance: *const fn (*anyopaque) callconv(win_cc) i32,
    GetRecoState: *const fn (*anyopaque, *types.SPRECOSTATE) callconv(win_cc) i32,
    SetRecoState: *const fn (*anyopaque, types.SPRECOSTATE) callconv(win_cc) i32,
    GetStatus: *const fn (*anyopaque, *types.SPRECOGNIZERSTATUS) callconv(win_cc) i32,
    GetFormat: *const fn (*anyopaque, i32, *abi.Guid, *?*types.WAVEFORMATEX) callconv(win_cc) i32,
    IsUISupported: *const fn (*anyopaque, ?[*:0]const u16, ?*anyopaque, u32, *abi.DllBool) callconv(win_cc) i32,
    DisplayUI: *const fn (*anyopaque, ?*anyopaque, ?[*:0]const u16, ?[*:0]const u16, ?*anyopaque, u32) callconv(win_cc) i32,
    EmulateRecognition: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
};

comptime {
    abi.assertVtableCount(ISpRecognizerVtbl, 23);
    abi.assertVtableSlot(ISpRecognizerVtbl, "SetInput", 9);
    abi.assertVtableSlot(ISpRecognizerVtbl, "CreateRecoContext", 12);
    abi.assertVtableSlot(ISpRecognizerVtbl, "IsSharedInstance", 15);
    abi.assertVtableSlot(ISpRecognizerVtbl, "GetRecoState", 16);
    abi.assertVtableSlot(ISpRecognizerVtbl, "SetRecoState", 17);
    abi.assertVtableSlot(ISpRecognizerVtbl, "GetStatus", 18);
}

// ---------------------------------------------------------------------------
// Streaming Capture Utterance Accumulator (for live WinMM mic input)
// ---------------------------------------------------------------------------

const MAX_UTTERANCE_SAMPLES: usize = 16000 * 4; // 4 seconds @ 16 kHz
const PRE_ROLL_SAMPLES: usize = 1600; // 100 ms pre-roll

const CaptureAccumulator = struct {
    samples: [MAX_UTTERANCE_SAMPLES]i16 = @splat(0),
    len: usize = 0,
    pre_roll: [PRE_ROLL_SAMPLES]i16 = @splat(0),
    pre_roll_len: usize = 0,
    noise_floor: f32 = 0.008,
    in_speech: bool = false,
    quiet_blocks: u32 = 0,
};

// ---------------------------------------------------------------------------
// Object implementations
// ---------------------------------------------------------------------------

pub const SpRecoGrammar = extern struct {
    lpVtbl: *const ISpRecoGrammarVtbl = &grammar_vtbl,
    refs: abi.ComRefCount = .{},
    grammar_id: u64 = 0,
    parent_ctx: ?*SpRecoContext = null,
    grammar_state: types.SPGRAMMARSTATE = .SPGS_ENABLED,
    committed: u32 = 0,
    next_state_handle: usize = 1,
    engine_ptr: ?*grammar_asr.GrammarRecognizer = null,
    lock: winmm_audio.SpinLock = .{},

    pub fn create(ctx: *SpRecoContext, grammar_id: u64) ?*SpRecoGrammar {
        const allocator = types.comAllocator();
        const obj = allocator.create(SpRecoGrammar) catch return null;
        const eng = allocator.create(grammar_asr.GrammarRecognizer) catch {
            allocator.destroy(obj);
            return null;
        };
        eng.* = grammar_asr.GrammarRecognizer.init(allocator);
        _ = ctx.refs.addRef();
        obj.* = .{
            .grammar_id = grammar_id,
            .parent_ctx = ctx,
            .engine_ptr = eng,
        };
        ctx.registerGrammar(obj);
        types.objectCreated();
        return obj;
    }

    fn fromOpaque(ptr: *anyopaque) *SpRecoGrammar {
        return @ptrCast(@alignCast(ptr));
    }

    fn queryInterface(raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        if (riid.eql(abi.IID.IUnknown) or riid.eql(abi.IID.ISpGrammarBuilder) or riid.eql(abi.IID.ISpRecoGrammar)) {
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
            const allocator = types.comAllocator();
            if (self.parent_ctx) |ctx| {
                ctx.unregisterGrammar(self);
                _ = ctx.lpVtbl.Release(ctx);
            }
            if (self.engine_ptr) |eng| {
                eng.deinit();
                allocator.destroy(eng);
            }
            allocator.destroy(self);
            types.objectDestroyed();
        }
        return rem;
    }

    fn resetGrammar(raw: *anyopaque, _: u16) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        self.lock.lock();
        defer self.lock.unlock();
        if (self.engine_ptr) |eng| eng.clear();
        self.committed = 0;
        return HResult.S_OK;
    }

    fn getRule(raw: *anyopaque, _: ?[*:0]const u16, _: u32, _: u32, _: abi.DllBool, ph_state: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        const handle_val = self.next_state_handle;
        self.next_state_handle += 1;
        ph_state.* = @ptrFromInt(handle_val);
        return HResult.S_OK;
    }

    fn clearRule(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn createNewState(raw: *anyopaque, _: ?*anyopaque, ph_state: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        const handle_val = self.next_state_handle;
        self.next_state_handle += 1;
        ph_state.* = @ptrFromInt(handle_val);
        return HResult.S_OK;
    }

    fn addWordTransition(
        raw: *anyopaque,
        _: ?*anyopaque,
        _: ?*anyopaque,
        psz: ?[*:0]const u16,
        _: ?[*:0]const u16,
        _: i32,
        _: f32,
        _: ?*const anyopaque,
    ) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        const eng = self.engine_ptr orelse return HResult.E_UNEXPECTED;
        const phrase = types.utf16zToUtf8Alloc(types.comAllocator(), psz) catch return HResult.E_OUTOFMEMORY;
        defer types.comAllocator().free(phrase);
        if (phrase.len > 0) {
            self.lock.lock();
            defer self.lock.unlock();
            _ = eng.addPhrase(phrase) catch return HResult.E_OUTOFMEMORY;
        }
        return HResult.S_OK;
    }

    fn addRuleTransition(_: *anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: f32, _: ?*const anyopaque) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn addResource(_: *anyopaque, _: ?*anyopaque, _: ?[*:0]const u16, _: ?[*:0]const u16) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn commit(raw: *anyopaque, _: u32) callconv(win_cc) i32 {
        fromOpaque(raw).committed = 1;
        return HResult.S_OK;
    }

    fn getGrammarId(raw: *anyopaque, p_id: *u64) callconv(win_cc) i32 {
        p_id.* = fromOpaque(raw).grammar_id;
        return HResult.S_OK;
    }

    fn getRecoContext(raw: *anyopaque, pp_ctx: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        if (self.parent_ctx) |ctx| {
            _ = ctx.refs.addRef();
            pp_ctx.* = ctx;
            return HResult.S_OK;
        }
        pp_ctx.* = null;
        return HResult.E_FAIL;
    }

    fn loadCmdFromFile(raw: *anyopaque, psz_file_name: ?[*:0]const u16, _: i32) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        const eng = self.engine_ptr orelse return HResult.E_UNEXPECTED;
        const path_w = psz_file_name orelse return HResult.E_POINTER;

        const allocator = types.comAllocator();
        const path_utf8 = types.utf16zToUtf8Alloc(allocator, path_w) catch return HResult.E_OUTOFMEMORY;
        defer allocator.free(path_utf8);
        if (path_utf8.len == 0) return HResult.E_INVALIDARG;

        const file_bytes = winmm_audio.readFileAlloc(allocator, path_utf8, 2 * 1024 * 1024) catch {
            return HResult.SPERR_NOT_FOUND;
        };
        defer allocator.free(file_bytes);

        self.lock.lock();
        defer self.lock.unlock();
        eng.clear();
        _ = eng.loadGrammar(file_bytes, .{}) catch return HResult.E_OUTOFMEMORY;
        self.committed = 1;
        return HResult.S_OK;
    }

    fn loadCmdFromObject(_: *anyopaque, _: *const abi.Guid, _: ?[*:0]const u16, _: i32) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn loadCmdFromResource(_: *anyopaque, _: ?*anyopaque, _: ?[*:0]const u16, _: ?[*:0]const u16, _: u16, _: i32) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn loadCmdFromMemory(raw: *anyopaque, p_grammar: ?*const anyopaque, _: i32) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        const eng = self.engine_ptr orelse return HResult.E_UNEXPECTED;
        const ptr = p_grammar orelse return HResult.E_POINTER;

        const bytes: [*]const u8 = @ptrCast(ptr);

        // Safely detect UTF-8/UTF-16LE XML or phrase-list buffers vs binary SAPI CFG blobs.
        // Binary SPBINARYGRAMMAR blobs begin with a binary size header / non-printable bytes;
        // accept them gracefully without crashing.
        const max_scan: usize = 256 * 1024;
        const is_utf16_bom = (bytes[0] == 0xFF and bytes[1] == 0xFE);
        const is_utf16_xml = (bytes[0] == '<' and bytes[1] == 0x00);

        if (is_utf16_bom or is_utf16_xml) {
            var byte_len: usize = 0;
            while (byte_len + 1 < max_scan) : (byte_len += 2) {
                if (bytes[byte_len] == 0 and bytes[byte_len + 1] == 0) break;
            }
            self.lock.lock();
            defer self.lock.unlock();
            eng.clear();
            _ = eng.loadGrammar(bytes[0..byte_len], .{}) catch return HResult.E_OUTOFMEMORY;
            self.committed = 1;
            return HResult.S_OK;
        }

        // Check if starts with UTF-8 BOM or printable XML/text characters.
        const is_utf8_bom = (bytes[0] == 0xEF and bytes[1] == 0xBB and bytes[2] == 0xBF);
        const starts_printable = (bytes[0] == '<' or bytes[0] == ' ' or bytes[0] == '\t' or bytes[0] == '\r' or bytes[0] == '\n' or
            (bytes[0] >= 0x20 and bytes[0] < 0x7F and bytes[1] >= 0x09 and bytes[1] < 0x7F));

        if (is_utf8_bom or starts_printable) {
            var len: usize = 0;
            while (len < max_scan and bytes[len] != 0) : (len += 1) {}
            const slice = bytes[0..len];
            if (!srgs.isLikelyBinaryGrammar(slice)) {
                self.lock.lock();
                defer self.lock.unlock();
                eng.clear();
                _ = eng.loadGrammar(slice, .{}) catch return HResult.E_OUTOFMEMORY;
                self.committed = 1;
                return HResult.S_OK;
            }
        }

        // Binary SAPI CFG header accepted cleanly without crashing.
        self.committed = 1;
        return HResult.S_OK;
    }

    fn loadCmdFromProprietaryGrammar(_: *anyopaque, _: *const abi.Guid, _: ?[*:0]const u16, _: ?*const anyopaque, _: u32, _: i32) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn setRuleState(raw: *anyopaque, psz_name: ?[*:0]const u16, _: ?*anyopaque, new_state: types.SPRULESTATE) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        const active = (new_state != .SPRS_INACTIVE);
        const eng = self.engine_ptr orelse return HResult.S_OK;

        self.lock.lock();
        defer self.lock.unlock();

        if (psz_name) |nw| {
            const name_utf8 = types.utf16zToUtf8Alloc(types.comAllocator(), nw) catch return HResult.E_OUTOFMEMORY;
            defer types.comAllocator().free(name_utf8);
            if (name_utf8.len > 0) {
                const updated = eng.setRuleNameActive(name_utf8, active);
                if (updated > 0) return HResult.S_OK;
            }
        }
        for (eng.rules.items) |*r| r.active = active;
        return HResult.S_OK;
    }

    fn setRuleIdState(raw: *anyopaque, rule_id: u32, new_state: types.SPRULESTATE) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        const active = (new_state != .SPRS_INACTIVE);
        self.lock.lock();
        defer self.lock.unlock();
        if (self.engine_ptr) |eng| {
            _ = eng.setRuleActive(rule_id, active);
        }
        return HResult.S_OK;
    }

    fn loadDictation(_: *anyopaque, _: ?[*:0]const u16, _: i32) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn unloadDictation(_: *anyopaque) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn setDictationState(_: *anyopaque, _: types.SPRULESTATE) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn setWordSequenceData(_: *anyopaque, _: ?[*:0]const u16, _: u32, _: ?*const anyopaque) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn setTextSelection(_: *anyopaque, _: ?*const anyopaque) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn isPronounceable(_: *anyopaque, _: ?[*:0]const u16, out_pron: *i32) callconv(win_cc) i32 {
        out_pron.* = 1; // SPWP_KNOWN_WORD_PRONOUNCEABLE
        return HResult.S_OK;
    }

    fn setGrammarState(raw: *anyopaque, state: types.SPGRAMMARSTATE) callconv(win_cc) i32 {
        fromOpaque(raw).grammar_state = state;
        return HResult.S_OK;
    }

    fn saveCmd(_: *anyopaque, _: ?*anyopaque, p_err: ?*?[*:0]u16) callconv(win_cc) i32 {
        if (p_err) |pe| pe.* = null;
        return HResult.E_NOTIMPL;
    }

    fn getGrammarState(raw: *anyopaque, p_state: *types.SPGRAMMARSTATE) callconv(win_cc) i32 {
        p_state.* = fromOpaque(raw).grammar_state;
        return HResult.S_OK;
    }
};

pub const grammar_vtbl = ISpRecoGrammarVtbl{
    .QueryInterface = &SpRecoGrammar.queryInterface,
    .AddRef = &SpRecoGrammar.addRef,
    .Release = &SpRecoGrammar.release,
    .ResetGrammar = &SpRecoGrammar.resetGrammar,
    .GetRule = &SpRecoGrammar.getRule,
    .ClearRule = &SpRecoGrammar.clearRule,
    .CreateNewState = &SpRecoGrammar.createNewState,
    .AddWordTransition = &SpRecoGrammar.addWordTransition,
    .AddRuleTransition = &SpRecoGrammar.addRuleTransition,
    .AddResource = &SpRecoGrammar.addResource,
    .Commit = &SpRecoGrammar.commit,
    .GetGrammarId = &SpRecoGrammar.getGrammarId,
    .GetRecoContext = &SpRecoGrammar.getRecoContext,
    .LoadCmdFromFile = &SpRecoGrammar.loadCmdFromFile,
    .LoadCmdFromObject = &SpRecoGrammar.loadCmdFromObject,
    .LoadCmdFromResource = &SpRecoGrammar.loadCmdFromResource,
    .LoadCmdFromMemory = &SpRecoGrammar.loadCmdFromMemory,
    .LoadCmdFromProprietaryGrammar = &SpRecoGrammar.loadCmdFromProprietaryGrammar,
    .SetRuleState = &SpRecoGrammar.setRuleState,
    .SetRuleIdState = &SpRecoGrammar.setRuleIdState,
    .LoadDictation = &SpRecoGrammar.loadDictation,
    .UnloadDictation = &SpRecoGrammar.unloadDictation,
    .SetDictationState = &SpRecoGrammar.setDictationState,
    .SetWordSequenceData = &SpRecoGrammar.setWordSequenceData,
    .SetTextSelection = &SpRecoGrammar.setTextSelection,
    .IsPronounceable = &SpRecoGrammar.isPronounceable,
    .SetGrammarState = &SpRecoGrammar.setGrammarState,
    .SaveCmd = &SpRecoGrammar.saveCmd,
    .GetGrammarState = &SpRecoGrammar.getGrammarState,
};

pub const SpRecoContext = extern struct {
    lpVtbl: *const ISpRecoContextVtbl = &reco_context_vtbl,
    refs: abi.ComRefCount = .{},
    recognizer: ?*SpRecognizer = null,
    context_state: types.SPCONTEXTSTATE = .SPCS_ENABLED,
    max_alternates: u32 = 1,
    event_interest: u64 = 0,
    queued_interest: u64 = 0,
    voice_purge_event: u64 = 0,
    event_count: u32 = 0,
    events: [MAX_CTX_EVENTS]types.SPEVENT = @splat(.{}),
    grammars: [MAX_CTX_GRAMMARS]?*SpRecoGrammar = @splat(null),
    notify: notify_mod.NotifyState = .{},
    lock: winmm_audio.SpinLock = .{},

    pub fn create(reco: *SpRecognizer) ?*SpRecoContext {
        const obj = types.comAllocator().create(SpRecoContext) catch return null;
        _ = reco.refs.addRef();
        obj.* = .{ .recognizer = reco };
        reco.registerContext(obj);
        types.objectCreated();
        return obj;
    }

    fn fromOpaque(ptr: *anyopaque) *SpRecoContext {
        return @ptrCast(@alignCast(ptr));
    }

    fn registerGrammar(self: *SpRecoContext, g: *SpRecoGrammar) void {
        self.lock.lock();
        defer self.lock.unlock();
        for (&self.grammars) |*slot| {
            if (slot.* == null) {
                slot.* = g;
                return;
            }
        }
    }

    fn unregisterGrammar(self: *SpRecoContext, g: *SpRecoGrammar) void {
        self.lock.lock();
        defer self.lock.unlock();
        for (&self.grammars) |*slot| {
            if (slot.* == g) {
                slot.* = null;
            }
        }
    }

    /// Constructs a real SpRecoResult COM object, queues an SPEI_RECOGNITION event
    /// (elParamType = SPET_LPARAM_IS_OBJECT), and triggers ISpNotifySource delivery.
    pub fn pushRecognition(
        self: *SpRecoContext,
        grammar_id: u64,
        rule_id: u32,
        rule_name: []const u8,
        phrase: []const u8,
        confidence: f32,
        audio_bytes: u32,
        sample_rate: u32,
    ) bool {
        if (self.context_state != .SPCS_ENABLED) return false;

        // Pass null parent_ctx while queued to avoid COM reference cycles;
        // GetEvents attaches and AddRefs `self` when transferring ownership to the caller.
        const res = result_mod.SpRecoResult.create(
            grammar_id,
            rule_id,
            rule_name,
            phrase,
            confidence,
            audio_bytes,
            sample_rate,
            null,
        ) orelse return false;

        const ev = types.SPEVENT{
            .eEventId = @intFromEnum(types.SPEVENTENUM.SPEI_RECOGNITION),
            .elParamType = types.SpEventParamType.SPET_LPARAM_IS_OBJECT,
            .ulStreamNum = 1,
            .ullAudioStreamOffset = audio_bytes,
            .wParam = 0,
            .lParam = @intCast(@intFromPtr(res)),
        };

        self.lock.lock();
        var queued = false;
        if (self.event_count < MAX_CTX_EVENTS) {
            self.events[self.event_count] = ev;
            self.event_count += 1;
            queued = true;
        }
        self.lock.unlock();

        if (!queued) {
            _ = res.lpVtbl.Release(res);
            return false;
        }

        self.notify.trigger();
        return true;
    }

    fn queryInterface(raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        if (riid.eql(abi.IID.IUnknown) or
            riid.eql(abi.IID.ISpNotifySource) or
            riid.eql(abi.IID.ISpEventSource) or
            riid.eql(abi.IID.ISpRecoContext))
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
            if (self.recognizer) |r| {
                r.unregisterContext(self);
                _ = r.lpVtbl.Release(r);
            }
            // Release any unconsumed COM object events (e.g. SpRecoResult) so nothing leaks.
            for (0..self.event_count) |i| {
                const ev = self.events[i];
                if (ev.elParamType == types.SpEventParamType.SPET_LPARAM_IS_OBJECT and ev.lParam != 0) {
                    const obj: *abi.IUnknown = @ptrFromInt(@as(usize, @intCast(ev.lParam)));
                    _ = obj.lpVtbl.Release(obj);
                }
            }
            self.notify.deinit();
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

    fn setInterest(raw: *anyopaque, ev_int: u64, q_int: u64) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        self.lock.lock();
        self.event_interest = ev_int;
        self.queued_interest = q_int;
        self.lock.unlock();
        return HResult.S_OK;
    }

    fn getEvents(raw: *anyopaque, count: u32, p_events: ?[*]types.SPEVENT, p_fetched: ?*u32) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        const out = p_events orelse return HResult.E_POINTER;

        self.lock.lock();
        const to_copy = @min(count, self.event_count);
        for (0..to_copy) |i| {
            const ev = self.events[i];
            // Attach parent context reference when handing SpRecoResult to caller.
            if (ev.eEventId == @intFromEnum(types.SPEVENTENUM.SPEI_RECOGNITION) and
                ev.elParamType == types.SpEventParamType.SPET_LPARAM_IS_OBJECT and
                ev.lParam != 0)
            {
                const res: *result_mod.SpRecoResult = @ptrFromInt(@as(usize, @intCast(ev.lParam)));
                if (res.parent_ctx == null) {
                    _ = self.refs.addRef();
                    res.parent_ctx = @ptrCast(self);
                }
            }
            out[i] = ev;
        }
        if (to_copy < self.event_count) {
            const rem = self.event_count - to_copy;
            for (0..rem) |i| self.events[i] = self.events[i + to_copy];
        }
        self.event_count -= to_copy;
        const now_empty = (self.event_count == 0);
        self.lock.unlock();

        if (now_empty) self.notify.resetEventIfEmpty();
        if (p_fetched) |pf| pf.* = to_copy;
        return if (to_copy == count) HResult.S_OK else HResult.S_FALSE;
    }

    fn getInfo(raw: *anyopaque, info: *types.SPEVENTSOURCEINFO) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        self.lock.lock();
        info.* = .{
            .ullEventInterest = self.event_interest,
            .ullQueuedInterest = self.queued_interest,
            .ulCount = self.event_count,
        };
        self.lock.unlock();
        return HResult.S_OK;
    }

    fn getRecognizer(raw: *anyopaque, pp_reco: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        if (self.recognizer) |r| {
            _ = r.refs.addRef();
            pp_reco.* = r;
            return HResult.S_OK;
        }
        pp_reco.* = null;
        return HResult.E_FAIL;
    }

    fn createGrammar(raw: *anyopaque, grammar_id: u64, pp_grammar: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        const g = SpRecoGrammar.create(self, grammar_id) orelse return HResult.E_OUTOFMEMORY;
        pp_grammar.* = g;
        return HResult.S_OK;
    }

    fn getStatus(_: *anyopaque, p_status: *types.SPRECOCONTEXTSTATUS) callconv(win_cc) i32 {
        p_status.* = .{};
        return HResult.S_OK;
    }

    fn getMaxAlternates(raw: *anyopaque, p_max: *u32) callconv(win_cc) i32 {
        p_max.* = fromOpaque(raw).max_alternates;
        return HResult.S_OK;
    }

    fn setMaxAlternates(raw: *anyopaque, max_alt: u32) callconv(win_cc) i32 {
        fromOpaque(raw).max_alternates = max_alt;
        return HResult.S_OK;
    }

    fn setAudioOptions(_: *anyopaque, _: i32, _: ?*const abi.Guid, _: ?*const types.WAVEFORMATEX) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn getAudioOptions(_: *anyopaque, p_opt: ?*i32, _: ?*abi.Guid, p_wf: ?*?*types.WAVEFORMATEX) callconv(win_cc) i32 {
        if (p_opt) |o| o.* = 0;
        if (p_wf) |w| w.* = null;
        return HResult.S_OK;
    }

    fn deserializeResult(_: *anyopaque, _: ?*const anyopaque, pp_res: *?*anyopaque) callconv(win_cc) i32 {
        pp_res.* = null;
        return HResult.E_NOTIMPL;
    }

    fn bookmark(_: *anyopaque, _: i32, _: u64, _: isize) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn setAdaptationData(_: *anyopaque, _: ?[*:0]const u16, _: u32) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn pause(_: *anyopaque, _: u32) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn @"resume"(_: *anyopaque, _: u32) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn setVoice(_: *anyopaque, _: ?*anyopaque, _: abi.DllBool) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn getVoice(_: *anyopaque, pp_voice: *?*anyopaque) callconv(win_cc) i32 {
        pp_voice.* = null;
        return HResult.S_FALSE;
    }

    fn setVoicePurgeEvent(raw: *anyopaque, ev: u64) callconv(win_cc) i32 {
        fromOpaque(raw).voice_purge_event = ev;
        return HResult.S_OK;
    }

    fn getVoicePurgeEvent(raw: *anyopaque, p_ev: *u64) callconv(win_cc) i32 {
        p_ev.* = fromOpaque(raw).voice_purge_event;
        return HResult.S_OK;
    }

    fn setContextState(raw: *anyopaque, st: types.SPCONTEXTSTATE) callconv(win_cc) i32 {
        fromOpaque(raw).context_state = st;
        return HResult.S_OK;
    }

    fn getContextState(raw: *anyopaque, p_st: *types.SPCONTEXTSTATE) callconv(win_cc) i32 {
        p_st.* = fromOpaque(raw).context_state;
        return HResult.S_OK;
    }
};

pub const reco_context_vtbl = ISpRecoContextVtbl{
    .QueryInterface = &SpRecoContext.queryInterface,
    .AddRef = &SpRecoContext.addRef,
    .Release = &SpRecoContext.release,
    .SetNotifySink = &SpRecoContext.setNotifySink,
    .SetNotifyWindowMessage = &SpRecoContext.setNotifyWindowMessage,
    .SetNotifyCallbackFunction = &SpRecoContext.setNotifyCallbackFunction,
    .SetNotifyCallbackInterface = &SpRecoContext.setNotifyCallbackInterface,
    .SetNotifyWin32Event = &SpRecoContext.setNotifyWin32Event,
    .WaitForNotifyEvent = &SpRecoContext.waitForNotifyEvent,
    .GetNotifyEventHandle = &SpRecoContext.getNotifyEventHandle,
    .SetInterest = &SpRecoContext.setInterest,
    .GetEvents = &SpRecoContext.getEvents,
    .GetInfo = &SpRecoContext.getInfo,
    .GetRecognizer = &SpRecoContext.getRecognizer,
    .CreateGrammar = &SpRecoContext.createGrammar,
    .GetStatus = &SpRecoContext.getStatus,
    .GetMaxAlternates = &SpRecoContext.getMaxAlternates,
    .SetMaxAlternates = &SpRecoContext.setMaxAlternates,
    .SetAudioOptions = &SpRecoContext.setAudioOptions,
    .GetAudioOptions = &SpRecoContext.getAudioOptions,
    .DeserializeResult = &SpRecoContext.deserializeResult,
    .Bookmark = &SpRecoContext.bookmark,
    .SetAdaptationData = &SpRecoContext.setAdaptationData,
    .Pause = &SpRecoContext.pause,
    .Resume = &SpRecoContext.@"resume",
    .SetVoice = &SpRecoContext.setVoice,
    .GetVoice = &SpRecoContext.getVoice,
    .SetVoicePurgeEvent = &SpRecoContext.setVoicePurgeEvent,
    .GetVoicePurgeEvent = &SpRecoContext.getVoicePurgeEvent,
    .SetContextState = &SpRecoContext.setContextState,
    .GetContextState = &SpRecoContext.getContextState,
};

pub const SpRecognizer = extern struct {
    lpVtbl: *const ISpRecognizerVtbl = &recognizer_vtbl,
    refs: abi.ComRefCount = .{},
    is_shared: u32 = 0,
    reco_state: types.SPRECOSTATE = .SPRST_INACTIVE,
    input_stream: ?*abi.IUnknown = null,
    contexts: [MAX_RECO_CONTEXTS]?*SpRecoContext = @splat(null),
    wave_in: winmm_audio.WaveInCapture = .{},
    capture_acc_ptr: ?*anyopaque = null,
    lock: winmm_audio.SpinLock = .{},

    pub fn create(shared: bool) ?*SpRecognizer {
        const obj = types.comAllocator().create(SpRecognizer) catch return null;
        obj.* = .{
            .is_shared = if (shared) 1 else 0,
            .reco_state = .SPRST_ACTIVE,
        };
        types.objectCreated();
        return obj;
    }

    fn fromOpaque(ptr: *anyopaque) *SpRecognizer {
        return @ptrCast(@alignCast(ptr));
    }

    fn registerContext(self: *SpRecognizer, ctx: *SpRecoContext) void {
        self.lock.lock();
        defer self.lock.unlock();
        for (&self.contexts) |*slot| {
            if (slot.* == null) {
                slot.* = ctx;
                return;
            }
        }
    }

    fn unregisterContext(self: *SpRecognizer, ctx: *SpRecoContext) void {
        self.lock.lock();
        defer self.lock.unlock();
        for (&self.contexts) |*slot| {
            if (slot.* == ctx) {
                slot.* = null;
            }
        }
    }

    fn ensureCaptureAcc(self: *SpRecognizer) ?*CaptureAccumulator {
        if (self.capture_acc_ptr) |p| return @ptrCast(@alignCast(p));
        const acc = types.comAllocator().create(CaptureAccumulator) catch return null;
        acc.* = .{};
        self.capture_acc_ptr = @ptrCast(acc);
        return acc;
    }

    fn startLiveCaptureIfAllowed(self: *SpRecognizer) void {
        if (builtin.os.tag != .windows) return;
        if (winmm_audio.isEnvFlagSet("TONIC_NO_MIC_CAPTURE")) return;
        if (self.wave_in.isRunning()) return;
        if (self.ensureCaptureAcc() == null) return;
        _ = self.wave_in.start(&onMicBlock, self);
    }

    fn stopLiveCapture(self: *SpRecognizer) void {
        self.wave_in.stop();
    }

    fn onMicBlock(raw_ctx: ?*anyopaque, samples: []const i16, sample_rate: u32) void {
        const self: *SpRecognizer = @ptrCast(@alignCast(raw_ctx orelse return));
        self.processCaptureBlock(samples, sample_rate);
    }

    /// Processes a streaming captured PCM16 block through adaptive VAD utterance
    /// segmentation and feeds completed utterances to `feedPcm16`.
    pub fn processCaptureBlock(self: *SpRecognizer, samples: []const i16, sample_rate: u32) void {
        if (samples.len == 0) return;
        if (self.reco_state != .SPRST_ACTIVE and self.reco_state != .SPRST_ACTIVE_ALWAYS) return;

        const acc = self.ensureCaptureAcc() orelse return;

        // Compute normalized RMS of this captured block.
        var sum_sq: f64 = 0.0;
        for (samples) |s| {
            const f = @as(f64, @floatFromInt(s)) / 32768.0;
            sum_sq += f * f;
        }
        const rms: f32 = @floatCast(@sqrt(sum_sq / @as(f64, @floatFromInt(samples.len))));

        const trigger_thresh = @max(@as(f32, 0.014), acc.noise_floor * 2.5);
        const keep_thresh = @max(@as(f32, 0.009), acc.noise_floor * 1.6);

        if (!acc.in_speech) {
            if (rms >= trigger_thresh) {
                acc.in_speech = true;
                acc.quiet_blocks = 0;
                acc.len = 0;
                // Include pre-roll block so initial stop/fricative onsets are preserved.
                if (acc.pre_roll_len > 0) {
                    const pr = @min(acc.pre_roll_len, MAX_UTTERANCE_SAMPLES);
                    @memcpy(acc.samples[0..pr], acc.pre_roll[0..pr]);
                    acc.len = pr;
                }
                const take = @min(samples.len, MAX_UTTERANCE_SAMPLES - acc.len);
                @memcpy(acc.samples[acc.len .. acc.len + take], samples[0..take]);
                acc.len += take;
            } else {
                // Smoothly track ambient microphone noise floor.
                acc.noise_floor = acc.noise_floor * 0.92 + rms * 0.08;
                const pr = @min(samples.len, PRE_ROLL_SAMPLES);
                @memcpy(acc.pre_roll[0..pr], samples[0..pr]);
                acc.pre_roll_len = pr;
            }
            return;
        }

        // Currently accumulating speech utterance.
        const take = @min(samples.len, MAX_UTTERANCE_SAMPLES - acc.len);
        if (take > 0) {
            @memcpy(acc.samples[acc.len .. acc.len + take], samples[0..take]);
            acc.len += take;
        }

        if (rms < keep_thresh) {
            acc.quiet_blocks += 1;
        } else {
            acc.quiet_blocks = 0;
        }

        // Flush utterance after ~500 ms trailing silence (5 blocks @ 100 ms) or buffer full.
        if (acc.quiet_blocks >= 5 or acc.len >= MAX_UTTERANCE_SAMPLES) {
            const utt_len = acc.len;
            acc.in_speech = false;
            acc.quiet_blocks = 0;
            acc.len = 0;
            if (utt_len >= sample_rate / 10) {
                _ = self.feedPcm16(acc.samples[0..utt_len], sample_rate);
            }
        }
    }

    /// Feeds a complete 16-bit PCM utterance through all attached active SpRecoContexts
    /// and their enabled SpRecoGrammars, emitting real SpRecoResult events and notifications.
    /// Returns the number of contexts that received an SPEI_RECOGNITION event.
    pub fn feedPcm16(self: *SpRecognizer, pcm: []const i16, sample_rate: u32) usize {
        if (pcm.len == 0 or sample_rate == 0) return 0;
        if (self.reco_state != .SPRST_ACTIVE and self.reco_state != .SPRST_ACTIVE_ALWAYS) return 0;

        // Snapshot attached contexts with AddRef so we don't hold self.lock during DTW.
        var ctx_snap: [MAX_RECO_CONTEXTS]?*SpRecoContext = @splat(null);
        var ctx_count: usize = 0;

        self.lock.lock();
        for (self.contexts) |opt_c| {
            if (opt_c) |c| {
                _ = c.refs.addRef();
                ctx_snap[ctx_count] = c;
                ctx_count += 1;
            }
        }
        self.lock.unlock();

        defer {
            for (0..ctx_count) |i| {
                if (ctx_snap[i]) |c| _ = c.lpVtbl.Release(c);
            }
        }

        var delivered: usize = 0;
        const audio_bytes: u32 = @intCast(@min(pcm.len * @sizeOf(i16), std.math.maxInt(u32)));

        for (0..ctx_count) |ci| {
            const ctx = ctx_snap[ci] orelse continue;
            if (ctx.context_state != .SPCS_ENABLED) continue;

            // Snapshot enabled grammars for this context.
            var gram_snap: [MAX_CTX_GRAMMARS]?*SpRecoGrammar = @splat(null);
            var gram_count: usize = 0;

            ctx.lock.lock();
            for (ctx.grammars) |opt_g| {
                if (opt_g) |g| {
                    if (g.grammar_state != .SPGS_DISABLED) {
                        _ = g.refs.addRef();
                        gram_snap[gram_count] = g;
                        gram_count += 1;
                    }
                }
            }
            ctx.lock.unlock();

            defer {
                for (0..gram_count) |gi| {
                    if (gram_snap[gi]) |g| _ = g.lpVtbl.Release(g);
                }
            }

            var best_matched = false;
            var best_conf: f32 = 0.0;
            var best_gram_id: u64 = 0;
            var best_rule_id: u32 = 0;
            var best_phrase_buf: [256]u8 = @splat(0);
            var best_phrase_len: usize = 0;
            var best_rname_buf: [64]u8 = @splat(0);
            var best_rname_len: usize = 0;

            for (0..gram_count) |gi| {
                const g = gram_snap[gi] orelse continue;
                const eng = g.engine_ptr orelse continue;

                g.lock.lock();
                const res = eng.recognizePcm16(pcm, sample_rate) catch grammar_asr.RecognitionResult{};
                if (res.matched and res.confidence > best_conf) {
                    best_matched = true;
                    best_conf = res.confidence;
                    best_gram_id = g.grammar_id;
                    best_rule_id = res.rule_id;
                    best_phrase_len = @min(res.phrase.len, best_phrase_buf.len);
                    @memcpy(best_phrase_buf[0..best_phrase_len], res.phrase[0..best_phrase_len]);
                    best_rname_len = @min(res.rule_name.len, best_rname_buf.len);
                    @memcpy(best_rname_buf[0..best_rname_len], res.rule_name[0..best_rname_len]);
                }
                g.lock.unlock();
            }

            if (best_matched and best_conf >= 0.35) {
                if (ctx.pushRecognition(
                    best_gram_id,
                    best_rule_id,
                    best_rname_buf[0..best_rname_len],
                    best_phrase_buf[0..best_phrase_len],
                    best_conf,
                    audio_bytes,
                    sample_rate,
                )) {
                    delivered += 1;
                }
            }
        }

        return delivered;
    }

    fn queryInterface(raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        if (riid.eql(abi.IID.IUnknown) or riid.eql(abi.IID.ISpProperties) or riid.eql(abi.IID.ISpRecognizer)) {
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
            self.stopLiveCapture();
            if (self.capture_acc_ptr) |p| {
                const acc: *CaptureAccumulator = @ptrCast(@alignCast(p));
                types.comAllocator().destroy(acc);
                self.capture_acc_ptr = null;
            }
            if (self.input_stream) |inp| _ = inp.lpVtbl.Release(inp);
            types.comAllocator().destroy(self);
            types.objectDestroyed();
        }
        return rem;
    }

    fn setPropertyNum(_: *anyopaque, _: ?[*:0]const u16, _: i32) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn getPropertyNum(_: *anyopaque, _: ?[*:0]const u16, p_val: *i32) callconv(win_cc) i32 {
        p_val.* = 0;
        return HResult.S_FALSE;
    }

    fn setPropertyString(_: *anyopaque, _: ?[*:0]const u16, _: ?[*:0]const u16) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn getPropertyString(_: *anyopaque, _: ?[*:0]const u16, pp_val: *?[*:0]u16) callconv(win_cc) i32 {
        pp_val.* = null;
        return HResult.S_FALSE;
    }

    fn setRecognizer(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn getRecognizer(_: *anyopaque, pp_tok: *?*anyopaque) callconv(win_cc) i32 {
        pp_tok.* = null;
        return HResult.S_FALSE;
    }

    fn setInput(raw: *anyopaque, p_unk_input: ?*anyopaque, _: abi.DllBool) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        if (self.input_stream) |old| {
            _ = old.lpVtbl.Release(old);
            self.input_stream = null;
        }
        if (p_unk_input) |inp_raw| {
            const unk: *abi.IUnknown = @ptrCast(@alignCast(inp_raw));
            _ = unk.lpVtbl.AddRef(inp_raw);
            self.input_stream = unk;
        }
        return HResult.S_OK;
    }

    fn getInputObjectToken(_: *anyopaque, pp_tok: *?*anyopaque) callconv(win_cc) i32 {
        pp_tok.* = null;
        return HResult.S_FALSE;
    }

    fn getInputStream(raw: *anyopaque, pp_stream: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        if (self.input_stream) |inp| {
            _ = inp.lpVtbl.AddRef(inp);
            pp_stream.* = inp;
            return HResult.S_OK;
        }
        pp_stream.* = null;
        return HResult.S_FALSE;
    }

    fn createRecoContext(raw: *anyopaque, pp_ctx: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        const ctx = SpRecoContext.create(self) orelse return HResult.E_OUTOFMEMORY;
        pp_ctx.* = ctx;
        return HResult.S_OK;
    }

    fn getRecoProfile(_: *anyopaque, pp_tok: *?*anyopaque) callconv(win_cc) i32 {
        pp_tok.* = null;
        return HResult.S_FALSE;
    }

    fn setRecoProfile(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn isSharedInstance(raw: *anyopaque) callconv(win_cc) i32 {
        return if (fromOpaque(raw).is_shared != 0) HResult.S_OK else HResult.S_FALSE;
    }

    fn getRecoState(raw: *anyopaque, p_state: *types.SPRECOSTATE) callconv(win_cc) i32 {
        p_state.* = fromOpaque(raw).reco_state;
        return HResult.S_OK;
    }

    fn setRecoState(raw: *anyopaque, new_state: types.SPRECOSTATE) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        self.reco_state = new_state;
        switch (new_state) {
            .SPRST_ACTIVE, .SPRST_ACTIVE_ALWAYS => self.startLiveCaptureIfAllowed(),
            .SPRST_INACTIVE, .SPRST_INACTIVE_WITH_PURGE => self.stopLiveCapture(),
            else => {},
        }
        return HResult.S_OK;
    }

    fn getStatus(raw: *anyopaque, p_status: *types.SPRECOGNIZERSTATUS) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        p_status.* = .{
            .clsidEngine = if (self.is_shared != 0) abi.CLSID.SpSharedRecognizer else abi.CLSID.SpInprocRecognizer,
        };
        return HResult.S_OK;
    }

    fn getFormat(_: *anyopaque, _: i32, p_fmt_id: *abi.Guid, pp_wfex: *?*types.WAVEFORMATEX) callconv(win_cc) i32 {
        p_fmt_id.* = abi.IID.IUnknown;
        pp_wfex.* = null;
        return HResult.S_OK;
    }

    fn isUiSupported(_: *anyopaque, _: ?[*:0]const u16, _: ?*anyopaque, _: u32, pf: *abi.DllBool) callconv(win_cc) i32 {
        pf.* = abi.DLL_FALSE;
        return HResult.S_OK;
    }

    fn displayUi(_: *anyopaque, _: ?*anyopaque, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?*anyopaque, _: u32) callconv(win_cc) i32 {
        return HResult.E_NOTIMPL;
    }

    fn emulateRecognition(raw: *anyopaque, p_phrase_raw: ?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        const phrase_ptr = p_phrase_raw orelse return HResult.E_POINTER;
        const phrase_iface: *result_mod.ISpPhrase = @ptrCast(@alignCast(phrase_ptr));

        var wtext: ?[*:0]u16 = null;
        const hr = phrase_iface.lpVtbl.GetText(
            phrase_iface,
            types.SP_GETWHOLEPHRASE,
            types.SP_GETWHOLEPHRASE,
            abi.DLL_TRUE,
            &wtext,
            null,
        );
        if (HResult.failed(hr) or wtext == null) return HResult.E_INVALIDARG;
        defer winmm_audio.coTaskMemFree(wtext);

        const allocator = types.comAllocator();
        const text = types.utf16zToUtf8Alloc(allocator, wtext) catch return HResult.E_OUTOFMEMORY;
        defer allocator.free(text);
        if (text.len == 0) return HResult.S_FALSE;

        // Dispatch emulated recognition to all enabled contexts.
        var ctx_snap: [MAX_RECO_CONTEXTS]?*SpRecoContext = @splat(null);
        var ctx_count: usize = 0;
        self.lock.lock();
        for (self.contexts) |opt_c| {
            if (opt_c) |c| {
                _ = c.refs.addRef();
                ctx_snap[ctx_count] = c;
                ctx_count += 1;
            }
        }
        self.lock.unlock();
        defer {
            for (0..ctx_count) |i| {
                if (ctx_snap[i]) |c| _ = c.lpVtbl.Release(c);
            }
        }

        for (0..ctx_count) |ci| {
            const ctx = ctx_snap[ci] orelse continue;
            if (ctx.context_state != .SPCS_ENABLED) continue;

            // Try to find exact rule metadata in active grammars.
            var gram_id: u64 = 0;
            var rule_id: u32 = 1;
            var rname_buf: [64]u8 = @splat(0);
            var rname_len: usize = 0;

            ctx.lock.lock();
            outer: for (ctx.grammars) |opt_g| {
                const g = opt_g orelse continue;
                if (g.grammar_state == .SPGS_DISABLED) continue;
                const eng = g.engine_ptr orelse continue;
                g.lock.lock();
                for (eng.rules.items) |r| {
                    if (r.active and std.ascii.eqlIgnoreCase(r.phrase, text)) {
                        gram_id = g.grammar_id;
                        rule_id = r.rule_id;
                        rname_len = @min(r.rule_name.len, rname_buf.len);
                        @memcpy(rname_buf[0..rname_len], r.rule_name[0..rname_len]);
                        g.lock.unlock();
                        break :outer;
                    }
                }
                g.lock.unlock();
            }
            ctx.lock.unlock();

            const rname = if (rname_len > 0) rname_buf[0..rname_len] else "Emulated";
            _ = ctx.pushRecognition(gram_id, rule_id, rname, text, 1.0, 0, 16000);
        }

        return HResult.S_OK;
    }
};

pub const recognizer_vtbl = ISpRecognizerVtbl{
    .QueryInterface = &SpRecognizer.queryInterface,
    .AddRef = &SpRecognizer.addRef,
    .Release = &SpRecognizer.release,
    .SetPropertyNum = &SpRecognizer.setPropertyNum,
    .GetPropertyNum = &SpRecognizer.getPropertyNum,
    .SetPropertyString = &SpRecognizer.setPropertyString,
    .GetPropertyString = &SpRecognizer.getPropertyString,
    .SetRecognizer = &SpRecognizer.setRecognizer,
    .GetRecognizer = &SpRecognizer.getRecognizer,
    .SetInput = &SpRecognizer.setInput,
    .GetInputObjectToken = &SpRecognizer.getInputObjectToken,
    .GetInputStream = &SpRecognizer.getInputStream,
    .CreateRecoContext = &SpRecognizer.createRecoContext,
    .GetRecoProfile = &SpRecognizer.getRecoProfile,
    .SetRecoProfile = &SpRecognizer.setRecoProfile,
    .IsSharedInstance = &SpRecognizer.isSharedInstance,
    .GetRecoState = &SpRecognizer.getRecoState,
    .SetRecoState = &SpRecognizer.setRecoState,
    .GetStatus = &SpRecognizer.getStatus,
    .GetFormat = &SpRecognizer.getFormat,
    .IsUISupported = &SpRecognizer.isUiSupported,
    .DisplayUI = &SpRecognizer.displayUi,
    .EmulateRecognition = &SpRecognizer.emulateRecognition,
};

// ---------------------------------------------------------------------------
// Unit tests
// ---------------------------------------------------------------------------

test "ISpRecognizer -> ISpRecoContext -> ISpRecoGrammar COM pipeline registers rules cleanly" {
    const allocator = std.testing.allocator;
    const reco = SpRecognizer.create(false) orelse return error.OutOfMemory;
    defer _ = reco.lpVtbl.Release(reco);

    try std.testing.expectEqual(HResult.S_FALSE, reco.lpVtbl.IsSharedInstance(reco));
    try std.testing.expectEqual(HResult.S_OK, reco.lpVtbl.SetRecoState(reco, .SPRST_ACTIVE));

    var st: types.SPRECOSTATE = .SPRST_INACTIVE;
    try std.testing.expectEqual(HResult.S_OK, reco.lpVtbl.GetRecoState(reco, &st));
    try std.testing.expectEqual(types.SPRECOSTATE.SPRST_ACTIVE, st);

    var raw_ctx: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, reco.lpVtbl.CreateRecoContext(reco, &raw_ctx));
    const ctx: *SpRecoContext = @ptrCast(@alignCast(raw_ctx.?));
    defer _ = ctx.lpVtbl.Release(ctx);

    try std.testing.expectEqual(HResult.S_OK, ctx.lpVtbl.SetNotifyWin32Event(ctx));
    try std.testing.expect(ctx.lpVtbl.GetNotifyEventHandle(ctx) != null);

    var raw_gram: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, ctx.lpVtbl.CreateGrammar(ctx, 42, &raw_gram));
    const gram: *SpRecoGrammar = @ptrCast(@alignCast(raw_gram.?));
    defer _ = gram.lpVtbl.Release(gram);

    const wcmd = try types.utf8ToUtf16zAlloc(allocator, "reload weapon");
    defer allocator.free(wcmd);

    var init_state: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, gram.lpVtbl.GetRule(gram, null, 1, 1, abi.DLL_TRUE, &init_state));
    try std.testing.expectEqual(HResult.S_OK, gram.lpVtbl.AddWordTransition(gram, init_state, null, wcmd.ptr, null, 1, 1.0, null));
    try std.testing.expectEqual(HResult.S_OK, gram.lpVtbl.Commit(gram, 0));
    try std.testing.expectEqual(HResult.S_OK, gram.lpVtbl.SetRuleState(gram, null, null, .SPRS_ACTIVE));

    try std.testing.expectEqual(@as(usize, 1), gram.engine_ptr.?.rules.items.len);
    try std.testing.expectEqualStrings("reload weapon", gram.engine_ptr.?.rules.items[0].phrase);
}

test "End-to-end SpRecognizer -> SRGS LoadCmdFromMemory -> feedPcm16 -> GetEvents -> ISpRecoResult" {
    const allocator = std.testing.allocator;

    const reco = SpRecognizer.create(false) orelse return error.OutOfMemory;
    defer _ = reco.lpVtbl.Release(reco);

    var raw_ctx: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, reco.lpVtbl.CreateRecoContext(reco, &raw_ctx));
    const ctx: *SpRecoContext = @ptrCast(@alignCast(raw_ctx.?));
    defer _ = ctx.lpVtbl.Release(ctx);

    try std.testing.expectEqual(HResult.S_OK, ctx.lpVtbl.SetNotifyWin32Event(ctx));

    var raw_gram: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, ctx.lpVtbl.CreateGrammar(ctx, 9001, &raw_gram));
    const gram: *SpRecoGrammar = @ptrCast(@alignCast(raw_gram.?));
    defer _ = gram.lpVtbl.Release(gram);

    const srgs_z: [:0]const u8 =
        \\<grammar root="ShipCmd">
        \\  <rule id="ShipCmd">
        \\    <one-of>
        \\      <item>fire missile</item>
        \\      <item>open cargo bay</item>
        \\      <item>raise shields</item>
        \\    </one-of>
        \\  </rule>
        \\</grammar>
    ;
    try std.testing.expectEqual(HResult.S_OK, gram.lpVtbl.LoadCmdFromMemory(gram, srgs_z.ptr, 0));
    try std.testing.expectEqual(@as(usize, 3), gram.engine_ptr.?.rules.items.len);

    // Synthesize a slightly faster utterance and feed it end-to-end through SpRecognizer.
    const pcm = try synth.synthesizePcm16(allocator, "raise shields", .{ .rate = 1, .volume = 90 });
    defer allocator.free(pcm);

    const delivered = reco.feedPcm16(pcm, synth.SAMPLE_RATE);
    try std.testing.expectEqual(@as(usize, 1), delivered);

    // Win32 notify event must be signaled!
    try std.testing.expectEqual(HResult.S_OK, ctx.lpVtbl.WaitForNotifyEvent(ctx, 0));

    // Fetch SPEI_RECOGNITION event and inspect the real ISpRecoResult object.
    var evs: [4]types.SPEVENT = undefined;
    var fetched: u32 = 0;
    _ = ctx.lpVtbl.GetEvents(ctx, 4, &evs, &fetched);
    try std.testing.expectEqual(@as(u32, 1), fetched);
    try std.testing.expectEqual(@intFromEnum(types.SPEVENTENUM.SPEI_RECOGNITION), evs[0].eEventId);
    try std.testing.expectEqual(types.SpEventParamType.SPET_LPARAM_IS_OBJECT, evs[0].elParamType);
    try std.testing.expect(evs[0].lParam != 0);

    const res: *result_mod.SpRecoResult = @ptrFromInt(@as(usize, @intCast(evs[0].lParam)));
    defer _ = res.lpVtbl.Release(res);

    // Verify ISpRecoResult::GetText
    var wtext: ?[*:0]u16 = null;
    try std.testing.expectEqual(
        HResult.S_OK,
        res.lpVtbl.GetText(res, types.SP_GETWHOLEPHRASE, types.SP_GETWHOLEPHRASE, abi.DLL_TRUE, &wtext, null),
    );
    defer winmm_audio.coTaskMemFree(wtext);
    const recognized_utf8 = try types.utf16zToUtf8Alloc(allocator, wtext);
    defer allocator.free(recognized_utf8);
    try std.testing.expectEqualStrings("raise shields", recognized_utf8);

    // Verify ISpRecoResult::GetPhrase
    var p_phrase: ?*result_mod.SPPHRASE = null;
    try std.testing.expectEqual(HResult.S_OK, res.lpVtbl.GetPhrase(res, &p_phrase));
    const ph = p_phrase.?;
    defer winmm_audio.coTaskMemFree(ph);

    try std.testing.expectEqual(@as(u64, 9001), ph.ullGrammarID);
    try std.testing.expectEqual(@as(u32, 2), ph.Rule.ulCountOfElements);
    try std.testing.expect(ph.Rule.SREngineConfidence > 0.5);

    const rname = try types.utf16zToUtf8Alloc(allocator, ph.Rule.pszName);
    defer allocator.free(rname);
    try std.testing.expectEqualStrings("ShipCmd", rname);

    // Verify ISpRecoResult::GetRecoContext returns the parent context.
    var raw_back_ctx: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, res.lpVtbl.GetRecoContext(res, &raw_back_ctx));
    try std.testing.expectEqual(@intFromPtr(ctx), @intFromPtr(raw_back_ctx.?));
    const back_unk: *abi.IUnknown = @ptrCast(@alignCast(raw_back_ctx.?));
    _ = back_unk.lpVtbl.Release(back_unk);

    // Exercise EmulateRecognition using the SpRecoResult as an ISpPhrase.
    try std.testing.expectEqual(HResult.S_OK, reco.lpVtbl.EmulateRecognition(reco, res));
    var emu_evs: [2]types.SPEVENT = undefined;
    var emu_fetched: u32 = 0;
    _ = ctx.lpVtbl.GetEvents(ctx, 2, &emu_evs, &emu_fetched);
    try std.testing.expectEqual(@as(u32, 1), emu_fetched);
    const emu_res: *result_mod.SpRecoResult = @ptrFromInt(@as(usize, @intCast(emu_evs[0].lParam)));
    defer _ = emu_res.lpVtbl.Release(emu_res);
    try std.testing.expectEqualStrings("raise shields", emu_res.phraseSlice());
    try std.testing.expectApproxEqAbs(@as(f32, 1.0), emu_res.confidence, 1e-5);
}

test "SpRecognizer streaming capture VAD and LoadCmdFromMemory UTF-16LE / binary CFG handling" {
    const allocator = std.testing.allocator;

    const reco = SpRecognizer.create(false) orelse return error.OutOfMemory;
    defer _ = reco.lpVtbl.Release(reco);

    var raw_ctx: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, reco.lpVtbl.CreateRecoContext(reco, &raw_ctx));
    const ctx: *SpRecoContext = @ptrCast(@alignCast(raw_ctx.?));
    defer _ = ctx.lpVtbl.Release(ctx);

    var raw_gram: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, ctx.lpVtbl.CreateGrammar(ctx, 100, &raw_gram));
    const gram: *SpRecoGrammar = @ptrCast(@alignCast(raw_gram.?));
    defer _ = gram.lpVtbl.Release(gram);

    // Binary SAPI CFG header must not crash and returns S_OK.
    const fake_cfg = [_]u8{ 0x20, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x02, 0x00, 0x00 };
    try std.testing.expectEqual(HResult.S_OK, gram.lpVtbl.LoadCmdFromMemory(gram, &fake_cfg, 0));

    // UTF-16LE SAPI 5 XML grammar via LoadCmdFromMemory.
    const wxml = try types.utf8ToUtf16zAlloc(
        allocator,
        "<GRAMMAR><RULE NAME=\"Nav\" TOPLEVEL=\"ACTIVE\"><L><P>engage warp</P><P>full stop</P></L></RULE></GRAMMAR>",
    );
    defer allocator.free(wxml);
    try std.testing.expectEqual(HResult.S_OK, gram.lpVtbl.LoadCmdFromMemory(gram, wxml.ptr, 0));
    try std.testing.expectEqual(@as(usize, 2), gram.engine_ptr.?.rules.items.len);

    // Stream silence -> synthesized utterance -> trailing silence through processCaptureBlock.
    const utt = try synth.synthesizePcm16(allocator, "engage warp", .{ .rate = 0, .volume = 95 });
    defer allocator.free(utt);

    var silence_block: [2205]i16 = @splat(0);
    reco.processCaptureBlock(&silence_block, synth.SAMPLE_RATE);

    var off: usize = 0;
    while (off < utt.len) {
        const take = @min(@as(usize, 2205), utt.len - off);
        reco.processCaptureBlock(utt[off .. off + take], synth.SAMPLE_RATE);
        off += take;
    }
    // 6 blocks of trailing silence flush the streaming VAD utterance.
    for (0..6) |_| {
        reco.processCaptureBlock(&silence_block, synth.SAMPLE_RATE);
    }

    var evs: [4]types.SPEVENT = undefined;
    var fetched: u32 = 0;
    _ = ctx.lpVtbl.GetEvents(ctx, 4, &evs, &fetched);
    try std.testing.expectEqual(@as(u32, 1), fetched);
    const res: *result_mod.SpRecoResult = @ptrFromInt(@as(usize, @intCast(evs[0].lParam)));
    defer _ = res.lpVtbl.Release(res);
    try std.testing.expectEqualStrings("engage warp", res.phraseSlice());
    try std.testing.expectEqualStrings("Nav", res.ruleNameSlice());
}
