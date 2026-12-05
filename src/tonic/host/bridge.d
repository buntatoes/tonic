// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Optional runtime Linux host speech bridge probing libspeechd.so.2 via dlopen (-betterC).

module tonic.host.bridge;

import core.stdc.stdlib : getenv;

enum BackendKind : ubyte {
    host_speechd,
    builtin_formant,
}

struct BridgeStatus {
    BackendKind backend = BackendKind.builtin_formant;
    bool hostProbeDisabled = false;
    bool speechdLibraryFound = false;
}

version (linux) {
    private extern (C) @nogc nothrow {
        void* dlopen(const(char)* filename, int flags);
        void* dlsym(void* handle, const(char)* symbol);
        int dlclose(void* handle);

        alias FnSpdOpen = void* function(const(char)* client, const(char)* conn, const(char)* user, int mode);
        alias FnSpdClose = void function(void* conn);
        alias FnSpdSay = int function(void* conn, int priority, const(char)* text);
    }
    enum int RTLD_LAZY = 1;
}

struct HostBridge {
    void* handle = null;
    void* conn = null;
    bool probeDisabled = false;

    static HostBridge initBridge() @nogc nothrow {
        HostBridge self;
        version (linux) {
            if (getenv("TONIC_NO_HOST_SPEECH") !is null) {
                self.probeDisabled = true;
                return self;
            }
            self.handle = dlopen("libspeechd.so.2", RTLD_LAZY);
            if (self.handle is null) return self;
            auto openSym = cast(FnSpdOpen) dlsym(self.handle, "spd_open");
            if (openSym !is null) {
                self.conn = openSym("tonic", "sapi", null, 0);
            }
        }
        return self;
    }

    void deinit() @nogc nothrow {
        version (linux) {
            if (conn !is null && handle !is null) {
                auto closeSym = cast(FnSpdClose) dlsym(handle, "spd_close");
                if (closeSym !is null) closeSym(conn);
                conn = null;
            }
            if (handle !is null) {
                dlclose(handle);
                handle = null;
            }
        }
    }

    BridgeStatus status() const @nogc nothrow pure @safe {
        return BridgeStatus(
            (conn !is null) ? BackendKind.host_speechd : BackendKind.builtin_formant,
            probeDisabled,
            handle !is null,
        );
    }

    bool trySpeak(const(char)* textZ) @nogc nothrow {
        version (linux) {
            if (conn is null || handle is null || textZ is null) return false;
            auto saySym = cast(FnSpdSay) dlsym(handle, "spd_say");
            if (saySym is null) return false;
            return saySym(conn, 2, textZ) >= 0;
        } else {
            return false;
        }
    }
}

unittest {
    auto hb = HostBridge.initBridge();
    scope (exit) hb.deinit();
    const st = hb.status();
    assert(st.backend == BackendKind.host_speechd || st.backend == BackendKind.builtin_formant);
}
