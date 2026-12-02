// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// From-scratch pure-Zig Klatt-style formant speech synthesizer (22050 Hz, 16-bit PCM & f32).
// Features a Rosenberg-style glottal pulse generator with natural pitch contour
// (declination + question rise), LFSR fricative/aspiration noise source, 3-stage
// cascaded biquad formant resonators (F1, F2, F3) with smooth parameter interpolation,
// SAPI-compatible rate (-10..+10) and volume (0..100) controls, and RIFF WAV writer.

const std = @import("std");
const phonemes = @import("phonemes.zig");

// Pure-Zig Klatt formant synthesis: three cascaded biquad resonators and a glottal pulse train doing their damndest not to sound like a haunted toaster gargling gravel.
pub const SAMPLE_RATE: u32 = 22050;
pub const SAMPLE_RATE_F32: f32 = 22050.0;

/// Synthesizer configuration matching SAPI 5 ISpVoice controls.
pub const SynthConfig = struct {
    /// SAPI speech rate in [-10, +10] (0 = 1.0x nominal speed).
    rate: i32 = 0,
    /// SAPI volume in [0, 100].
    volume: u16 = 100,
    /// Base fundamental frequency F0 in Hz (default 125 Hz neutral adult voice).
    base_pitch_hz: f32 = 125.0,
    /// Pitch multiplier for SSML / SAPI `<pitch>` and `<prosody pitch="...">` controls.
    pitch_scale: f32 = 1.0,

    pub fn rateMultiplier(self: SynthConfig) f32 {
        const clamped: f32 = @floatFromInt(std.math.clamp(self.rate, -10, 10));
        // SAPI 5 rate maps -10 -> ~0.35x, 0 -> 1.0x, +10 -> ~2.6x.
        return std.math.pow(f32, 1.10, clamped);
    }

    pub fn volumeGain(self: SynthConfig) f32 {
        const clamped: f32 = @floatFromInt(std.math.clamp(self.volume, 0, 100));
        return clamped / 100.0;
    }

    pub fn effectivePitchHz(self: SynthConfig) f32 {
        const scaled = self.base_pitch_hz * std.math.clamp(self.pitch_scale, 0.45, 2.5);
        return std.math.clamp(scaled, 55.0, 420.0);
    }
};

/// Direct Form II Transposed second-order resonator (bandpass biquad) used for vocal-tract formants.
pub const FormantResonator = struct {
    b0: f32 = 1.0,
    a1: f32 = 0.0,
    a2: f32 = 0.0,
    z1: f32 = 0.0,
    z2: f32 = 0.0,

    pub fn setCoeffs(self: *FormantResonator, freq_hz: f32, bandwidth_hz: f32, sample_rate: f32) void {
        const clamped_f = std.math.clamp(freq_hz, 80.0, sample_rate * 0.45);
        const clamped_bw = std.math.clamp(bandwidth_hz, 30.0, 1200.0);
        const r = @exp(-std.math.pi * clamped_bw / sample_rate);
        const theta = 2.0 * std.math.pi * clamped_f / sample_rate;
        const a1 = -2.0 * r * @cos(theta);
        const a2 = r * r;
        // Klatt cascade resonator: unity DC gain (b0 = 1 + a1 + a2) so lower formants
        // pass through higher-frequency cascade stages without attenuation.
        const b0 = 1.0 + a1 + a2;
        self.b0 = b0;
        self.a1 = a1;
        self.a2 = a2;
    }

    pub inline fn process(self: *FormantResonator, x: f32) f32 {
        const y = self.b0 * x - self.a1 * self.z1 - self.a2 * self.z2;
        self.z2 = self.z1;
        self.z1 = y;
        return y;
    }

    pub fn reset(self: *FormantResonator) void {
        self.z1 = 0.0;
        self.z2 = 0.0;
    }
};

/// Deterministic 32-bit Galois LFSR pseudo-random noise source for unvoiced fricatives & aspiration.
pub const LfsrNoise = struct {
    state: u32 = 0xACE1_BEEF,

    pub inline fn next(self: *LfsrNoise) f32 {
        const lsb = self.state & 1;
        self.state >>= 1;
        if (lsb != 0) {
            self.state ^= 0xB400_0001;
        }
        // Map lower 16 bits to [-1.0, +1.0].
        const signed_val: i32 = @as(i32, @intCast(self.state & 0xFFFF)) - 32768;
        return @as(f32, @floatFromInt(signed_val)) / 32768.0;
    }
};

/// Rosenberg-style smooth glottal pulse wave shape in phase [0, 1).
fn glottalPulse(phase: f32) f32 {
    // Open quotient ~0.62, closing abruptness ~0.16 produces rich harmonics without harsh aliasing.
    const t_open: f32 = 0.46;
    const t_close: f32 = 0.62;
    if (phase < t_open) {
        const u = phase / t_open;
        return 0.5 * (1.0 - @cos(std.math.pi * u)) * 2.0 - 0.5;
    } else if (phase < t_close) {
        const u = (phase - t_open) / (t_close - t_open);
        return @cos(0.5 * std.math.pi * u) * 1.5 - 0.5;
    } else {
        return -0.5;
    }
}

/// Synthesizes text into mono f32 PCM samples in [-1.0, 1.0] at 22050 Hz.
pub fn synthesizeF32(allocator: std.mem.Allocator, text: []const u8, config: SynthConfig) ![]f32 {
    const phones = try phonemes.textToPhonemes(allocator, text);
    defer allocator.free(phones);

    const is_question = blk: {
        var idx = text.len;
        while (idx > 0) {
            idx -= 1;
            const c = text[idx];
            if (c == ' ' or c == '\t' or c == '\r' or c == '\n') continue;
            break :blk (c == '?');
        }
        break :blk false;
    };

    return synthesizePhonemesF32(allocator, phones, is_question, config);
}

/// Synthesizes a phoneme sequence into mono f32 PCM at 22050 Hz.
pub fn synthesizePhonemesF32(
    allocator: std.mem.Allocator,
    phones: []const phonemes.Phoneme,
    is_question: bool,
    config: SynthConfig,
) ![]f32 {
    if (phones.len == 0) {
        return allocator.alloc(f32, 0);
    }

    const speed = config.rateMultiplier();
    const vol_gain = config.volumeGain();

    // Compute exact total sample length.
    var total_samples: usize = 0;
    for (phones) |p| {
        const ft = phonemes.formantTarget(p);
        const dur_ms = @max(18.0, ft.duration_ms / speed);
        total_samples += @intFromFloat(@round(dur_ms * SAMPLE_RATE_F32 / 1000.0));
    }

    const out = try allocator.alloc(f32, total_samples);
    errdefer allocator.free(out);
    if (total_samples == 0) return out;

    var r1 = FormantResonator{};
    var r2 = FormantResonator{};
    var r3 = FormantResonator{};
    var noise_gen = LfsrNoise{};

    // Smoothly interpolated formant state across phoneme boundaries to guarantee zero clicks.
    var cur_f1: f32 = 500.0;
    var cur_f2: f32 = 1500.0;
    var cur_f3: f32 = 2500.0;
    var cur_bw1: f32 = 90.0;
    var cur_bw2: f32 = 130.0;
    var cur_bw3: f32 = 180.0;
    var cur_amp: f32 = 0.0;
    var cur_voiced: f32 = 0.0;
    var cur_noise: f32 = 0.0;

    var glottal_phase: f32 = 0.0;
    var prev_glottal: f32 = 0.0;
    var prev_hp_in: f32 = 0.0;
    var prev_hp_out: f32 = 0.0;
    var sample_cursor: usize = 0;
    const total_f32: f32 = @floatFromInt(total_samples);

    // Update resonator coefficients every control frame (32 samples ~= 1.45 ms).
    const control_hop: usize = 32;
    const smooth_alpha: f32 = 0.22;

    for (phones) |p| {
        const base = phonemes.formantTarget(p);
        const glide_opt = phonemes.diphthongGlide(p);
        const dur_ms = @max(18.0, base.duration_ms / speed);
        const seg_samples: usize = @intFromFloat(@round(dur_ms * SAMPLE_RATE_F32 / 1000.0));

        var s: usize = 0;
        while (s < seg_samples and sample_cursor < total_samples) : ({
            s += 1;
            sample_cursor += 1;
        }) {
            const local_t: f32 = @as(f32, @floatFromInt(s)) / @as(f32, @floatFromInt(@max(@as(usize, 1), seg_samples)));
            const global_t: f32 = @as(f32, @floatFromInt(sample_cursor)) / total_f32;

            // Interpolate target formant for diphthongs.
            var tgt_f1 = base.f1;
            var tgt_f2 = base.f2;
            var tgt_f3 = base.f3;
            var tgt_bw1 = base.bw1;
            var tgt_bw2 = base.bw2;
            var tgt_bw3 = base.bw3;
            if (glide_opt) |g| {
                const gt = std.math.clamp((local_t - 0.35) / 0.55, 0.0, 1.0);
                tgt_f1 = base.f1 + (g.f1 - base.f1) * gt;
                tgt_f2 = base.f2 + (g.f2 - base.f2) * gt;
                tgt_f3 = base.f3 + (g.f3 - base.f3) * gt;
                tgt_bw1 = base.bw1 + (g.bw1 - base.bw1) * gt;
                tgt_bw2 = base.bw2 + (g.bw2 - base.bw2) * gt;
                tgt_bw3 = base.bw3 + (g.bw3 - base.bw3) * gt;
            }

            // Stop consonants have a brief silent closure in the first 45% followed by a release burst.
            var seg_amp = base.amplitude;
            var seg_noise = base.noise;
            if (base.is_stop) {
                if (local_t < 0.45) {
                    seg_amp *= if (base.voiced) 0.18 else 0.02;
                    seg_noise *= 0.08;
                } else if (local_t < 0.68) {
                    seg_amp *= 1.15;
                    seg_noise = @min(1.0, seg_noise * 1.35);
                }
            }

            // Gentle cosine fade-in / fade-out at utterance boundaries.
            var edge_env: f32 = 1.0;
            if (sample_cursor < 128) {
                edge_env = @as(f32, @floatFromInt(sample_cursor)) / 128.0;
            } else if (total_samples - sample_cursor < 160) {
                edge_env = @as(f32, @floatFromInt(total_samples - sample_cursor)) / 160.0;
            }

            if ((sample_cursor % control_hop) == 0) {
                cur_f1 += (tgt_f1 - cur_f1) * smooth_alpha;
                cur_f2 += (tgt_f2 - cur_f2) * smooth_alpha;
                cur_f3 += (tgt_f3 - cur_f3) * smooth_alpha;
                cur_bw1 += (tgt_bw1 - cur_bw1) * smooth_alpha;
                cur_bw2 += (tgt_bw2 - cur_bw2) * smooth_alpha;
                cur_bw3 += (tgt_bw3 - cur_bw3) * smooth_alpha;

                r1.setCoeffs(cur_f1, cur_bw1, SAMPLE_RATE_F32);
                r2.setCoeffs(cur_f2, cur_bw2, SAMPLE_RATE_F32);
                r3.setCoeffs(cur_f3, cur_bw3, SAMPLE_RATE_F32);
            }

            // Sample-rate envelope smoothing (eliminates any amplitude discontinuity).
            const env_alpha: f32 = 0.025;
            cur_amp += (seg_amp - cur_amp) * env_alpha;
            cur_voiced += ((if (base.voiced) @as(f32, 1.0) else @as(f32, 0.0)) - cur_voiced) * env_alpha;
            cur_noise += (seg_noise - cur_noise) * env_alpha;

            // Natural pitch contour: gentle declination across statements, rise on final 25% of questions.
            var f0 = config.effectivePitchHz() * (1.06 - 0.18 * global_t);
            if (is_question and global_t > 0.72) {
                const qt = (global_t - 0.72) / 0.28;
                f0 *= (1.0 + 0.32 * qt * qt);
            }
            // Subtle natural vibrato/micro-prosody (5 Hz, +/- 0.8%).
            f0 *= 1.0 + 0.008 * @sin(2.0 * std.math.pi * 5.0 * (@as(f32, @floatFromInt(sample_cursor)) / SAMPLE_RATE_F32));

            glottal_phase += f0 / SAMPLE_RATE_F32;
            if (glottal_phase >= 1.0) glottal_phase -= 1.0;

            // Differentiated glottal pulse (models lip radiation +6 dB/oct).
            const g_raw = glottalPulse(glottal_phase);
            const g_diff = (g_raw - prev_glottal) * 1.4;
            prev_glottal = g_raw;

            const n_raw = noise_gen.next();
            const source = cur_voiced * g_diff + cur_noise * n_raw * 0.18;

            // 3-stage cascaded Klatt formant resonator bank (F1 -> F2 -> F3).
            const y1 = r1.process(source);
            const y2 = r2.process(y1);
            const y3 = r3.process(y2);

            // Mild DC-blocking high-pass filter (~60 Hz) to keep waveform centered.
            const hp = y3 - prev_hp_in + 0.985 * prev_hp_out;
            prev_hp_in = y3;
            prev_hp_out = hp;

            // Soft tanh limiter + volume scaling.
            const scaled = hp * cur_amp * edge_env * vol_gain * 0.35;
            out[sample_cursor] = std.math.tanh(scaled) * 0.88;
        }
    }

    return out;
}

/// Synthesizes text directly into 16-bit signed mono PCM samples at 22050 Hz.
pub fn synthesizePcm16(allocator: std.mem.Allocator, text: []const u8, config: SynthConfig) ![]i16 {
    const f32_samples = try synthesizeF32(allocator, text, config);
    defer allocator.free(f32_samples);

    const pcm = try allocator.alloc(i16, f32_samples.len);
    for (f32_samples, 0..) |v, idx| {
        const clamped = std.math.clamp(v, -1.0, 1.0);
        pcm[idx] = @intFromFloat(@round(clamped * 32767.0));
    }
    return pcm;
}

/// Serializes 16-bit signed mono PCM samples into a standard 44-byte RIFF WAVE buffer.
pub fn writeWav16(allocator: std.mem.Allocator, samples: []const i16, sample_rate: u32) ![]u8 {
    const data_bytes: u32 = @intCast(samples.len * @sizeOf(i16));
    const riff_chunk_size: u32 = 36 + data_bytes;
    const byte_rate: u32 = sample_rate * 2;

    const buf = try allocator.alloc(u8, 44 + data_bytes);
    @memcpy(buf[0..4], "RIFF");
    std.mem.writeInt(u32, buf[4..8], riff_chunk_size, .little);
    @memcpy(buf[8..12], "WAVE");

    @memcpy(buf[12..16], "fmt ");
    std.mem.writeInt(u32, buf[16..20], 16, .little); // PCM fmt chunk size
    std.mem.writeInt(u16, buf[20..22], 1, .little); // PCM audio format
    std.mem.writeInt(u16, buf[22..24], 1, .little); // Mono
    std.mem.writeInt(u32, buf[24..28], sample_rate, .little);
    std.mem.writeInt(u32, buf[28..32], byte_rate, .little);
    std.mem.writeInt(u16, buf[32..34], 2, .little); // Block align (1 ch * 2 bytes)
    std.mem.writeInt(u16, buf[34..36], 16, .little); // Bits per sample

    @memcpy(buf[36..40], "data");
    std.mem.writeInt(u32, buf[40..44], data_bytes, .little);

    for (samples, 0..) |s, idx| {
        const off = 44 + idx * 2;
        std.mem.writeInt(i16, buf[off..][0..2], s, .little);
    }

    return buf;
}

test "Formant synthesizer produces non-silent bounded PCM and respects rate/volume" {
    const allocator = std.testing.allocator;

    const normal = try synthesizePcm16(allocator, "Hello world.", .{ .rate = 0, .volume = 100 });
    defer allocator.free(normal);
    try std.testing.expect(normal.len > 4000);

    var peak: i32 = 0;
    var max_step: i32 = 0;
    var prev: i32 = 0;
    for (normal) |s| {
        const a = @as(i32, if (s < 0) -@as(i32, s) else s);
        if (a > peak) peak = a;
        const diff = @as(i32, s) - prev;
        const abs_diff = if (diff < 0) -diff else diff;
        if (abs_diff > max_step) max_step = abs_diff;
        prev = s;
    }
    try std.testing.expect(peak > 1500);
    try std.testing.expect(peak <= 32767);

    // Faster rate produces shorter duration.
    const fast = try synthesizePcm16(allocator, "Hello world.", .{ .rate = 6, .volume = 100 });
    defer allocator.free(fast);
    try std.testing.expect(fast.len < normal.len);

    // Zero volume produces silent audio.
    const muted = try synthesizePcm16(allocator, "Hello world.", .{ .rate = 0, .volume = 0 });
    defer allocator.free(muted);
    for (muted) |s| try std.testing.expectEqual(@as(i16, 0), s);

    // RIFF WAV header validation.
    const wav = try writeWav16(allocator, normal, SAMPLE_RATE);
    defer allocator.free(wav);
    try std.testing.expectEqual(44 + normal.len * 2, wav.len);
    try std.testing.expectEqualStrings("RIFF", wav[0..4]);
    try std.testing.expectEqualStrings("WAVE", wav[8..12]);
    try std.testing.expectEqualStrings("fmt ", wav[12..16]);
    try std.testing.expectEqualStrings("data", wav[36..40]);
    try std.testing.expectEqual(SAMPLE_RATE, std.mem.readInt(u32, wav[24..28], .little));
}
