// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Tier 2 Engine Module: Unity (Tonic SAPI 5 / TTS / ASR).

const types = @import("../games/types.zig");

pub const profile = types.EngineProfile{
    .kind = .unity,
    .name = "Unity",
    .overrides = .{},
};
