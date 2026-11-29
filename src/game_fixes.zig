// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Tonic Per-Game Compatibility Fix Registry (game_fixes.zig).
//
// Architecture rule:
// - Universal SAPI 5 / TTS / ASR / audio ABI fixes belong in their respective
//   core subsystems so every title benefits.
// - Game-specific quirks or workarounds MUST be isolated in this file under a
//   clearly labeled `// Game specific fixes for <Game Name>` section and gated
//   strictly by executable basename so they never regress other titles.

const std = @import("std");

pub const GameFixFlags = struct {
    /// Force synchronous SAPI Speak completion if a title polls without draining notifications.
    force_sync_speak: bool = false,
    /// Prefer conservative speech recognition confidence threshold for older SAPI 5 titles.
    relaxed_asr_threshold: bool = false,
};

var g_active_exe_buf: [256]u8 = @splat(0);
var g_active_exe_len: usize = 0;
var g_active_flags: GameFixFlags = .{};

pub fn setActiveExecutable(path_or_name: []const u8) void {
    const base = if (std.mem.lastIndexOfAny(u8, path_or_name, "/\\")) |sep|
        path_or_name[sep + 1 ..]
    else
        path_or_name;
    const n = @min(base.len, g_active_exe_buf.len - 1);
    @memcpy(g_active_exe_buf[0..n], base[0..n]);
    g_active_exe_buf[n] = 0;
    g_active_exe_len = n;
    g_active_flags = resolveFixesForExecutable(g_active_exe_buf[0..n]);
}

pub fn activeExecutable() []const u8 {
    return g_active_exe_buf[0..g_active_exe_len];
}

pub fn activeFlags() GameFixFlags {
    return g_active_flags;
}

/// Resolves per-game speech/SAPI workaround flags strictly for the matched executable basename.
/// Keep each title's workarounds in its own labeled section below.
pub fn resolveFixesForExecutable(exe_basename: []const u8) GameFixFlags {
    var flags = GameFixFlags{};

    // =========================================================================
    // Game specific fixes for 9 Kings
    // =========================================================================
    // Currently 0 game-specific workarounds required.
    if (std.ascii.eqlIgnoreCase(exe_basename, "9Kings.exe")) {
        _ = &flags;
    }

    return flags;
}

test "tonic game_fixes isolates flags by executable basename" {
    setActiveExecutable("C:\\Games\\9 Kings\\9Kings.exe");
    try std.testing.expectEqualStrings("9Kings.exe", activeExecutable());
    const f = activeFlags();
    try std.testing.expect(!f.force_sync_speak);
    try std.testing.expect(!f.relaxed_asr_threshold);

    const other = resolveFixesForExecutable("OtherTitle.exe");
    try std.testing.expect(!other.force_sync_speak);
}
