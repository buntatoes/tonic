// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Tier 3 Isolated Tonic Profile: Deep Rock Galactic (Steam AppID 548430).

const types = @import("types.zig");

pub const profile = types.GameProfile{
    .appid = "548430",
    .name = "Deep Rock Galactic",
    .engine = .ue4,
    .status = .in_progress,
    .executables = &.{ "FSD.exe", "FSD-Win64-Shipping.exe" },
    .overrides = .{},
};
