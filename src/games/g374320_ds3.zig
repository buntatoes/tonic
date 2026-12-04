// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Tier 3 Isolated Tonic Profile: DARK SOULS III (Steam AppID 374320).

const types = @import("types.zig");

pub const profile = types.GameProfile{
    .appid = "374320",
    .name = "DARK SOULS III",
    .engine = .generic,
    .status = .in_progress,
    .executables = &.{"DarkSoulsIII.exe"},
    .overrides = .{},
};
