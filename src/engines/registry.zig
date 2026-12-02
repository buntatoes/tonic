// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Tier 2 Engine Module Registry for Tonic.

const std = @import("std");
const types = @import("../games/types.zig");
const generic = @import("generic.zig");
const unity = @import("unity.zig");
const ue4 = @import("ue4.zig");
const ue5 = @import("ue5.zig");
const sdl_love = @import("sdl_love.zig");

pub fn resolve(kind: types.EngineKind) types.EngineProfile {
    return switch (kind) {
        .unity => unity.profile,
        .ue4 => ue4.profile,
        .ue5 => ue5.profile,
        .sdl_love => sdl_love.profile,
        .generic, .source, .custom => generic.profile,
    };
}

pub fn parseSlug(slug: []const u8) types.EngineKind {
    if (std.ascii.eqlIgnoreCase(slug, "unity")) return .unity;
    if (std.ascii.eqlIgnoreCase(slug, "ue4")) return .ue4;
    if (std.ascii.eqlIgnoreCase(slug, "ue5")) return .ue5;
    if (std.ascii.eqlIgnoreCase(slug, "sdl_love")) return .sdl_love;
    if (std.ascii.eqlIgnoreCase(slug, "source")) return .source;
    if (std.ascii.eqlIgnoreCase(slug, "custom")) return .custom;
    return .generic;
}
