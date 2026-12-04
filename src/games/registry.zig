// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Central registry of isolated per-game Tonic speech profiles.

const std = @import("std");
pub const types = @import("types.zig");

const g2784470_9kings = @import("g2784470_9kings.zig");
const g548430_drg = @import("g548430_drg.zig");
const g739630_phasmophobia = @import("g739630_phasmophobia.zig");
const g2379780_balatro = @import("g2379780_balatro.zig");
const g374320_ds3 = @import("g374320_ds3.zig");

pub const all_profiles = [_]types.GameProfile{
    g2784470_9kings.profile,
    g548430_drg.profile,
    g739630_phasmophobia.profile,
    g2379780_balatro.profile,
    g374320_ds3.profile,
};

pub fn resolve(appid: []const u8, exe_basename: []const u8) types.GameProfile {
    if (appid.len > 0) {
        for (all_profiles) |p| {
            if (p.appid.len > 0 and std.mem.eql(u8, p.appid, appid)) return p;
        }
    }
    if (exe_basename.len > 0) {
        for (all_profiles) |p| {
            for (p.executables) |exe| {
                if (std.ascii.eqlIgnoreCase(exe_basename, exe)) return p;
            }
        }
    }
    return .{};
}
