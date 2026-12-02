// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Tonic 3-Tier Layered Speech Router (`Game -> Engine -> Core`).
//
// Architecture:
// - Tier 1 (Universal Core): Standard SAPI 5 / TTS / ASR ABI with concrete `CorePolicy` defaults.
// - Tier 2 (Engine Modules): Shared engine policies under `engines/*.zig`.
// - Tier 3 (Per-Game Modules): Isolated files under `games/g<appid>_<slug>.zig`.

const std = @import("std");
pub const games = @import("games/registry.zig");
pub const engines = @import("engines/registry.zig");
pub const GameStatus = games.types.GameStatus;
pub const EngineKind = games.types.EngineKind;
pub const CorePolicy = games.types.CorePolicy;
pub const PolicyOverrides = games.types.PolicyOverrides;
pub const GameFixFlags = games.types.GameFixFlags;
pub const EngineProfile = games.types.EngineProfile;
pub const GameProfile = games.types.GameProfile;

var g_active_exe_buf: [256]u8 = @splat(0);
var g_active_exe_len: usize = 0;
var g_active_appid_buf: [64]u8 = @splat(0);
var g_active_appid_len: usize = 0;
var g_active_profile: GameProfile = .{};
var g_active_engine: EngineProfile = .{};
var g_resolved_policy: CorePolicy = .{};

pub fn resolvePolicy(engine_prof: EngineProfile, game_prof: GameProfile) CorePolicy {
    const base = CorePolicy{};
    return base.apply(engine_prof.overrides).apply(game_prof.overrides);
}

pub fn bindProfile(profile: GameProfile) void {
    g_active_profile = profile;
    g_active_engine = engines.resolve(profile.engine);
    g_resolved_policy = resolvePolicy(g_active_engine, profile);
}

pub fn setActiveProcessWithEngine(appid: []const u8, path_or_name: []const u8, engine_hint: []const u8) void {
    const base = if (std.mem.lastIndexOfAny(u8, path_or_name, "/\\")) |sep|
        path_or_name[sep + 1 ..]
    else
        path_or_name;
    const n = @min(base.len, g_active_exe_buf.len - 1);
    if (n > 0) @memcpy(g_active_exe_buf[0..n], base[0..n]);
    g_active_exe_buf[n] = 0;
    g_active_exe_len = n;

    const an = @min(appid.len, g_active_appid_buf.len - 1);
    if (an > 0) @memcpy(g_active_appid_buf[0..an], appid[0..an]);
    g_active_appid_buf[an] = 0;
    g_active_appid_len = an;

    var prof = games.resolve(g_active_appid_buf[0..an], g_active_exe_buf[0..n]);
    if (prof.name.len == 0 and engine_hint.len > 0) {
        prof.engine = engines.parseSlug(engine_hint);
    }
    bindProfile(prof);
}

pub fn setActiveExecutable(path_or_name: []const u8) void {
    setActiveProcessWithEngine("", path_or_name, "");
}

pub fn activeExecutable() []const u8 {
    return g_active_exe_buf[0..g_active_exe_len];
}

pub fn activeProfile() GameProfile {
    return g_active_profile;
}

pub fn activeEngine() EngineProfile {
    return g_active_engine;
}

pub fn activePolicy() CorePolicy {
    return g_resolved_policy;
}

pub fn activeFlags() CorePolicy {
    return g_resolved_policy;
}

pub fn resolveFixesForExecutable(exe_basename: []const u8) CorePolicy {
    const prof = games.resolve("", exe_basename);
    return resolvePolicy(engines.resolve(prof.engine), prof);
}

test "tonic game_fixes enforces Core -> Engine -> Game policy inheritance and zero bleed" {
    setActiveProcessWithEngine("2784470", "C:\\Games\\9 Kings\\9Kings.exe", "");
    try std.testing.expectEqualStrings("9Kings.exe", activeExecutable());
    try std.testing.expectEqual(EngineKind.unity, activeProfile().engine);
    try std.testing.expect(!activePolicy().force_sync_speak);
    try std.testing.expect(!activePolicy().relaxed_asr_threshold);

    bindProfile(.{
        .appid = "9999998",
        .name = "SyntheticSpeechTitle",
        .engine = .ue4,
        .overrides = .{ .force_sync_speak = true },
    });
    try std.testing.expect(activePolicy().force_sync_speak);

    setActiveProcessWithEngine("548430", "FSD-Win64-Shipping.exe", "");
    try std.testing.expectEqual(EngineKind.ue4, activeEngine().kind);
    try std.testing.expect(!activePolicy().force_sync_speak);

    const other = resolveFixesForExecutable("OtherTitle.exe");
    try std.testing.expect(!other.force_sync_speak);
}
