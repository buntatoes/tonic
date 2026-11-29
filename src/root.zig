// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Tonic — From-scratch Apache-2.0 speech synthesis (TTS), finite-grammar speech
// recognition (ASR), and Windows SAPI 5 (sapi.dll) frontend in pure Zig.

const std = @import("std");
const builtin = @import("builtin");

pub const com = @import("com/abi.zig");
pub const tts = struct {
    pub const phonemes = @import("tts/phonemes.zig");
    pub const synth = @import("tts/synth.zig");
    pub const ssml = @import("tts/ssml.zig");
};
pub const asr = struct {
    pub const mfcc = @import("asr/mfcc.zig");
    pub const srgs = @import("asr/srgs.zig");
    pub const grammar = @import("asr/grammar.zig");
};
pub const host = @import("host/bridge.zig");
pub const sapi = @import("sapi/root.zig");
pub const game_fixes = @import("game_fixes.zig");

pub const VERSION = "0.1.0-dev";
pub const VERSION_Z: [*:0]const u8 = "0.1.0-dev";

// ---------------------------------------------------------------------------
// Native C ABI exports for libtonic.so consumers (e.g. Vodka / Pisco host integration)
// ---------------------------------------------------------------------------

pub export fn tonic_version() callconv(.c) [*:0]const u8 {
    return VERSION_Z;
}

pub export fn tonic_sample_rate() callconv(.c) u32 {
    return tts.synth.SAMPLE_RATE;
}

/// Synthesizes UTF-8 text into a newly allocated 16-bit mono PCM buffer at 22050 Hz.
/// Caller frees the buffer using `tonic_free_pcm16(ptr, count)`.
pub export fn tonic_synthesize_pcm16(
    text_ptr: ?[*:0]const u8,
    rate: i32,
    volume: u16,
    out_samples: ?*?[*]i16,
    out_count: ?*usize,
) callconv(.c) i32 {
    const out_s = out_samples orelse return -1;
    const out_c = out_count orelse return -1;
    out_s.* = null;
    out_c.* = 0;

    const ptr = text_ptr orelse return -1;
    const text = std.mem.span(ptr);
    const allocator = std.heap.page_allocator;

    const pcm = tts.synth.synthesizePcm16(allocator, text, .{
        .rate = rate,
        .volume = volume,
    }) catch return -2;

    if (pcm.len == 0) {
        allocator.free(pcm);
        return 0;
    }

    out_s.* = pcm.ptr;
    out_c.* = pcm.len;
    return 0;
}

pub export fn tonic_free_pcm16(ptr: ?[*]i16, count: usize) callconv(.c) void {
    const p = ptr orelse return;
    if (count == 0) return;
    std.heap.page_allocator.free(p[0..count]);
}

test "Tonic core modules and C ABI round-trip" {
    _ = com;
    _ = tts.phonemes;
    _ = tts.synth;
    _ = tts.ssml;
    _ = asr.mfcc;
    _ = asr.srgs;
    _ = asr.grammar;
    _ = host;
    _ = sapi;
    std.testing.refAllDecls(game_fixes);

    try std.testing.expectEqualStrings(VERSION, std.mem.span(tonic_version()));
    try std.testing.expectEqual(@as(u32, 22050), tonic_sample_rate());

    var samples: ?[*]i16 = null;
    var count: usize = 0;
    try std.testing.expectEqual(@as(i32, 0), tonic_synthesize_pcm16("Hello Tonic", 0, 100, &samples, &count));
    try std.testing.expect(samples != null);
    try std.testing.expect(count > 2000);
    tonic_free_pcm16(samples, count);
    _ = builtin;
}
