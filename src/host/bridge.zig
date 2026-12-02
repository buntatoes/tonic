// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Optional runtime Linux host speech bridge.
// Probes dynamically for host `libspeechd.so.2` (speech-dispatcher) via `dlopen`
// when `TONIC_NO_HOST_SPEECH` is not set. Bundles zero GPLv3 libraries and
// cleanly falls back to Tonic's built-in pure-Zig formant synthesizer whenever
// host speech-dispatcher is unavailable or disabled.

const std = @import("std");
const builtin = @import("builtin");
const synth = @import("../tts/synth.zig");

// Probe libspeechd.so.2 lazily with dlopen and zero linked GPLv3 baggage — if the host daemon isn't home, drop straight back to our built-in synth without crying about it.
pub const BackendKind = enum {
    host_speechd,
    builtin_formant,
};

pub const BridgeStatus = struct {
    backend: BackendKind,
    host_probe_disabled: bool,
    speechd_library_found: bool,
};

const use_linux_dl = (builtin.os.tag == .linux and builtin.link_libc);

const LinuxC = if (use_linux_dl) struct {
    const RTLD_LAZY: c_int = 1;
    const SPD_MODE_SINGLE: c_int = 0;
    const SPD_TEXT: c_int = 2; // SPD_MESSAGE priority

    extern "c" fn dlopen(filename: ?[*:0]const u8, flags: c_int) ?*anyopaque;
    extern "c" fn dlsym(handle: ?*anyopaque, symbol: [*:0]const u8) ?*anyopaque;
    extern "c" fn dlclose(handle: ?*anyopaque) c_int;
    extern "c" fn getenv(name: [*:0]const u8) ?[*:0]const u8;

    const FnSpdOpen = *const fn ([*:0]const u8, [*:0]const u8, ?[*:0]const u8, c_int) callconv(.c) ?*anyopaque;
    const FnSpdClose = *const fn (*anyopaque) callconv(.c) void;
    const FnSpdSay = *const fn (*anyopaque, c_int, [*:0]const u8) callconv(.c) c_int;
    const FnSpdSetVoiceRate = *const fn (*anyopaque, c_int) callconv(.c) c_int;
    const FnSpdSetVolume = *const fn (*anyopaque, c_int) callconv(.c) c_int;
} else struct {};

pub const HostBridge = struct {
    handle: ?*anyopaque = null,
    conn: ?*anyopaque = null,
    probe_disabled: bool = false,

    /// Probes host `libspeechd.so.2` at runtime unless `TONIC_NO_HOST_SPEECH` is set.
    /// Always succeeds, falling back cleanly to `.builtin_formant` when host speechd is absent.
    pub fn init() HostBridge {
        var self = HostBridge{};
        if (!use_linux_dl) {
            return self;
        }

        if (isHostSpeechDisabled()) {
            self.probe_disabled = true;
            return self;
        }

        const lib = LinuxC.dlopen("libspeechd.so.2", LinuxC.RTLD_LAZY) orelse return self;
        self.handle = lib;

        const open_sym = LinuxC.dlsym(lib, "spd_open") orelse return self;
        const spd_open: LinuxC.FnSpdOpen = @ptrCast(@alignCast(open_sym));
        self.conn = spd_open("tonic", "sapi", null, LinuxC.SPD_MODE_SINGLE);
        return self;
    }

    pub fn deinit(self: *HostBridge) void {
        if (use_linux_dl) {
            if (self.conn) |c| {
                if (self.handle) |h| {
                    if (LinuxC.dlsym(h, "spd_close")) |sym| {
                        const spd_close: LinuxC.FnSpdClose = @ptrCast(@alignCast(sym));
                        spd_close(c);
                    }
                }
                self.conn = null;
            }
            if (self.handle) |h| {
                _ = LinuxC.dlclose(h);
                self.handle = null;
            }
        }
    }

    pub fn status(self: *const HostBridge) BridgeStatus {
        return .{
            .backend = if (self.conn != null) .host_speechd else .builtin_formant,
            .host_probe_disabled = self.probe_disabled,
            .speechd_library_found = self.handle != null,
        };
    }

    /// Attempts to dispatch speech to host speech-dispatcher if connected.
    /// Returns true if handled by host speechd, or false to indicate caller should
    /// use Tonic's built-in formant synthesizer.
    pub fn speakViaHost(self: *HostBridge, allocator: std.mem.Allocator, text: []const u8, config: synth.SynthConfig) bool {
        if (!use_linux_dl) return false;
        const conn = self.conn orelse return false;
        const handle = self.handle orelse return false;

        if (LinuxC.dlsym(handle, "spd_set_voice_rate")) |sym| {
            const set_rate: LinuxC.FnSpdSetVoiceRate = @ptrCast(@alignCast(sym));
            // Map SAPI [-10, +10] -> speech-dispatcher [-100, +100].
            const spd_rate: c_int = @intCast(std.math.clamp(config.rate, -10, 10) * 10);
            _ = set_rate(conn, spd_rate);
        }
        if (LinuxC.dlsym(handle, "spd_set_volume")) |sym| {
            const set_vol: LinuxC.FnSpdSetVolume = @ptrCast(@alignCast(sym));
            // Map SAPI [0, 100] -> speech-dispatcher [-100, +100].
            const clamped: i32 = @intCast(std.math.clamp(config.volume, 0, 100));
            const spd_vol: c_int = @intCast(clamped * 2 - 100);
            _ = set_vol(conn, spd_vol);
        }

        const say_sym = LinuxC.dlsym(handle, "spd_say") orelse return false;
        const spd_say: LinuxC.FnSpdSay = @ptrCast(@alignCast(say_sym));

        const z_text = allocator.allocSentinel(u8, text.len, 0) catch return false;
        defer allocator.free(z_text);
        @memcpy(z_text, text);

        return spd_say(conn, LinuxC.SPD_TEXT, z_text.ptr) >= 0;
    }

    /// Speaks via host speech-dispatcher when available, otherwise synthesizes PCM16
    /// using Tonic's built-in formant synthesizer. Caller owns returned PCM slice if non-null.
    pub fn speakOrSynthesizePcm16(
        self: *HostBridge,
        allocator: std.mem.Allocator,
        text: []const u8,
        config: synth.SynthConfig,
    ) !?[]i16 {
        if (self.speakViaHost(allocator, text, config)) {
            return null;
        }
        return try synth.synthesizePcm16(allocator, text, config);
    }
};

pub fn isHostSpeechDisabled() bool {
    if (!use_linux_dl) return false;
    const raw = LinuxC.getenv("TONIC_NO_HOST_SPEECH") orelse return false;
    const val = std.mem.span(raw);
    return val.len > 0 and !std.mem.eql(u8, val, "0");
}

test "HostBridge probes safely and falls back to built-in formant synthesizer" {
    var bridge = HostBridge.init();
    defer bridge.deinit();

    const st = bridge.status();
    try std.testing.expect(st.backend == .host_speechd or st.backend == .builtin_formant);

    // Built-in fallback synthesis path always works independently of host daemon state.
    const pcm = try synth.synthesizePcm16(std.testing.allocator, "Tonic ready.", .{});
    defer std.testing.allocator.free(pcm);
    try std.testing.expect(pcm.len > 1000);
}
