// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Tonic 3-Tier Layered Speech Router (`Game -> Engine -> Core`, -betterC compatible).

module tonic.game_fixes;

import core.stdc.string : memcpy;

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

private immutable EngineProfile[5] g_engines = [
    EngineProfile(EngineKind.generic, "generic", PolicyOverrides()),
    EngineProfile(EngineKind.unity, "unity", PolicyOverrides()),
    EngineProfile(EngineKind.ue4, "ue4", PolicyOverrides()),
    EngineProfile(EngineKind.ue5, "ue5", PolicyOverrides()),
    EngineProfile(EngineKind.sdl_love, "sdl_love", PolicyOverrides()),
];

private immutable GameProfile[5] g_games = [
    GameProfile("2784470", "9 Kings", "9Kings.exe", EngineKind.unity, GameStatus.playable, PolicyOverrides()),
    GameProfile("2379780", "Balatro", "Balatro.exe", EngineKind.sdl_love, GameStatus.platinum, PolicyOverrides()),
    GameProfile("548430", "Deep Rock Galactic", "FSD-Win64-Shipping.exe", EngineKind.ue4, GameStatus.playable, PolicyOverrides()),
    GameProfile("739630", "Phasmophobia", "Phasmophobia.exe", EngineKind.unity, GameStatus.playable, PolicyOverrides()),
    GameProfile("374320", "DARK SOULS III", "DarkSoulsIII.exe", EngineKind.generic, GameStatus.playable, PolicyOverrides()),
];

private bool strEqAscii(const(char)[] a, const(char)[] b) @nogc nothrow pure @safe {
    if (a.length != b.length) return false;
    for (size_t i = 0; i < a.length; i++) {
        char ca = a[i];
        char cb = b[i];
        if (ca >= 'A' && ca <= 'Z') ca = cast(char)(ca + 32);
        if (cb >= 'A' && cb <= 'Z') cb = cast(char)(cb + 32);
        if (ca != cb) return false;
    }
    return true;
}

EngineProfile resolveEngine(EngineKind kind) @nogc nothrow pure @safe {
    foreach (ref e; g_engines) {
        if (e.kind == kind) return e;
    }
    return g_engines[0];
}

EngineKind parseEngineSlug(const(char)[] slug) @nogc nothrow pure @safe {
    foreach (ref e; g_engines) {
        if (strEqAscii(e.slug, slug)) return e.kind;
    }
    return EngineKind.generic;
}

GameProfile resolveGame(const(char)[] appid, const(char)[] exeName) @nogc nothrow pure @safe {
    if (appid.length > 0) {
        foreach (ref g; g_games) {
            if (strEqAscii(g.appid, appid)) return g;
        }
    }
    if (exeName.length > 0) {
        foreach (ref g; g_games) {
            if (strEqAscii(g.exe, exeName)) return g;
        }
    }
    return GameProfile();
}

CorePolicy resolvePolicy(EngineProfile eng, GameProfile game) @nogc nothrow pure @safe {
    return CorePolicy().apply(eng.overrides).apply(game.overrides);
}

private __gshared char[256] g_activeExeBuf;
private __gshared size_t g_activeExeLen = 0;
private __gshared GameProfile g_activeProfile;
private __gshared CorePolicy g_resolvedPolicy;

void setActiveProcessWithEngine(const(char)[] appid, const(char)[] pathOrName, const(char)[] engineHint) @nogc nothrow {
    size_t start = 0;
    for (size_t i = 0; i < pathOrName.length; i++) {
        if (pathOrName[i] == '/' || pathOrName[i] == '\\') start = i + 1;
    }
    const base = pathOrName[start .. pathOrName.length];
    const size_t n = (base.length < g_activeExeBuf.length - 1) ? base.length : g_activeExeBuf.length - 1;
    if (n > 0) memcpy(g_activeExeBuf.ptr, base.ptr, n);
    g_activeExeBuf[n] = 0;
    g_activeExeLen = n;

    GameProfile prof = resolveGame(appid, g_activeExeBuf[0 .. n]);
    if (prof.name.length == 0 && engineHint.length > 0) {
        prof.engine = parseEngineSlug(engineHint);
    }
    g_activeProfile = prof;
    g_resolvedPolicy = resolvePolicy(resolveEngine(prof.engine), prof);
}

CorePolicy activePolicy() @nogc nothrow {
    return g_resolvedPolicy;
}

GameProfile activeProfile() @nogc nothrow {
    return g_activeProfile;
}

unittest {
    setActiveProcessWithEngine("2784470", `C:\Games\9 Kings\9Kings.exe`, "");
    assert(activeProfile().engine == EngineKind.unity);
    assert(!activePolicy().forceSyncSpeak);
    assert(!activePolicy().relaxedAsrThreshold);
}
