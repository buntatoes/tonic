// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// From-scratch W3C SSML and Microsoft SAPI 5 XML markup segment parser and
// synthesizer bridge. Parses <rate>, <volume>, <pitch>, <silence>, <break>,
// and <prosody> tags, synthesizing each speech segment with exact prosody
// adjustments and inserting exact silence durations.

const std = @import("std");
const synth = @import("synth.zig");

pub const MAX_NESTING_DEPTH: usize = 32;
pub const MAX_SILENCE_MS: u32 = 10_000;

pub const SpeechSegment = struct {
    text: []u8,
    config: synth.SynthConfig,
};

pub const Segment = union(enum) {
    speech: SpeechSegment,
    silence_ms: u32,
};

pub fn freeSegments(allocator: std.mem.Allocator, segments: []Segment) void {
    for (segments) |seg| {
        switch (seg) {
            .speech => |sp| allocator.free(sp.text),
            .silence_ms => {},
        }
    }
    allocator.free(segments);
}

const ScopeEntry = struct {
    tag_name: [24]u8 = @splat(0),
    tag_len: usize = 0,
    prev_config: synth.SynthConfig,
};

/// Parses SSML / SAPI 5 XML input into ordered speech and silence segments.
pub fn parseSsml(
    allocator: std.mem.Allocator,
    input: []const u8,
    base_config: synth.SynthConfig,
) ![]Segment {
    var segments: std.ArrayList(Segment) = .empty;
    errdefer {
        for (segments.items) |seg| {
            if (seg == .speech) allocator.free(seg.speech.text);
        }
        segments.deinit(allocator);
    }

    var text_buf: std.ArrayList(u8) = .empty;
    defer text_buf.deinit(allocator);

    var cur_cfg = base_config;
    var stack: [MAX_NESTING_DEPTH]ScopeEntry = undefined;
    var stack_len: usize = 0;

    var i: usize = 0;
    while (i < input.len) {
        if (input[i] == '<') {
            // Handle XML comments <!-- ... --> and processing instructions <? ... ?>
            if (std.mem.startsWith(u8, input[i..], "<!--")) {
                if (std.mem.indexOfPos(u8, input, i + 4, "-->")) |end_c| {
                    i = end_c + 3;
                    continue;
                } else break;
            }
            if (std.mem.startsWith(u8, input[i..], "<?")) {
                if (std.mem.indexOfPos(u8, input, i + 2, "?>")) |end_pi| {
                    i = end_pi + 2;
                    continue;
                } else break;
            }

            const close_gt = findTagEnd(input, i + 1) orelse break;
            const raw_tag = std.mem.trim(u8, input[i + 1 .. close_gt], " \t\r\n");
            i = close_gt + 1;

            if (raw_tag.len == 0) continue;

            // Flush accumulated text before state transition.
            try flushTextSegment(allocator, &segments, &text_buf, cur_cfg);

            const is_closing = (raw_tag[0] == '/');
            const self_closing = (!is_closing and raw_tag[raw_tag.len - 1] == '/');

            const body = if (is_closing)
                std.mem.trim(u8, raw_tag[1..], " \t\r\n")
            else if (self_closing)
                std.mem.trim(u8, raw_tag[0 .. raw_tag.len - 1], " \t\r\n")
            else
                raw_tag;

            const name_end = findWordEnd(body);
            const tag_name = body[0..name_end];
            const attrs = if (name_end < body.len) body[name_end..] else "";

            if (is_closing) {
                // Pop matching scope entry if present.
                var k = stack_len;
                while (k > 0) {
                    k -= 1;
                    if (std.ascii.eqlIgnoreCase(stack[k].tag_name[0..stack[k].tag_len], tag_name)) {
                        cur_cfg = stack[k].prev_config;
                        stack_len = k;
                        break;
                    }
                }
                continue;
            }

            // Silence / break elements emit exact silence segments.
            if (std.ascii.eqlIgnoreCase(tag_name, "silence")) {
                const ms = parseSilenceTag(attrs);
                if (ms > 0) {
                    try segments.append(allocator, .{ .silence_ms = ms });
                }
                continue;
            }
            if (std.ascii.eqlIgnoreCase(tag_name, "break")) {
                const ms = parseBreakTag(attrs);
                if (ms > 0) {
                    try segments.append(allocator, .{ .silence_ms = ms });
                }
                continue;
            }

            const prev_cfg = cur_cfg;
            var changed = false;

            if (std.ascii.eqlIgnoreCase(tag_name, "rate")) {
                changed = applyRateTag(attrs, &cur_cfg);
            } else if (std.ascii.eqlIgnoreCase(tag_name, "volume")) {
                changed = applyVolumeTag(attrs, &cur_cfg);
            } else if (std.ascii.eqlIgnoreCase(tag_name, "pitch")) {
                changed = applyPitchTag(attrs, &cur_cfg);
            } else if (std.ascii.eqlIgnoreCase(tag_name, "prosody")) {
                changed = applyProsodyTag(attrs, &cur_cfg);
            }

            if (!self_closing and changed and stack_len < MAX_NESTING_DEPTH) {
                var entry = ScopeEntry{ .prev_config = prev_cfg };
                const n = @min(tag_name.len, entry.tag_name.len);
                @memcpy(entry.tag_name[0..n], tag_name[0..n]);
                entry.tag_len = n;
                stack[stack_len] = entry;
                stack_len += 1;
            }
            continue;
        }

        // Decode basic XML entities in text nodes.
        if (input[i] == '&') {
            if (decodeEntity(input[i..])) |dec| {
                try text_buf.append(allocator, dec.ch);
                i += dec.consumed;
                continue;
            }
        }

        try text_buf.append(allocator, input[i]);
        i += 1;
    }

    try flushTextSegment(allocator, &segments, &text_buf, cur_cfg);
    return segments.toOwnedSlice(allocator);
}

/// Synthesizes SSML or SAPI 5 XML into mono f32 PCM at 22050 Hz.
pub fn synthesizeSsmlF32(
    allocator: std.mem.Allocator,
    input: []const u8,
    base_config: synth.SynthConfig,
) ![]f32 {
    const segs = try parseSsml(allocator, input, base_config);
    defer freeSegments(allocator, segs);

    var out: std.ArrayList(f32) = .empty;
    errdefer out.deinit(allocator);

    for (segs) |seg| {
        switch (seg) {
            .speech => |sp| {
                const samples = try synth.synthesizeF32(allocator, sp.text, sp.config);
                defer allocator.free(samples);
                try out.appendSlice(allocator, samples);
            },
            .silence_ms => |ms| {
                const n_samples: usize = (@as(usize, ms) * synth.SAMPLE_RATE) / 1000;
                if (n_samples > 0) {
                    const start_len = out.items.len;
                    try out.resize(allocator, start_len + n_samples);
                    @memset(out.items[start_len..], 0.0);
                }
            },
        }
    }

    return out.toOwnedSlice(allocator);
}

/// Synthesizes SSML or SAPI 5 XML directly into 16-bit signed mono PCM at 22050 Hz.
pub fn synthesizeSsmlPcm16(
    allocator: std.mem.Allocator,
    input: []const u8,
    base_config: synth.SynthConfig,
) ![]i16 {
    const f32_samples = try synthesizeSsmlF32(allocator, input, base_config);
    defer allocator.free(f32_samples);

    const pcm = try allocator.alloc(i16, f32_samples.len);
    for (f32_samples, 0..) |v, idx| {
        const clamped = std.math.clamp(v, -1.0, 1.0);
        pcm[idx] = @intFromFloat(@round(clamped * 32767.0));
    }
    return pcm;
}

/// Returns true if input looks like SSML / SAPI 5 XML markup.
pub fn looksLikeXml(input: []const u8) bool {
    const trimmed = std.mem.trimStart(u8, input, " \t\r\n");
    return trimmed.len >= 3 and trimmed[0] == '<' and std.mem.indexOfScalar(u8, trimmed, '>') != null;
}

// ---------------------------------------------------------------------------
// Attribute & tag helpers
// ---------------------------------------------------------------------------

fn flushTextSegment(
    allocator: std.mem.Allocator,
    segments: *std.ArrayList(Segment),
    text_buf: *std.ArrayList(u8),
    cfg: synth.SynthConfig,
) !void {
    const trimmed = std.mem.trim(u8, text_buf.items, " \t\r\n");
    if (trimmed.len > 0) {
        const owned = try allocator.dupe(u8, trimmed);
        errdefer allocator.free(owned);
        try segments.append(allocator, .{
            .speech = .{
                .text = owned,
                .config = cfg,
            },
        });
    }
    text_buf.clearRetainingCapacity();
}

fn findTagEnd(input: []const u8, start: usize) ?usize {
    var quote: u8 = 0;
    var i = start;
    while (i < input.len) : (i += 1) {
        const c = input[i];
        if (quote != 0) {
            if (c == quote) quote = 0;
        } else {
            if (c == '"' or c == '\'') {
                quote = c;
            } else if (c == '>') {
                return i;
            }
        }
    }
    return null;
}

fn findWordEnd(s: []const u8) usize {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        const c = s[i];
        if (c == ' ' or c == '\t' or c == '\r' or c == '\n' or c == '/' or c == '>') break;
    }
    return i;
}

const EntityResult = struct { ch: u8, consumed: usize };

fn decodeEntity(s: []const u8) ?EntityResult {
    if (std.mem.startsWith(u8, s, "&amp;")) return .{ .ch = '&', .consumed = 5 };
    if (std.mem.startsWith(u8, s, "&lt;")) return .{ .ch = '<', .consumed = 4 };
    if (std.mem.startsWith(u8, s, "&gt;")) return .{ .ch = '>', .consumed = 4 };
    if (std.mem.startsWith(u8, s, "&quot;")) return .{ .ch = '"', .consumed = 6 };
    if (std.mem.startsWith(u8, s, "&apos;")) return .{ .ch = '\'', .consumed = 6 };
    return null;
}

/// Extracts a case-insensitive attribute value from an XML tag attribute slice.
fn findAttr(attrs: []const u8, wanted: []const u8) ?[]const u8 {
    var i: usize = 0;
    while (i < attrs.len) {
        while (i < attrs.len and (attrs[i] == ' ' or attrs[i] == '\t' or attrs[i] == '\r' or attrs[i] == '\n')) : (i += 1) {}
        if (i >= attrs.len) break;

        const name_start = i;
        while (i < attrs.len and attrs[i] != '=' and attrs[i] != ' ' and attrs[i] != '\t' and attrs[i] != '\r' and attrs[i] != '\n') : (i += 1) {}
        const name = attrs[name_start..i];

        while (i < attrs.len and (attrs[i] == ' ' or attrs[i] == '\t')) : (i += 1) {}
        if (i >= attrs.len or attrs[i] != '=') {
            continue;
        }
        i += 1;
        while (i < attrs.len and (attrs[i] == ' ' or attrs[i] == '\t')) : (i += 1) {}
        if (i >= attrs.len) break;

        var val: []const u8 = "";
        if (attrs[i] == '"' or attrs[i] == '\'') {
            const q = attrs[i];
            i += 1;
            const v_start = i;
            while (i < attrs.len and attrs[i] != q) : (i += 1) {}
            val = attrs[v_start..i];
            if (i < attrs.len and attrs[i] == q) i += 1;
        } else {
            const v_start = i;
            while (i < attrs.len and attrs[i] != ' ' and attrs[i] != '\t' and attrs[i] != '\r' and attrs[i] != '\n') : (i += 1) {}
            val = attrs[v_start..i];
        }

        if (std.ascii.eqlIgnoreCase(name, wanted)) {
            return std.mem.trim(u8, val, " \t\r\n");
        }
    }
    return null;
}

fn parseSilenceTag(attrs: []const u8) u32 {
    const raw = findAttr(attrs, "msec") orelse return 0;
    const ms = std.fmt.parseUnsigned(u32, raw, 10) catch return 0;
    return @min(ms, MAX_SILENCE_MS);
}

fn parseBreakTag(attrs: []const u8) u32 {
    if (findAttr(attrs, "time")) |raw| {
        return parseDurationMs(raw);
    }
    if (findAttr(attrs, "strength")) |str| {
        if (std.ascii.eqlIgnoreCase(str, "none")) return 0;
        if (std.ascii.eqlIgnoreCase(str, "x-weak")) return 80;
        if (std.ascii.eqlIgnoreCase(str, "weak")) return 150;
        if (std.ascii.eqlIgnoreCase(str, "medium")) return 300;
        if (std.ascii.eqlIgnoreCase(str, "strong")) return 500;
        if (std.ascii.eqlIgnoreCase(str, "x-strong")) return 800;
    }
    return 250; // Standard SSML default <break/>
}

fn parseDurationMs(raw: []const u8) u32 {
    const s = std.mem.trim(u8, raw, " \t");
    if (s.len == 0) return 0;
    if (std.ascii.endsWithIgnoreCase(s, "ms")) {
        const num_str = std.mem.trim(u8, s[0 .. s.len - 2], " \t");
        const val = std.fmt.parseFloat(f32, num_str) catch return 0;
        return @min(MAX_SILENCE_MS, @as(u32, @intFromFloat(@max(0.0, @round(val)))));
    }
    if (std.ascii.endsWithIgnoreCase(s, "s")) {
        const num_str = std.mem.trim(u8, s[0 .. s.len - 1], " \t");
        const val = std.fmt.parseFloat(f32, num_str) catch return 0;
        return @min(MAX_SILENCE_MS, @as(u32, @intFromFloat(@max(0.0, @round(val * 1000.0)))));
    }
    const val = std.fmt.parseFloat(f32, s) catch return 0;
    return @min(MAX_SILENCE_MS, @as(u32, @intFromFloat(@max(0.0, @round(val)))));
}

fn applyRateTag(attrs: []const u8, cfg: *synth.SynthConfig) bool {
    if (findAttr(attrs, "absspeed")) |v| {
        const n = std.fmt.parseInt(i32, v, 10) catch return false;
        cfg.rate = std.math.clamp(n, -10, 10);
        return true;
    }
    if (findAttr(attrs, "speed")) |v| {
        const delta = std.fmt.parseInt(i32, v, 10) catch return false;
        cfg.rate = std.math.clamp(cfg.rate + delta, -10, 10);
        return true;
    }
    return false;
}

fn applyVolumeTag(attrs: []const u8, cfg: *synth.SynthConfig) bool {
    if (findAttr(attrs, "level")) |v| {
        const n = std.fmt.parseInt(i32, v, 10) catch return false;
        cfg.volume = @intCast(std.math.clamp(n, 0, 100));
        return true;
    }
    return false;
}

fn applyPitchTag(attrs: []const u8, cfg: *synth.SynthConfig) bool {
    if (findAttr(attrs, "absmiddle")) |v| {
        const n = std.fmt.parseInt(i32, v, 10) catch return false;
        const clamped: f32 = @floatFromInt(std.math.clamp(n, -10, 10));
        // SAPI pitch -10..+10 maps smoothly (~0.56x..1.79x).
        cfg.pitch_scale = std.math.pow(f32, 1.06, clamped);
        return true;
    }
    if (findAttr(attrs, "middle")) |v| {
        const delta = std.fmt.parseInt(i32, v, 10) catch return false;
        const clamped: f32 = @floatFromInt(std.math.clamp(delta, -10, 10));
        cfg.pitch_scale = std.math.clamp(cfg.pitch_scale * std.math.pow(f32, 1.06, clamped), 0.45, 2.5);
        return true;
    }
    return false;
}

fn applyProsodyTag(attrs: []const u8, cfg: *synth.SynthConfig) bool {
    var changed = false;

    if (findAttr(attrs, "rate")) |rv| {
        if (parseProsodyRate(rv, cfg.rate)) |new_rate| {
            cfg.rate = new_rate;
            changed = true;
        }
    }
    if (findAttr(attrs, "volume")) |vv| {
        if (parseProsodyVolume(vv, cfg.volume)) |new_vol| {
            cfg.volume = new_vol;
            changed = true;
        }
    }
    if (findAttr(attrs, "pitch")) |pv| {
        if (parseProsodyPitch(pv, cfg.pitch_scale, cfg.base_pitch_hz)) |new_scale| {
            cfg.pitch_scale = new_scale;
            changed = true;
        }
    }
    return changed;
}

fn parseProsodyRate(val: []const u8, cur_rate: i32) ?i32 {
    if (std.ascii.eqlIgnoreCase(val, "x-slow")) return -6;
    if (std.ascii.eqlIgnoreCase(val, "slow")) return -3;
    if (std.ascii.eqlIgnoreCase(val, "medium") or std.ascii.eqlIgnoreCase(val, "default")) return 0;
    if (std.ascii.eqlIgnoreCase(val, "fast")) return 3;
    if (std.ascii.eqlIgnoreCase(val, "x-fast")) return 6;

    if (val.len > 1 and val[val.len - 1] == '%') {
        const num = std.fmt.parseFloat(f32, val[0 .. val.len - 1]) catch return null;
        const mult: f32 = if (val[0] == '+' or val[0] == '-')
            std.math.clamp(1.0 + num / 100.0, 0.35, 2.6)
        else
            std.math.clamp(num / 100.0, 0.35, 2.6);
        const steps = @log(mult) / @log(@as(f32, 1.10));
        return std.math.clamp(@as(i32, @intFromFloat(@round(steps))), -10, 10);
    }
    if (std.fmt.parseInt(i32, val, 10)) |n| {
        if (val[0] == '+' or val[0] == '-') return std.math.clamp(cur_rate + n, -10, 10);
        return std.math.clamp(n, -10, 10);
    } else |_| {}
    return null;
}

fn parseProsodyVolume(val: []const u8, cur_vol: u16) ?u16 {
    if (std.ascii.eqlIgnoreCase(val, "silent")) return 0;
    if (std.ascii.eqlIgnoreCase(val, "x-soft")) return 25;
    if (std.ascii.eqlIgnoreCase(val, "soft")) return 50;
    if (std.ascii.eqlIgnoreCase(val, "medium")) return 75;
    if (std.ascii.eqlIgnoreCase(val, "loud")) return 92;
    if (std.ascii.eqlIgnoreCase(val, "x-loud") or std.ascii.eqlIgnoreCase(val, "default")) return 100;

    if (val.len > 1 and val[val.len - 1] == '%') {
        const num = std.fmt.parseFloat(f32, val[0 .. val.len - 1]) catch return null;
        const next_f: f32 = if (val[0] == '+' or val[0] == '-')
            @as(f32, @floatFromInt(cur_vol)) * (1.0 + num / 100.0)
        else
            num;
        return @intFromFloat(std.math.clamp(@round(next_f), 0.0, 100.0));
    }
    if (std.fmt.parseFloat(f32, val)) |num| {
        const next_f: f32 = if (val[0] == '+' or val[0] == '-')
            @as(f32, @floatFromInt(cur_vol)) + num
        else
            num;
        return @intFromFloat(std.math.clamp(@round(next_f), 0.0, 100.0));
    } else |_| {}
    return null;
}

fn parseProsodyPitch(val: []const u8, cur_scale: f32, base_hz: f32) ?f32 {
    if (std.ascii.eqlIgnoreCase(val, "x-low")) return 0.72;
    if (std.ascii.eqlIgnoreCase(val, "low")) return 0.86;
    if (std.ascii.eqlIgnoreCase(val, "medium") or std.ascii.eqlIgnoreCase(val, "default")) return 1.0;
    if (std.ascii.eqlIgnoreCase(val, "high")) return 1.18;
    if (std.ascii.eqlIgnoreCase(val, "x-high")) return 1.38;

    if (val.len > 2 and std.ascii.endsWithIgnoreCase(val, "st")) {
        const st = std.fmt.parseFloat(f32, val[0 .. val.len - 2]) catch return null;
        return std.math.clamp(cur_scale * std.math.pow(f32, 2.0, st / 12.0), 0.45, 2.5);
    }
    if (val.len > 2 and std.ascii.endsWithIgnoreCase(val, "hz")) {
        const hz = std.fmt.parseFloat(f32, val[0 .. val.len - 2]) catch return null;
        if (val[0] == '+' or val[0] == '-') {
            const new_hz = base_hz * cur_scale + hz;
            return std.math.clamp(new_hz / @max(55.0, base_hz), 0.45, 2.5);
        }
        return std.math.clamp(hz / @max(55.0, base_hz), 0.45, 2.5);
    }
    if (val.len > 1 and val[val.len - 1] == '%') {
        const pct = std.fmt.parseFloat(f32, val[0 .. val.len - 1]) catch return null;
        if (val[0] == '+' or val[0] == '-') {
            return std.math.clamp(cur_scale * (1.0 + pct / 100.0), 0.45, 2.5);
        }
        return std.math.clamp(pct / 100.0, 0.45, 2.5);
    }
    return null;
}

// ---------------------------------------------------------------------------
// Unit tests
// ---------------------------------------------------------------------------

test "SSML parser handles rate, volume, pitch, prosody, break, and silence tags" {
    const allocator = std.testing.allocator;
    const xml =
        \\<speak>
        \\  Alpha
        \\  <break time="200ms"/>
        \\  <prosody rate="fast" volume="50" pitch="high">Bravo &amp; Charlie</prosody>
        \\  <silence msec="150"/>
        \\  <rate absspeed="-4"/><volume level="80"/><pitch absmiddle="-3"/>Delta
        \\</speak>
    ;

    const segs = try parseSsml(allocator, xml, .{ .rate = 0, .volume = 100 });
    defer freeSegments(allocator, segs);

    try std.testing.expectEqual(@as(usize, 5), segs.len);
    try std.testing.expectEqualStrings("Alpha", segs[0].speech.text);
    try std.testing.expectEqual(@as(i32, 0), segs[0].speech.config.rate);

    try std.testing.expectEqual(@as(u32, 200), segs[1].silence_ms);

    try std.testing.expectEqualStrings("Bravo & Charlie", segs[2].speech.text);
    try std.testing.expectEqual(@as(i32, 3), segs[2].speech.config.rate);
    try std.testing.expectEqual(@as(u16, 50), segs[2].speech.config.volume);
    try std.testing.expect(segs[2].speech.config.pitch_scale > 1.1);

    try std.testing.expectEqual(@as(u32, 150), segs[3].silence_ms);

    try std.testing.expectEqualStrings("Delta", segs[4].speech.text);
    try std.testing.expectEqual(@as(i32, -4), segs[4].speech.config.rate);
    try std.testing.expectEqual(@as(u16, 80), segs[4].speech.config.volume);
    try std.testing.expect(segs[4].speech.config.pitch_scale < 0.9);
}

test "SSML synthesis inserts exact break silence duration and applies pitch scaling" {
    const allocator = std.testing.allocator;

    const plain = try synthesizeSsmlPcm16(allocator, "<speak>Ready</speak>", .{});
    defer allocator.free(plain);

    const with_break = try synthesizeSsmlPcm16(allocator, "<speak>Ready<break time=\"0.5s\"/></speak>", .{});
    defer allocator.free(with_break);

    // 0.5s @ 22050 Hz = 11025 zero samples appended.
    const expected_extra: usize = synth.SAMPLE_RATE / 2;
    try std.testing.expectEqual(plain.len + expected_extra, with_break.len);
    for (with_break[plain.len..]) |s| {
        try std.testing.expectEqual(@as(i16, 0), s);
    }

    const high_pitch = try synthesizeSsmlPcm16(allocator, "<prosody pitch=\"+25%\">Ready</prosody>", .{});
    defer allocator.free(high_pitch);
    try std.testing.expectEqual(plain.len, high_pitch.len);

    // High pitch waveform must differ meaningfully from neutral pitch waveform.
    var diff_count: usize = 0;
    for (plain, high_pitch) |a, b| {
        if (a != b) diff_count += 1;
    }
    try std.testing.expect(diff_count > plain.len / 4);
}
