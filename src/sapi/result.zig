// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Windows SAPI 5 ISpPhrase and ISpRecoResult COM implementations with exact
// SPPHRASE / SPPHRASERULE / SPPHRASEELEMENT / SPRECORESULTTIMES binary layouts
// and single-block CoTaskMemAlloc packing matching Windows SAPI 5 ownership rules.

const std = @import("std");
const abi = @import("../com/abi.zig");
const types = @import("types.zig");
const winmm_audio = @import("winmm_audio.zig");

const win_cc = abi.win_cc;
const HResult = abi.HResult;

/// Windows FILETIME structure (64-bit 100-nanosecond timestamp).
pub const FILETIME = extern struct {
    dwLowDateTime: u32 = 0,
    dwHighDateTime: u32 = 0,
};

/// Exact SAPI 5 SPPHRASERULE binary layout.
pub const SPPHRASERULE = extern struct {
    pszName: ?[*:0]const u16 = null,
    ulId: u32 = 0,
    ulFirstElement: u32 = 0,
    ulCountOfElements: u32 = 0,
    pNextSibling: ?*const SPPHRASERULE = null,
    pFirstChild: ?*const SPPHRASERULE = null,
    SREngineConfidence: f32 = 0.0,
    Confidence: i8 = types.SP_NORMAL_CONFIDENCE,
};

/// Exact SAPI 5 SPPHRASEELEMENT binary layout.
pub const SPPHRASEELEMENT = extern struct {
    ulAudioTimeOffset: u32 = 0,
    ulAudioSizeTime: u32 = 0,
    ulAudioStreamOffset: u32 = 0,
    ulAudioSizeBytes: u32 = 0,
    ulRetainedStreamOffset: u32 = 0,
    ulRetainedSizeBytes: u32 = 0,
    pszDisplayText: ?[*:0]const u16 = null,
    pszLexicalForm: ?[*:0]const u16 = null,
    pszPronunciation: ?[*:0]const u16 = null,
    bDisplayAttributes: u8 = 0x02, // SPAF_ONE_TRAILING_SPACE
    RequiredConfidence: i8 = types.SP_NORMAL_CONFIDENCE,
    ActualConfidence: i8 = types.SP_NORMAL_CONFIDENCE,
    Reserved: u8 = 0,
    SREngineConfidence: f32 = 0.0,
};

/// Exact SAPI 5 SPPHRASE binary layout.
pub const SPPHRASE = extern struct {
    cbSize: u32 = @sizeOf(SPPHRASE),
    LangID: u16 = 0x0409,
    wHomophoneGroupId: u16 = 0,
    ullGrammarID: u64 = 0,
    ftStartTime: u64 = 0,
    ullAudioStreamPosition: u64 = 0,
    ulAudioSizeBytes: u32 = 0,
    ulRetainedSizeBytes: u32 = 0,
    ulAudioSizeTime: u32 = 0,
    Rule: SPPHRASERULE = .{},
    pProperties: ?*const anyopaque = null,
    pElements: ?[*]const SPPHRASEELEMENT = null,
    cReplacements: u32 = 0,
    pReplacements: ?*const anyopaque = null,
    SREngineID: abi.Guid = abi.CLSID.SpInprocRecognizer,
    ulSREnginePrivateDataSize: u32 = 0,
    pSREnginePrivateData: ?[*]const u8 = null,
};

/// Exact SAPI 5 SPRECORESULTTIMES binary layout.
pub const SPRECORESULTTIMES = extern struct {
    ftStreamTime: FILETIME = .{},
    ullLength: u64 = 0,
    dwTickCount: u32 = 0,
    ullStart: u64 = 0,
};

// ---------------------------------------------------------------------------
// ISpPhrase (slots 0..6) & ISpRecoResult (slots 0..13) COM Vtables
// ---------------------------------------------------------------------------

pub const ISpPhraseVtbl = extern struct {
    // IUnknown (0..2)
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    // ISpPhrase (3..6)
    GetPhrase: *const fn (*anyopaque, *?*SPPHRASE) callconv(win_cc) i32,
    GetSerializedPhrase: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetText: *const fn (*anyopaque, u32, u32, abi.DllBool, *?[*:0]u16, ?*u8) callconv(win_cc) i32,
    Discard: *const fn (*anyopaque, u32) callconv(win_cc) i32,
};

pub const ISpPhrase = extern struct {
    lpVtbl: *const ISpPhraseVtbl,
};

pub const ISpRecoResultVtbl = extern struct {
    // IUnknown (0..2)
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    // ISpPhrase (3..6)
    GetPhrase: *const fn (*anyopaque, *?*SPPHRASE) callconv(win_cc) i32,
    GetSerializedPhrase: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetText: *const fn (*anyopaque, u32, u32, abi.DllBool, *?[*:0]u16, ?*u8) callconv(win_cc) i32,
    Discard: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    // ISpRecoResult (7..13)
    GetResultTimes: *const fn (*anyopaque, *SPRECORESULTTIMES) callconv(win_cc) i32,
    GetAlternates: *const fn (*anyopaque, u32, u32, u32, [*]?*anyopaque, *u32) callconv(win_cc) i32,
    GetAudio: *const fn (*anyopaque, u32, u32, *?*anyopaque) callconv(win_cc) i32,
    SpeakAudio: *const fn (*anyopaque, u32, u32, u32, ?*u32) callconv(win_cc) i32,
    Serialize: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    ScaleAudio: *const fn (*anyopaque, *const abi.Guid, ?*const types.WAVEFORMATEX) callconv(win_cc) i32,
    GetRecoContext: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
};

comptime {
    abi.assertVtableCount(ISpPhraseVtbl, 7);
    abi.assertVtableSlot(ISpPhraseVtbl, "GetPhrase", 3);
    abi.assertVtableSlot(ISpPhraseVtbl, "GetSerializedPhrase", 4);
    abi.assertVtableSlot(ISpPhraseVtbl, "GetText", 5);
    abi.assertVtableSlot(ISpPhraseVtbl, "Discard", 6);

    abi.assertVtableCount(ISpRecoResultVtbl, 14);
    abi.assertVtableSlot(ISpRecoResultVtbl, "GetPhrase", 3);
    abi.assertVtableSlot(ISpRecoResultVtbl, "GetText", 5);
    abi.assertVtableSlot(ISpRecoResultVtbl, "GetResultTimes", 7);
    abi.assertVtableSlot(ISpRecoResultVtbl, "GetAlternates", 8);
    abi.assertVtableSlot(ISpRecoResultVtbl, "GetAudio", 9);
    abi.assertVtableSlot(ISpRecoResultVtbl, "SpeakAudio", 10);
    abi.assertVtableSlot(ISpRecoResultVtbl, "Serialize", 11);
    abi.assertVtableSlot(ISpRecoResultVtbl, "ScaleAudio", 12);
    abi.assertVtableSlot(ISpRecoResultVtbl, "GetRecoContext", 13);
}

pub fn confidenceTier(conf: f32) i8 {
    if (conf >= 0.72) return types.SP_HIGH_CONFIDENCE;
    if (conf >= 0.42) return types.SP_NORMAL_CONFIDENCE;
    return types.SP_LOW_CONFIDENCE;
}

fn countUtf16Units(utf8: []const u8) usize {
    var count: usize = 0;
    var view = std.unicode.Utf8View.initUnchecked(utf8);
    var it = view.iterator();
    while (it.nextCodepoint()) |cp| {
        count += if (cp <= 0xFFFF) 1 else 2;
    }
    return count;
}

fn writeUtf16z(dst: [*]u16, utf8: []const u8) usize {
    var idx: usize = 0;
    var view = std.unicode.Utf8View.initUnchecked(utf8);
    var it = view.iterator();
    while (it.nextCodepoint()) |cp| {
        if (cp <= 0xFFFF) {
            dst[idx] = @intCast(cp);
            idx += 1;
        } else {
            const adj = cp - 0x10000;
            dst[idx] = @intCast(0xD800 + (adj >> 10));
            dst[idx + 1] = @intCast(0xDC00 + (adj & 0x3FF));
            idx += 2;
        }
    }
    dst[idx] = 0;
    return idx + 1;
}

fn alignUp(val: usize, alignment: usize) usize {
    return (val + alignment - 1) & ~(alignment - 1);
}

/// Real SAPI 5 ISpRecoResult / ISpPhrase COM object.
pub const SpRecoResult = extern struct {
    lpVtbl: *const ISpRecoResultVtbl = &reco_result_vtbl,
    refs: abi.ComRefCount = .{},
    grammar_id: u64 = 0,
    rule_id: u32 = 0,
    confidence: f32 = 0.0,
    audio_size_bytes: u32 = 0,
    sample_rate: u32 = 16000,
    parent_ctx: ?*abi.IUnknown = null,
    phrase_ptr: ?[*]u8 = null,
    phrase_len: usize = 0,
    rule_name_ptr: ?[*]u8 = null,
    rule_name_len: usize = 0,

    pub fn create(
        grammar_id: u64,
        rule_id: u32,
        rule_name: []const u8,
        phrase: []const u8,
        confidence: f32,
        audio_size_bytes: u32,
        sample_rate: u32,
        parent_ctx: ?*abi.IUnknown,
    ) ?*SpRecoResult {
        const allocator = types.comAllocator();
        const obj = allocator.create(SpRecoResult) catch return null;

        const phrase_copy = allocator.dupe(u8, phrase) catch {
            allocator.destroy(obj);
            return null;
        };
        const effective_rule_name = if (rule_name.len > 0) rule_name else "Command";
        const rname_copy = allocator.dupe(u8, effective_rule_name) catch {
            allocator.free(phrase_copy);
            allocator.destroy(obj);
            return null;
        };

        if (parent_ctx) |ctx| _ = ctx.lpVtbl.AddRef(ctx);

        obj.* = .{
            .grammar_id = grammar_id,
            .rule_id = rule_id,
            .confidence = std.math.clamp(confidence, 0.0, 1.0),
            .audio_size_bytes = audio_size_bytes,
            .sample_rate = if (sample_rate > 0) sample_rate else 16000,
            .parent_ctx = parent_ctx,
            .phrase_ptr = if (phrase_copy.len > 0) phrase_copy.ptr else null,
            .phrase_len = phrase_copy.len,
            .rule_name_ptr = if (rname_copy.len > 0) rname_copy.ptr else null,
            .rule_name_len = rname_copy.len,
        };
        types.objectCreated();
        return obj;
    }

    pub fn phraseSlice(self: *const SpRecoResult) []const u8 {
        if (self.phrase_ptr) |p| return p[0..self.phrase_len];
        return "";
    }

    pub fn ruleNameSlice(self: *const SpRecoResult) []const u8 {
        if (self.rule_name_ptr) |p| return p[0..self.rule_name_len];
        return "Command";
    }

    fn fromOpaque(ptr: *anyopaque) *SpRecoResult {
        return @ptrCast(@alignCast(ptr));
    }

    fn queryInterface(raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        if (riid.eql(abi.IID.IUnknown) or riid.eql(abi.IID.ISpPhrase) or riid.eql(abi.IID.ISpRecoResult)) {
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
            if (self.parent_ctx) |ctx| _ = ctx.lpVtbl.Release(ctx);
            if (self.phrase_ptr) |p| allocator.free(p[0..self.phrase_len]);
            if (self.rule_name_ptr) |p| allocator.free(p[0..self.rule_name_len]);
            allocator.destroy(self);
            types.objectDestroyed();
        }
        return rem;
    }

    /// Packs SPPHRASE + SPPHRASEELEMENT array + UTF-16LE strings into a single CoTaskMemAlloc block.
    fn getPhrase(raw: *anyopaque, pp_phrase: *?*SPPHRASE) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        pp_phrase.* = null;

        const text = self.phraseSlice();
        const rule_name = self.ruleNameSlice();

        // Collect word spans (up to 128 words per command phrase).
        var words: [128][]const u8 = undefined;
        var word_count: usize = 0;
        var tok_it = std.mem.tokenizeAny(u8, text, " \t\r\n");
        while (tok_it.next()) |w| {
            if (word_count < words.len) {
                words[word_count] = w;
                word_count += 1;
            }
        }
        if (word_count == 0 and text.len > 0) {
            words[0] = text;
            word_count = 1;
        }

        // Calculate exact single-block CoTaskMemAlloc layout.
        const header_end = alignUp(@sizeOf(SPPHRASE), @alignOf(SPPHRASEELEMENT));
        const elems_bytes = word_count * @sizeOf(SPPHRASEELEMENT);
        const strings_start = alignUp(header_end + elems_bytes, @alignOf(u16));

        var total_u16_units: usize = countUtf16Units(rule_name) + 1;
        for (0..word_count) |i| {
            total_u16_units += countUtf16Units(words[i]) + 1;
        }
        const total_bytes = strings_start + total_u16_units * @sizeOf(u16);

        const block = winmm_audio.coTaskMemAlloc(total_bytes) orelse return HResult.E_OUTOFMEMORY;
        @memset(block[0..total_bytes], 0);

        const phrase_out: *SPPHRASE = @ptrCast(@alignCast(block));
        const elems_out: [*]SPPHRASEELEMENT = @ptrCast(@alignCast(block + header_end));
        const u16_base: [*]u16 = @ptrCast(@alignCast(block + strings_start));

        var u16_cursor: usize = 0;
        const rule_name_ptr: [*:0]const u16 = @ptrCast(u16_base + u16_cursor);
        u16_cursor += writeUtf16z(u16_base + u16_cursor, rule_name);

        const tier = confidenceTier(self.confidence);
        const bytes_per_word: u32 = if (word_count > 0) self.audio_size_bytes / @as(u32, @intCast(word_count)) else 0;
        const audio_ms: u32 = if (self.sample_rate > 0)
            @intCast((@as(u64, self.audio_size_bytes) * 1000) / (@as(u64, self.sample_rate) * 2))
        else
            0;
        const time_per_word: u32 = if (word_count > 0) (audio_ms * 10_000) / @as(u32, @intCast(word_count)) else 0;

        for (0..word_count) |i| {
            const w_ptr: [*:0]const u16 = @ptrCast(u16_base + u16_cursor);
            u16_cursor += writeUtf16z(u16_base + u16_cursor, words[i]);

            elems_out[i] = .{
                .ulAudioTimeOffset = time_per_word * @as(u32, @intCast(i)),
                .ulAudioSizeTime = time_per_word,
                .ulAudioStreamOffset = bytes_per_word * @as(u32, @intCast(i)),
                .ulAudioSizeBytes = bytes_per_word,
                .ulRetainedStreamOffset = bytes_per_word * @as(u32, @intCast(i)),
                .ulRetainedSizeBytes = bytes_per_word,
                .pszDisplayText = w_ptr,
                .pszLexicalForm = w_ptr,
                .pszPronunciation = null,
                .bDisplayAttributes = if (i + 1 < word_count) 0x02 else 0x00,
                .RequiredConfidence = types.SP_NORMAL_CONFIDENCE,
                .ActualConfidence = tier,
                .Reserved = 0,
                .SREngineConfidence = self.confidence,
            };
        }

        phrase_out.* = .{
            .cbSize = @sizeOf(SPPHRASE),
            .LangID = 0x0409,
            .wHomophoneGroupId = 0,
            .ullGrammarID = self.grammar_id,
            .ftStartTime = 0,
            .ullAudioStreamPosition = 0,
            .ulAudioSizeBytes = self.audio_size_bytes,
            .ulRetainedSizeBytes = self.audio_size_bytes,
            .ulAudioSizeTime = audio_ms * 10_000,
            .Rule = .{
                .pszName = rule_name_ptr,
                .ulId = self.rule_id,
                .ulFirstElement = 0,
                .ulCountOfElements = @intCast(word_count),
                .pNextSibling = null,
                .pFirstChild = null,
                .SREngineConfidence = self.confidence,
                .Confidence = tier,
            },
            .pProperties = null,
            .pElements = if (word_count > 0) elems_out else null,
            .cReplacements = 0,
            .pReplacements = null,
            .SREngineID = abi.CLSID.SpInprocRecognizer,
            .ulSREnginePrivateDataSize = 0,
            .pSREnginePrivateData = null,
        };

        pp_phrase.* = phrase_out;
        return HResult.S_OK;
    }

    fn getSerializedPhrase(_: *anyopaque, pp_serialized: *?*anyopaque) callconv(win_cc) i32 {
        pp_serialized.* = null;
        return HResult.E_NOTIMPL;
    }

    fn getText(
        raw: *anyopaque,
        ul_start: u32,
        ul_count: u32,
        _: abi.DllBool,
        ppsz_co_mem_text: *?[*:0]u16,
        pb_display_attributes: ?*u8,
    ) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        ppsz_co_mem_text.* = null;
        if (pb_display_attributes) |pb| pb.* = 0x02;

        const text = self.phraseSlice();
        if (ul_start == types.SP_GETWHOLEPHRASE or (ul_start == 0 and ul_count == types.SP_GETWHOLEPHRASE)) {
            ppsz_co_mem_text.* = winmm_audio.coTaskMemAllocUtf16z(text) orelse return HResult.E_OUTOFMEMORY;
            return HResult.S_OK;
        }

        const allocator = types.comAllocator();
        var joined: std.ArrayList(u8) = .empty;
        defer joined.deinit(allocator);

        var tok_it = std.mem.tokenizeAny(u8, text, " \t\r\n");
        var idx: u32 = 0;
        var taken: u32 = 0;
        while (tok_it.next()) |w| {
            if (idx >= ul_start) {
                if (ul_count != types.SP_GETWHOLEPHRASE and taken >= ul_count) break;
                if (taken > 0) joined.append(allocator, ' ') catch return HResult.E_OUTOFMEMORY;
                joined.appendSlice(allocator, w) catch return HResult.E_OUTOFMEMORY;
                taken += 1;
            }
            idx += 1;
        }

        ppsz_co_mem_text.* = winmm_audio.coTaskMemAllocUtf16z(joined.items) orelse return HResult.E_OUTOFMEMORY;
        return HResult.S_OK;
    }

    fn discard(_: *anyopaque, _: u32) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn getResultTimes(raw: *anyopaque, p_times: *SPRECORESULTTIMES) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        const len_100ns: u64 = if (self.sample_rate > 0)
            (@as(u64, self.audio_size_bytes) * 10_000_000) / (@as(u64, self.sample_rate) * 2)
        else
            0;
        p_times.* = .{
            .ftStreamTime = .{},
            .ullLength = len_100ns,
            .dwTickCount = 0,
            .ullStart = 0,
        };
        return HResult.S_OK;
    }

    fn getAlternates(_: *anyopaque, _: u32, _: u32, _: u32, _: [*]?*anyopaque, pc_ret: *u32) callconv(win_cc) i32 {
        pc_ret.* = 0;
        return HResult.S_OK;
    }

    fn getAudio(_: *anyopaque, _: u32, _: u32, pp_stream: *?*anyopaque) callconv(win_cc) i32 {
        pp_stream.* = null;
        return HResult.E_NOTIMPL;
    }

    fn speakAudio(_: *anyopaque, _: u32, _: u32, _: u32, pul_stream: ?*u32) callconv(win_cc) i32 {
        if (pul_stream) |ps| ps.* = 0;
        return HResult.E_NOTIMPL;
    }

    fn serialize(_: *anyopaque, pp_result: *?*anyopaque) callconv(win_cc) i32 {
        pp_result.* = null;
        return HResult.E_NOTIMPL;
    }

    fn scaleAudio(_: *anyopaque, _: *const abi.Guid, _: ?*const types.WAVEFORMATEX) callconv(win_cc) i32 {
        return HResult.E_NOTIMPL;
    }

    fn getRecoContext(raw: *anyopaque, pp_ctx: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        if (self.parent_ctx) |ctx| {
            _ = ctx.lpVtbl.AddRef(ctx);
            pp_ctx.* = ctx;
            return HResult.S_OK;
        }
        pp_ctx.* = null;
        return HResult.E_FAIL;
    }
};

pub const reco_result_vtbl = ISpRecoResultVtbl{
    .QueryInterface = &SpRecoResult.queryInterface,
    .AddRef = &SpRecoResult.addRef,
    .Release = &SpRecoResult.release,
    .GetPhrase = &SpRecoResult.getPhrase,
    .GetSerializedPhrase = &SpRecoResult.getSerializedPhrase,
    .GetText = &SpRecoResult.getText,
    .Discard = &SpRecoResult.discard,
    .GetResultTimes = &SpRecoResult.getResultTimes,
    .GetAlternates = &SpRecoResult.getAlternates,
    .GetAudio = &SpRecoResult.getAudio,
    .SpeakAudio = &SpRecoResult.speakAudio,
    .Serialize = &SpRecoResult.serialize,
    .ScaleAudio = &SpRecoResult.scaleAudio,
    .GetRecoContext = &SpRecoResult.getRecoContext,
};

// ---------------------------------------------------------------------------
// Unit tests
// ---------------------------------------------------------------------------

test "SpRecoResult implements ISpPhrase & ISpRecoResult GetText and single-block GetPhrase" {
    const allocator = std.testing.allocator;
    const res = SpRecoResult.create(77, 5, "TacticalCmd", "open cargo bay", 0.88, 32000, 16000, null) orelse
        return error.OutOfMemory;
    defer _ = res.lpVtbl.Release(res);

    // QueryInterface for ISpPhrase and ISpRecoResult
    var raw_phrase: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, res.lpVtbl.QueryInterface(res, &abi.IID.ISpPhrase, &raw_phrase));
    const iphrase: *ISpPhrase = @ptrCast(@alignCast(raw_phrase.?));
    defer _ = iphrase.lpVtbl.Release(iphrase);

    // Whole phrase GetText
    var wtext: ?[*:0]u16 = null;
    try std.testing.expectEqual(
        HResult.S_OK,
        iphrase.lpVtbl.GetText(iphrase, types.SP_GETWHOLEPHRASE, types.SP_GETWHOLEPHRASE, abi.DLL_TRUE, &wtext, null),
    );
    defer winmm_audio.coTaskMemFree(wtext);

    const full_utf8 = try types.utf16zToUtf8Alloc(allocator, wtext);
    defer allocator.free(full_utf8);
    try std.testing.expectEqualStrings("open cargo bay", full_utf8);

    // Sub-range GetText (words 1..2 -> "cargo bay")
    var wsub: ?[*:0]u16 = null;
    try std.testing.expectEqual(HResult.S_OK, res.lpVtbl.GetText(res, 1, 2, abi.DLL_TRUE, &wsub, null));
    defer winmm_audio.coTaskMemFree(wsub);
    const sub_utf8 = try types.utf16zToUtf8Alloc(allocator, wsub);
    defer allocator.free(sub_utf8);
    try std.testing.expectEqualStrings("cargo bay", sub_utf8);

    // GetPhrase packs SPPHRASE + SPPHRASEELEMENT[3] + strings into one CoTaskMemFree block
    var p_phrase: ?*SPPHRASE = null;
    try std.testing.expectEqual(HResult.S_OK, res.lpVtbl.GetPhrase(res, &p_phrase));
    const ph = p_phrase.?;
    defer winmm_audio.coTaskMemFree(ph);

    try std.testing.expectEqual(@as(u32, @sizeOf(SPPHRASE)), ph.cbSize);
    try std.testing.expectEqual(@as(u64, 77), ph.ullGrammarID);
    try std.testing.expectEqual(@as(u32, 5), ph.Rule.ulId);
    try std.testing.expectEqual(@as(u32, 0), ph.Rule.ulFirstElement);
    try std.testing.expectEqual(@as(u32, 3), ph.Rule.ulCountOfElements);
    try std.testing.expectEqual(types.SP_HIGH_CONFIDENCE, ph.Rule.Confidence);
    try std.testing.expectApproxEqAbs(@as(f32, 0.88), ph.Rule.SREngineConfidence, 1e-5);

    const rname_utf8 = try types.utf16zToUtf8Alloc(allocator, ph.Rule.pszName);
    defer allocator.free(rname_utf8);
    try std.testing.expectEqualStrings("TacticalCmd", rname_utf8);

    const elems = ph.pElements.?;
    const w0 = try types.utf16zToUtf8Alloc(allocator, elems[0].pszDisplayText);
    defer allocator.free(w0);
    const w1 = try types.utf16zToUtf8Alloc(allocator, elems[1].pszDisplayText);
    defer allocator.free(w1);
    const w2 = try types.utf16zToUtf8Alloc(allocator, elems[2].pszLexicalForm);
    defer allocator.free(w2);
    try std.testing.expectEqualStrings("open", w0);
    try std.testing.expectEqualStrings("cargo", w1);
    try std.testing.expectEqualStrings("bay", w2);

    var times = SPRECORESULTTIMES{};
    try std.testing.expectEqual(HResult.S_OK, res.lpVtbl.GetResultTimes(res, &times));
    try std.testing.expectEqual(@as(u64, 10_000_000), times.ullLength); // 32000 bytes @ 16kHz 16-bit = 1.0s
}
