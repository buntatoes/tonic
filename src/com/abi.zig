// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Windows COM ABI foundations, exact 16-byte GUID definitions, lock-free atomic
// reference counting, comptime vtable slot-offset verification helpers, and
// documented public SAPI 5 CLSIDs and IIDs.

const std = @import("std");
const builtin = @import("builtin");

pub const win_cc: std.builtin.CallingConvention = if (builtin.os.tag == .windows) .winapi else .c;
pub const DllBool = if (builtin.os.tag == .windows) std.os.windows.BOOL else i32;
pub const DLL_TRUE: DllBool = if (builtin.os.tag == .windows) .TRUE else 1;
pub const DLL_FALSE: DllBool = if (builtin.os.tag == .windows) .FALSE else 0;

/// Standard Windows COM and SAPI 5 HRESULT status codes.
pub const HResult = struct {
    pub const S_OK: i32 = 0;
    pub const S_FALSE: i32 = 1;
    pub const E_NOTIMPL: i32 = @bitCast(@as(u32, 0x8000_4001));
    pub const E_NOINTERFACE: i32 = @bitCast(@as(u32, 0x8000_4002));
    pub const E_POINTER: i32 = @bitCast(@as(u32, 0x8000_4003));
    pub const E_ABORT: i32 = @bitCast(@as(u32, 0x8000_4004));
    pub const E_FAIL: i32 = @bitCast(@as(u32, 0x8000_4005));
    pub const E_UNEXPECTED: i32 = @bitCast(@as(u32, 0x8000_FFFF));
    pub const E_ACCESSDENIED: i32 = @bitCast(@as(u32, 0x8007_0005));
    pub const E_HANDLE: i32 = @bitCast(@as(u32, 0x8007_0006));
    pub const E_OUTOFMEMORY: i32 = @bitCast(@as(u32, 0x8007_000E));
    pub const E_INVALIDARG: i32 = @bitCast(@as(u32, 0x8007_0057));

    pub const CLASS_E_NOAGGREGATION: i32 = @bitCast(@as(u32, 0x8004_0110));
    pub const CLASS_E_CLASSNOTAVAILABLE: i32 = @bitCast(@as(u32, 0x8004_0111));

    // SAPI 5 error codes (FACILITY_ITF = 0x04, base 0x5000).
    pub const SPERR_UNINITIALIZED: i32 = @bitCast(@as(u32, 0x8004_5001));
    pub const SPERR_ALREADY_INITIALIZED: i32 = @bitCast(@as(u32, 0x8004_5002));
    pub const SPERR_UNSUPPORTED_FORMAT: i32 = @bitCast(@as(u32, 0x8004_5003));
    pub const SPERR_INVALID_FLAGS: i32 = @bitCast(@as(u32, 0x8004_5004));
    pub const SPERR_NOT_FOUND: i32 = @bitCast(@as(u32, 0x8004_503A));
    pub const SPERR_NO_MORE_ITEMS: i32 = @bitCast(@as(u32, 0x8004_5039));

    pub inline fn succeeded(hr: i32) bool {
        return hr >= 0;
    }

    pub inline fn failed(hr: i32) bool {
        return hr < 0;
    }
};

/// Standard 16-byte Windows COM GUID layout.
pub const Guid = extern struct {
    data1: u32,
    data2: u16,
    data3: u16,
    data4: [8]u8,

    pub inline fn eql(a: Guid, b: Guid) bool {
        return std.mem.eql(u8, std.mem.asBytes(&a), std.mem.asBytes(&b));
    }

    pub fn from(
        d1: u32,
        d2: u16,
        d3: u16,
        b0: u8,
        b1: u8,
        b2: u8,
        b3: u8,
        b4: u8,
        b5: u8,
        b6: u8,
        b7: u8,
    ) Guid {
        return .{
            .data1 = d1,
            .data2 = d2,
            .data3 = d3,
            .data4 = .{ b0, b1, b2, b3, b4, b5, b6, b7 },
        };
    }
};

/// Documented public SAPI 5 Class IDs (CLSIDs).
pub const CLSID = struct {
    /// {96749377-3391-11D2-9EE3-00C04F797396}
    pub const SpVoice = Guid.from(0x96749377, 0x3391, 0x11D2, 0x9E, 0xE3, 0x00, 0xC0, 0x4F, 0x79, 0x73, 0x96);
    /// {41B89B6B-9399-11D2-9623-00C04F8EE628}
    pub const SpInprocRecognizer = Guid.from(0x41B89B6B, 0x9399, 0x11D2, 0x96, 0x23, 0x00, 0xC0, 0x4F, 0x8E, 0xE6, 0x28);
    /// {3BEE4890-4FE9-4A37-8C1E-5E7E12791C1F}
    pub const SpSharedRecognizer = Guid.from(0x3BEE4890, 0x4FE9, 0x4A37, 0x8C, 0x1E, 0x5E, 0x7E, 0x12, 0x79, 0x1C, 0x1F);
    /// {A910187F-0C7A-45AC-92CC-59EDAFB77B53}
    pub const SpObjectTokenCategory = Guid.from(0xA910187F, 0x0C7A, 0x45AC, 0x92, 0xCC, 0x59, 0xED, 0xAF, 0xB7, 0x7B, 0x53);
    /// {EF411752-3736-4CB4-9C8C-8EF4CCB58EFE}
    pub const SpObjectToken = Guid.from(0xEF411752, 0x3736, 0x4CB4, 0x9C, 0x8C, 0x8E, 0xF4, 0xCC, 0xB5, 0x8E, 0xFE);
    /// {715D9C59-4442-11D2-9605-00C04F8EE628}
    pub const SpStream = Guid.from(0x715D9C59, 0x4442, 0x11D2, 0x96, 0x05, 0x00, 0xC0, 0x4F, 0x8E, 0xE6, 0x28);
};

/// Documented public COM and SAPI 5 Interface IDs (IIDs).
pub const IID = struct {
    // Core COM
    /// {00000000-0000-0000-C000-000000000046}
    pub const IUnknown = Guid.from(0x00000000, 0x0000, 0x0000, 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46);
    /// {00000001-0000-0000-C000-000000000046}
    pub const IClassFactory = Guid.from(0x00000001, 0x0000, 0x0000, 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46);
    /// {0C733A30-2A1C-11CE-ADE5-00AA0044773D}
    pub const ISequentialStream = Guid.from(0x0C733A30, 0x2A1C, 0x11CE, 0xAD, 0xE5, 0x00, 0xAA, 0x00, 0x44, 0x77, 0x3D);
    /// {0000000C-0000-0000-C000-000000000046}
    pub const IStream = Guid.from(0x0000000C, 0x0000, 0x0000, 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46);

    // SAPI 5 notifications and events
    /// {259684DC-37C3-11D2-9603-00C04F8EE628}
    pub const ISpNotifySink = Guid.from(0x259684DC, 0x37C3, 0x11D2, 0x96, 0x03, 0x00, 0xC0, 0x4F, 0x8E, 0xE6, 0x28);
    /// {5EFF4AEF-8487-11D2-961C-00C04F8EE628}
    pub const ISpNotifySource = Guid.from(0x5EFF4AEF, 0x8487, 0x11D2, 0x96, 0x1C, 0x00, 0xC0, 0x4F, 0x8E, 0xE6, 0x28);
    /// {BE7A9CCE-5F9E-11D2-960F-00C04F8EE628}
    pub const ISpEventSource = Guid.from(0xBE7A9CCE, 0x5F9E, 0x11D2, 0x96, 0x0F, 0x00, 0xC0, 0x4F, 0x8E, 0xE6, 0x28);

    // SAPI 5 voice synthesis
    /// {6C44DF74-72B9-4992-A1EC-EF996E0422D4}
    pub const ISpVoice = Guid.from(0x6C44DF74, 0x72B9, 0x4992, 0xA1, 0xEC, 0xEF, 0x99, 0x6E, 0x04, 0x22, 0xD4);

    // SAPI 5 speech recognition
    /// {1A5C0354-B621-4B5A-8791-D306ED379E53}
    pub const ISpPhrase = Guid.from(0x1A5C0354, 0xB621, 0x4B5A, 0x87, 0x91, 0xD3, 0x06, 0xED, 0x37, 0x9E, 0x53);
    /// {20B053BE-E235-43CD-9A2A-8D17A48B7842}
    pub const ISpRecoResult = Guid.from(0x20B053BE, 0xE235, 0x43CD, 0x9A, 0x2A, 0x8D, 0x17, 0xA4, 0x8B, 0x78, 0x42);
    /// {5B4FB971-B115-4DE1-AD97-E482E3BF6EE4}
    pub const ISpProperties = Guid.from(0x5B4FB971, 0xB115, 0x4DE1, 0xAD, 0x97, 0xE4, 0x82, 0xE3, 0xBF, 0x6E, 0xE4);
    /// {C2B5F241-DAA0-4507-9E16-5A1EAA2B7A5C}
    pub const ISpRecognizer = Guid.from(0xC2B5F241, 0xDAA0, 0x4507, 0x9E, 0x16, 0x5A, 0x1E, 0xAA, 0x2B, 0x7A, 0x5C);
    /// {F740A62F-7C15-489E-8234-940A33D9272D}
    pub const ISpRecoContext = Guid.from(0xF740A62F, 0x7C15, 0x489E, 0x82, 0x34, 0x94, 0x0A, 0x33, 0xD9, 0x27, 0x2D);
    /// {8137828F-591A-4A42-BE58-49EA7EBAAC68}
    pub const ISpGrammarBuilder = Guid.from(0x8137828F, 0x591A, 0x4A42, 0xBE, 0x58, 0x49, 0xEA, 0x7E, 0xBA, 0xAC, 0x68);
    /// {2177DB29-7F45-47D0-8554-067E91C80502}
    pub const ISpRecoGrammar = Guid.from(0x2177DB29, 0x7F45, 0x47D0, 0x85, 0x54, 0x06, 0x7E, 0x91, 0xC8, 0x05, 0x02);

    // SAPI 5 object tokens and categories
    /// {14056581-E16C-11D2-BB90-00C04F8EE6C0}
    pub const ISpDataKey = Guid.from(0x14056581, 0xE16C, 0x11D2, 0xBB, 0x90, 0x00, 0xC0, 0x4F, 0x8E, 0xE6, 0xC0);
    /// {2D3D3845-39AF-4850-BBF9-40B49780011D}
    pub const ISpObjectTokenCategory = Guid.from(0x2D3D3845, 0x39AF, 0x4850, 0xBB, 0xF9, 0x40, 0xB4, 0x97, 0x80, 0x01, 0x1D);
    /// {14056589-E16C-11D2-BB90-00C04F8EE6C0}
    pub const ISpObjectToken = Guid.from(0x14056589, 0xE16C, 0x11D2, 0xBB, 0x90, 0x00, 0xC0, 0x4F, 0x8E, 0xE6, 0xC0);
    /// {06B64F9E-7FDA-11D2-B4F2-00C04F797396}
    pub const IEnumSpObjectTokens = Guid.from(0x06B64F9E, 0x7FDA, 0x11D2, 0xB4, 0xF2, 0x00, 0xC0, 0x4F, 0x79, 0x73, 0x96);

    // SAPI 5 streams
    /// {BED530BE-2606-4F4D-A1C0-54C5CDA5566F}
    pub const ISpStreamFormat = Guid.from(0xBED530BE, 0x2606, 0x4F4D, 0xA1, 0xC0, 0x54, 0xC5, 0xCD, 0xA5, 0x56, 0x6F);
    /// {12E3CCA9-7518-44C5-A5E7-BA5A79CB929E}
    pub const ISpStream = Guid.from(0x12E3CCA9, 0x7518, 0x44C5, 0xA5, 0xE7, 0xBA, 0x5A, 0x79, 0xCB, 0x92, 0x9E);
};

// Convenience aliases matching standard SAPI constant naming.
pub const CLSID_SpVoice = CLSID.SpVoice;
pub const CLSID_SpInprocRecognizer = CLSID.SpInprocRecognizer;
pub const CLSID_SpSharedRecognizer = CLSID.SpSharedRecognizer;
pub const CLSID_SpObjectTokenCategory = CLSID.SpObjectTokenCategory;
pub const CLSID_SpObjectToken = CLSID.SpObjectToken;
pub const CLSID_SpStream = CLSID.SpStream;

pub const IID_IUnknown = IID.IUnknown;
pub const IID_IClassFactory = IID.IClassFactory;
pub const IID_ISpNotifySink = IID.ISpNotifySink;
pub const IID_ISpVoice = IID.ISpVoice;
pub const IID_ISpPhrase = IID.ISpPhrase;
pub const IID_ISpRecoResult = IID.ISpRecoResult;
pub const IID_ISpRecognizer = IID.ISpRecognizer;
pub const IID_ISpRecoContext = IID.ISpRecoContext;
pub const IID_ISpRecoGrammar = IID.ISpRecoGrammar;
pub const IID_ISpObjectTokenCategory = IID.ISpObjectTokenCategory;
pub const IID_ISpObjectToken = IID.ISpObjectToken;
pub const IID_IEnumSpObjectTokens = IID.IEnumSpObjectTokens;
pub const IID_ISpStream = IID.ISpStream;

/// Base COM IUnknown vtable layout (slots 0..2).
pub const IUnknownVtbl = extern struct {
    QueryInterface: *const fn (self: *anyopaque, riid: *const Guid, ppv: *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (self: *anyopaque) callconv(win_cc) u32,
    Release: *const fn (self: *anyopaque) callconv(win_cc) u32,
};

pub const IUnknown = extern struct {
    lpVtbl: *const IUnknownVtbl,
};

/// Standard COM IClassFactory vtable layout (slots 0..4).
pub const IClassFactoryVtbl = extern struct {
    QueryInterface: *const fn (self: *anyopaque, riid: *const Guid, ppv: *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (self: *anyopaque) callconv(win_cc) u32,
    Release: *const fn (self: *anyopaque) callconv(win_cc) u32,
    CreateInstance: *const fn (self: *anyopaque, p_unk_outer: ?*anyopaque, riid: *const Guid, ppv: *?*anyopaque) callconv(win_cc) i32,
    LockServer: *const fn (self: *anyopaque, f_lock: DllBool) callconv(win_cc) i32,
};

pub const IClassFactory = extern struct {
    lpVtbl: *const IClassFactoryVtbl,
};

/// Lock-free atomic COM reference counter mixin (extern-layout safe for COM structs).
pub const ComRefCount = extern struct {
    raw: u32 = 1,

    pub inline fn addRef(self: *ComRefCount) u32 {
        return @atomicRmw(u32, &self.raw, .Add, 1, .monotonic) + 1;
    }

    /// Decrements reference count with release/acquire ordering and returns the new count.
    /// Caller destroys the object when the returned count is 0.
    pub inline fn release(self: *ComRefCount) u32 {
        const prev = @atomicRmw(u32, &self.raw, .Sub, 1, .release);
        if (prev == 1) {
            _ = @atomicLoad(u32, &self.raw, .acquire);
            return 0;
        }
        return prev - 1;
    }

    pub inline fn load(self: *const ComRefCount) u32 {
        return @atomicLoad(u32, &self.raw, .monotonic);
    }
};

/// Comptime assertion verifying that a vtable field lives at the exact Windows COM slot index.
pub fn assertVtableSlot(comptime Vtbl: type, comptime field_name: []const u8, comptime expected_slot: usize) void {
    comptime {
        const expected_offset = expected_slot * @sizeOf(usize);
        const actual_offset = @offsetOf(Vtbl, field_name);
        if (actual_offset != expected_offset) {
            @compileError(std.fmt.comptimePrint(
                "COM vtable slot mismatch for {s}.{s}: expected slot {} (offset {}), got offset {}",
                .{ @typeName(Vtbl), field_name, expected_slot, expected_offset, actual_offset },
            ));
        }
    }
}

/// Comptime assertion verifying total slot count of an extern COM vtable struct.
pub fn assertVtableCount(comptime Vtbl: type, comptime expected_slots: usize) void {
    comptime {
        const expected_size = expected_slots * @sizeOf(usize);
        if (@sizeOf(Vtbl) != expected_size) {
            @compileError(std.fmt.comptimePrint(
                "COM vtable size mismatch for {s}: expected {} slots ({} bytes), got {} bytes",
                .{ @typeName(Vtbl), expected_slots, expected_size, @sizeOf(Vtbl) },
            ));
        }
    }
}

comptime {
    assertVtableCount(IUnknownVtbl, 3);
    assertVtableSlot(IUnknownVtbl, "QueryInterface", 0);
    assertVtableSlot(IUnknownVtbl, "AddRef", 1);
    assertVtableSlot(IUnknownVtbl, "Release", 2);

    assertVtableCount(IClassFactoryVtbl, 5);
    assertVtableSlot(IClassFactoryVtbl, "CreateInstance", 3);
    assertVtableSlot(IClassFactoryVtbl, "LockServer", 4);
}

test "COM Guid layout, SAPI 5 CLSID/IID uniqueness, and ComRefCount lifecycle" {
    try std.testing.expectEqual(@as(usize, 16), @sizeOf(Guid));
    try std.testing.expect(IID.IUnknown.eql(IID_IUnknown));
    try std.testing.expect(CLSID.SpVoice.eql(CLSID_SpVoice));
    try std.testing.expect(!CLSID.SpVoice.eql(IID.ISpVoice));
    try std.testing.expect(!CLSID.SpInprocRecognizer.eql(CLSID.SpSharedRecognizer));
    try std.testing.expect(!IID.ISpRecognizer.eql(IID.ISpRecoContext));
    try std.testing.expect(!IID.ISpRecoGrammar.eql(IID.ISpObjectToken));
    try std.testing.expect(!IID.ISpObjectTokenCategory.eql(IID.ISpStream));
    try std.testing.expect(!IID.IUnknown.eql(IID.IClassFactory));

    var rc = ComRefCount{};
    try std.testing.expectEqual(@as(u32, 1), rc.load());
    try std.testing.expectEqual(@as(u32, 2), rc.addRef());
    try std.testing.expectEqual(@as(u32, 1), rc.release());
    try std.testing.expectEqual(@as(u32, 0), rc.release());

    try std.testing.expect(HResult.succeeded(HResult.S_OK));
    try std.testing.expect(HResult.succeeded(HResult.S_FALSE));
    try std.testing.expect(HResult.failed(HResult.E_NOINTERFACE));
    try std.testing.expect(HResult.failed(HResult.CLASS_E_CLASSNOTAVAILABLE));
    try std.testing.expect(HResult.failed(HResult.SPERR_NOT_FOUND));
}
