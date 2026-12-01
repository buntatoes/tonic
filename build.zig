// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes

const std = @import("std");
const builtin = @import("builtin");

fn applyPortableX86Baseline(query: std.Target.Query) std.Target.Query {
    var out = query;
    const arch = out.cpu_arch orelse builtin.cpu.arch;
    if (arch == .x86_64 and out.cpu_model == .determined_by_arch_os) {
        out.cpu_model = .{ .explicit = &std.Target.x86.cpu.x86_64_v2 };
    }
    return out;
}

const WinArch = struct {
    key: []const u8,
    arch: std.Target.Cpu.Arch,
    dir: []const u8,
};

const win_arches = [_]WinArch{
    .{ .key = "x86_64", .arch = .x86_64, .dir = "x86_64-windows" },
    .{ .key = "i386", .arch = .x86, .dir = "i386-windows" },
    .{ .key = "aarch64", .arch = .aarch64, .dir = "aarch64-windows" },
};

fn archRequested(filter: []const u8, key: []const u8) bool {
    if (std.mem.eql(u8, filter, "all")) return true;
    var it = std.mem.splitScalar(u8, filter, ',');
    while (it.next()) |part| {
        if (std.mem.eql(u8, std.mem.trim(u8, part, " "), key)) return true;
    }
    return false;
}

pub fn build(b: *std.Build) void {
    const target_query = applyPortableX86Baseline(b.standardTargetOptionsQueryOnly(.{}));
    const default_target = b.resolveTargetQuery(target_query);
    const optimize = b.standardOptimizeOption(.{});
    const glibc_compat = b.option(bool, "glibc-compat", "Target glibc 2.31 for broad Linux compatibility (default: true in Release builds)") orelse (optimize != .debug);
    const with_pe_dlls = b.option(bool, "pe-dlls", "Build multi-arch Windows PE sapi.dll (default: true)") orelse true;
    const pe_archs = b.option([]const u8, "pe-archs", "Comma-separated Windows PE architectures: x86_64,i386,aarch64 (default: all)") orelse "all";

    const target = if (glibc_compat and default_target.result.os.tag == .linux and default_target.result.abi.isGnu()) blk: {
        var compat_query = target_query;
        compat_query.cpu_arch = default_target.result.cpu.arch;
        compat_query.os_tag = .linux;
        compat_query.abi = .gnu;
        compat_query.glibc_version = .{ .major = 2, .minor = 31, .patch = 0 };
        break :blk b.resolveTargetQuery(compat_query);
    } else default_target;

    // Native host core module (links libc on Linux so optional dlopen speechd bridge works).
    const host_link_libc = (target.result.os.tag == .linux);
    const tonic_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = host_link_libc,
        .strip = (optimize != .debug),
    });

    // Native shared library (libtonic.so on Linux).
    const shared_lib = b.addLibrary(.{
        .name = "tonic",
        .root_module = tonic_mod,
        .linkage = .dynamic,
    });
    b.installArtifact(shared_lib);

    // Native CLI executable (`tonic`).
    const cli_mod = b.createModule(.{
        .root_source_file = b.path("src/cli/main.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .strip = (optimize != .debug),
    });
    cli_mod.addImport("tonic", tonic_mod);

    const cli_exe = b.addExecutable(.{
        .name = "tonic",
        .root_module = cli_mod,
    });
    b.installArtifact(cli_exe);

    // Unit test suite covering all modules (COM ABI, G2P, formant synth, MFCC/FFT, DTW ASR, host bridge, SAPI 5).
    const test_step = b.step("test", "Run Tonic host unit tests");
    const unit_tests = b.addTest(.{ .root_module = tonic_mod });
    test_step.dependOn(&b.addRunArtifact(unit_tests).step);

    // Multi-architecture Windows PE sapi.dll cross-compilation (x86_64, i386, aarch64).
    if (with_pe_dlls) {
        for (win_arches) |wa| {
            if (!archRequested(pe_archs, wa.key)) continue;

            const win_query: std.Target.Query = if (wa.arch == .x86_64)
                if (target.result.cpu.arch == .x86_64) .{
                    .cpu_arch = .x86_64,
                    .cpu_model = target_query.cpu_model,
                    .cpu_features_add = target_query.cpu_features_add,
                    .cpu_features_sub = target_query.cpu_features_sub,
                    .os_tag = .windows,
                    .abi = .gnu,
                } else .{
                    .cpu_arch = .x86_64,
                    .cpu_model = .{ .explicit = &std.Target.x86.cpu.x86_64_v2 },
                    .os_tag = .windows,
                    .abi = .gnu,
                }
            else .{
                .cpu_arch = wa.arch,
                .os_tag = .windows,
                .abi = .gnu,
            };
            const win_target = b.resolveTargetQuery(win_query);

            const core_mod = b.createModule(.{
                .root_source_file = b.path("src/root.zig"),
                .target = win_target,
                .optimize = optimize,
                .link_libc = false,
            });

            const dll_mod = b.createModule(.{
                .root_source_file = b.path("src/sapi/dllmain.zig"),
                .target = win_target,
                .optimize = optimize,
                .link_libc = false,
                .strip = (optimize != .debug),
            });
            dll_mod.addImport("tonic_core", core_mod);

            const dll = b.addLibrary(.{
                .name = "sapi",
                .linkage = .dynamic,
                .root_module = dll_mod,
            });

            const inst = b.addInstallFileWithDir(
                dll.getEmittedBin(),
                .{ .custom = b.fmt("lib/tonic/{s}", .{wa.dir}) },
                "sapi.dll",
            );
            b.getInstallStep().dependOn(&inst.step);
        }
    }
}
