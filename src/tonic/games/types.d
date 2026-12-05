// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Shared Tier 1/2/3 speech compatibility policy types (-betterC).

module tonic.games.types;

enum GameStatus : ubyte {
    unverified,
    playable,
    platinum,
}

enum EngineKind : ubyte {
    generic,
    unity,
    ue4,
    ue5,
    sdl_love,
}

struct CorePolicy {
    bool forceSyncSpeak = false;
    bool relaxedAsrThreshold = false;

    CorePolicy apply(const PolicyOverrides ov) const @nogc nothrow pure @safe {
        CorePolicy outPol = this;
        if (ov.hasForceSyncSpeak) outPol.forceSyncSpeak = ov.forceSyncSpeak;
        if (ov.hasRelaxedAsrThreshold) outPol.relaxedAsrThreshold = ov.relaxedAsrThreshold;
        return outPol;
    }
}

struct PolicyOverrides {
    bool hasForceSyncSpeak = false;
    bool forceSyncSpeak = false;
    bool hasRelaxedAsrThreshold = false;
    bool relaxedAsrThreshold = false;
}

struct EngineProfile {
    EngineKind kind = EngineKind.generic;
    const(char)[] slug = "generic";
    PolicyOverrides overrides;
}

struct GameProfile {
    const(char)[] appid = "";
    const(char)[] name = "";
    const(char)[] exe = "";
    EngineKind engine = EngineKind.generic;
    GameStatus status = GameStatus.unverified;
    PolicyOverrides overrides;
}
