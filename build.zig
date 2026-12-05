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

fn ldcCpuFlag(target: std.Target) ?[]const u8 {
    if (target.cpu.arch != .x86_64) return null;
    const name = target.cpu.model.name;
    if (std.mem.eql(u8, name, "x86_64_v2")) return "-mcpu=x86-64-v2";
    if (std.mem.eql(u8, name, "x86_64_v3")) return "-mcpu=x86-64-v3";
    if (std.mem.eql(u8, name, "x86_64_v4")) return "-mcpu=x86-64-v4";
    return "-mcpu=x86-64-v2";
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

const core_sources = [_][]const u8{
    "src/tonic/com/abi.d",
    "src/tonic/tts/phonemes.d",
    "src/tonic/tts/synth.d",
    "src/tonic/tts/ssml.d",
    "src/tonic/asr/mfcc.d",
    "src/tonic/asr/srgs.d",
    "src/tonic/asr/grammar.d",
    "src/tonic/host/bridge.d",
    "src/tonic/games/types.d",
    "src/tonic/engines/generic.d",
    "src/tonic/engines/unity.d",
    "src/tonic/engines/ue4.d",
    "src/tonic/engines/ue5.d",
    "src/tonic/engines/sdl_love.d",
    "src/tonic/engines/registry.d",
    "src/tonic/games/g2784470_9kings.d",
    "src/tonic/games/g2379780_balatro.d",
    "src/tonic/games/g548430_drg.d",
    "src/tonic/games/g739630_phasmophobia.d",
    "src/tonic/games/g374320_ds3.d",
    "src/tonic/games/registry.d",
    "src/tonic/game_fixes.d",
    "src/tonic/sapi/state.d",
    "src/tonic/sapi/winmm.d",
    "src/tonic/sapi/notify.d",
    "src/tonic/sapi/token.d",
    "src/tonic/sapi/result.d",
    "src/tonic/sapi/recognizer.d",
    "src/tonic/sapi/voice.d",
    "src/tonic/root.d",
};

const sapi_sources = [_][]const u8{
    "src/tonic/com/abi.d",
    "src/tonic/tts/phonemes.d",
    "src/tonic/tts/synth.d",
    "src/tonic/tts/ssml.d",
    "src/tonic/asr/mfcc.d",
    "src/tonic/asr/srgs.d",
    "src/tonic/asr/grammar.d",
    "src/tonic/host/bridge.d",
    "src/tonic/sapi/state.d",
    "src/tonic/sapi/winmm.d",
    "src/tonic/sapi/notify.d",
    "src/tonic/sapi/token.d",
    "src/tonic/sapi/result.d",
    "src/tonic/sapi/recognizer.d",
    "src/tonic/sapi/voice.d",
    "src/tonic/sapi/dllmain.d",
};

fn archRequested(filter: []const u8, key: []const u8) bool {
    if (std.mem.eql(u8, filter, "all")) return true;
    var it = std.mem.splitScalar(u8, filter, ',');
    while (it.next()) |part| {
        if (std.mem.eql(u8, std.mem.trim(u8, part, " "), key)) return true;
    }
    return false;
}

fn resolveLdc2(b: *std.Build, override: ?[]const u8) []const u8 {
    if (override) |p| return p;
    if (b.graph.environ_map.get("LDC2")) |v| {
        if (v.len > 0) return v;
    }
    return b.findProgram(.{ .names = &.{"ldc2"} }) orelse "ldc2";
}

fn compileDObject(
    b: *std.Build,
    ldc2: []const u8,
    src_path: []const u8,
    triple: []const u8,
    pic: bool,
    hidden_vis: bool,
    release_halt: bool,
    cpu_flag: ?[]const u8,
) std.Build.LazyPath {
    const cmd = b.addSystemCommand(&.{ ldc2, "-betterC", "-O2", "-Isrc" });
    if (release_halt) {
        cmd.addArgs(&.{ "-release", "-checkaction=halt" });
    }
    if (pic) cmd.addArg("-relocation-model=pic");
    if (hidden_vis) cmd.addArg("-fvisibility=hidden");
    cmd.addArg(b.fmt("-mtriple={s}", .{triple}));
    if (cpu_flag) |cf| cmd.addArg(cf);
    cmd.addArgs(&.{ "-c", src_path, "-of" });
    const stem = std.fs.path.stem(src_path);
    const parent = std.fs.path.basename(std.fs.path.dirname(src_path) orelse "root");
    const out_obj = cmd.addOutputFileArg(b.fmt("{s}_{s}_{s}.o", .{ parent, stem, triple }));
    cmd.setCwd(b.path("."));
    for (core_sources) |dep| cmd.addFileInput(b.path(dep));
    cmd.addFileInput(b.path("src/tonic/sapi/dllmain.d"));
    cmd.addFileInput(b.path("src/tonic/cli/main.d"));
    return out_obj;
}

pub fn build(b: *std.Build) void {
    const target_query = applyPortableX86Baseline(b.standardTargetOptionsQueryOnly(.{}));
    const default_target = b.resolveTargetQuery(target_query);
    const optimize = b.standardOptimizeOption(.{});
    const glibc_compat = b.option(bool, "glibc-compat", "Target glibc 2.31 for broad Linux compatibility (default: true in Release builds)") orelse (optimize != .debug);
    const with_pe_dlls = b.option(bool, "pe-dlls", "Build multi-arch Windows PE sapi.dll (default: true)") orelse true;
    const pe_archs = b.option([]const u8, "pe-archs", "Comma-separated Windows PE architectures: x86_64,i386,aarch64 (default: all)") orelse "all";
    const ldc2_override = b.option([]const u8, "ldc2-bin", "Path to LDC2 compiler binary");

    const ldc2 = resolveLdc2(b, ldc2_override);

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
    const host_cpu_flag = ldcCpuFlag(eff_target.result);

    // Native shared library (libtonic.so, hidden default visibility -> only tonic_* exported)
    const tonic_so_mod = b.createModule(.{
        .target = eff_target,
        .optimize = optimize,
        .link_libc = true,
        .strip = (optimize != .debug),
    });
    for (core_sources) |src| {
        const obj = compileDObject(b, ldc2, src, host_triple, true, true, false, host_cpu_flag);
        tonic_so_mod.addObjectFile(obj);
    }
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
    for (core_sources) |src| {
        cli_mod.addObjectFile(compileDObject(b, ldc2, src, host_triple, false, false, false, host_cpu_flag));
    }
    cli_mod.addObjectFile(compileDObject(b, ldc2, "src/tonic/cli/main.d", host_triple, false, false, false, host_cpu_flag));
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
            const pe_cpu_flag: ?[]const u8 = if (wa.arch == .x86_64) (host_cpu_flag orelse "-mcpu=x86-64-v2") else null;

            const link_cmd = b.addSystemCommand(&.{
                b.graph.zig_exe,
                "cc",
                "-target",
                zig_triple,
                "-shared",
                "-s",
            });
            for (sapi_sources) |src| {
                const win_obj = compileDObject(b, ldc2, src, wa.triple, false, false, true, pe_cpu_flag);
                link_cmd.addFileArg(win_obj);
            }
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

    // Unit + C-ABI test suite
    const test_step = b.step("test", "Run Tonic D unit tests and C-ABI parity checks");
    const unit_cmd = b.addSystemCommand(&.{ ldc2, "-unittest", "-main", "-Isrc" });
    for (core_sources) |src| unit_cmd.addFileArg(b.path(src));
    unit_cmd.addArg("-of");
    const unit_bin = unit_cmd.addOutputFileArg("tonic_unit_tests");
    unit_cmd.setCwd(b.path("."));
    const run_units = std.Build.Step.Run.create(b, "run tonic unit tests");
    run_units.addFileArg(unit_bin);
    test_step.dependOn(&run_units.step);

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
