// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Tier 3 Isolated Tonic Profile: Phasmophobia (Steam AppID 739630).

const types = @import("types.zig");

pub const profile = types.GameProfile{
    .appid = "739630",
    .name = "Phasmophobia",
    .engine = .unity,
    .status = .in_progress,
    .executables = &.{"Phasmophobia.exe"},
    .overrides = .{},
};
