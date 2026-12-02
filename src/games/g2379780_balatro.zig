// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Tier 3 Isolated Tonic Profile: Balatro (Steam AppID 2379780).

const types = @import("types.zig");

pub const profile = types.GameProfile{
    .appid = "2379780",
    .name = "Balatro",
    .engine = .sdl_love,
    .status = .playable,
    .executables = &.{"Balatro.exe"},
    .overrides = .{},
};
