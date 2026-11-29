// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Windows PE sapi.dll COM entry points (x86_64-windows, i386-windows, aarch64-windows).

const std = @import("std");
const builtin = @import("builtin");
const core = @import("tonic_core");
const abi = core.com;
const sapi = core.sapi;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const HResult = abi.HResult;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) abi.DllBool {
    return abi.DLL_TRUE;
}

pub export fn DllGetClassObject(
    rclsid: ?*const abi.Guid,
    riid: ?*const abi.Guid,
    ppv: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return sapi.getClassObject(rclsid, riid, ppv);
}

pub export fn DllCanUnloadNow() callconv(win_cc) i32 {
    return if (sapi.types.canUnloadNow()) HResult.S_OK else HResult.S_FALSE;
}

pub export fn DllRegisterServer() callconv(win_cc) i32 {
    return HResult.S_OK;
}

pub export fn DllUnregisterServer() callconv(win_cc) i32 {
    return HResult.S_OK;
}
