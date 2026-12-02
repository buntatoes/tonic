// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Tier 3 Isolated Tonic Profile: 9 Kings (Steam AppID 2784470).

const types = @import("types.zig");

pub const profile = types.GameProfile{
    .appid = "2784470",
    .name = "9 Kings",
    .engine = .unity,
    .status = .playable,
    .executables = &.{"9Kings.exe"},
    .overrides = .{},
};
