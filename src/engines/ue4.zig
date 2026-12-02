// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Tier 2 Engine Module: Unreal Engine 4 (Tonic SAPI 5 / TTS / ASR).

const types = @import("../games/types.zig");

pub const profile = types.EngineProfile{
    .kind = .ue4,
    .name = "Unreal Engine 4",
    .overrides = .{},
};
