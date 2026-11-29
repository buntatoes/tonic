// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// From-scratch finite-grammar speech command recognizer (ASR).
// Registers voice-command phrases (as Windows SAPI ISpRecoGrammar does), builds
// acoustic MFCC reference templates via Tonic's formant synthesizer or user PCM,
// applies energy-based Voice Activity Detection (VAD), and scores incoming
// 16kHz/22kHz PCM via Sakoe-Chiba banded Dynamic Time Warping (DTW).

const std = @import("std");
const mfcc = @import("mfcc.zig");
const synth = @import("../tts/synth.zig");

pub const PhraseRule = struct {
    rule_id: u32,
    phrase: []u8,
    active: bool = true,
    template: []mfcc.MfccFrame,
};

pub const RecognitionResult = struct {
    matched: bool = false,
    rule_id: u32 = 0,
    phrase: []const u8 = "",
    confidence: f32 = 0.0,
    dtw_distance: f32 = std.math.inf(f32),
};

/// Finite-grammar command recognizer matching SAPI 5 grammar-driven command workloads.
pub const GrammarRecognizer = struct {
    allocator: std.mem.Allocator,
    rules: std.ArrayList(PhraseRule) = .empty,
    next_rule_id: u32 = 1,

    pub fn init(allocator: std.mem.Allocator) GrammarRecognizer {
        return .{ .allocator = allocator };
    }

    pub fn deinit(self: *GrammarRecognizer) void {
        for (self.rules.items) |r| {
            self.allocator.free(r.phrase);
            self.allocator.free(r.template);
        }
        self.rules.deinit(self.allocator);
    }

    /// Registers a grammar phrase rule using Tonic's built-in synthesizer to generate
    /// a reference MFCC acoustic template.
    pub fn addPhrase(self: *GrammarRecognizer, phrase: []const u8) !u32 {
        const pcm_f32 = try synth.synthesizeF32(self.allocator, phrase, .{ .rate = 0, .volume = 100 });
        defer self.allocator.free(pcm_f32);
        return self.addPhraseWithTemplateF32(phrase, pcm_f32, synth.SAMPLE_RATE);
    }

    /// Registers a grammar phrase rule with a caller-supplied PCM acoustic template.
    pub fn addPhraseWithTemplateF32(
        self: *GrammarRecognizer,
        phrase: []const u8,
        template_pcm: []const f32,
        sample_rate: u32,
    ) !u32 {
        const trimmed = trimSilenceVad(template_pcm, sample_rate);
        const frames = try mfcc.extractMfcc(self.allocator, trimmed, sample_rate);
        errdefer self.allocator.free(frames);

        const owned_phrase = try self.allocator.dupe(u8, phrase);
        errdefer self.allocator.free(owned_phrase);

        const id = self.next_rule_id;
        self.next_rule_id += 1;

        try self.rules.append(self.allocator, .{
            .rule_id = id,
            .phrase = owned_phrase,
            .active = true,
            .template = frames,
        });
        return id;
    }

    pub fn setRuleActive(self: *GrammarRecognizer, rule_id: u32, active: bool) bool {
        for (self.rules.items) |*r| {
            if (r.rule_id == rule_id) {
                r.active = active;
                return true;
            }
        }
        return false;
    }

    pub fn clear(self: *GrammarRecognizer) void {
        for (self.rules.items) |r| {
            self.allocator.free(r.phrase);
            self.allocator.free(r.template);
        }
        self.rules.clearRetainingCapacity();
    }

    /// Recognizes the best matching active grammar rule from 16-bit PCM audio.
    pub fn recognizePcm16(
        self: *const GrammarRecognizer,
        pcm: []const i16,
        sample_rate: u32,
    ) !RecognitionResult {
        const f32_buf = try self.allocator.alloc(f32, pcm.len);
        defer self.allocator.free(f32_buf);
        for (pcm, 0..) |s, idx| {
            f32_buf[idx] = @as(f32, @floatFromInt(s)) / 32768.0;
        }
        return self.recognizeF32(f32_buf, sample_rate);
    }

    /// Recognizes the best matching active grammar rule from f32 PCM audio via VAD + banded DTW.
    pub fn recognizeF32(
        self: *const GrammarRecognizer,
        samples: []const f32,
        sample_rate: u32,
    ) !RecognitionResult {
        const active_speech = trimSilenceVad(samples, sample_rate);
        if (active_speech.len == 0) return .{};

        const query_frames = try mfcc.extractMfcc(self.allocator, active_speech, sample_rate);
        defer self.allocator.free(query_frames);
        if (query_frames.len == 0) return .{};

        var best_idx: ?usize = null;
        var best_dist: f32 = std.math.inf(f32);
        var second_dist: f32 = std.math.inf(f32);

        for (self.rules.items, 0..) |rule, idx| {
            if (!rule.active or rule.template.len == 0) continue;
            const dist = try bandedDtwDistance(self.allocator, query_frames, rule.template);
            if (dist < best_dist) {
                second_dist = best_dist;
                best_dist = dist;
                best_idx = idx;
            } else if (dist < second_dist) {
                second_dist = dist;
            }
        }

        const idx = best_idx orelse return .{};
        const rule = self.rules.items[idx];

        // Map normalized DTW distance + margin against runner-up into confidence [0.0, 1.0].
        const base_conf = @exp(-best_dist / 14.0);
        const margin_boost: f32 = if (std.math.isFinite(second_dist) and second_dist > best_dist)
            std.math.clamp((second_dist - best_dist) / (second_dist + 1e-4), 0.0, 0.25)
        else
            0.0;
        const confidence = std.math.clamp(base_conf * 0.85 + margin_boost + (if (best_dist < 1e-3) @as(f32, 0.15) else 0.0), 0.0, 1.0);

        return .{
            .matched = true,
            .rule_id = rule.rule_id,
            .phrase = rule.phrase,
            .confidence = confidence,
            .dtw_distance = best_dist,
        };
    }
};

/// Simple short-term energy Voice Activity Detector trimming leading and trailing silence.
pub fn trimSilenceVad(samples: []const f32, sample_rate: u32) []const f32 {
    if (samples.len == 0 or sample_rate == 0) return samples[0..0];

    const frame_len: usize = @max(1, sample_rate / 100); // 10 ms blocks
    const num_blocks = samples.len / frame_len;
    if (num_blocks == 0) return samples;

    // Find peak RMS across blocks to establish an adaptive noise gate.
    var peak_rms: f32 = 0.0;
    for (0..num_blocks) |b| {
        const rms = blockRms(samples[b * frame_len .. (b + 1) * frame_len]);
        if (rms > peak_rms) peak_rms = rms;
    }

    // Pure silence guard.
    if (peak_rms < 0.005) return samples[0..0];

    const threshold = @max(0.008, peak_rms * 0.12);
    var first_active: ?usize = null;
    var last_active: usize = 0;

    for (0..num_blocks) |b| {
        const rms = blockRms(samples[b * frame_len .. (b + 1) * frame_len]);
        if (rms >= threshold) {
            if (first_active == null) first_active = b;
            last_active = b;
        }
    }

    const start_b = first_active orelse return samples[0..0];
    const pad_start = if (start_b >= 2) start_b - 2 else 0;
    const pad_end = @min(num_blocks, last_active + 3);
    const start_idx = pad_start * frame_len;
    const end_idx = @min(samples.len, pad_end * frame_len);
    return samples[start_idx..end_idx];
}

fn blockRms(block: []const f32) f32 {
    if (block.len == 0) return 0.0;
    var sum_sq: f32 = 0.0;
    for (block) |v| sum_sq += v * v;
    return @sqrt(sum_sq / @as(f32, @floatFromInt(block.len)));
}

/// Euclidean distance over MFCC dimensions C1..C12 (omits C0 energy for gain invariance).
fn frameDistance(a: mfcc.MfccFrame, b: mfcc.MfccFrame) f32 {
    var acc: f32 = 0.0;
    for (1..mfcc.NUM_MFCC) |c| {
        const d = a[c] - b[c];
        acc += d * d;
    }
    return @sqrt(acc);
}

/// Sakoe-Chiba banded Dynamic Time Warping distance normalized by path length (n + m).
pub fn bandedDtwDistance(
    allocator: std.mem.Allocator,
    a: []const mfcc.MfccFrame,
    b: []const mfcc.MfccFrame,
) !f32 {
    const n = a.len;
    const m = b.len;
    if (n == 0 or m == 0) return std.math.inf(f32);

    const diff_len: usize = if (n > m) n - m else m - n;
    const band: usize = @max(diff_len + 4, @max(n, m) / 3);
    const inf = std.math.inf(f32);

    var prev = try allocator.alloc(f32, m + 1);
    defer allocator.free(prev);
    var curr = try allocator.alloc(f32, m + 1);
    defer allocator.free(curr);

    @memset(prev, inf);
    prev[0] = 0.0;

    for (1..n + 1) |i| {
        @memset(curr, inf);
        const j_center = (i * m) / n;
        const j_min: usize = if (j_center > band) j_center - band else 1;
        const j_max: usize = @min(m, j_center + band);

        for (j_min..j_max + 1) |j| {
            const cost = frameDistance(a[i - 1], b[j - 1]);
            const best_prev = @min(prev[j], @min(curr[j - 1], prev[j - 1]));
            curr[j] = cost + best_prev;
        }

        const tmp = prev;
        prev = curr;
        curr = tmp;
    }

    return prev[m] / @as(f32, @floatFromInt(n + m));
}

test "GrammarRecognizer matches synthesized commands accurately across speed variations" {
    const allocator = std.testing.allocator;

    var reco = GrammarRecognizer.init(allocator);
    defer reco.deinit();

    const id_fire = try reco.addPhrase("fire missile");
    const id_open = try reco.addPhrase("open cargo bay");
    const id_shield = try reco.addPhrase("raise shields");
    _ = id_fire;
    _ = id_shield;

    // Synthesize slightly faster version of "open cargo bay" with leading/trailing silence.
    const raw = try synth.synthesizeF32(allocator, "open cargo bay", .{ .rate = 2, .volume = 85 });
    defer allocator.free(raw);

    const padded = try allocator.alloc(f32, raw.len + 4410);
    defer allocator.free(padded);
    @memset(padded, 0.0);
    @memcpy(padded[2205 .. 2205 + raw.len], raw);

    const res = try reco.recognizeF32(padded, synth.SAMPLE_RATE);
    try std.testing.expect(res.matched);
    try std.testing.expectEqual(id_open, res.rule_id);
    try std.testing.expectEqualStrings("open cargo bay", res.phrase);
    try std.testing.expect(res.confidence > 0.5);
    try std.testing.expect(res.confidence <= 1.0);
}

test "VAD returns empty slice on pure silence" {
    var silence: [4000]f32 = @splat(0.0);
    const trimmed = trimSilenceVad(&silence, 16000);
    try std.testing.expectEqual(@as(usize, 0), trimmed.len);
}
