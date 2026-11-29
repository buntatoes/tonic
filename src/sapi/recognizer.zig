// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Windows SAPI 5 ISpRecognizer, ISpRecoContext, and ISpRecoGrammar COM
// implementations wired directly into Tonic's MFCC + banded-DTW GrammarRecognizer.

const std = @import("std");
const abi = @import("../com/abi.zig");
const types = @import("types.zig");
const grammar_asr = @import("../asr/grammar.zig");

const win_cc = abi.win_cc;
const HResult = abi.HResult;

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
            if (self.engine_ptr) |eng| {
                eng.deinit();
                allocator.destroy(eng);
            }
            if (self.parent_ctx) |ctx| _ = ctx.lpVtbl.Release(ctx);
            allocator.destroy(self);
            types.objectDestroyed();
        }
        return rem;
    }

    fn resetGrammar(raw: *anyopaque, _: u16) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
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

    fn loadCmdFromFile(_: *anyopaque, _: ?[*:0]const u16, _: i32) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn loadCmdFromObject(_: *anyopaque, _: *const abi.Guid, _: ?[*:0]const u16, _: i32) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn loadCmdFromResource(_: *anyopaque, _: ?*anyopaque, _: ?[*:0]const u16, _: ?[*:0]const u16, _: u16, _: i32) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn loadCmdFromMemory(raw: *anyopaque, p_grammar: ?*const anyopaque, _: i32) callconv(win_cc) i32 {
        if (p_grammar == null) return HResult.E_POINTER;
        fromOpaque(raw).committed = 1;
        return HResult.S_OK;
    }

    fn loadCmdFromProprietaryGrammar(_: *anyopaque, _: *const abi.Guid, _: ?[*:0]const u16, _: ?*const anyopaque, _: u32, _: i32) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn setRuleState(raw: *anyopaque, _: ?[*:0]const u16, _: ?*anyopaque, new_state: types.SPRULESTATE) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        const active = (new_state != .SPRS_INACTIVE);
        if (self.engine_ptr) |eng| {
            for (eng.rules.items) |*r| r.active = active;
        }
        return HResult.S_OK;
    }

    fn setRuleIdState(raw: *anyopaque, rule_id: u32, new_state: types.SPRULESTATE) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        const active = (new_state != .SPRS_INACTIVE);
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

pub const MAX_CTX_EVENTS: usize = 32;

pub const SpRecoContext = extern struct {
    lpVtbl: *const ISpRecoContextVtbl = &reco_context_vtbl,
    refs: abi.ComRefCount = .{},
    recognizer: ?*SpRecognizer = null,
    context_state: types.SPCONTEXTSTATE = .SPCS_ENABLED,
    max_alternates: u32 = 1,
    event_interest: u64 = 0,
    queued_interest: u64 = 0,
    voice_purge_event: u64 = 0,
    win32_event_enabled: u32 = 0,
    event_count: u32 = 0,
    events: [MAX_CTX_EVENTS]types.SPEVENT = @splat(.{}),

    pub fn create(reco: *SpRecognizer) ?*SpRecoContext {
        const obj = types.comAllocator().create(SpRecoContext) catch return null;
        _ = reco.refs.addRef();
        obj.* = .{ .recognizer = reco };
        types.objectCreated();
        return obj;
    }

    fn fromOpaque(ptr: *anyopaque) *SpRecoContext {
        return @ptrCast(@alignCast(ptr));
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
            if (self.recognizer) |r| _ = r.lpVtbl.Release(r);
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

    fn setNotifyWin32Event(raw: *anyopaque) callconv(win_cc) i32 {
        fromOpaque(raw).win32_event_enabled = 1;
        return HResult.S_OK;
    }

    fn waitForNotifyEvent(_: *anyopaque, _: u32) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn getNotifyEventHandle(_: *anyopaque) callconv(win_cc) ?*anyopaque {
        return null;
    }

    fn setInterest(raw: *anyopaque, ev_int: u64, q_int: u64) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        self.event_interest = ev_int;
        self.queued_interest = q_int;
        return HResult.S_OK;
    }

    fn getEvents(raw: *anyopaque, count: u32, p_events: ?[*]types.SPEVENT, p_fetched: ?*u32) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        const out = p_events orelse return HResult.E_POINTER;
        const to_copy = @min(count, self.event_count);
        for (0..to_copy) |i| out[i] = self.events[i];
        if (to_copy < self.event_count) {
            const rem = self.event_count - to_copy;
            for (0..rem) |i| self.events[i] = self.events[i + to_copy];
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
    reco_state: types.SPRECOSTATE = .SPRST_ACTIVE,
    input_stream: ?*abi.IUnknown = null,

    pub fn create(shared: bool) ?*SpRecognizer {
        const obj = types.comAllocator().create(SpRecognizer) catch return null;
        obj.* = .{ .is_shared = if (shared) 1 else 0 };
        types.objectCreated();
        return obj;
    }

    fn fromOpaque(ptr: *anyopaque) *SpRecognizer {
        return @ptrCast(@alignCast(ptr));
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
        fromOpaque(raw).reco_state = new_state;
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

    fn emulateRecognition(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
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
