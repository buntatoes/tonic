// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Global COM object & class-factory lock counters for DllCanUnloadNow (-betterC).

module tonic.sapi.state;

import core.atomic : atomicOp, atomicLoad;

shared uint g_objectCount = 0;
shared uint g_lockCount = 0;

void objectCreated() @nogc nothrow {
    atomicOp!"+="(g_objectCount, 1);
}

void objectDestroyed() @nogc nothrow {
    if (atomicLoad(g_objectCount) > 0) {
        atomicOp!"-="(g_objectCount, 1);
    }
}

void lockServer(bool inc) @nogc nothrow {
    if (inc) {
        atomicOp!"+="(g_lockCount, 1);
    } else if (atomicLoad(g_lockCount) > 0) {
        atomicOp!"-="(g_lockCount, 1);
    }
}

bool canUnloadNow() @nogc nothrow {
    return atomicLoad(g_objectCount) == 0 && atomicLoad(g_lockCount) == 0;
}
