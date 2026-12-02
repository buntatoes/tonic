// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// From-scratch English text normalizer (numbers 0..999, common abbreviations,
// punctuation pauses) and rule-based grapheme-to-phoneme (G2P) converter
// targeting an ARPAbet-style phoneme inventory with formant parameters.
//
//         o  .
//        .  o  (\
//       .-------\-.
//       |  o   o  |
//       |    .  o |
//       |  o   .  |
//       | .  o    |
//       '========='

const std = @import("std");

/// ARPAbet-style phoneme inventory for formant synthesis.
// English spelling is three drunk languages stacked in a trench coat throwing vowels out a moving van, so this G2P table earns every goddamn grey hair it has.
pub const Phoneme = enum(u8) {
    // Silence / prosodic pauses
    SIL,
    PAUSE_SHORT,
    PAUSE_LONG,

    // Monophthong vowels
    AA, // "father"
    AE, // "cat"
    AH, // "but" / schwa
    AO, // "thought"
    EH, // "bed"
    ER, // "bird"
    IH, // "bit"
    IY, // "beet"
    UH, // "book"
    UW, // "boot"

    // Diphthongs (represented cleanly as primary vowel + offglide in expansion)
    AW, // "cow"
    AY, // "bite"
    EY, // "bait"
    OW, // "boat"
    OY, // "boy"

    // Nasals
    M,
    N,
    NG,

    // Liquids & glides
    L,
    R,
    W,
    Y,

    // Voiced stops
    B,
    D,
    G,

    // Unvoiced stops
    P,
    T,
    K,

    // Voiced fricatives
    V,
    DH, // "this"
    Z,
    ZH, // "measure"

    // Unvoiced fricatives & aspirate
    F,
    TH, // "thin"
    S,
    SH, // "she"
    HH,

    // Affricates
    CH, // "church"
    JH, // "judge"
};

pub const PHONEME_COUNT: usize = @intFromEnum(Phoneme.JH) + 1;

/// Acoustic formant target parameters for a single phoneme segment.
pub const FormantTarget = struct {
    f1: f32, // First formant center frequency (Hz)
    f2: f32, // Second formant center frequency (Hz)
    f3: f32, // Third formant center frequency (Hz)
    bw1: f32, // First formant bandwidth (Hz)
    bw2: f32, // Second formant bandwidth (Hz)
    bw3: f32, // Third formant bandwidth (Hz)
    voiced: bool, // Glottal voicing source active
    noise: f32, // Fricative / aspiration noise mix [0.0, 1.0]
    duration_ms: f32, // Nominal duration in milliseconds
    amplitude: f32, // Target linear gain [0.0, 1.0]
    is_stop: bool = false, // Brief closure before burst
};

/// Returns acoustic formant parameters for a given phoneme.
/// Formant frequencies follow standard adult vocal-tract acoustic phonetics.
pub fn formantTarget(p: Phoneme) FormantTarget {
    return switch (p) {
        .SIL => .{ .f1 = 500, .f2 = 1500, .f3 = 2500, .bw1 = 100, .bw2 = 150, .bw3 = 200, .voiced = false, .noise = 0.0, .duration_ms = 60, .amplitude = 0.0 },
        .PAUSE_SHORT => .{ .f1 = 500, .f2 = 1500, .f3 = 2500, .bw1 = 100, .bw2 = 150, .bw3 = 200, .voiced = false, .noise = 0.0, .duration_ms = 95, .amplitude = 0.0 },
        .PAUSE_LONG => .{ .f1 = 500, .f2 = 1500, .f3 = 2500, .bw1 = 100, .bw2 = 150, .bw3 = 200, .voiced = false, .noise = 0.0, .duration_ms = 190, .amplitude = 0.0 },

        // Vowels
        .AA => .{ .f1 = 730, .f2 = 1090, .f3 = 2440, .bw1 = 80, .bw2 = 100, .bw3 = 140, .voiced = true, .noise = 0.02, .duration_ms = 110, .amplitude = 0.90 },
        .AE => .{ .f1 = 660, .f2 = 1720, .f3 = 2410, .bw1 = 75, .bw2 = 110, .bw3 = 150, .voiced = true, .noise = 0.02, .duration_ms = 105, .amplitude = 0.88 },
        .AH => .{ .f1 = 520, .f2 = 1190, .f3 = 2390, .bw1 = 80, .bw2 = 100, .bw3 = 140, .voiced = true, .noise = 0.02, .duration_ms = 85, .amplitude = 0.82 },
        .AO => .{ .f1 = 570, .f2 = 840, .f3 = 2410, .bw1 = 75, .bw2 = 95, .bw3 = 140, .voiced = true, .noise = 0.02, .duration_ms = 110, .amplitude = 0.88 },
        .EH => .{ .f1 = 530, .f2 = 1840, .f3 = 2480, .bw1 = 70, .bw2 = 110, .bw3 = 150, .voiced = true, .noise = 0.02, .duration_ms = 95, .amplitude = 0.86 },
        .ER => .{ .f1 = 490, .f2 = 1350, .f3 = 1690, .bw1 = 70, .bw2 = 100, .bw3 = 130, .voiced = true, .noise = 0.03, .duration_ms = 105, .amplitude = 0.84 },
        .IH => .{ .f1 = 390, .f2 = 1990, .f3 = 2550, .bw1 = 65, .bw2 = 110, .bw3 = 150, .voiced = true, .noise = 0.02, .duration_ms = 85, .amplitude = 0.84 },
        .IY => .{ .f1 = 270, .f2 = 2290, .f3 = 3010, .bw1 = 60, .bw2 = 105, .bw3 = 160, .voiced = true, .noise = 0.02, .duration_ms = 110, .amplitude = 0.86 },
        .UH => .{ .f1 = 440, .f2 = 1020, .f3 = 2240, .bw1 = 70, .bw2 = 95, .bw3 = 140, .voiced = true, .noise = 0.02, .duration_ms = 90, .amplitude = 0.84 },
        .UW => .{ .f1 = 300, .f2 = 870, .f3 = 2240, .bw1 = 65, .bw2 = 90, .bw3 = 140, .voiced = true, .noise = 0.02, .duration_ms = 110, .amplitude = 0.86 },

        // Diphthongs (primary nucleus; synth glides cleanly to second target)
        .AW => .{ .f1 = 700, .f2 = 1150, .f3 = 2420, .bw1 = 80, .bw2 = 105, .bw3 = 145, .voiced = true, .noise = 0.02, .duration_ms = 135, .amplitude = 0.88 },
        .AY => .{ .f1 = 710, .f2 = 1220, .f3 = 2450, .bw1 = 80, .bw2 = 105, .bw3 = 145, .voiced = true, .noise = 0.02, .duration_ms = 135, .amplitude = 0.88 },
        .EY => .{ .f1 = 500, .f2 = 1920, .f3 = 2550, .bw1 = 70, .bw2 = 110, .bw3 = 150, .voiced = true, .noise = 0.02, .duration_ms = 125, .amplitude = 0.86 },
        .OW => .{ .f1 = 500, .f2 = 920, .f3 = 2360, .bw1 = 75, .bw2 = 95, .bw3 = 140, .voiced = true, .noise = 0.02, .duration_ms = 125, .amplitude = 0.86 },
        .OY => .{ .f1 = 540, .f2 = 900, .f3 = 2400, .bw1 = 75, .bw2 = 100, .bw3 = 145, .voiced = true, .noise = 0.02, .duration_ms = 135, .amplitude = 0.86 },

        // Nasals
        .M => .{ .f1 = 280, .f2 = 900, .f3 = 2200, .bw1 = 90, .bw2 = 150, .bw3 = 200, .voiced = true, .noise = 0.02, .duration_ms = 70, .amplitude = 0.62 },
        .N => .{ .f1 = 280, .f2 = 1650, .f3 = 2550, .bw1 = 90, .bw2 = 160, .bw3 = 210, .voiced = true, .noise = 0.02, .duration_ms = 65, .amplitude = 0.62 },
        .NG => .{ .f1 = 280, .f2 = 2200, .f3 = 2800, .bw1 = 95, .bw2 = 180, .bw3 = 220, .voiced = true, .noise = 0.02, .duration_ms = 75, .amplitude = 0.60 },

        // Liquids & glides
        .L => .{ .f1 = 360, .f2 = 1050, .f3 = 2650, .bw1 = 75, .bw2 = 110, .bw3 = 160, .voiced = true, .noise = 0.02, .duration_ms = 70, .amplitude = 0.72 },
        .R => .{ .f1 = 420, .f2 = 1300, .f3 = 1650, .bw1 = 75, .bw2 = 110, .bw3 = 140, .voiced = true, .noise = 0.03, .duration_ms = 70, .amplitude = 0.72 },
        .W => .{ .f1 = 310, .f2 = 720, .f3 = 2250, .bw1 = 70, .bw2 = 100, .bw3 = 150, .voiced = true, .noise = 0.02, .duration_ms = 65, .amplitude = 0.72 },
        .Y => .{ .f1 = 280, .f2 = 2250, .f3 = 2950, .bw1 = 65, .bw2 = 110, .bw3 = 160, .voiced = true, .noise = 0.02, .duration_ms = 65, .amplitude = 0.72 },

        // Voiced stops
        .B => .{ .f1 = 220, .f2 = 850, .f3 = 2150, .bw1 = 100, .bw2 = 160, .bw3 = 220, .voiced = true, .noise = 0.12, .duration_ms = 55, .amplitude = 0.45, .is_stop = true },
        .D => .{ .f1 = 240, .f2 = 1750, .f3 = 2600, .bw1 = 100, .bw2 = 160, .bw3 = 220, .voiced = true, .noise = 0.15, .duration_ms = 55, .amplitude = 0.48, .is_stop = true },
        .G => .{ .f1 = 240, .f2 = 2100, .f3 = 2700, .bw1 = 100, .bw2 = 170, .bw3 = 230, .voiced = true, .noise = 0.14, .duration_ms = 60, .amplitude = 0.48, .is_stop = true },

        // Unvoiced stops
        .P => .{ .f1 = 300, .f2 = 950, .f3 = 2200, .bw1 = 140, .bw2 = 220, .bw3 = 280, .voiced = false, .noise = 0.55, .duration_ms = 60, .amplitude = 0.35, .is_stop = true },
        .T => .{ .f1 = 350, .f2 = 1850, .f3 = 2900, .bw1 = 140, .bw2 = 240, .bw3 = 300, .voiced = false, .noise = 0.65, .duration_ms = 60, .amplitude = 0.40, .is_stop = true },
        .K => .{ .f1 = 350, .f2 = 2200, .f3 = 2850, .bw1 = 140, .bw2 = 240, .bw3 = 300, .voiced = false, .noise = 0.60, .duration_ms = 65, .amplitude = 0.38, .is_stop = true },

        // Voiced fricatives
        .V => .{ .f1 = 260, .f2 = 1150, .f3 = 2350, .bw1 = 110, .bw2 = 180, .bw3 = 240, .voiced = true, .noise = 0.30, .duration_ms = 75, .amplitude = 0.55 },
        .DH => .{ .f1 = 280, .f2 = 1500, .f3 = 2500, .bw1 = 110, .bw2 = 180, .bw3 = 240, .voiced = true, .noise = 0.28, .duration_ms = 65, .amplitude = 0.55 },
        .Z => .{ .f1 = 300, .f2 = 1750, .f3 = 3400, .bw1 = 120, .bw2 = 200, .bw3 = 300, .voiced = true, .noise = 0.45, .duration_ms = 80, .amplitude = 0.60 },
        .ZH => .{ .f1 = 300, .f2 = 1950, .f3 = 2750, .bw1 = 120, .bw2 = 200, .bw3 = 280, .voiced = true, .noise = 0.42, .duration_ms = 80, .amplitude = 0.58 },

        // Unvoiced fricatives & aspirate
        .F => .{ .f1 = 420, .f2 = 1400, .f3 = 2800, .bw1 = 180, .bw2 = 300, .bw3 = 360, .voiced = false, .noise = 0.60, .duration_ms = 85, .amplitude = 0.34 },
        .TH => .{ .f1 = 420, .f2 = 1550, .f3 = 2850, .bw1 = 180, .bw2 = 300, .bw3 = 360, .voiced = false, .noise = 0.55, .duration_ms = 85, .amplitude = 0.32 },
        .S => .{ .f1 = 450, .f2 = 2100, .f3 = 4200, .bw1 = 200, .bw2 = 300, .bw3 = 400, .voiced = false, .noise = 0.85, .duration_ms = 90, .amplitude = 0.44 },
        .SH => .{ .f1 = 420, .f2 = 2250, .f3 = 3100, .bw1 = 180, .bw2 = 260, .bw3 = 320, .voiced = false, .noise = 0.80, .duration_ms = 95, .amplitude = 0.44 },
        .HH => .{ .f1 = 500, .f2 = 1500, .f3 = 2500, .bw1 = 200, .bw2 = 280, .bw3 = 340, .voiced = false, .noise = 0.50, .duration_ms = 70, .amplitude = 0.36 },

        // Affricates
        .CH => .{ .f1 = 400, .f2 = 2200, .f3 = 3100, .bw1 = 170, .bw2 = 260, .bw3 = 320, .voiced = false, .noise = 0.80, .duration_ms = 95, .amplitude = 0.44, .is_stop = true },
        .JH => .{ .f1 = 280, .f2 = 1950, .f3 = 2750, .bw1 = 120, .bw2 = 200, .bw3 = 280, .voiced = true, .noise = 0.40, .duration_ms = 85, .amplitude = 0.56, .is_stop = true },
    };
}

/// Optional offglide target for diphthongs so vowels glide smoothly across their duration.
pub fn diphthongGlide(p: Phoneme) ?FormantTarget {
    return switch (p) {
        .AW => formantTarget(.UW),
        .AY => formantTarget(.IY),
        .EY => formantTarget(.IY),
        .OW => formantTarget(.UW),
        .OY => formantTarget(.IY),
        else => null,
    };
}

fn expandExactPhrase(input: []const u8) ?[]const u8 {
    const trimmed = std.mem.trim(u8, input, " \t\r\n");
    if (std.ascii.eqlIgnoreCase(trimmed, "tonic://twist")) {
        return "Sparkling, crisp, and poured fresh with a twist of lime. Zero bubbles wasted.";
    }
    if (std.ascii.eqlIgnoreCase(trimmed, "pisco and tonic please")) {
        return "Excellent choice. Chilled glass, fresh lime, and pure Zig fizz.";
    }
    return null;
}

/// Normalizes raw ASCII/UTF-8 English text: expands integers `0..999` and common
/// abbreviations while preserving sentence punctuation for prosody.
pub fn normalizeText(allocator: std.mem.Allocator, input: []const u8) ![]u8 {
    const src = expandExactPhrase(input) orelse input;

    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    var i: usize = 0;
    while (i < src.len) {
        const c = src[i];

        // Collapse whitespace into single spaces.
        if (c == ' ' or c == '\t' or c == '\r' or c == '\n') {
            if (out.items.len > 0 and out.items[out.items.len - 1] != ' ') {
                try out.append(allocator, ' ');
            }
            i += 1;
            continue;
        }

        // Punctuation kept as prosody tokens.
        if (c == ',' or c == ';' or c == ':') {
            try out.append(allocator, ',');
            i += 1;
            continue;
        }
        if (c == '.' or c == '!' or c == '?') {
            try out.append(allocator, c);
            i += 1;
            continue;
        }

        // Numbers (expand integer tokens 0..999; larger digit sequences spoken digit-by-digit).
        if (std.ascii.isDigit(c)) {
            const start = i;
            while (i < src.len and std.ascii.isDigit(src[i])) : (i += 1) {}
            const digits = src[start..i];
            if (out.items.len > 0 and out.items[out.items.len - 1] != ' ') {
                try out.append(allocator, ' ');
            }
            if (digits.len <= 3) {
                const val = std.fmt.parseUnsigned(u16, digits, 10) catch 0;
                try appendNumber0To999(allocator, &out, val);
            } else {
                for (digits, 0..) |d, idx| {
                    if (idx > 0) try out.append(allocator, ' ');
                    try appendNumber0To999(allocator, &out, d - '0');
                }
            }
            continue;
        }

        // Alphabetic words & abbreviations.
        if (std.ascii.isAlphabetic(c)) {
            const start = i;
            while (i < src.len and (std.ascii.isAlphabetic(src[i]) or src[i] == '\'')) : (i += 1) {}
            const has_dot = (i < src.len and src[i] == '.');
            const word = src[start..i];

            if (out.items.len > 0 and out.items[out.items.len - 1] != ' ') {
                try out.append(allocator, ' ');
            }

            if (expandAbbreviation(word, has_dot)) |expanded| {
                try out.appendSlice(allocator, expanded);
                if (has_dot) i += 1;
            } else {
                for (word) |wc| {
                    try out.append(allocator, std.ascii.toLower(wc));
                }
            }
            continue;
        }

        // Skip unsupported symbols/UTF-8 punctuation gracefully as word separator.
        if (out.items.len > 0 and out.items[out.items.len - 1] != ' ') {
            try out.append(allocator, ' ');
        }
        i += 1;
    }

    // Trim trailing spaces.
    while (out.items.len > 0 and out.items[out.items.len - 1] == ' ') {
        _ = out.pop();
    }

    return out.toOwnedSlice(allocator);
}

fn expandAbbreviation(word: []const u8, has_dot: bool) ?[]const u8 {
    var lower_buf: [16]u8 = undefined;
    if (word.len == 0 or word.len > lower_buf.len) return null;
    for (word, 0..) |c, idx| lower_buf[idx] = std.ascii.toLower(c);
    const low = lower_buf[0..word.len];

    if (has_dot) {
        if (std.mem.eql(u8, low, "mr")) return "mister";
        if (std.mem.eql(u8, low, "mrs")) return "missus";
        if (std.mem.eql(u8, low, "ms")) return "miz";
        if (std.mem.eql(u8, low, "dr")) return "doctor";
        if (std.mem.eql(u8, low, "st")) return "saint";
        if (std.mem.eql(u8, low, "vs")) return "versus";
        if (std.mem.eql(u8, low, "etc")) return "et cetera";
    }
    if (std.mem.eql(u8, low, "fps")) return "frames per second";
    if (std.mem.eql(u8, low, "hp")) return "health points";
    if (std.mem.eql(u8, low, "xp")) return "experience";
    if (std.mem.eql(u8, low, "km")) return "kilometers";
    if (std.mem.eql(u8, low, "ok")) return "okay";
    return null;
}

fn appendNumber0To999(allocator: std.mem.Allocator, out: *std.ArrayList(u8), n: u16) !void {
    const ones = [_][]const u8{
        "zero",    "one",     "two",       "three",    "four",
        "five",    "six",     "seven",     "eight",    "nine",
        "ten",     "eleven",  "twelve",    "thirteen", "fourteen",
        "fifteen", "sixteen", "seventeen", "eighteen", "nineteen",
    };
    const tens = [_][]const u8{
        "",      "",      "twenty",  "thirty", "forty",
        "fifty", "sixty", "seventy", "eighty", "ninety",
    };

    if (n < 20) {
        try out.appendSlice(allocator, ones[n]);
        return;
    }

    var rem = n;
    if (rem >= 100) {
        const h = rem / 100;
        try out.appendSlice(allocator, ones[h]);
        try out.appendSlice(allocator, " hundred");
        rem %= 100;
        if (rem == 0) return;
        try out.append(allocator, ' ');
    }

    if (rem < 20) {
        try out.appendSlice(allocator, ones[rem]);
    } else {
        const t = rem / 10;
        const u = rem % 10;
        try out.appendSlice(allocator, tens[t]);
        if (u > 0) {
            try out.append(allocator, ' ');
            try out.appendSlice(allocator, ones[u]);
        }
    }
}

/// High-frequency English exception lexicon for clearer pronunciation of
/// common function words, numbers, and voice-command vocabulary.
const LexEntry = struct {
    word: []const u8,
    phones: []const Phoneme,
};

const core_lexicon = [_]LexEntry{
    .{ .word = "the", .phones = &.{ .DH, .AH } },
    .{ .word = "a", .phones = &.{ .AH } },
    .{ .word = "an", .phones = &.{ .AE, .N } },
    .{ .word = "and", .phones = &.{ .AE, .N, .D } },
    .{ .word = "to", .phones = &.{ .T, .UW } },
    .{ .word = "of", .phones = &.{ .AH, .V } },
    .{ .word = "in", .phones = &.{ .IH, .N } },
    .{ .word = "is", .phones = &.{ .IH, .Z } },
    .{ .word = "are", .phones = &.{ .AA, .R } },
    .{ .word = "you", .phones = &.{ .Y, .UW } },
    .{ .word = "your", .phones = &.{ .Y, .AO, .R } },
    .{ .word = "hello", .phones = &.{ .HH, .EH, .L, .OW } },
    .{ .word = "world", .phones = &.{ .W, .ER, .L, .D } },
    .{ .word = "tonic", .phones = &.{ .T, .AA, .N, .IH, .K } },
    .{ .word = "speech", .phones = &.{ .S, .P, .IY, .CH } },
    .{ .word = "voice", .phones = &.{ .V, .OY, .S } },
    .{ .word = "ready", .phones = &.{ .R, .EH, .D, .IY } },
    .{ .word = "one", .phones = &.{ .W, .AH, .N } },
    .{ .word = "two", .phones = &.{ .T, .UW } },
    .{ .word = "three", .phones = &.{ .TH, .R, .IY } },
    .{ .word = "four", .phones = &.{ .F, .AO, .R } },
    .{ .word = "five", .phones = &.{ .F, .AY, .V } },
    .{ .word = "six", .phones = &.{ .S, .IH, .K, .S } },
    .{ .word = "seven", .phones = &.{ .S, .EH, .V, .AH, .N } },
    .{ .word = "eight", .phones = &.{ .EY, .T } },
    .{ .word = "nine", .phones = &.{ .N, .AY, .N } },
    .{ .word = "zero", .phones = &.{ .Z, .IH, .R, .OW } },
    .{ .word = "fire", .phones = &.{ .F, .AY, .ER } },
    .{ .word = "open", .phones = &.{ .OW, .P, .AH, .N } },
    .{ .word = "close", .phones = &.{ .K, .L, .OW, .Z } },
    .{ .word = "start", .phones = &.{ .S, .T, .AA, .R, .T } },
    .{ .word = "stop", .phones = &.{ .S, .T, .AA, .P } },
    .{ .word = "reload", .phones = &.{ .R, .IY, .L, .OW, .D } },
    .{ .word = "shield", .phones = &.{ .SH, .IY, .L, .D } },
    .{ .word = "okay", .phones = &.{ .OW, .K, .EY } },
    .{ .word = "yes", .phones = &.{ .Y, .EH, .S } },
    .{ .word = "no", .phones = &.{ .N, .OW } },
};

fn lookupLexicon(word: []const u8) ?[]const Phoneme {
    for (core_lexicon) |entry| {
        if (std.mem.eql(u8, entry.word, word)) return entry.phones;
    }
    return null;
}

/// Converts normalized or raw English text into an ARPAbet-style phoneme sequence.
pub fn textToPhonemes(allocator: std.mem.Allocator, text: []const u8) ![]Phoneme {
    const norm = try normalizeText(allocator, text);
    defer allocator.free(norm);

    var phones: std.ArrayList(Phoneme) = .empty;
    errdefer phones.deinit(allocator);

    var i: usize = 0;
    while (i < norm.len) {
        const c = norm[i];
        if (c == ' ') {
            if (phones.items.len > 0 and !isPause(phones.items[phones.items.len - 1])) {
                try phones.append(allocator, .SIL);
            }
            i += 1;
            continue;
        }
        if (c == ',') {
            try phones.append(allocator, .PAUSE_SHORT);
            i += 1;
            continue;
        }
        if (c == '.' or c == '!' or c == '?') {
            try phones.append(allocator, .PAUSE_LONG);
            i += 1;
            continue;
        }

        const start = i;
        while (i < norm.len and (std.ascii.isAlphabetic(norm[i]) or norm[i] == '\'')) : (i += 1) {}
        const word = norm[start..i];
        if (word.len == 0) {
            i += 1;
            continue;
        }

        if (lookupLexicon(word)) |lex_phones| {
            try phones.appendSlice(allocator, lex_phones);
        } else {
            try wordToPhonemesRuleBased(allocator, &phones, word);
        }
    }

    return phones.toOwnedSlice(allocator);
}

fn isPause(p: Phoneme) bool {
    return p == .SIL or p == .PAUSE_SHORT or p == .PAUSE_LONG;
}

fn isVowelChar(c: u8) bool {
    return c == 'a' or c == 'e' or c == 'i' or c == 'o' or c == 'u' or c == 'y';
}

/// Rule-based English grapheme-to-phoneme fallback covering digraphs, trigraphs,
/// silent-e patterns, and context-sensitive c/g/vowel pronunciations.
fn wordToPhonemesRuleBased(allocator: std.mem.Allocator, out: *std.ArrayList(Phoneme), word: []const u8) !void {
    var i: usize = 0;
    const len = word.len;

    while (i < len) {
        const rem = word[i..];

        // Skip apostrophes inside contractions.
        if (rem[0] == '\'') {
            i += 1;
            continue;
        }

        // Trigraphs & suffixes.
        if (std.mem.startsWith(u8, rem, "tion") or std.mem.startsWith(u8, rem, "sion")) {
            try out.appendSlice(allocator, &.{ .SH, .AH, .N });
            i += 4;
            continue;
        }
        if (std.mem.startsWith(u8, rem, "igh")) {
            try out.append(allocator, .AY);
            i += 3;
            continue;
        }
        if (std.mem.startsWith(u8, rem, "tch")) {
            try out.append(allocator, .CH);
            i += 3;
            continue;
        }
        if (std.mem.startsWith(u8, rem, "ing") and i + 3 == len) {
            try out.appendSlice(allocator, &.{ .IH, .NG });
            i += 3;
            continue;
        }

        // Consonant digraphs.
        if (rem.len >= 2) {
            const d = rem[0..2];
            if (std.mem.eql(u8, d, "sh")) {
                try out.append(allocator, .SH);
                i += 2;
                continue;
            }
            if (std.mem.eql(u8, d, "ch")) {
                try out.append(allocator, .CH);
                i += 2;
                continue;
            }
            if (std.mem.eql(u8, d, "th")) {
                const voiced_th = (i == 0 and (std.mem.startsWith(u8, rem, "this") or
                    std.mem.startsWith(u8, rem, "that") or std.mem.startsWith(u8, rem, "them") or
                    std.mem.startsWith(u8, rem, "they") or std.mem.startsWith(u8, rem, "then")));
                try out.append(allocator, if (voiced_th) .DH else .TH);
                i += 2;
                continue;
            }
            if (std.mem.eql(u8, d, "ph")) {
                try out.append(allocator, .F);
                i += 2;
                continue;
            }
            if (std.mem.eql(u8, d, "ng")) {
                try out.append(allocator, .NG);
                i += 2;
                continue;
            }
            if (std.mem.eql(u8, d, "ck")) {
                try out.append(allocator, .K);
                i += 2;
                continue;
            }
            if (std.mem.eql(u8, d, "qu")) {
                try out.appendSlice(allocator, &.{ .K, .W });
                i += 2;
                continue;
            }
            if (std.mem.eql(u8, d, "wh")) {
                try out.append(allocator, .W);
                i += 2;
                continue;
            }
            if (std.mem.eql(u8, d, "kn") and i == 0) {
                try out.append(allocator, .N);
                i += 2;
                continue;
            }
            if (std.mem.eql(u8, d, "wr") and i == 0) {
                try out.append(allocator, .R);
                i += 2;
                continue;
            }

            // Vowel digraphs.
            if (std.mem.eql(u8, d, "ee") or std.mem.eql(u8, d, "ea")) {
                try out.append(allocator, .IY);
                i += 2;
                continue;
            }
            if (std.mem.eql(u8, d, "oo")) {
                try out.append(allocator, .UW);
                i += 2;
                continue;
            }
            if (std.mem.eql(u8, d, "ou") or std.mem.eql(u8, d, "ow")) {
                try out.append(allocator, .AW);
                i += 2;
                continue;
            }
            if (std.mem.eql(u8, d, "oi") or std.mem.eql(u8, d, "oy")) {
                try out.append(allocator, .OY);
                i += 2;
                continue;
            }
            if (std.mem.eql(u8, d, "ai") or std.mem.eql(u8, d, "ay")) {
                try out.append(allocator, .EY);
                i += 2;
                continue;
            }
            if (std.mem.eql(u8, d, "oa")) {
                try out.append(allocator, .OW);
                i += 2;
                continue;
            }
            if (std.mem.eql(u8, d, "au") or std.mem.eql(u8, d, "aw")) {
                try out.append(allocator, .AO);
                i += 2;
                continue;
            }
            if (std.mem.eql(u8, d, "er") or std.mem.eql(u8, d, "ir") or std.mem.eql(u8, d, "ur")) {
                try out.append(allocator, .ER);
                i += 2;
                continue;
            }
            if (std.mem.eql(u8, d, "ar")) {
                try out.appendSlice(allocator, &.{ .AA, .R });
                i += 2;
                continue;
            }
            if (std.mem.eql(u8, d, "or")) {
                try out.appendSlice(allocator, &.{ .AO, .R });
                i += 2;
                continue;
            }
        }

        const c = rem[0];
        const next_c: u8 = if (i + 1 < len) word[i + 1] else 0;
        const has_silent_e = (i + 2 < len and !isVowelChar(next_c) and word[i + 2] == 'e' and i + 3 == len);

        // Collapse doubled consonants (e.g. "tt", "ll", "ss").
        if (next_c == c and !isVowelChar(c)) {
            i += 1;
            continue;
        }

        switch (c) {
            'a' => try out.append(allocator, if (has_silent_e) .EY else .AE),
            'e' => {
                // Silent final 'e' in multi-letter words with an earlier vowel.
                if (i + 1 == len and len > 2) {
                    i += 1;
                    continue;
                }
                try out.append(allocator, if (has_silent_e) .IY else .EH);
            },
            'i' => try out.append(allocator, if (has_silent_e) .AY else .IH),
            'o' => try out.append(allocator, if (has_silent_e) .OW else .AA),
            'u' => try out.append(allocator, if (has_silent_e) .UW else .AH),
            'y' => {
                if (i == 0) {
                    try out.append(allocator, .Y);
                } else if (i + 1 == len) {
                    try out.append(allocator, if (len <= 3) .AY else .IY);
                } else {
                    try out.append(allocator, .IH);
                }
            },
            'b' => try out.append(allocator, .B),
            'c' => {
                if (next_c == 'e' or next_c == 'i' or next_c == 'y') {
                    try out.append(allocator, .S);
                } else {
                    try out.append(allocator, .K);
                }
            },
            'd' => try out.append(allocator, .D),
            'f' => try out.append(allocator, .F),
            'g' => {
                if (next_c == 'e' or next_c == 'i' or next_c == 'y') {
                    try out.append(allocator, .JH);
                } else {
                    try out.append(allocator, .G);
                }
            },
            'h' => try out.append(allocator, .HH),
            'j' => try out.append(allocator, .JH),
            'k' => try out.append(allocator, .K),
            'l' => try out.append(allocator, .L),
            'm' => try out.append(allocator, .M),
            'n' => try out.append(allocator, .N),
            'p' => try out.append(allocator, .P),
            'q' => try out.append(allocator, .K),
            'r' => try out.append(allocator, .R),
            's' => try out.append(allocator, .S),
            't' => try out.append(allocator, .T),
            'v' => try out.append(allocator, .V),
            'w' => try out.append(allocator, .W),
            'x' => try out.appendSlice(allocator, &.{ .K, .S }),
            'z' => try out.append(allocator, .Z),
            else => {},
        }
        i += 1;
    }
}

test "English text normalizer expands numbers 0..999 and abbreviations" {
    const allocator = std.testing.allocator;

    {
        const s = try normalizeText(allocator, "Dr. Smith has 42 HP, 305 XP, and 0 errors.");
        defer allocator.free(s);
        try std.testing.expectEqualStrings(
            "doctor smith has forty two health points, three hundred five experience, and zero errors.",
            s,
        );
    }
    {
        const s = try normalizeText(allocator, "Mr. Rogers vs. 999 km at 60 fps!");
        defer allocator.free(s);
        try std.testing.expectEqualStrings(
            "mister rogers versus nine hundred ninety nine kilometers at sixty frames per second!",
            s,
        );
    }
}

test "G2P converts lexicon words, digraphs, and punctuation pauses cleanly" {
    const allocator = std.testing.allocator;

    const phones = try textToPhonemes(allocator, "Hello world, ship 7!");
    defer allocator.free(phones);

    try std.testing.expect(phones.len >= 12);
    try std.testing.expectEqual(Phoneme.HH, phones[0]);
    try std.testing.expectEqual(Phoneme.EH, phones[1]);
    try std.testing.expectEqual(Phoneme.L, phones[2]);
    try std.testing.expectEqual(Phoneme.OW, phones[3]);

    var saw_short_pause = false;
    var saw_long_pause = false;
    var saw_sh = false;
    for (phones) |p| {
        if (p == .PAUSE_SHORT) saw_short_pause = true;
        if (p == .PAUSE_LONG) saw_long_pause = true;
        if (p == .SH) saw_sh = true;
        const ft = formantTarget(p);
        try std.testing.expect(ft.f1 > 0 and ft.f2 > ft.f1 and ft.f3 > ft.f2);
        try std.testing.expect(ft.duration_ms > 0);
    }
    try std.testing.expect(saw_short_pause);
    try std.testing.expect(saw_long_pause);
    try std.testing.expect(saw_sh);
}

test "exact phrase macro normalization" {
    const allocator = std.testing.allocator;
    {
        const s = try normalizeText(allocator, "TONIC://TWIST");
        defer allocator.free(s);
        try std.testing.expectEqualStrings(
            "sparkling, crisp, and poured fresh with a twist of lime. zero bubbles wasted.",
            s,
        );
    }
    {
        const s = try normalizeText(allocator, "  Pisco and Tonic please  ");
        defer allocator.free(s);
        try std.testing.expectEqualStrings(
            "excellent choice. chilled glass, fresh lime, and pure zig fizz.",
            s,
        );
    }
    {
        const s = try normalizeText(allocator, "tonic water please");
        defer allocator.free(s);
        try std.testing.expectEqualStrings("tonic water please", s);
    }
}
