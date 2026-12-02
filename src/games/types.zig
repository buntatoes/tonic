// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Shared types for Tonic's 3-tier speech/SAPI compatibility architecture:
//   Tier 1: Universal Core (SAPI 5 / TTS / ASR)
//   Tier 2: Engine Modules (`engines/*.zig`)
//   Tier 3: Per-Game Modules (`games/g<appid>_<slug>.zig`)

pub const GameStatus = enum {
    playable,
    conditions,
    in_progress,
    planned,
    broken,
};

pub const EngineKind = enum {
    generic,
    unity,
    ue4,
    ue5,
    sdl_love,
    source,
    custom,
};

/// Optional per-layer overrides (`null` inherits from the layer below: Game -> Engine -> Core).
pub const PolicyOverrides = struct {
    force_sync_speak: ?bool = null,
    relaxed_asr_threshold: ?bool = null,
};

/// Concrete Tier 1 universal speech defaults resolved via CorePolicy |> Engine.overrides |> Game.overrides.
pub const CorePolicy = struct {
    /// Force synchronous SAPI Speak completion if a title polls without draining notifications.
    force_sync_speak: bool = false,
    /// Prefer conservative speech recognition confidence threshold for older SAPI 5 titles.
    relaxed_asr_threshold: bool = false,

    pub fn apply(self: CorePolicy, ov: PolicyOverrides) CorePolicy {
        return .{
            .force_sync_speak = ov.force_sync_speak orelse self.force_sync_speak,
            .relaxed_asr_threshold = ov.relaxed_asr_threshold orelse self.relaxed_asr_threshold,
        };
    }
};

pub const GameFixFlags = CorePolicy;

pub const EngineProfile = struct {
    kind: EngineKind = .generic,
    name: []const u8 = "Generic",
    overrides: PolicyOverrides = .{},
};

pub const GameProfile = struct {
    appid: []const u8 = "",
    name: []const u8 = "",
    engine: EngineKind = .generic,
    status: GameStatus = .in_progress,
    executables: []const []const u8 = &.{},
    overrides: PolicyOverrides = .{},
};
