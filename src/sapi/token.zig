// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Windows SAPI 5 ISpObjectTokenCategory, ISpObjectToken, and IEnumSpObjectTokens
// COM implementations exposing Tonic's built-in English voice and recognizer tokens.

const std = @import("std");
const abi = @import("../com/abi.zig");
const types = @import("types.zig");

const win_cc = abi.win_cc;
const HResult = abi.HResult;

pub const TONIC_VOICE_TOKEN_ID = "HKEY_LOCAL_MACHINE\\SOFTWARE\\Microsoft\\Speech\\Voices\\Tokens\\TonicEnglish";
pub const TONIC_VOICE_NAME = "Tonic English";
pub const TONIC_VOICE_VENDOR = "Tonic";
pub const TONIC_VOICE_LANGUAGE = "409";

// ---------------------------------------------------------------------------
// IEnumSpObjectTokens (slots 0..8)
// ---------------------------------------------------------------------------

pub const IEnumSpObjectTokensVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    Next: *const fn (*anyopaque, u32, [*]?*anyopaque, ?*u32) callconv(win_cc) i32,
    Skip: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    Reset: *const fn (*anyopaque) callconv(win_cc) i32,
    Clone: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    Item: *const fn (*anyopaque, u32, *?*anyopaque) callconv(win_cc) i32,
    GetCount: *const fn (*anyopaque, *u32) callconv(win_cc) i32,
};

comptime {
    abi.assertVtableCount(IEnumSpObjectTokensVtbl, 9);
    abi.assertVtableSlot(IEnumSpObjectTokensVtbl, "Next", 3);
    abi.assertVtableSlot(IEnumSpObjectTokensVtbl, "Reset", 5);
    abi.assertVtableSlot(IEnumSpObjectTokensVtbl, "Item", 7);
    abi.assertVtableSlot(IEnumSpObjectTokensVtbl, "GetCount", 8);
}

// ---------------------------------------------------------------------------
// ISpObjectToken (inherits ISpDataKey -> IUnknown; slots 0..24)
// ---------------------------------------------------------------------------

pub const ISpObjectTokenVtbl = extern struct {
    // IUnknown (0..2)
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    // ISpDataKey (3..14)
    SetData: *const fn (*anyopaque, ?[*:0]const u16, u32, ?[*]const u8) callconv(win_cc) i32,
    GetData: *const fn (*anyopaque, ?[*:0]const u16, *u32, ?[*]u8) callconv(win_cc) i32,
    SetStringValue: *const fn (*anyopaque, ?[*:0]const u16, ?[*:0]const u16) callconv(win_cc) i32,
    GetStringValue: *const fn (*anyopaque, ?[*:0]const u16, *?[*:0]u16) callconv(win_cc) i32,
    SetDWORD: *const fn (*anyopaque, ?[*:0]const u16, u32) callconv(win_cc) i32,
    GetDWORD: *const fn (*anyopaque, ?[*:0]const u16, *u32) callconv(win_cc) i32,
    OpenKey: *const fn (*anyopaque, ?[*:0]const u16, *?*anyopaque) callconv(win_cc) i32,
    CreateKey: *const fn (*anyopaque, ?[*:0]const u16, *?*anyopaque) callconv(win_cc) i32,
    DeleteKey: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    DeleteValue: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    EnumKeys: *const fn (*anyopaque, u32, *?[*:0]u16) callconv(win_cc) i32,
    EnumValues: *const fn (*anyopaque, u32, *?[*:0]u16) callconv(win_cc) i32,
    // ISpObjectToken (15..24)
    SetId: *const fn (*anyopaque, ?[*:0]const u16, ?[*:0]const u16, abi.DllBool) callconv(win_cc) i32,
    GetId: *const fn (*anyopaque, *?[*:0]u16) callconv(win_cc) i32,
    GetCategory: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CreateInstance: *const fn (*anyopaque, ?*anyopaque, u32, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    GetStorageFileName: *const fn (*anyopaque, *const abi.Guid, ?[*:0]const u16, ?[*:0]const u16, u32, *?[*:0]u16) callconv(win_cc) i32,
    RemoveStorageFileName: *const fn (*anyopaque, *const abi.Guid, ?[*:0]const u16, abi.DllBool) callconv(win_cc) i32,
    Remove: *const fn (*anyopaque, ?*const abi.Guid) callconv(win_cc) i32,
    IsUISupported: *const fn (*anyopaque, ?[*:0]const u16, ?*anyopaque, u32, ?*anyopaque, *abi.DllBool) callconv(win_cc) i32,
    DisplayUI: *const fn (*anyopaque, ?*anyopaque, ?[*:0]const u16, ?[*:0]const u16, ?*anyopaque, u32, ?*anyopaque) callconv(win_cc) i32,
    MatchesAttributes: *const fn (*anyopaque, ?[*:0]const u16, *abi.DllBool) callconv(win_cc) i32,
};

comptime {
    abi.assertVtableCount(ISpObjectTokenVtbl, 25);
    abi.assertVtableSlot(ISpObjectTokenVtbl, "GetStringValue", 6);
    abi.assertVtableSlot(ISpObjectTokenVtbl, "SetId", 15);
    abi.assertVtableSlot(ISpObjectTokenVtbl, "GetId", 16);
    abi.assertVtableSlot(ISpObjectTokenVtbl, "MatchesAttributes", 24);
}

// ---------------------------------------------------------------------------
// ISpObjectTokenCategory (inherits ISpDataKey -> IUnknown; slots 0..20)
// ---------------------------------------------------------------------------

pub const ISpObjectTokenCategoryVtbl = extern struct {
    // IUnknown (0..2)
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    // ISpDataKey (3..14)
    SetData: *const fn (*anyopaque, ?[*:0]const u16, u32, ?[*]const u8) callconv(win_cc) i32,
    GetData: *const fn (*anyopaque, ?[*:0]const u16, *u32, ?[*]u8) callconv(win_cc) i32,
    SetStringValue: *const fn (*anyopaque, ?[*:0]const u16, ?[*:0]const u16) callconv(win_cc) i32,
    GetStringValue: *const fn (*anyopaque, ?[*:0]const u16, *?[*:0]u16) callconv(win_cc) i32,
    SetDWORD: *const fn (*anyopaque, ?[*:0]const u16, u32) callconv(win_cc) i32,
    GetDWORD: *const fn (*anyopaque, ?[*:0]const u16, *u32) callconv(win_cc) i32,
    OpenKey: *const fn (*anyopaque, ?[*:0]const u16, *?*anyopaque) callconv(win_cc) i32,
    CreateKey: *const fn (*anyopaque, ?[*:0]const u16, *?*anyopaque) callconv(win_cc) i32,
    DeleteKey: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    DeleteValue: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    EnumKeys: *const fn (*anyopaque, u32, *?[*:0]u16) callconv(win_cc) i32,
    EnumValues: *const fn (*anyopaque, u32, *?[*:0]u16) callconv(win_cc) i32,
    // ISpObjectTokenCategory (15..20)
    SetId: *const fn (*anyopaque, ?[*:0]const u16, abi.DllBool) callconv(win_cc) i32,
    GetId: *const fn (*anyopaque, *?[*:0]u16) callconv(win_cc) i32,
    GetDataKey: *const fn (*anyopaque, i32, *?*anyopaque) callconv(win_cc) i32,
    EnumTokens: *const fn (*anyopaque, ?[*:0]const u16, ?[*:0]const u16, *?*anyopaque) callconv(win_cc) i32,
    SetDefaultTokenId: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    GetDefaultTokenId: *const fn (*anyopaque, *?[*:0]u16) callconv(win_cc) i32,
};

comptime {
    abi.assertVtableCount(ISpObjectTokenCategoryVtbl, 21);
    abi.assertVtableSlot(ISpObjectTokenCategoryVtbl, "SetId", 15);
    abi.assertVtableSlot(ISpObjectTokenCategoryVtbl, "EnumTokens", 18);
    abi.assertVtableSlot(ISpObjectTokenCategoryVtbl, "GetDefaultTokenId", 20);
}

// ---------------------------------------------------------------------------
// Object implementations
// ---------------------------------------------------------------------------

pub const SpObjectToken = extern struct {
    lpVtbl: *const ISpObjectTokenVtbl = &token_vtbl,
    refs: abi.ComRefCount = .{},
    id_len: usize = 0,
    id_buf: [160]u8 = @splat(0),

    pub fn createDefaultVoice() ?*SpObjectToken {
        const obj = types.comAllocator().create(SpObjectToken) catch return null;
        obj.* = .{};
        obj.setIdAscii(TONIC_VOICE_TOKEN_ID);
        types.objectCreated();
        return obj;
    }

    pub fn setIdAscii(self: *SpObjectToken, id: []const u8) void {
        const n = @min(id.len, self.id_buf.len);
        @memcpy(self.id_buf[0..n], id[0..n]);
        self.id_len = n;
    }

    pub fn getIdSlice(self: *const SpObjectToken) []const u8 {
        return self.id_buf[0..self.id_len];
    }

    fn fromOpaque(ptr: *anyopaque) *SpObjectToken {
        return @ptrCast(@alignCast(ptr));
    }

    fn queryInterface(raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        if (riid.eql(abi.IID.IUnknown) or riid.eql(abi.IID.ISpDataKey) or riid.eql(abi.IID.ISpObjectToken)) {
            _ = self.refs.addRef();
            ppv.* = raw;
            return HResult.S_OK;
        }
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }

    fn addRef(raw: *anyopaque) callconv(win_cc) u32 {
        return fromOpaque(raw).refs.addRef();
    }

    fn release(raw: *anyopaque) callconv(win_cc) u32 {
        const self = fromOpaque(raw);
        const rem = self.refs.release();
        if (rem == 0) {
            types.comAllocator().destroy(self);
            types.objectDestroyed();
        }
        return rem;
    }

    fn setData(_: *anyopaque, _: ?[*:0]const u16, _: u32, _: ?[*]const u8) callconv(win_cc) i32 {
        return HResult.E_NOTIMPL;
    }

    fn getData(_: *anyopaque, _: ?[*:0]const u16, _: *u32, _: ?[*]u8) callconv(win_cc) i32 {
        return HResult.SPERR_NOT_FOUND;
    }

    fn setStringValue(_: *anyopaque, _: ?[*:0]const u16, _: ?[*:0]const u16) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn getStringValue(_: *anyopaque, value_name: ?[*:0]const u16, pp_val: *?[*:0]u16) callconv(win_cc) i32 {
        const allocator = types.comAllocator();
        const key_utf8 = types.utf16zToUtf8Alloc(allocator, value_name) catch return HResult.E_OUTOFMEMORY;
        defer allocator.free(key_utf8);

        const result_str: []const u8 = if (key_utf8.len == 0 or std.ascii.eqlIgnoreCase(key_utf8, "Name"))
            TONIC_VOICE_NAME
        else if (std.ascii.eqlIgnoreCase(key_utf8, "Vendor"))
            TONIC_VOICE_VENDOR
        else if (std.ascii.eqlIgnoreCase(key_utf8, "Language"))
            TONIC_VOICE_LANGUAGE
        else if (std.ascii.eqlIgnoreCase(key_utf8, "Gender"))
            "Neutral"
        else {
            pp_val.* = null;
            return HResult.SPERR_NOT_FOUND;
        };

        const wide = types.utf8ToUtf16zAlloc(allocator, result_str) catch return HResult.E_OUTOFMEMORY;
        pp_val.* = wide.ptr;
        return HResult.S_OK;
    }

    fn setDword(_: *anyopaque, _: ?[*:0]const u16, _: u32) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn getDword(_: *anyopaque, _: ?[*:0]const u16, out_val: *u32) callconv(win_cc) i32 {
        out_val.* = 0;
        return HResult.SPERR_NOT_FOUND;
    }

    fn openKey(raw: *anyopaque, _: ?[*:0]const u16, pp_subkey: *?*anyopaque) callconv(win_cc) i32 {
        // Attributes subkey queries resolve cleanly against the same token key.
        _ = fromOpaque(raw).refs.addRef();
        pp_subkey.* = raw;
        return HResult.S_OK;
    }

    fn createKey(raw: *anyopaque, sub_name: ?[*:0]const u16, pp_subkey: *?*anyopaque) callconv(win_cc) i32 {
        return openKey(raw, sub_name, pp_subkey);
    }

    fn deleteKey(_: *anyopaque, _: ?[*:0]const u16) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn deleteValue(_: *anyopaque, _: ?[*:0]const u16) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn enumKeys(_: *anyopaque, _: u32, pp_name: *?[*:0]u16) callconv(win_cc) i32 {
        pp_name.* = null;
        return HResult.SPERR_NO_MORE_ITEMS;
    }

    fn enumValues(_: *anyopaque, idx: u32, pp_name: *?[*:0]u16) callconv(win_cc) i32 {
        const names = [_][]const u8{ "Name", "Vendor", "Language", "Gender" };
        if (idx >= names.len) {
            pp_name.* = null;
            return HResult.SPERR_NO_MORE_ITEMS;
        }
        const wide = types.utf8ToUtf16zAlloc(types.comAllocator(), names[idx]) catch return HResult.E_OUTOFMEMORY;
        pp_name.* = wide.ptr;
        return HResult.S_OK;
    }

    fn setId(raw: *anyopaque, _: ?[*:0]const u16, token_id: ?[*:0]const u16, _: abi.DllBool) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        const utf8 = types.utf16zToUtf8Alloc(types.comAllocator(), token_id) catch return HResult.E_OUTOFMEMORY;
        defer types.comAllocator().free(utf8);
        if (utf8.len > 0) self.setIdAscii(utf8);
        return HResult.S_OK;
    }

    fn getId(raw: *anyopaque, pp_id: *?[*:0]u16) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        const wide = types.utf8ToUtf16zAlloc(types.comAllocator(), self.getIdSlice()) catch return HResult.E_OUTOFMEMORY;
        pp_id.* = wide.ptr;
        return HResult.S_OK;
    }

    fn getCategory(_: *anyopaque, pp_cat: *?*anyopaque) callconv(win_cc) i32 {
        const cat = SpObjectTokenCategory.create() orelse return HResult.E_OUTOFMEMORY;
        pp_cat.* = cat;
        return HResult.S_OK;
    }

    fn createInstance(_: *anyopaque, _: ?*anyopaque, _: u32, _: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        ppv.* = null;
        return HResult.E_NOTIMPL;
    }

    fn getStorageFileName(_: *anyopaque, _: *const abi.Guid, _: ?[*:0]const u16, _: ?[*:0]const u16, _: u32, pp_path: *?[*:0]u16) callconv(win_cc) i32 {
        pp_path.* = null;
        return HResult.E_NOTIMPL;
    }

    fn removeStorageFileName(_: *anyopaque, _: *const abi.Guid, _: ?[*:0]const u16, _: abi.DllBool) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn remove(_: *anyopaque, _: ?*const abi.Guid) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn isUiSupported(_: *anyopaque, _: ?[*:0]const u16, _: ?*anyopaque, _: u32, _: ?*anyopaque, pf: *abi.DllBool) callconv(win_cc) i32 {
        pf.* = abi.DLL_FALSE;
        return HResult.S_OK;
    }

    fn displayUi(_: *anyopaque, _: ?*anyopaque, _: ?[*:0]const u16, _: ?[*:0]const u16, _: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
        return HResult.E_NOTIMPL;
    }

    fn matchesAttributes(_: *anyopaque, _: ?[*:0]const u16, pf_matches: *abi.DllBool) callconv(win_cc) i32 {
        pf_matches.* = abi.DLL_TRUE;
        return HResult.S_OK;
    }
};

pub const token_vtbl = ISpObjectTokenVtbl{
    .QueryInterface = &SpObjectToken.queryInterface,
    .AddRef = &SpObjectToken.addRef,
    .Release = &SpObjectToken.release,
    .SetData = &SpObjectToken.setData,
    .GetData = &SpObjectToken.getData,
    .SetStringValue = &SpObjectToken.setStringValue,
    .GetStringValue = &SpObjectToken.getStringValue,
    .SetDWORD = &SpObjectToken.setDword,
    .GetDWORD = &SpObjectToken.getDword,
    .OpenKey = &SpObjectToken.openKey,
    .CreateKey = &SpObjectToken.createKey,
    .DeleteKey = &SpObjectToken.deleteKey,
    .DeleteValue = &SpObjectToken.deleteValue,
    .EnumKeys = &SpObjectToken.enumKeys,
    .EnumValues = &SpObjectToken.enumValues,
    .SetId = &SpObjectToken.setId,
    .GetId = &SpObjectToken.getId,
    .GetCategory = &SpObjectToken.getCategory,
    .CreateInstance = &SpObjectToken.createInstance,
    .GetStorageFileName = &SpObjectToken.getStorageFileName,
    .RemoveStorageFileName = &SpObjectToken.removeStorageFileName,
    .Remove = &SpObjectToken.remove,
    .IsUISupported = &SpObjectToken.isUiSupported,
    .DisplayUI = &SpObjectToken.displayUi,
    .MatchesAttributes = &SpObjectToken.matchesAttributes,
};

pub const SpObjectTokenEnum = extern struct {
    lpVtbl: *const IEnumSpObjectTokensVtbl = &enum_vtbl,
    refs: abi.ComRefCount = .{},
    index: u32 = 0,
    count: u32 = 1,

    pub fn create() ?*SpObjectTokenEnum {
        const obj = types.comAllocator().create(SpObjectTokenEnum) catch return null;
        obj.* = .{};
        types.objectCreated();
        return obj;
    }

    fn fromOpaque(ptr: *anyopaque) *SpObjectTokenEnum {
        return @ptrCast(@alignCast(ptr));
    }

    fn queryInterface(raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        if (riid.eql(abi.IID.IUnknown) or riid.eql(abi.IID.IEnumSpObjectTokens)) {
            _ = self.refs.addRef();
            ppv.* = raw;
            return HResult.S_OK;
        }
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }

    fn addRef(raw: *anyopaque) callconv(win_cc) u32 {
        return fromOpaque(raw).refs.addRef();
    }

    fn release(raw: *anyopaque) callconv(win_cc) u32 {
        const self = fromOpaque(raw);
        const rem = self.refs.release();
        if (rem == 0) {
            types.comAllocator().destroy(self);
            types.objectDestroyed();
        }
        return rem;
    }

    fn next(raw: *anyopaque, celt: u32, pelt: [*]?*anyopaque, pcelt_fetched: ?*u32) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        var fetched: u32 = 0;
        while (fetched < celt and self.index < self.count) {
            const tok = SpObjectToken.createDefaultVoice() orelse return HResult.E_OUTOFMEMORY;
            pelt[fetched] = tok;
            fetched += 1;
            self.index += 1;
        }
        if (pcelt_fetched) |pf| pf.* = fetched;
        return if (fetched == celt) HResult.S_OK else HResult.S_FALSE;
    }

    fn skip(raw: *anyopaque, celt: u32) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        const remaining = self.count - self.index;
        if (celt <= remaining) {
            self.index += celt;
            return HResult.S_OK;
        }
        self.index = self.count;
        return HResult.S_FALSE;
    }

    fn reset(raw: *anyopaque) callconv(win_cc) i32 {
        fromOpaque(raw).index = 0;
        return HResult.S_OK;
    }

    fn clone(raw: *anyopaque, pp_enum: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        const copy = create() orelse return HResult.E_OUTOFMEMORY;
        copy.index = self.index;
        copy.count = self.count;
        pp_enum.* = copy;
        return HResult.S_OK;
    }

    fn item(raw: *anyopaque, index: u32, pp_token: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        if (index >= self.count) {
            pp_token.* = null;
            return HResult.SPERR_NO_MORE_ITEMS;
        }
        const tok = SpObjectToken.createDefaultVoice() orelse return HResult.E_OUTOFMEMORY;
        pp_token.* = tok;
        return HResult.S_OK;
    }

    fn getCount(raw: *anyopaque, p_count: *u32) callconv(win_cc) i32 {
        p_count.* = fromOpaque(raw).count;
        return HResult.S_OK;
    }
};

pub const enum_vtbl = IEnumSpObjectTokensVtbl{
    .QueryInterface = &SpObjectTokenEnum.queryInterface,
    .AddRef = &SpObjectTokenEnum.addRef,
    .Release = &SpObjectTokenEnum.release,
    .Next = &SpObjectTokenEnum.next,
    .Skip = &SpObjectTokenEnum.skip,
    .Reset = &SpObjectTokenEnum.reset,
    .Clone = &SpObjectTokenEnum.clone,
    .Item = &SpObjectTokenEnum.item,
    .GetCount = &SpObjectTokenEnum.getCount,
};

pub const SpObjectTokenCategory = extern struct {
    lpVtbl: *const ISpObjectTokenCategoryVtbl = &category_vtbl,
    refs: abi.ComRefCount = .{},
    id_len: usize = 0,
    id_buf: [160]u8 = @splat(0),

    pub fn create() ?*SpObjectTokenCategory {
        const obj = types.comAllocator().create(SpObjectTokenCategory) catch return null;
        obj.* = .{};
        obj.setIdAscii("HKEY_LOCAL_MACHINE\\SOFTWARE\\Microsoft\\Speech\\Voices");
        types.objectCreated();
        return obj;
    }

    pub fn setIdAscii(self: *SpObjectTokenCategory, id: []const u8) void {
        const n = @min(id.len, self.id_buf.len);
        @memcpy(self.id_buf[0..n], id[0..n]);
        self.id_len = n;
    }

    fn fromOpaque(ptr: *anyopaque) *SpObjectTokenCategory {
        return @ptrCast(@alignCast(ptr));
    }

    fn queryInterface(raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        if (riid.eql(abi.IID.IUnknown) or riid.eql(abi.IID.ISpDataKey) or riid.eql(abi.IID.ISpObjectTokenCategory)) {
            _ = self.refs.addRef();
            ppv.* = raw;
            return HResult.S_OK;
        }
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }

    fn addRef(raw: *anyopaque) callconv(win_cc) u32 {
        return fromOpaque(raw).refs.addRef();
    }

    fn release(raw: *anyopaque) callconv(win_cc) u32 {
        const self = fromOpaque(raw);
        const rem = self.refs.release();
        if (rem == 0) {
            types.comAllocator().destroy(self);
            types.objectDestroyed();
        }
        return rem;
    }

    fn setData(_: *anyopaque, _: ?[*:0]const u16, _: u32, _: ?[*]const u8) callconv(win_cc) i32 {
        return HResult.E_NOTIMPL;
    }

    fn getData(_: *anyopaque, _: ?[*:0]const u16, _: *u32, _: ?[*]u8) callconv(win_cc) i32 {
        return HResult.SPERR_NOT_FOUND;
    }

    fn setStringValue(_: *anyopaque, _: ?[*:0]const u16, _: ?[*:0]const u16) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn getStringValue(_: *anyopaque, _: ?[*:0]const u16, pp_val: *?[*:0]u16) callconv(win_cc) i32 {
        pp_val.* = null;
        return HResult.SPERR_NOT_FOUND;
    }

    fn setDword(_: *anyopaque, _: ?[*:0]const u16, _: u32) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn getDword(_: *anyopaque, _: ?[*:0]const u16, out_val: *u32) callconv(win_cc) i32 {
        out_val.* = 0;
        return HResult.SPERR_NOT_FOUND;
    }

    fn openKey(raw: *anyopaque, _: ?[*:0]const u16, pp_subkey: *?*anyopaque) callconv(win_cc) i32 {
        _ = fromOpaque(raw).refs.addRef();
        pp_subkey.* = raw;
        return HResult.S_OK;
    }

    fn createKey(raw: *anyopaque, sub_name: ?[*:0]const u16, pp_subkey: *?*anyopaque) callconv(win_cc) i32 {
        return openKey(raw, sub_name, pp_subkey);
    }

    fn deleteKey(_: *anyopaque, _: ?[*:0]const u16) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn deleteValue(_: *anyopaque, _: ?[*:0]const u16) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn enumKeys(_: *anyopaque, _: u32, pp_name: *?[*:0]u16) callconv(win_cc) i32 {
        pp_name.* = null;
        return HResult.SPERR_NO_MORE_ITEMS;
    }

    fn enumValues(_: *anyopaque, _: u32, pp_name: *?[*:0]u16) callconv(win_cc) i32 {
        pp_name.* = null;
        return HResult.SPERR_NO_MORE_ITEMS;
    }

    fn setId(raw: *anyopaque, cat_id: ?[*:0]const u16, _: abi.DllBool) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        const utf8 = types.utf16zToUtf8Alloc(types.comAllocator(), cat_id) catch return HResult.E_OUTOFMEMORY;
        defer types.comAllocator().free(utf8);
        if (utf8.len > 0) self.setIdAscii(utf8);
        return HResult.S_OK;
    }

    fn getId(raw: *anyopaque, pp_id: *?[*:0]u16) callconv(win_cc) i32 {
        const self = fromOpaque(raw);
        const wide = types.utf8ToUtf16zAlloc(types.comAllocator(), self.id_buf[0..self.id_len]) catch return HResult.E_OUTOFMEMORY;
        pp_id.* = wide.ptr;
        return HResult.S_OK;
    }

    fn getDataKey(raw: *anyopaque, _: i32, pp_key: *?*anyopaque) callconv(win_cc) i32 {
        _ = fromOpaque(raw).refs.addRef();
        pp_key.* = raw;
        return HResult.S_OK;
    }

    fn enumTokens(_: *anyopaque, _: ?[*:0]const u16, _: ?[*:0]const u16, pp_enum: *?*anyopaque) callconv(win_cc) i32 {
        const en = SpObjectTokenEnum.create() orelse return HResult.E_OUTOFMEMORY;
        pp_enum.* = en;
        return HResult.S_OK;
    }

    fn setDefaultTokenId(_: *anyopaque, _: ?[*:0]const u16) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn getDefaultTokenId(_: *anyopaque, pp_id: *?[*:0]u16) callconv(win_cc) i32 {
        const wide = types.utf8ToUtf16zAlloc(types.comAllocator(), TONIC_VOICE_TOKEN_ID) catch return HResult.E_OUTOFMEMORY;
        pp_id.* = wide.ptr;
        return HResult.S_OK;
    }
};

pub const category_vtbl = ISpObjectTokenCategoryVtbl{
    .QueryInterface = &SpObjectTokenCategory.queryInterface,
    .AddRef = &SpObjectTokenCategory.addRef,
    .Release = &SpObjectTokenCategory.release,
    .SetData = &SpObjectTokenCategory.setData,
    .GetData = &SpObjectTokenCategory.getData,
    .SetStringValue = &SpObjectTokenCategory.setStringValue,
    .GetStringValue = &SpObjectTokenCategory.getStringValue,
    .SetDWORD = &SpObjectTokenCategory.setDword,
    .GetDWORD = &SpObjectTokenCategory.getDword,
    .OpenKey = &SpObjectTokenCategory.openKey,
    .CreateKey = &SpObjectTokenCategory.createKey,
    .DeleteKey = &SpObjectTokenCategory.deleteKey,
    .DeleteValue = &SpObjectTokenCategory.deleteValue,
    .EnumKeys = &SpObjectTokenCategory.enumKeys,
    .EnumValues = &SpObjectTokenCategory.enumValues,
    .SetId = &SpObjectTokenCategory.setId,
    .GetId = &SpObjectTokenCategory.getId,
    .GetDataKey = &SpObjectTokenCategory.getDataKey,
    .EnumTokens = &SpObjectTokenCategory.enumTokens,
    .SetDefaultTokenId = &SpObjectTokenCategory.setDefaultTokenId,
    .GetDefaultTokenId = &SpObjectTokenCategory.getDefaultTokenId,
};

test "ISpObjectTokenCategory EnumTokens exposes Tonic built-in voice token" {
    const cat = SpObjectTokenCategory.create() orelse return error.OutOfMemory;
    defer _ = cat.lpVtbl.Release(cat);

    var raw_enum: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, cat.lpVtbl.EnumTokens(cat, null, null, &raw_enum));
    const en: *SpObjectTokenEnum = @ptrCast(@alignCast(raw_enum.?));
    defer _ = en.lpVtbl.Release(en);

    var count: u32 = 0;
    try std.testing.expectEqual(HResult.S_OK, en.lpVtbl.GetCount(en, &count));
    try std.testing.expectEqual(@as(u32, 1), count);

    var raw_tok: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, en.lpVtbl.Item(en, 0, &raw_tok));
    const tok: *SpObjectToken = @ptrCast(@alignCast(raw_tok.?));
    defer _ = tok.lpVtbl.Release(tok);

    try std.testing.expectEqualStrings(TONIC_VOICE_TOKEN_ID, tok.getIdSlice());
}
