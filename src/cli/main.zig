// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Native Linux CLI for Tonic (`tonic info`, `tonic speak`, `tonic recognize`).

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
        \\  tonic speak "<text>" [--wav <out.wav>] [--rate <-10..10>] [--volume <0..100>] [--ssml]
        \\  tonic recognize <input.wav> --grammar <file.xml> [--phrase "<cmd>" ...]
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
        \\  TTS Engine:         Klatt-style 3-formant resonator synthesizer ({d} Hz, 16-bit PCM / f32) + SSML/SAPI XML
        \\  Phoneme Inventory:  {d} ARPAbet-style phonemes + English G2P & number normalizer
        \\  ASR Engine:         Radix-2 FFT ({d}-pt), {d}-band Mel, {d}-dim CMVN+Delta MFCC, adaptive VAD, multi-rate DTW
        \\  Grammar Formats:    W3C SRGS XML, SAPI 5 XML, and plain phrase lists
        \\  SAPI 5 Frontend:    sapi.dll (ISpVoice, ISpRecognizer, ISpRecoContext, ISpRecoGrammar, ISpRecoResult, ISpNotifySource)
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
            tonic.asr.mfcc.NUM_FEATURES,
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
    var force_ssml: bool = false;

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
        } else if (std.mem.eql(u8, arg, "--ssml")) {
            force_ssml = true;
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
    const use_ssml = force_ssml or tonic.tts.ssml.looksLikeXml(input);

    if (wav_path) |out_path| {
        const pcm = if (use_ssml)
            try tonic.tts.ssml.synthesizeSsmlPcm16(allocator, input, cfg)
        else
            try tonic.tts.synth.synthesizePcm16(allocator, input, cfg);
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

    // No --wav specified: try optional host speech-dispatcher bridge for plain text,
    // else synthesize and report.
    if (!use_ssml) {
        var hb = tonic.host.HostBridge.init();
        defer hb.deinit();

        if (hb.speakViaHost(allocator, input, cfg)) {
            printStdout("Spoken via host speech-dispatcher.\n");
            return 0;
        }
    }

    const pcm = if (use_ssml)
        try tonic.tts.ssml.synthesizeSsmlPcm16(allocator, input, cfg)
    else
        try tonic.tts.synth.synthesizePcm16(allocator, input, cfg);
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

const DecodedWav = struct {
    samples: []i16,
    sample_rate: u32,
};

fn parseWav16(allocator: std.mem.Allocator, data: []const u8) !DecodedWav {
    if (data.len < 44) return error.InvalidWav;
    if (!std.mem.eql(u8, data[0..4], "RIFF") or !std.mem.eql(u8, data[8..12], "WAVE")) {
        return error.InvalidWav;
    }

    var audio_fmt: u16 = 0;
    var channels: u16 = 0;
    var sample_rate: u32 = 0;
    var bits_per_sample: u16 = 0;
    var pcm_bytes: []const u8 = &.{};

    var off: usize = 12;
    while (off + 8 <= data.len) {
        const chunk_id = data[off .. off + 4];
        const chunk_size: usize = std.mem.readInt(u32, data[off + 4 ..][0..4], .little);
        off += 8;
        if (off + chunk_size > data.len) break;

        if (std.mem.eql(u8, chunk_id, "fmt ") and chunk_size >= 16) {
            audio_fmt = std.mem.readInt(u16, data[off..][0..2], .little);
            channels = std.mem.readInt(u16, data[off + 2 ..][0..2], .little);
            sample_rate = std.mem.readInt(u32, data[off + 4 ..][0..4], .little);
            bits_per_sample = std.mem.readInt(u16, data[off + 14 ..][0..2], .little);
        } else if (std.mem.eql(u8, chunk_id, "data")) {
            pcm_bytes = data[off .. off + chunk_size];
        }

        off += chunk_size;
        if ((chunk_size & 1) != 0 and off < data.len) off += 1; // RIFF word alignment
    }

    if (audio_fmt != 1 or bits_per_sample != 16 or channels == 0 or sample_rate == 0 or pcm_bytes.len < 2) {
        return error.UnsupportedWavFormat;
    }

    const frame_bytes: usize = @as(usize, channels) * 2;
    const num_frames = pcm_bytes.len / frame_bytes;
    const samples = try allocator.alloc(i16, num_frames);
    errdefer allocator.free(samples);

    for (0..num_frames) |f| {
        var acc: i32 = 0;
        for (0..channels) |ch| {
            const idx = f * frame_bytes + ch * 2;
            acc += std.mem.readInt(i16, pcm_bytes[idx..][0..2], .little);
        }
        samples[f] = @intCast(@divTrunc(acc, @as(i32, channels)));
    }

    return .{
        .samples = samples,
        .sample_rate = sample_rate,
    };
}

fn cmdRecognize(allocator: std.mem.Allocator, args: []const [*:0]const u8) !u8 {
    var wav_path: ?[]const u8 = null;
    var grammar_path: ?[]const u8 = null;
    var extra_phrases: std.ArrayList([]const u8) = .empty;
    defer extra_phrases.deinit(allocator);

    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        const arg = std.mem.span(args[i]);
        if (std.mem.eql(u8, arg, "--grammar") or std.mem.eql(u8, arg, "-g")) {
            if (i + 1 >= args.len) {
                printStderr("tonic: --grammar requires a file path\n");
                return 2;
            }
            i += 1;
            grammar_path = std.mem.span(args[i]);
        } else if (std.mem.eql(u8, arg, "--wav") or std.mem.eql(u8, arg, "-w")) {
            if (i + 1 >= args.len) {
                printStderr("tonic: --wav requires a WAV file path\n");
                return 2;
            }
            i += 1;
            wav_path = std.mem.span(args[i]);
        } else if (std.mem.eql(u8, arg, "--phrase") or std.mem.eql(u8, arg, "-p")) {
            if (i + 1 >= args.len) {
                printStderr("tonic: --phrase requires a command phrase\n");
                return 2;
            }
            i += 1;
            try extra_phrases.append(allocator, std.mem.span(args[i]));
        } else if (wav_path == null) {
            wav_path = arg;
        } else {
            printStderr("tonic: unexpected argument in recognize\n");
            return 2;
        }
    }

    const input_wav = wav_path orelse {
        printStderr("tonic: recognize requires an input 16-bit PCM WAV file\n");
        return 2;
    };
    if (grammar_path == null and extra_phrases.items.len == 0) {
        printStderr("tonic: recognize requires --grammar <file.xml> or at least one --phrase \"<cmd>\"\n");
        return 2;
    }

    var reco = tonic.asr.grammar.GrammarRecognizer.init(allocator);
    defer reco.deinit();

    if (grammar_path) |gpath| {
        const gbytes = tonic.sapi.winmm_audio.readFileAlloc(allocator, gpath, 2 * 1024 * 1024) catch {
            printStderr("tonic: failed to read grammar file\n");
            return 1;
        };
        defer allocator.free(gbytes);
        _ = try reco.loadGrammar(gbytes, .{});
    }

    for (extra_phrases.items) |ph| {
        _ = try reco.addPhrase(ph);
    }

    if (reco.rules.items.len == 0) {
        printStderr("tonic: grammar contains zero active phrases\n");
        return 1;
    }

    const wav_bytes = tonic.sapi.winmm_audio.readFileAlloc(allocator, input_wav, 32 * 1024 * 1024) catch {
        printStderr("tonic: failed to read input WAV file\n");
        return 1;
    };
    defer allocator.free(wav_bytes);

    const decoded = parseWav16(allocator, wav_bytes) catch {
        printStderr("tonic: input must be an uncompressed 16-bit PCM RIFF WAV file\n");
        return 1;
    };
    defer allocator.free(decoded.samples);

    const res = try reco.recognizePcm16(decoded.samples, decoded.sample_rate);
    if (!res.matched) {
        printStdout("No speech or grammar match detected.\n");
        return 1;
    }

    const out = try std.fmt.allocPrint(
        allocator,
        "Matched: \"{s}\" (rule={s}, id={d}, confidence={d:.2}, dtw={d:.3}, rules={d})\n",
        .{ res.phrase, res.rule_name, res.rule_id, res.confidence, res.dtw_distance, reco.rules.items.len },
    );
    defer allocator.free(out);
    printStdout(out);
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
    if (std.mem.eql(u8, sub, "recognize")) {
        return cmdRecognize(allocator, argv[2..]);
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
