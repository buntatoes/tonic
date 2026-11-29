// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// From-scratch pure-Zig acoustic feature extractor:
// - Radix-2 Cooley-Tukey iterative FFT
// - Pre-emphasis filter (alpha = 0.97)
// - Hamming windowing
// - 26-band triangular Mel filterbank
// - Log energy + DCT-II producing 13 MFCC coefficients per 10 ms frame.

const std = @import("std");

pub const NUM_MEL_FILTERS: usize = 26;
pub const NUM_MFCC: usize = 13;
pub const FFT_SIZE: usize = 512;
pub const HALF_FFT: usize = FFT_SIZE / 2 + 1;

pub const Complex = struct {
    re: f32,
    im: f32,
};

pub const MfccFrame = [NUM_MFCC]f32;

/// In-place Radix-2 Cooley-Tukey iterative FFT (buffer length must be a power of two).
pub fn fftRadix2(buf: []Complex) void {
    const n = buf.len;
    if (n <= 1) return;
    std.debug.assert((n & (n - 1)) == 0);

    // Bit-reversal permutation.
    var j: usize = 0;
    for (0..n) |i| {
        if (i < j) {
            const tmp = buf[i];
            buf[i] = buf[j];
            buf[j] = tmp;
        }
        var bit = n >> 1;
        while (bit > 0 and (j & bit) != 0) {
            j ^= bit;
            bit >>= 1;
        }
        j |= bit;
    }

    // Butterfly stages.
    var len: usize = 2;
    while (len <= n) : (len <<= 1) {
        const half = len >> 1;
        const angle = -2.0 * std.math.pi / @as(f32, @floatFromInt(len));
        const w_step = Complex{ .re = @cos(angle), .im = @sin(angle) };

        var i: usize = 0;
        while (i < n) : (i += len) {
            var w = Complex{ .re = 1.0, .im = 0.0 };
            for (0..half) |k| {
                const u = buf[i + k];
                const v_raw = buf[i + k + half];
                const v = Complex{
                    .re = v_raw.re * w.re - v_raw.im * w.im,
                    .im = v_raw.re * w.im + v_raw.im * w.re,
                };
                buf[i + k] = .{ .re = u.re + v.re, .im = u.im + v.im };
                buf[i + k + half] = .{ .re = u.re - v.re, .im = u.im - v.im };

                const next_re = w.re * w_step.re - w.im * w_step.im;
                const next_im = w.re * w_step.im + w.im * w_step.re;
                w = .{ .re = next_re, .im = next_im };
            }
        }
    }
}

pub inline fn hzToMel(hz: f32) f32 {
    return 2595.0 * std.math.log10(1.0 + hz / 700.0);
}

pub inline fn melToHz(mel: f32) f32 {
    return 700.0 * (std.math.pow(f32, 10.0, mel / 2595.0) - 1.0);
}

/// Computes the 26-band triangular Mel filterbank weights over `HALF_FFT` power spectrum bins.
pub fn buildMelFilterbank(sample_rate: u32) [NUM_MEL_FILTERS][HALF_FFT]f32 {
    var bank: [NUM_MEL_FILTERS][HALF_FFT]f32 = @splat(@splat(0.0));
    const sr_f: f32 = @floatFromInt(sample_rate);
    const low_mel = hzToMel(80.0);
    const high_mel = hzToMel(@min(sr_f * 0.5, 8000.0));

    var bin_points: [NUM_MEL_FILTERS + 2]usize = undefined;
    for (0..NUM_MEL_FILTERS + 2) |i| {
        const frac = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(NUM_MEL_FILTERS + 1));
        const hz = melToHz(low_mel + frac * (high_mel - low_mel));
        const bin_f = @floor((@as(f32, FFT_SIZE) + 1.0) * hz / sr_f);
        bin_points[i] = @min(HALF_FFT - 1, @as(usize, @intFromFloat(@max(0.0, bin_f))));
    }

    for (0..NUM_MEL_FILTERS) |m| {
        const left = bin_points[m];
        const center = bin_points[m + 1];
        const right = bin_points[m + 2];

        if (center > left) {
            const denom: f32 = @floatFromInt(center - left);
            for (left..center) |k| {
                bank[m][k] = @as(f32, @floatFromInt(k - left)) / denom;
            }
        }
        bank[m][center] = 1.0;
        if (right > center) {
            const denom: f32 = @floatFromInt(right - center);
            for (center..right) |k| {
                bank[m][k] = @as(f32, @floatFromInt(right - k)) / denom;
            }
        }
    }

    return bank;
}

/// Extracts 13-dimensional MFCC vectors with 10 ms frame hop and 25 ms analysis window.
/// Supports arbitrary sample rates (e.g. 16000 Hz or 22050 Hz).
pub fn extractMfcc(
    allocator: std.mem.Allocator,
    samples: []const f32,
    sample_rate: u32,
) ![]MfccFrame {
    if (samples.len == 0 or sample_rate == 0) {
        return allocator.alloc(MfccFrame, 0);
    }

    const hop_len: usize = @max(1, sample_rate / 100); // 10 ms hop
    const win_len: usize = @min(FFT_SIZE, @max(hop_len, (sample_rate * 25) / 1000)); // 25 ms window

    if (samples.len < win_len) {
        return allocator.alloc(MfccFrame, 0);
    }

    const num_frames = 1 + (samples.len - win_len) / hop_len;
    const frames = try allocator.alloc(MfccFrame, num_frames);
    errdefer allocator.free(frames);

    // Precompute Hamming window and Mel filterbank.
    var window: [FFT_SIZE]f32 = @splat(0.0);
    for (0..win_len) |i| {
        const denom: f32 = @floatFromInt(@max(@as(usize, 1), win_len - 1));
        window[i] = 0.54 - 0.46 * @cos(2.0 * std.math.pi * @as(f32, @floatFromInt(i)) / denom);
    }
    const filterbank = buildMelFilterbank(sample_rate);

    // Precompute DCT-II cosine table.
    var dct_cos: [NUM_MFCC][NUM_MEL_FILTERS]f32 = undefined;
    for (0..NUM_MFCC) |c| {
        for (0..NUM_MEL_FILTERS) |m| {
            dct_cos[c][m] = @cos(
                std.math.pi * @as(f32, @floatFromInt(c)) * (@as(f32, @floatFromInt(m)) + 0.5) /
                    @as(f32, @floatFromInt(NUM_MEL_FILTERS)),
            );
        }
    }

    var fft_buf: [FFT_SIZE]Complex = undefined;
    var power: [HALF_FFT]f32 = undefined;
    var log_mel: [NUM_MEL_FILTERS]f32 = undefined;
    const pre_emph: f32 = 0.97;

    for (0..num_frames) |f| {
        const base = f * hop_len;
        for (0..win_len) |i| {
            const x = samples[base + i];
            const prev = if (base + i > 0) samples[base + i - 1] else 0.0;
            const emphasized = x - pre_emph * prev;
            fft_buf[i] = .{ .re = emphasized * window[i], .im = 0.0 };
        }
        for (win_len..FFT_SIZE) |i| {
            fft_buf[i] = .{ .re = 0.0, .im = 0.0 };
        }

        fftRadix2(&fft_buf);

        const inv_n = 1.0 / @as(f32, FFT_SIZE);
        for (0..HALF_FFT) |k| {
            const c = fft_buf[k];
            power[k] = (c.re * c.re + c.im * c.im) * inv_n;
        }

        for (0..NUM_MEL_FILTERS) |m| {
            var energy: f32 = 1e-10;
            for (0..HALF_FFT) |k| {
                const w = filterbank[m][k];
                if (w > 0.0) energy += w * power[k];
            }
            log_mel[m] = @log(energy);
        }

        var mfcc: MfccFrame = undefined;
        for (0..NUM_MFCC) |c| {
            var sum: f32 = 0.0;
            for (0..NUM_MEL_FILTERS) |m| {
                sum += log_mel[m] * dct_cos[c][m];
            }
            mfcc[c] = sum;
        }
        frames[f] = mfcc;
    }

    // Apply per-utterance Cepstral Mean Normalization (CMN) on C1..C12 for channel invariance.
    if (frames.len > 1) {
        var mean: MfccFrame = @splat(0.0);
        for (frames) |fr| {
            for (1..NUM_MFCC) |c| mean[c] += fr[c];
        }
        const inv_frames = 1.0 / @as(f32, @floatFromInt(frames.len));
        for (1..NUM_MFCC) |c| mean[c] *= inv_frames;
        for (frames) |*fr| {
            for (1..NUM_MFCC) |c| fr[c] -= mean[c];
        }
    }

    return frames;
}

/// Convenience helper converting 16-bit PCM into f32 and extracting MFCC frames.
pub fn extractMfccPcm16(
    allocator: std.mem.Allocator,
    pcm: []const i16,
    sample_rate: u32,
) ![]MfccFrame {
    const f32_buf = try allocator.alloc(f32, pcm.len);
    defer allocator.free(f32_buf);
    for (pcm, 0..) |s, idx| {
        f32_buf[idx] = @as(f32, @floatFromInt(s)) / 32768.0;
    }
    return extractMfcc(allocator, f32_buf, sample_rate);
}

test "Radix-2 FFT detects exact sinusoidal peak frequency" {
    var buf: [FFT_SIZE]Complex = undefined;
    const bin_target: usize = 32;
    for (0..FFT_SIZE) |n| {
        const theta = 2.0 * std.math.pi * @as(f32, @floatFromInt(bin_target * n)) / @as(f32, FFT_SIZE);
        buf[n] = .{ .re = @cos(theta), .im = 0.0 };
    }
    fftRadix2(&buf);

    var best_bin: usize = 0;
    var best_mag: f32 = -1.0;
    for (0..HALF_FFT) |k| {
        const mag = @sqrt(buf[k].re * buf[k].re + buf[k].im * buf[k].im);
        if (mag > best_mag) {
            best_mag = mag;
            best_bin = k;
        }
    }
    try std.testing.expectEqual(bin_target, best_bin);
    try std.testing.expect(best_mag > 250.0);
}

test "MFCC extractor produces 13 finite coefficients per 10ms frame" {
    const allocator = std.testing.allocator;
    const sr: u32 = 16000;
    const samples = try allocator.alloc(f32, sr / 2); // 500 ms
    defer allocator.free(samples);

    for (samples, 0..) |*s, i| {
        const t = @as(f32, @floatFromInt(i)) / @as(f32, sr);
        s.* = 0.5 * @sin(2.0 * std.math.pi * 440.0 * t) + 0.25 * @sin(2.0 * std.math.pi * 1320.0 * t);
    }

    const frames = try extractMfcc(allocator, samples, sr);
    defer allocator.free(frames);

    // ~48 frames for 500ms with 25ms window and 10ms hop.
    try std.testing.expect(frames.len >= 45 and frames.len <= 50);
    for (frames) |fr| {
        for (fr) |v| {
            try std.testing.expect(std.math.isFinite(v));
        }
    }
}
