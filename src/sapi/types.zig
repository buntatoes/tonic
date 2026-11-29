// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Documented public Windows SAPI 5 binary data structures, enumerations,
// speaking flags, and UTF-16 conversion utilities.

const std = @import("std");
const abi = @import("../com/abi.zig");

/// Global live COM object and class factory lock counters for DllCanUnloadNow.
pub var g_object_count: std.atomic.Value(u32) = std.atomic.Value(u32).init(0);
pub var g_lock_count: std.atomic.Value(u32) = std.atomic.Value(u32).init(0);

pub inline fn objectCreated() void {
    _ = g_object_count.fetchAdd(1, .monotonic);
}

pub inline fn objectDestroyed() void {
    _ = g_object_count.fetchSub(1, .release);
}

pub inline fn canUnloadNow() bool {
    return g_object_count.load(.acquire) == 0 and g_lock_count.load(.acquire) == 0;
}

/// Allocator used for COM objects across native Linux and freestanding Windows PE DLLs.
pub fn comAllocator() std.mem.Allocator {
    return std.heap.page_allocator;
}

/// SAPI 5 SPEAKFLAGS bitmask constants.
pub const SpeakFlags = struct {
    pub const SPF_DEFAULT: u32 = 0;
    pub const SPF_ASYNC: u32 = 1 << 0;
    pub const SPF_PURGEBEFORESPEAK: u32 = 1 << 1;
    pub const SPF_IS_FILENAME: u32 = 1 << 2;
    pub const SPF_IS_XML: u32 = 1 << 3;
    pub const SPF_IS_NOT_XML: u32 = 1 << 4;
    pub const SPF_PERSIST_XML: u32 = 1 << 5;
    pub const SPF_NLP_SPEAK_PUNC: u32 = 1 << 6;
    pub const SPF_PARSE_SAPI: u32 = 1 << 7;
    pub const SPF_PARSE_SSML: u32 = 1 << 8;
};

/// SAPI 5 voice run state constants (SPRUNSTATE).
pub const SpRunState = struct {
    pub const SPRS_DONE: u32 = 1 << 0;
    pub const SPRS_IS_SPEAKING: u32 = 1 << 1;
};

/// SAPI 5 voice priority (SPVPRIORITY).
pub const SPVPRIORITY = enum(i32) {
    SPVPRI_NORMAL = 0,
    SPVPRI_ALERT = 1,
    SPVPRI_OVER = 2,
};

/// SAPI 5 event enum (SPEVENTENUM).
pub const SPEVENTENUM = enum(u16) {
    SPEI_UNDEFINED = 0,
    SPEI_START_INPUT_STREAM = 1,
    SPEI_END_INPUT_STREAM = 2,
    SPEI_VOICE_CHANGE = 3,
    SPEI_TTS_BOOKMARK = 4,
    SPEI_WORD_BOUNDARY = 5,
    SPEI_PHONEME = 6,
    SPEI_SENTENCE_BOUNDARY = 7,
    SPEI_VISEME = 8,
    SPEI_TTS_AUDIO_LEVEL = 9,
    SPEI_SOUND_START = 34,
    SPEI_SOUND_END = 35,
    SPEI_PHRASE_START = 36,
    SPEI_RECOGNITION = 38,
    SPEI_HYPOTHESIS = 39,
    SPEI_FALSE_RECOGNITION = 43,
};

/// SAPI 5 recognizer state (SPRECOSTATE).
pub const SPRECOSTATE = enum(i32) {
    SPRST_INACTIVE = 0,
    SPRST_ACTIVE = 1,
    SPRST_ACTIVE_ALWAYS = 2,
    SPRST_INACTIVE_WITH_PURGE = 3,
    SPRST_NUM_STATES = 4,
};

/// SAPI 5 grammar state (SPGRAMMARSTATE).
pub const SPGRAMMARSTATE = enum(i32) {
    SPGS_ENABLED = 0,
    SPGS_DISABLED = 1,
    SPGS_EXCLUSIVE = 3,
};

/// SAPI 5 rule state (SPRULESTATE).
pub const SPRULESTATE = enum(i32) {
    SPRS_INACTIVE = 0,
    SPRS_ACTIVE = 1,
    SPRS_ACTIVE_WITH_AUTO_PAUSE = 3,
    SPRS_ACTIVE_USER_DELIMITED = 4,
};

/// SAPI 5 reco context state (SPCONTEXTSTATE).
pub const SPCONTEXTSTATE = enum(i32) {
    SPCS_DISABLED = 0,
    SPCS_ENABLED = 1,
};

/// SAPI 5 SPEVENTLPARAMTYPE constants.
pub const SpEventParamType = struct {
    pub const SPET_LPARAM_IS_UNDEFINED: u16 = 0;
    pub const SPET_LPARAM_IS_TOKEN: u16 = 1;
    pub const SPET_LPARAM_IS_OBJECT: u16 = 2;
    pub const SPET_LPARAM_IS_POINTER: u16 = 3;
    pub const SPET_LPARAM_IS_STRING: u16 = 4;
};

/// SAPI 5 phrase / confidence constants.
pub const SP_GETWHOLEPHRASE: u32 = 0xFFFF_FFFF;
pub const SP_LOW_CONFIDENCE: i8 = -1;
pub const SP_NORMAL_CONFIDENCE: i8 = 0;
pub const SP_HIGH_CONFIDENCE: i8 = 1;

/// SAPI 5 SPEVENT structure.
pub const SPEVENT = extern struct {
    eEventId: u16 = 0,
    elParamType: u16 = 0,
    ulStreamNum: u32 = 0,
    ullAudioStreamOffset: u64 = 0,
    wParam: usize = 0,
    lParam: isize = 0,
};

/// SAPI 5 SPEVENTSOURCEINFO structure.
pub const SPEVENTSOURCEINFO = extern struct {
    ullEventInterest: u64 = 0,
    ullQueuedInterest: u64 = 0,
    ulCount: u32 = 0,
};

/// SAPI 5 SPVOICESTATUS structure.
pub const SPVOICESTATUS = extern struct {
    ulCurrentStream: u32 = 0,
    ulLastStreamQueued: u32 = 0,
    hrLastResult: i32 = abi.HResult.S_OK,
    dwRunningState: u32 = SpRunState.SPRS_DONE,
    ulInputWordPos: u32 = 0,
    ulInputWordLen: u32 = 0,
    ulInputSentPos: u32 = 0,
    ulInputSentLen: u32 = 0,
    lBookmarkId: i32 = 0,
    PhonemeId: u16 = 0,
    VisemeId: u16 = 0,
    dwReserved1: u32 = 0,
    dwReserved2: u32 = 0,
};

/// SAPI 5 SPRECOGNIZERSTATUS structure.
pub const SPRECOGNIZERSTATUS = extern struct {
    AudioStatus: SPAUDIOSTATUS = .{},
    ullRecognitionStreamPos: u64 = 0,
    ulStreamNumber: u32 = 0,
    ulNumActive: u32 = 0,
    clsidEngine: abi.Guid = abi.CLSID.SpInprocRecognizer,
    cLangIDs: u32 = 1,
    aLangID: [20]u16 = .{ 0x0409, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 },
    ullRecognitionStreamTime: u64 = 0,
};

pub const SPAUDIOSTATUS = extern struct {
    cbFreeBuffSpace: i32 = 0,
    cbNonBlockingIO: u32 = 0,
    State: i32 = 0,
    CurSeekPos: u64 = 0,
    CurDevicePos: u64 = 0,
    dwAudioLevel: u32 = 0,
    dwReserved2: u32 = 0,
};

/// SAPI 5 SPRECOCONTEXTSTATUS structure.
pub const SPRECOCONTEXTSTATUS = extern struct {
    eInterference: i32 = 0,
    szRequestTypeOfUI: [255]u16 = @splat(0),
    dwReserved1: u32 = 0,
    dwReserved2: u32 = 0,
};

/// Minimal COM ISequentialStream / IStream vtable prefix for reading/writing audio streams.
pub const ISequentialStreamVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(abi.win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(abi.win_cc) u32,
    Release: *const fn (*anyopaque) callconv(abi.win_cc) u32,
    Read: *const fn (*anyopaque, *anyopaque, u32, ?*u32) callconv(abi.win_cc) i32,
    Write: *const fn (*anyopaque, *const anyopaque, u32, ?*u32) callconv(abi.win_cc) i32,
};

pub const ISequentialStream = extern struct {
    lpVtbl: *const ISequentialStreamVtbl,
};

/// Standard WAVEFORMATEX header for PCM streams.
pub const WAVEFORMATEX = extern struct {
    wFormatTag: u16 = 1, // WAVE_FORMAT_PCM
    nChannels: u16 = 1,
    nSamplesPerSec: u32 = 22050,
    nAvgBytesPerSec: u32 = 44100,
    nBlockAlign: u16 = 2,
    wBitsPerSample: u16 = 16,
    cbSize: u16 = 0,
};

/// Converts a null-terminated UTF-16LE Windows string into owned UTF-8.
pub fn utf16zToUtf8Alloc(allocator: std.mem.Allocator, wstr: ?[*:0]const u16) ![]u8 {
    const ptr = wstr orelse return allocator.alloc(u8, 0);
    const slice = std.mem.span(ptr);
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    var it = std.unicode.Utf16LeIterator.init(slice);
    while (try it.nextCodepoint()) |cp| {
        var buf: [4]u8 = undefined;
        const n = std.unicode.utf8Encode(cp, &buf) catch continue;
        try out.appendSlice(allocator, buf[0..n]);
    }
    return out.toOwnedSlice(allocator);
}

/// Allocates a null-terminated UTF-16LE string from ASCII/UTF-8 text.
pub fn utf8ToUtf16zAlloc(allocator: std.mem.Allocator, text: []const u8) ![:0]u16 {
    var out: std.ArrayList(u16) = .empty;
    errdefer out.deinit(allocator);

    var view = std.unicode.Utf8View.initUnchecked(text);
    var it = view.iterator();
    while (it.nextCodepoint()) |cp| {
        if (cp <= 0xFFFF) {
            try out.append(allocator, @intCast(cp));
        } else {
            const adj = cp - 0x10000;
            try out.append(allocator, @intCast(0xD800 + (adj >> 10)));
            try out.append(allocator, @intCast(0xDC00 + (adj & 0x3FF)));
        }
    }
    return out.toOwnedSliceSentinel(allocator, 0);
}

/// Strips simple SAPI/SSML XML tags when SPF_IS_XML is supplied.
pub fn stripSimpleXmlAlloc(allocator: std.mem.Allocator, input: []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    var in_tag = false;
    for (input) |c| {
        if (c == '<') {
            in_tag = true;
            continue;
        }
        if (c == '>') {
            in_tag = false;
            try out.append(allocator, ' ');
            continue;
        }
        if (!in_tag) {
            try out.append(allocator, c);
        }
    }
    return out.toOwnedSlice(allocator);
}

test "UTF-16 round-trip and simple XML stripping" {
    const allocator = std.testing.allocator;
    const w = try utf8ToUtf16zAlloc(allocator, "Hello SAPI 5!");
    defer allocator.free(w);

    const back = try utf16zToUtf8Alloc(allocator, w.ptr);
    defer allocator.free(back);
    try std.testing.expectEqualStrings("Hello SAPI 5!", back);

    const stripped = try stripSimpleXmlAlloc(allocator, "<voice required=\"Language=409\">Ready <emph>now</emph></voice>");
    defer allocator.free(stripped);
    try std.testing.expect(std.mem.indexOf(u8, stripped, "Ready") != null);
    try std.testing.expect(std.mem.indexOf(u8, stripped, "now") != null);
    try std.testing.expect(std.mem.indexOf(u8, stripped, "<voice") == null);
}
