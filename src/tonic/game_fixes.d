// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Tonic 3-Tier Layered Speech Router (`Game -> Engine -> Core`, -betterC compatible).

module tonic.game_fixes;

import core.stdc.string : memcpy;
public import tonic.games.types;
import engines = tonic.engines.registry;
import games = tonic.games.registry;

CorePolicy resolvePolicy(EngineProfile eng, GameProfile game) @nogc nothrow pure @safe {
    return CorePolicy().apply(eng.overrides).apply(game.overrides);
}

private __gshared char[256] g_activeExeBuf;
private __gshared size_t g_activeExeLen = 0;
private __gshared GameProfile g_activeProfile;
private __gshared EngineProfile g_activeEngine;
private __gshared CorePolicy g_resolvedPolicy;

void bindProfile(GameProfile profile) @nogc nothrow {
    g_activeProfile = profile;
    g_activeEngine = engines.resolve(profile.engine);
    g_resolvedPolicy = resolvePolicy(g_activeEngine, profile);
}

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

    GameProfile prof = games.resolve(appid, g_activeExeBuf[0 .. n]);
    if (prof.name.length == 0 && engineHint.length > 0) {
        prof.engine = engines.parseSlug(engineHint);
    }
    bindProfile(prof);
}

CorePolicy activePolicy() @nogc nothrow { return g_resolvedPolicy; }
GameProfile activeProfile() @nogc nothrow { return g_activeProfile; }
EngineProfile activeEngine() @nogc nothrow { return g_activeEngine; }

unittest {
    setActiveProcessWithEngine("2784470", `C:\Games\9 Kings\9Kings.exe`, "");
    assert(activeProfile().engine == EngineKind.unity);
    assert(!activePolicy().forceSyncSpeak);
    assert(!activePolicy().relaxedAsrThreshold);

    setActiveProcessWithEngine("739630", "Phasmophobia.exe", "");
    assert(activeProfile().engine == EngineKind.unity);

    setActiveProcessWithEngine("374320", "DarkSoulsIII.exe", "");
    assert(activeProfile().engine == EngineKind.generic);
}
