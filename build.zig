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

fn resolveVCompiler(b: *std.Build) []const u8 {
    if (b.graph.environ_map.get("V")) |v_env| {
        if (v_env.len > 0) return v_env;
    }
    if (b.graph.environ_map.get("HOME")) |home| {
        const candidates = [_][]const u8{
            "v",
            b.fmt("{s}/.local/bin/v", .{home}),
            b.fmt("{s}/v/v", .{home}),
        };
        if (b.findProgram(.{ .names = &candidates })) |found| return found;
    } else {
        if (b.findProgram(.{ .names = &.{"v"} })) |found| return found;
    }
    return "v";
}

pub fn build(b: *std.Build) void {
    const target_query = applyPortableX86Baseline(b.standardTargetOptionsQueryOnly(.{}));
    const default_target = b.resolveTargetQuery(target_query);
    const optimize = b.standardOptimizeOption(.{});
    const with_opus = b.option(bool, "with-opus", "Build make_blank_ptna (requires libopus)") orelse true;
    const with_steam_exe = b.option(bool, "with-steam-exe", "Cross-compile native Zig Windows PE steam.exe (x86_64, i386, aarch64)") orelse true;
    const with_go = b.option(bool, "with-go", "Build static Go Pisco launcher and regression gate (pisco, pisco-regress)") orelse true;
    const with_v = b.option(bool, "with-v", "Build V Pisco cleanup CLI (pisco-clean)") orelse true;
    const glibc_compat = b.option(bool, "glibc-compat", "Target glibc 2.31 for broad SteamRT/Linux compatibility (default: true in Release builds)") orelse (optimize != .debug);

    const target = if (glibc_compat and default_target.result.os.tag == .linux and default_target.result.abi.isGnu()) blk: {
        var compat_query = target_query;
        compat_query.cpu_arch = default_target.result.cpu.arch;
        compat_query.os_tag = .linux;
        compat_query.abi = .gnu;
        compat_query.glibc_version = .{ .major = 2, .minor = 31, .patch = 0 };
        break :blk b.resolveTargetQuery(compat_query);
    } else default_target;

    const common_mod = b.createModule(.{
        .root_source_file = b.path("zig/src/common/root.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .strip = (optimize != .debug),
    });

    // 1. Go control-plane binaries (pisco launcher, pisco-regress) built with CGO_ENABLED=0
    if (with_go) {
        const go_arch: []const u8 = switch (default_target.result.cpu.arch) {
            .aarch64 => "arm64",
            else => "amd64",
        };
        const go_bins = [_]struct { name: []const u8, pkg: []const u8 }{
            .{ .name = "pisco", .pkg = "./cmd/pisco" },
            .{ .name = "pisco-regress", .pkg = "./cmd/pisco-regress" },
        };
        for (go_bins) |gb| {
            const cmd = b.addSystemCommand(&.{
                "go", "build", "-trimpath", "-ldflags=-s -w", "-o",
            });
            const out_file = cmd.addOutputFileArg(gb.name);
            cmd.addArg(gb.pkg);
            cmd.setCwd(b.path("go"));
            cmd.setEnvironmentVariable("CGO_ENABLED", "0");
            cmd.setEnvironmentVariable("GOOS", "linux");
            cmd.setEnvironmentVariable("GOARCH", go_arch);
            if (std.mem.eql(u8, go_arch, "amd64")) {
                cmd.setEnvironmentVariable("GOAMD64", "v2");
            }
            const inst = b.addInstallBinFile(out_file, gb.name);
            b.getInstallStep().dependOn(&inst.step);
        }
    }

    // 1b. V companion CLI (pisco-clean) — transpiled to C and compiled via Zig for glibc 2.31 + x86_64_v2 portability
    if (with_v) {
        const v_bin = resolveVCompiler(b);
        const v_arch: []const u8 = switch (target.result.cpu.arch) {
            .x86 => "x86",
            .aarch64 => "arm64",
            else => "amd64",
        };
        const v_emit = b.addSystemCommand(&.{
            v_bin,
            "-arch",
            v_arch,
            "-nocache",
            "-gc",
            "none",
            "-d",
            "no_segfault_handler",
            "-d",
            "no_backtrace",
            "-prod",
            "-o",
        });
        const generated_c = v_emit.addOutputFileArg("pisco_clean_raw.c");
        v_emit.addArg(".");
        v_emit.setCwd(b.path("v/cmd/pisco-clean"));
        v_emit.addFileInput(b.path("v/cmd/pisco-clean/main.v"));

        // Clear the build-host VEXE literal emitted into V's generated main() for relocatable builds.
        const sanitize_c = b.addSystemCommand(&.{
            "sed",
            "-E",
            "s|const char\\* v3_vexe = \"[^\"]*\";|const char* v3_vexe = \"\";|",
        });
        sanitize_c.addFileArg(generated_c);
        const relocatable_c = sanitize_c.captureStdOut(.{ .basename = "pisco_clean.c" });

        const pisco_clean_mod = b.createModule(.{
            .target = target,
            .optimize = optimize,
            .link_libc = true,
            .strip = (optimize != .debug),
        });
        pisco_clean_mod.addCSourceFile(.{
            .file = relocatable_c,
            .flags = &.{
                "-fno-strict-aliasing",
                "-Wno-unused-variable",
                "-Wno-unused-function",
                "-Wno-incompatible-pointer-types",
                "-Wno-int-conversion",
            },
        });
        pisco_clean_mod.linkSystemLibrary("m", .{});
        const pisco_clean_exe = b.addExecutable(.{
            .name = "pisco-clean",
            .root_module = pisco_clean_mod,
        });
        b.installArtifact(pisco_clean_exe);
    }

    // 2. default_pfx — Native Zig default prefix builder (replaces default_pfx.py)
    const default_pfx_mod = b.createModule(.{
        .root_source_file = b.path("zig/src/default_pfx.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .strip = (optimize != .debug),
        .imports = &.{
            .{ .name = "common", .module = common_mod },
        },
    });
    const default_pfx_exe = b.addExecutable(.{
        .name = "default_pfx",
        .root_module = default_pfx_mod,
    });
    b.installArtifact(default_pfx_exe);

    // 3. steampipe_fixups — Native Zig SteamPipe manifest processor (replaces steampipe_fixups.py)
    const steampipe_mod = b.createModule(.{
        .root_source_file = b.path("zig/src/steampipe_fixups.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .strip = (optimize != .debug),
        .imports = &.{
            .{ .name = "common", .module = common_mod },
        },
    });
    const steampipe_exe = b.addExecutable(.{
        .name = "steampipe_fixups",
        .root_module = steampipe_mod,
    });
    b.installArtifact(steampipe_exe);

    // 4. symstore — Native Zig Windows symbol store indexer (replaces symstore/symstore.c)
    const symstore_mod = b.createModule(.{
        .root_source_file = b.path("zig/src/symstore.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .strip = (optimize != .debug),
        .imports = &.{
            .{ .name = "common", .module = common_mod },
        },
    });
    const symstore_exe = b.addExecutable(.{
        .name = "symstore",
        .root_module = symstore_mod,
    });
    b.installArtifact(symstore_exe);

    // 5. font_merge — Pure-Zig TrueType font subsetter, merger, and renamer (replaces fonts/scripts/merge.py)
    const font_merge_mod = b.createModule(.{
        .root_source_file = b.path("zig/src/font_merge.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .strip = (optimize != .debug),
        .imports = &.{
            .{ .name = "common", .module = common_mod },
        },
    });
    const font_merge_exe = b.addExecutable(.{
        .name = "font_merge",
        .root_module = font_merge_mod,
    });
    b.installArtifact(font_merge_exe);

    // 6. steam.exe — Cross-compiled pure-Zig Win32/Win64/ARM64 stub (replaces steam_helper/steam.c)
    if (with_steam_exe) {
        const SteamArch = struct { arch: std.Target.Cpu.Arch, dir: []const u8 };
        const steam_arches = [_]SteamArch{
            .{ .arch = .x86_64, .dir = "x86_64-windows" },
            .{ .arch = .x86, .dir = "i386-windows" },
            .{ .arch = .aarch64, .dir = "aarch64-windows" },
        };
        const win_libs = [_][]const u8{
            "kernel32",
            "user32",
            "advapi32",
            "shlwapi",
            "shell32",
            "msi",
            "ole32",
        };
        for (steam_arches) |sa| {
            const win_query: std.Target.Query = if (sa.arch == .x86_64)
                if (default_target.result.cpu.arch == .x86_64) .{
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
                .cpu_arch = sa.arch,
                .os_tag = .windows,
                .abi = .gnu,
            };
            const win_target = b.resolveTargetQuery(win_query);
            const steam_mod = b.createModule(.{
                .root_source_file = b.path("zig/src/steam_helper/main.zig"),
                .target = win_target,
                .optimize = optimize,
                .link_libc = true,
                .strip = (optimize != .debug),
            });
            for (win_libs) |lib| steam_mod.linkSystemLibrary(lib, .{});
            const steam_exe = b.addExecutable(.{
                .name = "steam",
                .root_module = steam_mod,
            });
            steam_exe.subsystem = .windows;
            const install_pe = b.addInstallFileWithDir(
                steam_exe.getEmittedBin(),
                .{ .custom = b.fmt("windows/{s}", .{sa.dir}) },
                "steam.exe",
            );
            b.getInstallStep().dependOn(&install_pe.step);
        }
    }

    // 7. make_blank_ptna — Native Zig Proton Audio generator (replaces media/make_blank_ptna.c)
    // Built for host target so system libopus search paths are available.
    if (with_opus) {
        const ptna_mod = b.createModule(.{
            .root_source_file = b.path("zig/src/make_blank_ptna.zig"),
            .target = default_target,
            .optimize = optimize,
            .link_libc = true,
            .strip = (optimize != .debug),
        });
        ptna_mod.linkSystemLibrary("opus", .{});
        const ptna_exe = b.addExecutable(.{
            .name = "make_blank_ptna",
            .root_module = ptna_mod,
        });
        b.installArtifact(ptna_exe);
    }

    // 8. make_openxr — Pure-Zig OpenXR header & thunk generator (replaces vodkaopenxr/make_openxr)
    const make_openxr_mod = b.createModule(.{
        .root_source_file = b.path("zig/src/generators/make_openxr.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .strip = (optimize != .debug),
        .imports = &.{
            .{ .name = "common", .module = common_mod },
        },
    });
    const make_openxr_exe = b.addExecutable(.{
        .name = "make_openxr",
        .root_module = make_openxr_mod,
    });
    b.installArtifact(make_openxr_exe);

    // 9. gen_vrclient — Pure-Zig OpenVR C++/ABI wrapper generator (replaces vrclient_x64/gen_wrapper.py)
    const gen_vrclient_mod = b.createModule(.{
        .root_source_file = b.path("zig/src/generators/gen_vrclient.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .strip = (optimize != .debug),
        .imports = &.{
            .{ .name = "common", .module = common_mod },
        },
    });
    const gen_vrclient_exe = b.addExecutable(.{
        .name = "gen_vrclient",
        .root_module = gen_vrclient_mod,
    });
    b.installArtifact(gen_vrclient_exe);

    // Unit tests
    const test_step = b.step("test", "Run Pisco Go, V, and Zig unit tests");

    if (with_go) {
        const go_test = b.addSystemCommand(&.{ "go", "test", "./..." });
        go_test.setCwd(b.path("go"));
        test_step.dependOn(&go_test.step);
    }

    if (with_v) {
        const v_bin = resolveVCompiler(b);
        const v_test = b.addSystemCommand(&.{ v_bin, "-nocache", "test", "." });
        v_test.setCwd(b.path("v/cmd/pisco-clean"));
        test_step.dependOn(&v_test.step);
    }

    const common_tests = b.addTest(.{ .root_module = common_mod });
    test_step.dependOn(&b.addRunArtifact(common_tests).step);

    const symstore_tests = b.addTest(.{ .root_module = symstore_mod });
    test_step.dependOn(&b.addRunArtifact(symstore_tests).step);

    const default_pfx_tests = b.addTest(.{ .root_module = default_pfx_mod });
    test_step.dependOn(&b.addRunArtifact(default_pfx_tests).step);

    const font_merge_tests = b.addTest(.{ .root_module = font_merge_mod });
    test_step.dependOn(&b.addRunArtifact(font_merge_tests).step);

    const make_openxr_tests = b.addTest(.{ .root_module = make_openxr_mod });
    test_step.dependOn(&b.addRunArtifact(make_openxr_tests).step);

    const gen_vrclient_tests = b.addTest(.{ .root_module = gen_vrclient_mod });
    test_step.dependOn(&b.addRunArtifact(gen_vrclient_tests).step);

    const steam_helper_test_mod = b.createModule(.{
        .root_source_file = b.path("zig/src/steam_helper/main.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    const steam_helper_tests = b.addTest(.{ .root_module = steam_helper_test_mod });
    test_step.dependOn(&b.addRunArtifact(steam_helper_tests).step);

    const inline_test_paths = [_][]const u8{
        "zig/src/campari/bridge.zig",
        "zig/src/cask/sdk.zig",
        "zig/src/decant/sfnt.zig",
    };
    for (inline_test_paths) |p| {
        const m = b.createModule(.{
            .root_source_file = b.path(p),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        });
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = m })).step);
    }
}
