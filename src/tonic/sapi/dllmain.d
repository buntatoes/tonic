// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Windows PE sapi.dll COM entry points (x86_64-windows, i386-windows, aarch64-windows).

module tonic.sapi.dllmain;

import tonic.com.abi;
import tonic.sapi.state;
import tonic.sapi.voice;

extern (Windows) export @nogc nothrow {
    DllBool DllMain(void*, uint, void*) {
        return DLL_TRUE;
    }

    int DllGetClassObject(const(Guid)* rclsid, const(Guid)* riid, void** ppv) {
        return getClassObject(rclsid, riid, ppv);
    }

    int DllCanUnloadNow() {
        return canUnloadNow() ? HResult.S_OK : HResult.S_FALSE;
    }

    int DllRegisterServer() {
        return HResult.S_OK;
    }

    int DllUnregisterServer() {
        return HResult.S_OK;
    }
}
