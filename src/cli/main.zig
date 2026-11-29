// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Native Linux CLI for Tonic (`tonic info`, `tonic speak "<text>" --wav <out.wav>`).

const std = @import("std");
const tonic = @import("tonic");

extern "c" fn write(fd: c_int, buf: [*]const u8, count: usize) isize;
extern "c" fn open(pathname: [*:0]const u8, flags: c_int, mode: c_uint) c_int;
extern "c" fn close(fd: c_int) c_int;

const O_WRONLY: c_int = 1;
const O_CREAT: c_int = 0o100;
const O_TRUNC: c_int = 0o1000;

fn writeFd(fd: c_int, data: []const u8) bool {
    var off: usize = 0;
    while (off < data.len) {
        const n = write(fd, data.ptr + off, data.len - off);
        if (n <= 0) return false;
        off += @intCast(n);
    }
    return true;
}

fn printStdout(msg: []const u8) void {
    _ = writeFd(1, msg);
}

fn printStderr(msg: []const u8) void {
    _ = writeFd(2, msg);
}

fn printUsage() void {
    printStdout(
        \\Tonic - From-scratch Apache-2.0 Speech Synthesis & Finite-Grammar ASR Engine
        \\
        \\Usage:
        \\  tonic info
        \\  tonic speak "<text>" [--wav <out.wav>] [--rate <-10..10>] [--volume <0..100>]
        \\  tonic --version
        \\  tonic --help
        \\
    );
}

fn cmdInfo(allocator: std.mem.Allocator) !u8 {
    var hb = tonic.host.HostBridge.init();
    defer hb.deinit();
    const st = hb.status();

    const backend_name: []const u8 = switch (st.backend) {
        .host_speechd => "host-speech-dispatcher (libspeechd.so.2)",
        .builtin_formant => "builtin-formant (pure Zig)",
    };

    const msg = try std.fmt.allocPrint(
        allocator,
        \\Tonic {s}
        \\  License:            Apache-2.0 (from-scratch pure Zig, zero bundled GPLv3 libraries)
        \\  TTS Engine:         Klatt-style 3-formant resonator synthesizer ({d} Hz, 16-bit PCM / f32)
        \\  Phoneme Inventory:  {d} ARPAbet-style phonemes + English G2P & number normalizer
        \\  ASR Engine:         Radix-2 FFT ({d}-pt), {d}-band Mel filterbank, {d} MFCCs, VAD + banded DTW
        \\  SAPI 5 Frontend:    sapi.dll (ISpVoice, ISpRecognizer, ISpRecoContext, ISpRecoGrammar, tokens)
        \\  Active Host Bridge: {s}
        \\  Host Probe Disabled:{s}
        \\  speechd Library:    {s}
        \\
    ,
        .{
            tonic.VERSION,
            tonic.tts.synth.SAMPLE_RATE,
            tonic.tts.phonemes.PHONEME_COUNT,
            tonic.asr.mfcc.FFT_SIZE,
            tonic.asr.mfcc.NUM_MEL_FILTERS,
            tonic.asr.mfcc.NUM_MFCC,
            backend_name,
            if (st.host_probe_disabled) " yes (TONIC_NO_HOST_SPEECH)" else " no",
            if (st.speechd_library_found) "detected" else "not found (using built-in formant synth)",
        },
    );
    defer allocator.free(msg);
    printStdout(msg);
    return 0;
}

fn cmdSpeak(allocator: std.mem.Allocator, args: []const [*:0]const u8) !u8 {
    var text: ?[]const u8 = null;
    var wav_path: ?[*:0]const u8 = null;
    var rate: i32 = 0;
    var volume: u16 = 100;

    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        const arg = std.mem.span(args[i]);
        if (std.mem.eql(u8, arg, "--wav")) {
            if (i + 1 >= args.len) {
                printStderr("tonic: --wav requires an output file path\n");
                return 2;
            }
            i += 1;
            wav_path = args[i];
        } else if (std.mem.eql(u8, arg, "--rate")) {
            if (i + 1 >= args.len) {
                printStderr("tonic: --rate requires an integer in -10..10\n");
                return 2;
            }
            i += 1;
            rate = std.fmt.parseInt(i32, std.mem.span(args[i]), 10) catch {
                printStderr("tonic: invalid --rate value\n");
                return 2;
            };
        } else if (std.mem.eql(u8, arg, "--volume")) {
            if (i + 1 >= args.len) {
                printStderr("tonic: --volume requires an integer in 0..100\n");
                return 2;
            }
            i += 1;
            volume = std.fmt.parseUnsigned(u16, std.mem.span(args[i]), 10) catch {
                printStderr("tonic: invalid --volume value\n");
                return 2;
            };
        } else if (text == null) {
            text = arg;
        } else {
            printStderr("tonic: unexpected argument\n");
            return 2;
        }
    }

    const input = text orelse {
        printStderr("tonic: speak requires a text string\n");
        return 2;
    };

    const cfg = tonic.tts.synth.SynthConfig{
        .rate = std.math.clamp(rate, -10, 10),
        .volume = std.math.clamp(volume, 0, 100),
    };

    if (wav_path) |out_path| {
        const pcm = try tonic.tts.synth.synthesizePcm16(allocator, input, cfg);
        defer allocator.free(pcm);
        const wav = try tonic.tts.synth.writeWav16(allocator, pcm, tonic.tts.synth.SAMPLE_RATE);
        defer allocator.free(wav);

        const fd = open(out_path, O_WRONLY | O_CREAT | O_TRUNC, 0o644);
        if (fd < 0) {
            printStderr("tonic: failed to open output WAV file\n");
            return 1;
        }
        defer _ = close(fd);

        if (!writeFd(fd, wav)) {
            printStderr("tonic: failed to write WAV data\n");
            return 1;
        }

        const dur_ms = (pcm.len * 1000) / tonic.tts.synth.SAMPLE_RATE;
        const summary = try std.fmt.allocPrint(
            allocator,
            "Wrote {d} bytes ({d} samples, {d} ms @ {d} Hz) to {s}\n",
            .{ wav.len, pcm.len, dur_ms, tonic.tts.synth.SAMPLE_RATE, std.mem.span(out_path) },
        );
        defer allocator.free(summary);
        printStdout(summary);
        return 0;
    }

    // No --wav specified: try optional host speech-dispatcher bridge, else synthesize and report.
    var hb = tonic.host.HostBridge.init();
    defer hb.deinit();

    if (hb.speakViaHost(allocator, input, cfg)) {
        printStdout("Spoken via host speech-dispatcher.\n");
        return 0;
    }

    const pcm = try tonic.tts.synth.synthesizePcm16(allocator, input, cfg);
    defer allocator.free(pcm);
    const dur_ms = (pcm.len * 1000) / tonic.tts.synth.SAMPLE_RATE;
    const summary = try std.fmt.allocPrint(
        allocator,
        "Synthesized {d} samples ({d} ms @ {d} Hz) via built-in formant engine (pass --wav <file.wav> to save).\n",
        .{ pcm.len, dur_ms, tonic.tts.synth.SAMPLE_RATE },
    );
    defer allocator.free(summary);
    printStdout(summary);
    return 0;
}

pub fn main(init: std.process.Init) !u8 {
    const allocator = std.heap.c_allocator;
    const argv = init.minimal.args.vector;

    if (argv.len < 2) {
        printUsage();
        return 0;
    }

    const sub = std.mem.span(argv[1]);
    if (std.mem.eql(u8, sub, "info")) {
        return cmdInfo(allocator);
    }
    if (std.mem.eql(u8, sub, "speak")) {
        return cmdSpeak(allocator, argv[2..]);
    }
    if (std.mem.eql(u8, sub, "--version") or std.mem.eql(u8, sub, "-v")) {
        const line = try std.fmt.allocPrint(allocator, "tonic {s}\n", .{tonic.VERSION});
        defer allocator.free(line);
        printStdout(line);
        return 0;
    }
    if (std.mem.eql(u8, sub, "--help") or std.mem.eql(u8, sub, "-h")) {
        printUsage();
        return 0;
    }

    printStderr("tonic: unknown command (run `tonic --help`)\n");
    return 2;
}
