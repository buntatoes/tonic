// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes

module tonic.engines.registry;

import tonic.games.types;
import generic = tonic.engines.generic;
import unity = tonic.engines.unity;
import ue4 = tonic.engines.ue4;
import ue5 = tonic.engines.ue5;
import sdl_love = tonic.engines.sdl_love;

immutable EngineProfile[5] all = [
    generic.profile,
    unity.profile,
    ue4.profile,
    ue5.profile,
    sdl_love.profile,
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

EngineProfile resolve(EngineKind kind) @nogc nothrow pure @safe {
    foreach (ref e; all) {
        if (e.kind == kind) return e;
    }
    return generic.profile;
}

EngineKind parseSlug(const(char)[] slug) @nogc nothrow pure @safe {
    foreach (ref e; all) {
        if (eqIgnoreCase(e.slug, slug)) return e.kind;
    }
    return EngineKind.generic;
}
