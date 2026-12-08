// SPDX-License-Identifier: BSD-3-Clause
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

fn hlcCpuName(target: std.Target) ?[]const u8 {
    if (target.cpu.arch != .x86_64) return null;
    const name = target.cpu.model.name;
    if (std.mem.eql(u8, name, "x86_64_v2")) return "x86-64-v2";
    if (std.mem.eql(u8, name, "x86_64_v3")) return "x86-64-v3";
    if (std.mem.eql(u8, name, "x86_64_v4")) return "x86-64-v4";
    return "x86-64-v2";
}

const WinArch = struct {
    key: []const u8,
    arch: std.Target.Cpu.Arch,
    triple: []const u8,
    dir: []const u8,
    entry: []const u8,
};

const win_arches = [_]WinArch{
    .{ .key = "x86_64", .arch = .x86_64, .triple = "x86_64-pc-windows-gnu", .dir = "x86_64-windows", .entry = "--entry=DllMain" },
    .{ .key = "i386", .arch = .x86, .triple = "i386-pc-windows-gnu", .dir = "i386-windows", .entry = "--entry=DllMain@12" },
    .{ .key = "aarch64", .arch = .aarch64, .triple = "aarch64-pc-windows-gnu", .dir = "aarch64-windows", .entry = "--entry=DllMain" },
};

const all_h_sources = [_][]const u8{
    "src/tonic/c_rt.hln",
    "src/tonic/com/abi.hln",
    "src/tonic/tts/phonemes.hln",
    "src/tonic/tts/synth.hln",
    "src/tonic/tts/ssml.hln",
    "src/tonic/asr/mfcc.hln",
    "src/tonic/asr/srgs.hln",
    "src/tonic/asr/grammar.hln",
    "src/tonic/host/bridge.hln",
    "src/tonic/games/types.hln",
    "src/tonic/engines/generic.hln",
    "src/tonic/engines/unity.hln",
    "src/tonic/engines/ue4.hln",
    "src/tonic/engines/ue5.hln",
    "src/tonic/engines/sdl_love.hln",
    "src/tonic/engines/registry.hln",
    "src/tonic/games/g2784470_9kings.hln",
    "src/tonic/games/g2379780_balatro.hln",
    "src/tonic/games/g548430_drg.hln",
    "src/tonic/games/g739630_phasmophobia.hln",
    "src/tonic/games/g374320_ds3.hln",
    "src/tonic/games/registry.hln",
    "src/tonic/game_fixes.hln",
    "src/tonic/sapi/state.hln",
    "src/tonic/sapi/winmm.hln",
    "src/tonic/sapi/notify.hln",
    "src/tonic/sapi/token.hln",
    "src/tonic/sapi/result.hln",
    "src/tonic/sapi/recognizer.hln",
    "src/tonic/sapi/voice.hln",
    "src/tonic/sapi/dllmain.hln",
    "src/tonic/cli/main.hln",
    "src/tonic/root.hln",
};

fn archRequested(filter: []const u8, key: []const u8) bool {
    if (std.mem.eql(u8, filter, "all")) return true;
    var it = std.mem.splitScalar(u8, filter, ',');
    while (it.next()) |part| {
        if (std.mem.eql(u8, std.mem.trim(u8, part, " "), key)) return true;
    }
    return false;
}

fn resolveHlc(b: *std.Build, override: ?[]const u8) []const u8 {
    if (override) |p| return p;
    if (b.graph.environ_map.get("HLC")) |v| {
        if (v.len > 0) return v;
    }
    return b.findProgram(.{ .names = &.{"hlc"} }) orelse "hlc";
}

fn compileHObject(
    b: *std.Build,
    hlc: []const u8,
    entry_src: []const u8,
    out_name: []const u8,
    triple: ?[]const u8,
    pic: bool,
    hidden_vis: bool,
    cpu_name: ?[]const u8,
) std.Build.LazyPath {
    const cmd = b.addSystemCommand(&.{ hlc, "--no-gc", "-c", "--shared", "-O2", "-I", "src" });
    if (pic) cmd.addArg("--pic");
    if (hidden_vis) cmd.addArgs(&.{ "--visibility", "hidden" });
    if (triple) |tr| cmd.addArgs(&.{ "--target", tr });
    if (cpu_name) |cn| cmd.addArgs(&.{ "--cpu", cn });
    cmd.addArg(entry_src);
    cmd.addArg("-o");
    const out_obj = cmd.addOutputFileArg(out_name);
    cmd.setCwd(b.path("."));
    for (all_h_sources) |dep| cmd.addFileInput(b.path(dep));
    return out_obj;
}

pub fn build(b: *std.Build) void {
    const target_query = applyPortableX86Baseline(b.standardTargetOptionsQueryOnly(.{}));
    const default_target = b.resolveTargetQuery(target_query);
    const optimize = b.standardOptimizeOption(.{});
    const glibc_compat = b.option(bool, "glibc-compat", "Target glibc 2.31 for broad Linux compatibility (default: true in Release builds)") orelse (optimize != .debug);
    const with_pe_dlls = b.option(bool, "pe-dlls", "Build multi-arch Windows PE sapi.dll (default: true)") orelse true;
    const pe_archs = b.option([]const u8, "pe-archs", "Comma-separated Windows PE architectures: x86_64,i386,aarch64 (default: all)") orelse "all";
    const hlc_override = b.option([]const u8, "hlc-bin", "Path to H compiler binary (hlc)");

    const hlc = resolveHlc(b, hlc_override);

    const eff_target = if (glibc_compat and default_target.result.os.tag == .linux and default_target.result.abi.isGnu()) blk: {
        var compat_query = target_query;
        compat_query.cpu_arch = default_target.result.cpu.arch;
        compat_query.os_tag = .linux;
        compat_query.abi = .gnu;
        compat_query.glibc_version = .{ .major = 2, .minor = 31, .patch = 0 };
        break :blk b.resolveTargetQuery(compat_query);
    } else default_target;

    const host_triple: []const u8 = switch (eff_target.result.cpu.arch) {
        .aarch64 => "aarch64-unknown-linux-gnu",
        .x86 => "i386-unknown-linux-gnu",
        else => "x86_64-unknown-linux-gnu",
    };
    const host_cpu = hlcCpuName(eff_target.result);

    // Native shared library (libtonic.so, hidden default visibility -> only tonic_* exported)
    const tonic_so_mod = b.createModule(.{
        .target = eff_target,
        .optimize = optimize,
        .link_libc = true,
        .strip = (optimize != .debug),
    });
    const lib_obj = compileHObject(b, hlc, "src/tonic/root.hln", "tonic_lib.o", host_triple, true, true, host_cpu);
    tonic_so_mod.addObjectFile(lib_obj);
    tonic_so_mod.linkSystemLibrary("m", .{});
    if (eff_target.result.os.tag == .linux) tonic_so_mod.linkSystemLibrary("dl", .{});

    const shared_lib = b.addLibrary(.{
        .name = "tonic",
        .root_module = tonic_so_mod,
        .linkage = .dynamic,
    });
    b.installArtifact(shared_lib);

    // Native CLI executable (`tonic`)
    const cli_mod = b.createModule(.{
        .target = eff_target,
        .optimize = optimize,
        .link_libc = true,
        .strip = (optimize != .debug),
    });
    const cli_obj = compileHObject(b, hlc, "src/tonic/cli/main.hln", "tonic_cli.o", host_triple, false, false, host_cpu);
    cli_mod.addObjectFile(cli_obj);
    cli_mod.linkSystemLibrary("m", .{});
    if (eff_target.result.os.tag == .linux) cli_mod.linkSystemLibrary("dl", .{});

    const cli_exe = b.addExecutable(.{
        .name = "tonic",
        .root_module = cli_mod,
    });
    b.installArtifact(cli_exe);

    // Multi-architecture Windows PE sapi.dll cross-compilation (x86_64, i386, aarch64)
    if (with_pe_dlls) {
        for (win_arches) |wa| {
            if (!archRequested(pe_archs, wa.key)) continue;

            const zig_triple: []const u8 = switch (wa.arch) {
                .x86_64 => "x86_64-windows-gnu",
                .x86 => "x86-windows-gnu",
                .aarch64 => "aarch64-windows-gnu",
                else => unreachable,
            };
            const pe_cpu: ?[]const u8 = if (wa.arch == .x86_64) (host_cpu orelse "x86-64-v2") else null;

            const win_obj = compileHObject(
                b,
                hlc,
                "src/tonic/sapi/dllmain.hln",
                b.fmt("sapi_{s}.o", .{wa.key}),
                wa.triple,
                false,
                false,
                pe_cpu,
            );

            const link_cmd = b.addSystemCommand(&.{
                b.graph.zig_exe,
                "cc",
                "-target",
                zig_triple,
                "-shared",
                "-s",
            });
            link_cmd.addFileArg(win_obj);
            link_cmd.addFileArg(b.path("src/tonic/sapi/sapi.def"));
            link_cmd.addArg(b.fmt("-Wl,{s}", .{wa.entry}));
            link_cmd.addArg("-o");
            const dll_bin = link_cmd.addOutputFileArg("sapi.dll");

            const inst = b.addInstallFileWithDir(
                dll_bin,
                .{ .custom = b.fmt("lib/tonic/{s}", .{wa.dir}) },
                "sapi.dll",
            );
            b.getInstallStep().dependOn(&inst.step);
        }
    }

    // Native H unit tests + C-ABI parity test suite
    const test_step = b.step("test", "Run Tonic Native H unit tests and C-ABI parity checks");
    const h_test_cmd = b.addSystemCommand(&.{ hlc, "test", "-I", "src", "tests/tonic_test.hln" });
    h_test_cmd.setCwd(b.path("."));
    for (all_h_sources) |dep| h_test_cmd.addFileInput(b.path(dep));
    h_test_cmd.addFileInput(b.path("tests/tonic_test.hln"));
    test_step.dependOn(&h_test_cmd.step);

    const c_test_mod = b.createModule(.{
        .target = eff_target,
        .optimize = optimize,
        .link_libc = true,
    });
    c_test_mod.addCSourceFile(.{ .file = b.path("tests/c_abi_test.c"), .flags = &.{} });
    c_test_mod.linkLibrary(shared_lib);
    const c_test_exe = b.addExecutable(.{
        .name = "tonic-c-abi-test",
        .root_module = c_test_mod,
    });
    test_step.dependOn(&b.addRunArtifact(c_test_exe).step);
}
