// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// From-scratch finite-grammar speech command recognizer (ASR).
// Registers voice-command phrases (as Windows SAPI ISpRecoGrammar does), builds
// multi-rate 26-dim CMVN + Delta MFCC acoustic reference templates via Tonic's
// formant synthesizer or user PCM, applies adaptive noise-floor Voice Activity
// Detection (VAD), and scores incoming PCM via Sakoe-Chiba banded DTW.

const std = @import("std");
const mfcc = @import("mfcc.zig");
const srgs = @import("srgs.zig");
const synth = @import("../tts/synth.zig");

pub const PhraseRule = struct {
    rule_id: u32,
    phrase: []u8,
    rule_name: []u8,
    active: bool = true,
    templates: [][]mfcc.FeatureFrame,
};

pub const RecognitionResult = struct {
    matched: bool = false,
    rule_id: u32 = 0,
    rule_name: []const u8 = "Command",
    phrase: []const u8 = "",
    confidence: f32 = 0.0,
    dtw_distance: f32 = std.math.inf(f32),
};

/// SAPI speaking rates corresponding to ~0.83x, 1.0x, and ~1.21x duration variation.
const MULTI_RATE_TEMPLATES = [_]i32{ -2, 0, 2 };

/// Finite-grammar command recognizer matching SAPI 5 grammar-driven command workloads.
pub const GrammarRecognizer = struct {
    allocator: std.mem.Allocator,
    rules: std.ArrayList(PhraseRule) = .empty,
    next_rule_id: u32 = 1,

    pub fn init(allocator: std.mem.Allocator) GrammarRecognizer {
        return .{ .allocator = allocator };
    }

    pub fn deinit(self: *GrammarRecognizer) void {
        self.clear();
        self.rules.deinit(self.allocator);
    }

    fn freeTemplates(allocator: std.mem.Allocator, templates: [][]mfcc.FeatureFrame) void {
        for (templates) |t| allocator.free(t);
        allocator.free(templates);
    }

    /// Registers a grammar phrase rule using Tonic's built-in synthesizer to generate
    /// multi-rate (0.83x, 1.0x, 1.21x) 26-dim CMVN + Delta MFCC acoustic templates.
    pub fn addPhrase(self: *GrammarRecognizer, phrase: []const u8) !u32 {
        return self.addPhraseWithName(phrase, "Command");
    }

    /// Registers a named grammar phrase rule with multi-rate synthetic acoustic templates.
    pub fn addPhraseWithName(self: *GrammarRecognizer, phrase: []const u8, rule_name: []const u8) !u32 {
        var tmpls: std.ArrayList([]mfcc.FeatureFrame) = .empty;
        errdefer {
            for (tmpls.items) |t| self.allocator.free(t);
            tmpls.deinit(self.allocator);
        }

        for (MULTI_RATE_TEMPLATES) |rate_val| {
            const pcm_f32 = try synth.synthesizeF32(self.allocator, phrase, .{
                .rate = rate_val,
                .volume = 100,
            });
            defer self.allocator.free(pcm_f32);

            const trimmed = trimSilenceVad(pcm_f32, synth.SAMPLE_RATE);
            const feats = try mfcc.extractFeatures(self.allocator, trimmed, synth.SAMPLE_RATE);
            if (feats.len > 0) {
                try tmpls.append(self.allocator, feats);
            } else {
                self.allocator.free(feats);
            }
        }

        const owned_phrase = try self.allocator.dupe(u8, phrase);
        errdefer self.allocator.free(owned_phrase);
        const eff_name = if (rule_name.len > 0) rule_name else "Command";
        const owned_name = try self.allocator.dupe(u8, eff_name);
        errdefer self.allocator.free(owned_name);

        const owned_tmpls = try tmpls.toOwnedSlice(self.allocator);
        errdefer freeTemplates(self.allocator, owned_tmpls);

        const id = self.next_rule_id;
        self.next_rule_id += 1;

        try self.rules.append(self.allocator, .{
            .rule_id = id,
            .phrase = owned_phrase,
            .rule_name = owned_name,
            .active = true,
            .templates = owned_tmpls,
        });
        return id;
    }

    /// Registers a grammar phrase rule with a caller-supplied PCM acoustic template.
    pub fn addPhraseWithTemplateF32(
        self: *GrammarRecognizer,
        phrase: []const u8,
        template_pcm: []const f32,
        sample_rate: u32,
    ) !u32 {
        const trimmed = trimSilenceVad(template_pcm, sample_rate);
        const frames = try mfcc.extractFeatures(self.allocator, trimmed, sample_rate);
        errdefer self.allocator.free(frames);

        const tmpls = try self.allocator.alloc([]mfcc.FeatureFrame, 1);
        errdefer self.allocator.free(tmpls);
        tmpls[0] = frames;

        const owned_phrase = try self.allocator.dupe(u8, phrase);
        errdefer self.allocator.free(owned_phrase);
        const owned_name = try self.allocator.dupe(u8, "Command");
        errdefer self.allocator.free(owned_name);

        const id = self.next_rule_id;
        self.next_rule_id += 1;

        try self.rules.append(self.allocator, .{
            .rule_id = id,
            .phrase = owned_phrase,
            .rule_name = owned_name,
            .active = true,
            .templates = tmpls,
        });
        return id;
    }

    /// Parses W3C SRGS XML, Microsoft SAPI 5 XML, or plain phrase lists and registers
    /// all expanded phrases into this recognizer. Returns number of rules added.
    pub fn loadGrammar(self: *GrammarRecognizer, raw_bytes: []const u8, opts: srgs.ParseOptions) !usize {
        const expanded = try srgs.parseGrammar(self.allocator, raw_bytes, opts);
        defer srgs.freePhrases(self.allocator, expanded);

        var added: usize = 0;
        for (expanded) |entry| {
            _ = try self.addPhraseWithName(entry.text, entry.rule_name);
            added += 1;
        }
        return added;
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

    pub fn setRuleNameActive(self: *GrammarRecognizer, rule_name: []const u8, active: bool) usize {
        var updated: usize = 0;
        for (self.rules.items) |*r| {
            if (std.ascii.eqlIgnoreCase(r.rule_name, rule_name)) {
                r.active = active;
                updated += 1;
            }
        }
        return updated;
    }

    pub fn clear(self: *GrammarRecognizer) void {
        for (self.rules.items) |r| {
            self.allocator.free(r.phrase);
            self.allocator.free(r.rule_name);
            freeTemplates(self.allocator, r.templates);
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

    /// Recognizes the best matching active grammar rule from f32 PCM audio via
    /// adaptive noise-floor VAD + 26-dim CMVN/Delta banded DTW across multi-rate templates.
    pub fn recognizeF32(
        self: *const GrammarRecognizer,
        samples: []const f32,
        sample_rate: u32,
    ) !RecognitionResult {
        const active_speech = trimSilenceVad(samples, sample_rate);
        if (active_speech.len == 0) return .{};

        const query_frames = try mfcc.extractFeatures(self.allocator, active_speech, sample_rate);
        defer self.allocator.free(query_frames);
        if (query_frames.len == 0) return .{};

        var best_idx: ?usize = null;
        var best_dist: f32 = std.math.inf(f32);
        var second_dist: f32 = std.math.inf(f32);

        for (self.rules.items, 0..) |rule, idx| {
            if (!rule.active or rule.templates.len == 0) continue;

            var rule_best: f32 = std.math.inf(f32);
            for (rule.templates) |tmpl| {
                if (tmpl.len == 0) continue;
                const d = try bandedDtwFeatureDistance(self.allocator, query_frames, tmpl);
                if (d < rule_best) rule_best = d;
            }

            if (rule_best < best_dist) {
                second_dist = best_dist;
                best_dist = rule_best;
                best_idx = idx;
            } else if (rule_best < second_dist) {
                second_dist = rule_best;
            }
        }

        const idx = best_idx orelse return .{};
        if (!std.math.isFinite(best_dist)) return .{};
        const rule = self.rules.items[idx];

        // Map normalized 26-dim CMVN+Delta DTW distance + runner-up margin to confidence [0.0, 1.0].
        const base_conf = @exp(-best_dist / 3.4);
        const margin_boost: f32 = if (std.math.isFinite(second_dist) and second_dist > best_dist)
            std.math.clamp((second_dist - best_dist) / (second_dist + 1e-4) * 0.45, 0.0, 0.25)
        else
            0.0;
        const confidence = std.math.clamp(
            base_conf * 0.85 + margin_boost + (if (best_dist < 0.05) @as(f32, 0.15) else 0.0),
            0.0,
            1.0,
        );

        return .{
            .matched = true,
            .rule_id = rule.rule_id,
            .rule_name = rule.rule_name,
            .phrase = rule.phrase,
            .confidence = confidence,
            .dtw_distance = best_dist,
        };
    }
};

/// Adaptive noise-floor Voice Activity Detector trimming leading and trailing silence/noise.
/// Estimates the background noise floor from the quietest 20% of 10 ms blocks rather than
/// relying solely on a fixed amplitude threshold.
pub fn trimSilenceVad(samples: []const f32, sample_rate: u32) []const f32 {
    if (samples.len == 0 or sample_rate == 0) return samples[0..0];

    const frame_len: usize = @max(1, sample_rate / 100); // 10 ms blocks
    const num_blocks = samples.len / frame_len;
    if (num_blocks == 0) return samples;

    // Collect up to 512 sampled block RMS values on the stack to estimate the 20th-percentile noise floor.
    var rms_sample: [512]f32 = undefined;
    var sample_count: usize = 0;
    const stride: usize = @max(1, (num_blocks + rms_sample.len - 1) / rms_sample.len);

    var peak_rms: f32 = 0.0;
    for (0..num_blocks) |b| {
        const rms = blockRms(samples[b * frame_len .. (b + 1) * frame_len]);
        if (rms > peak_rms) peak_rms = rms;
        if ((b % stride) == 0 and sample_count < rms_sample.len) {
            rms_sample[sample_count] = rms;
            sample_count += 1;
        }
    }

    // Pure silence guard.
    if (peak_rms < 0.005) return samples[0..0];

    // Insertion-sort sampled RMS values to find background noise floor (20th percentile).
    const slice_rms = rms_sample[0..sample_count];
    for (1..slice_rms.len) |i| {
        const key = slice_rms[i];
        var j = i;
        while (j > 0 and slice_rms[j - 1] > key) : (j -= 1) {
            slice_rms[j] = slice_rms[j - 1];
        }
        slice_rms[j] = key;
    }

    const p20_idx = (slice_rms.len * 20) / 100;
    const noise_floor = if (slice_rms.len > 0) slice_rms[p20_idx] else 0.0;

    // Stationary noise rejection: require clear peak-to-noise-floor SNR when noise floor is non-trivial.
    if (noise_floor > 0.004 and peak_rms < noise_floor * 1.75) {
        return samples[0..0];
    }

    const threshold = @max(
        @as(f32, 0.008),
        @max(noise_floor * 2.4, noise_floor + (peak_rms - noise_floor) * 0.16),
    );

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

pub fn blockRms(block: []const f32) f32 {
    if (block.len == 0) return 0.0;
    var sum_sq: f32 = 0.0;
    for (block) |v| sum_sq += v * v;
    return @sqrt(sum_sq / @as(f32, @floatFromInt(block.len)));
}

/// Euclidean distance over static MFCC dimensions C1..C12 (omits C0 energy for gain invariance).
fn frameDistance(a: mfcc.MfccFrame, b: mfcc.MfccFrame) f32 {
    var acc: f32 = 0.0;
    for (1..mfcc.NUM_MFCC) |c| {
        const d = a[c] - b[c];
        acc += d * d;
    }
    return @sqrt(acc);
}

/// Euclidean distance over 26-dim CMVN static + Delta MFCC features (omits C0 and ΔC0).
fn featureFrameDistance(a: mfcc.FeatureFrame, b: mfcc.FeatureFrame) f32 {
    var acc: f32 = 0.0;
    for (1..mfcc.NUM_MFCC) |c| {
        const d = a[c] - b[c];
        acc += d * d;
    }
    // Weight temporal deltas so dynamic formant transitions carry strong discriminative power.
    const delta_w: f32 = 1.8;
    for (1..mfcc.NUM_MFCC) |c| {
        const d = a[mfcc.NUM_MFCC + c] - b[mfcc.NUM_MFCC + c];
        acc += delta_w * d * d;
    }
    return @sqrt(acc);
}

/// Sakoe-Chiba banded Dynamic Time Warping distance over 13-dim MFCCs, normalized by (n + m).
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

/// Sakoe-Chiba banded DTW over 26-dim CMVN static + Delta features, normalized by (n + m).
pub fn bandedDtwFeatureDistance(
    allocator: std.mem.Allocator,
    a: []const mfcc.FeatureFrame,
    b: []const mfcc.FeatureFrame,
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
            const cost = featureFrameDistance(a[i - 1], b[j - 1]);
            const best_prev = @min(prev[j], @min(curr[j - 1], prev[j - 1]));
            curr[j] = cost + best_prev;
        }

        const tmp = prev;
        prev = curr;
        curr = tmp;
    }

    return prev[m] / @as(f32, @floatFromInt(n + m));
}

// ---------------------------------------------------------------------------
// Unit tests
// ---------------------------------------------------------------------------

test "GrammarRecognizer matches synthesized commands accurately across speed and pitch variations" {
    const allocator = std.testing.allocator;

    var reco = GrammarRecognizer.init(allocator);
    defer reco.deinit();

    const id_fire = try reco.addPhrase("fire missile");
    const id_open = try reco.addPhrase("open cargo bay");
    const id_shield = try reco.addPhrase("raise shields");
    _ = id_fire;
    _ = id_shield;

    // Synthesize slightly faster & higher-pitched version of "open cargo bay" with noisy lead/trail.
    const raw = try synth.synthesizeF32(allocator, "open cargo bay", .{
        .rate = 2,
        .volume = 85,
        .pitch_scale = 1.15,
    });
    defer allocator.free(raw);

    const padded = try allocator.alloc(f32, raw.len + 6615);
    defer allocator.free(padded);
    // Low-level background hum (~0.008 RMS) to exercise adaptive noise-floor VAD.
    var lfsr = synth.LfsrNoise{};
    for (padded) |*s| s.* = lfsr.next() * 0.012;
    for (raw, 0..) |v, idx| {
        padded[3307 + idx] += v;
    }

    const res = try reco.recognizeF32(padded, synth.SAMPLE_RATE);
    try std.testing.expect(res.matched);
    try std.testing.expectEqual(id_open, res.rule_id);
    try std.testing.expectEqualStrings("open cargo bay", res.phrase);
    try std.testing.expect(res.confidence > 0.5);
    try std.testing.expect(res.confidence <= 1.0);
}

test "Adaptive VAD rejects pure silence and steady background noise" {
    var silence: [4000]f32 = @splat(0.0);
    try std.testing.expectEqual(@as(usize, 0), trimSilenceVad(&silence, 16000).len);

    // Steady stationary noise with no speech burst should also be rejected cleanly.
    var steady_noise: [4000]f32 = undefined;
    var lfsr = synth.LfsrNoise{};
    for (&steady_noise) |*s| s.* = lfsr.next() * 0.03;
    try std.testing.expectEqual(@as(usize, 0), trimSilenceVad(&steady_noise, 16000).len);
}
