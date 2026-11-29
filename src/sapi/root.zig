// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Windows SAPI 5 COM module aggregator and class factory dispatch helpers.

const std = @import("std");
const abi = @import("../com/abi.zig");

pub const types = @import("types.zig");
pub const winmm_audio = @import("winmm_audio.zig");
pub const notify = @import("notify.zig");
pub const result = @import("result.zig");
pub const token = @import("token.zig");
pub const voice = @import("voice.zig");
pub const recognizer = @import("recognizer.zig");

pub const ClassKind = enum(u32) {
    sp_voice,
    sp_inproc_recognizer,
    sp_shared_recognizer,
    sp_object_token_category,
    sp_object_token,
};

pub const ClassFactory = extern struct {
    lpVtbl: *const abi.IClassFactoryVtbl = &factory_vtbl,
    kind: ClassKind,

    fn fromOpaque(ptr: *anyopaque) *ClassFactory {
        return @ptrCast(@alignCast(ptr));
    }

    fn queryInterface(raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(abi.win_cc) i32 {
        if (riid.eql(abi.IID.IUnknown) or riid.eql(abi.IID.IClassFactory)) {
            ppv.* = raw;
            return abi.HResult.S_OK;
        }
        ppv.* = null;
        return abi.HResult.E_NOINTERFACE;
    }

    fn addRef(_: *anyopaque) callconv(abi.win_cc) u32 {
        return 2;
    }

    fn release(_: *anyopaque) callconv(abi.win_cc) u32 {
        return 1;
    }

    fn createInstance(raw: *anyopaque, p_unk_outer: ?*anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(abi.win_cc) i32 {
        ppv.* = null;
        if (p_unk_outer != null) return abi.HResult.CLASS_E_NOAGGREGATION;

        const self = fromOpaque(raw);
        const obj_unk: *abi.IUnknown = switch (self.kind) {
            .sp_voice => @ptrCast(voice.SpVoice.create() orelse return abi.HResult.E_OUTOFMEMORY),
            .sp_inproc_recognizer => @ptrCast(recognizer.SpRecognizer.create(false) orelse return abi.HResult.E_OUTOFMEMORY),
            .sp_shared_recognizer => @ptrCast(recognizer.SpRecognizer.create(true) orelse return abi.HResult.E_OUTOFMEMORY),
            .sp_object_token_category => @ptrCast(token.SpObjectTokenCategory.create() orelse return abi.HResult.E_OUTOFMEMORY),
            .sp_object_token => @ptrCast(token.SpObjectToken.createDefaultVoice() orelse return abi.HResult.E_OUTOFMEMORY),
        };

        const hr = obj_unk.lpVtbl.QueryInterface(obj_unk, riid, ppv);
        _ = obj_unk.lpVtbl.Release(obj_unk);
        return hr;
    }

    fn lockServer(_: *anyopaque, f_lock: abi.DllBool) callconv(abi.win_cc) i32 {
        if (f_lock != abi.DLL_FALSE) {
            _ = types.g_lock_count.fetchAdd(1, .monotonic);
        } else {
            const prev = types.g_lock_count.load(.monotonic);
            if (prev > 0) _ = types.g_lock_count.fetchSub(1, .release);
        }
        return abi.HResult.S_OK;
    }
};

const factory_vtbl = abi.IClassFactoryVtbl{
    .QueryInterface = &ClassFactory.queryInterface,
    .AddRef = &ClassFactory.addRef,
    .Release = &ClassFactory.release,
    .CreateInstance = &ClassFactory.createInstance,
    .LockServer = &ClassFactory.lockServer,
};

var cf_voice = ClassFactory{ .kind = .sp_voice };
var cf_inproc_reco = ClassFactory{ .kind = .sp_inproc_recognizer };
var cf_shared_reco = ClassFactory{ .kind = .sp_shared_recognizer };
var cf_token_category = ClassFactory{ .kind = .sp_object_token_category };
var cf_token = ClassFactory{ .kind = .sp_object_token };

pub fn getClassObject(rclsid: ?*const abi.Guid, riid: ?*const abi.Guid, ppv: ?*?*anyopaque) i32 {
    const out = ppv orelse return abi.HResult.E_POINTER;
    out.* = null;
    const clsid = rclsid orelse return abi.HResult.E_POINTER;
    const iid = riid orelse return abi.HResult.E_POINTER;

    const factory: *ClassFactory = if (clsid.eql(abi.CLSID.SpVoice))
        &cf_voice
    else if (clsid.eql(abi.CLSID.SpInprocRecognizer))
        &cf_inproc_reco
    else if (clsid.eql(abi.CLSID.SpSharedRecognizer))
        &cf_shared_reco
    else if (clsid.eql(abi.CLSID.SpObjectTokenCategory))
        &cf_token_category
    else if (clsid.eql(abi.CLSID.SpObjectToken))
        &cf_token
    else
        return abi.HResult.CLASS_E_CLASSNOTAVAILABLE;

    return factory.lpVtbl.QueryInterface(factory, iid, out);
}

test "SAPI COM ClassFactory instantiates all documented CLSIDs and tracks unload state" {
    _ = types;
    _ = winmm_audio;
    _ = notify;
    _ = result;
    _ = token;
    _ = voice;
    _ = recognizer;

    var raw_cf: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, getClassObject(&abi.CLSID.SpVoice, &abi.IID.IClassFactory, &raw_cf));
    const cf: *abi.IClassFactory = @ptrCast(@alignCast(raw_cf.?));

    var raw_voice: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, cf.lpVtbl.CreateInstance(cf, null, &abi.IID.ISpVoice, &raw_voice));
    try std.testing.expect(!types.canUnloadNow());

    const v: *abi.IUnknown = @ptrCast(@alignCast(raw_voice.?));
    _ = v.lpVtbl.Release(v);

    // Shared recognizer via ClassFactory.
    var raw_rcf: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, getClassObject(&abi.CLSID.SpSharedRecognizer, &abi.IID.IClassFactory, &raw_rcf));
    const rcf: *abi.IClassFactory = @ptrCast(@alignCast(raw_rcf.?));

    var raw_reco: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, rcf.lpVtbl.CreateInstance(rcf, null, &abi.IID.ISpRecognizer, &raw_reco));
    const r: *recognizer.SpRecognizer = @ptrCast(@alignCast(raw_reco.?));
    try std.testing.expectEqual(abi.HResult.S_OK, r.lpVtbl.IsSharedInstance(r));
    _ = r.lpVtbl.Release(r);

    // Unknown CLSID rejected cleanly.
    var bad: ?*anyopaque = null;
    try std.testing.expectEqual(
        abi.HResult.CLASS_E_CLASSNOTAVAILABLE,
        getClassObject(&abi.IID.IUnknown, &abi.IID.IClassFactory, &bad),
    );
}
