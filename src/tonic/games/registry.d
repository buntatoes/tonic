// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes

module tonic.games.registry;

import tonic.games.types;
import g2784470 = tonic.games.g2784470_9kings;
import g2379780 = tonic.games.g2379780_balatro;
import g548430 = tonic.games.g548430_drg;
import g739630 = tonic.games.g739630_phasmophobia;
import g374320 = tonic.games.g374320_ds3;

immutable GameProfile[5] all = [
    g2784470.profile,
    g2379780.profile,
    g548430.profile,
    g739630.profile,
    g374320.profile,
];

private bool eqIgnoreCase(const(char)[] a, const(char)[] b) @nogc nothrow pure @safe {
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

GameProfile resolve(const(char)[] appid, const(char)[] exeName) @nogc nothrow pure @safe {
    if (appid.length > 0) {
        foreach (ref g; all) {
            if (eqIgnoreCase(g.appid, appid)) return g;
        }
    }
    if (exeName.length > 0) {
        foreach (ref g; all) {
            if (eqIgnoreCase(g.exe, exeName)) return g;
        }
    }
    return GameProfile();
}
