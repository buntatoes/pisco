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

fn resolveHCompiler(b: *std.Build) []const u8 {
    if (b.graph.environ_map.get("HLC")) |hlc_env| {
        if (hlc_env.len > 0) return hlc_env;
    }
    if (b.graph.environ_map.get("HOME")) |home| {
        const candidates = [_][]const u8{
            "hlc",
            b.fmt("{s}/.local/bin/hlc", .{home}),
        };
        if (b.findProgram(.{ .names = &candidates })) |found| return found;
    } else {
        if (b.findProgram(.{ .names = &.{"hlc"} })) |found| return found;
    }
    return "hlc";
}

fn resolveHRuntimeObj(b: *std.Build) []const u8 {
    if (b.graph.environ_map.get("H_HOME")) |h_home| {
        if (h_home.len > 0) {
            return b.fmt("{s}/libhl_runtime_h.o", .{h_home});
        }
    }
    if (b.graph.environ_map.get("HOME")) |home| {
        return b.fmt("{s}/.local/share/h/libhl_runtime_h.o", .{home});
    }
    return "/usr/local/share/h/libhl_runtime_h.o";
}

pub fn build(b: *std.Build) void {
    const target_query = applyPortableX86Baseline(b.standardTargetOptionsQueryOnly(.{}));
    const default_target = b.resolveTargetQuery(target_query);
    const optimize = b.standardOptimizeOption(.{});
    const with_opus = b.option(bool, "with-opus", "Build make_blank_ptna (requires libopus)") orelse true;
    const with_steam_exe = b.option(bool, "with-steam-exe", "Cross-compile native Zig Windows PE steam.exe (x86_64, i386, aarch64)") orelse true;
    const with_h = b.option(bool, "with-h", "Build Native H Pisco control-plane binaries (pisco, pisco-regress, pisco-clean)") orelse true;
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

    // 1. Native H control-plane binaries (pisco launcher, pisco-regress, pisco-clean) compiled via hlc
    // with x86-64-v2 baseline and linked via Zig for glibc 2.31 portability.
    if (with_h) {
        const h_step = b.step("h", "Build native H launcher, tools, and Linuxulator preload shims");
        const hlc_bin = resolveHCompiler(b);
        const h_rt_obj = resolveHRuntimeObj(b);
        const h_cpu: ?[]const u8 = switch (target.result.cpu.arch) {
            .x86_64 => "x86-64-v2",
            else => null,
        };
        const all_h_deps = [_][]const u8{
            "h/cmd/pisco/main.hln",
            "h/cmd/pisco_clean/clean_lib.hln",
            "h/cmd/pisco_clean/main.hln",
            "h/cmd/pisco_regress/main.hln",
            "h/cmd/pisco_regress/regress_lib.hln",
            "h/internal/distro.hln",
            "h/internal/fsutil.hln",
            "h/internal/gamefixes/engines.hln",
            "h/internal/gamefixes/engines/generic.hln",
            "h/internal/gamefixes/engines/sdl_love.hln",
            "h/internal/gamefixes/engines/source.hln",
            "h/internal/gamefixes/engines/ue4.hln",
            "h/internal/gamefixes/engines/ue5.hln",
            "h/internal/gamefixes/engines/unity.hln",
            "h/internal/gamefixes/gamefixes.hln",
            "h/internal/gamefixes/games/g2379780_balatro.hln",
            "h/internal/gamefixes/games/g2784470_9kings.hln",
            "h/internal/gamefixes/games/g374320_ds3.hln",
            "h/internal/gamefixes/games/g548430_drg.hln",
            "h/internal/gamefixes/games/g550_l4d2.hln",
            "h/internal/gamefixes/games/g739630_phasmophobia.hln",
            "h/internal/gamefixes/types.hln",
            "h/internal/gpu_nvidia.hln",
            "h/internal/gpu_vendors.hln",
            "h/internal/launcher.hln",
            "h/internal/linux_target.hln",
            "h/internal/pe.hln",
            "h/internal/posix.hln",
            "h/internal/quirks.hln",
            "h/internal/reg.hln",
            "h/internal/settings.hln",
            "h/internal/steampipe.hln",
            "h/internal/steamrt.hln",
            "h/lxshim/main.hln",
            "h/lxshim/pdev.hln",
        };
        const h_bins = [_]struct { name: []const u8, entry: []const u8 }{
            .{ .name = "pisco", .entry = "h/cmd/pisco/main.hln" },
            .{ .name = "pisco-regress", .entry = "h/cmd/pisco_regress/main.hln" },
            .{ .name = "pisco-clean", .entry = "h/cmd/pisco_clean/main.hln" },
        };
        for (h_bins) |hb| {
            const cmd = b.addSystemCommand(&.{ hlc_bin, "-c", "-O2" });
            if (h_cpu) |cpu| {
                cmd.addArgs(&.{ "--cpu", cpu });
            }
            cmd.addArgs(&.{ "-I", "h" });
            cmd.addFileArg(b.path(hb.entry));
            cmd.addArg("-o");
            const obj_file = cmd.addOutputFileArg(b.fmt("{s}.o", .{hb.name}));
            for (all_h_deps) |dep| {
                cmd.addFileInput(b.path(dep));
            }

            const h_mod = b.createModule(.{
                .target = target,
                .optimize = optimize,
                .link_libc = true,
                .strip = (optimize != .debug),
            });
            h_mod.addObjectFile(obj_file);
            h_mod.addObjectFile(.{ .cwd_relative = h_rt_obj });
            h_mod.linkSystemLibrary("m", .{});
            h_mod.linkSystemLibrary("pthread", .{});
            if (target.result.os.tag != .freebsd) {
                h_mod.linkSystemLibrary("dl", .{});
            }

            const h_exe = b.addExecutable(.{
                .name = hb.name,
                .root_module = h_mod,
            });
            b.installArtifact(h_exe);
            const h_install = b.addInstallArtifact(h_exe, .{});
            h_step.dependOn(&h_install.step);
        }

        // 1b. Native H FreeBSD Linuxulator preload shims (32-bit and 64-bit Linux ELF)
        const LxShimArch = struct {
            hlc_triple: []const u8,
            cpu: ?[]const u8,
            arch: std.Target.Cpu.Arch,
            lib_dir: []const u8,
            obj_name: []const u8,
        };
        const lxshim_arches = [_]LxShimArch{
            .{
                .hlc_triple = "x86_64-unknown-linux-gnu",
                .cpu = "x86-64-v2",
                .arch = .x86_64,
                .lib_dir = "lib/linux/lib64",
                .obj_name = "pisco_lxshim_x86_64.o",
            },
            .{
                .hlc_triple = "i386-unknown-linux-gnu",
                .cpu = null,
                .arch = .x86,
                .lib_dir = "lib/linux/lib",
                .obj_name = "pisco_lxshim_i386.o",
            },
        };
        for (lxshim_arches) |la| {
            const shim_cmd = b.addSystemCommand(&.{ hlc_bin, "--no-gc", "-c", "--shared", "--pic", "--visibility", "hidden", "--target", la.hlc_triple, "-O2" });
            if (la.cpu) |cpu| {
                shim_cmd.addArgs(&.{ "--cpu", cpu });
            }
            shim_cmd.addFileArg(b.path("h/lxshim/main.hln"));
            shim_cmd.addArg("-o");
            const shim_obj = shim_cmd.addOutputFileArg(la.obj_name);

            const lx_target = b.resolveTargetQuery(.{
                .cpu_arch = la.arch,
                .cpu_model = if (la.arch == .x86_64) .{ .explicit = &std.Target.x86.cpu.x86_64_v2 } else .determined_by_arch_os,
                .os_tag = .linux,
                .abi = .gnu,
                .glibc_version = .{ .major = 2, .minor = 31, .patch = 0 },
            });
            const shim_mod = b.createModule(.{
                .target = lx_target,
                .optimize = optimize,
                .link_libc = true,
                .strip = (optimize != .debug),
            });
            shim_mod.addObjectFile(shim_obj);
            shim_mod.linkSystemLibrary("dl", .{});

            const shim_so = b.addLibrary(.{
                .name = "pisco_lxshim",
                .root_module = shim_mod,
                .linkage = .dynamic,
            });
            const install_shim = b.addInstallFileWithDir(
                shim_so.getEmittedBin(),
                .{ .custom = la.lib_dir },
                "libpisco_lxshim.so",
            );
            b.getInstallStep().dependOn(&install_shim.step);
            h_step.dependOn(&install_shim.step);

            const pdev_cmd = b.addSystemCommand(&.{ hlc_bin, "--no-gc", "-c", "--shared", "--pic", "--visibility", "hidden", "--target", la.hlc_triple, "-O2" });
            if (la.cpu) |cpu| {
                pdev_cmd.addArgs(&.{ "--cpu", cpu });
            }
            pdev_cmd.addFileArg(b.path("h/lxshim/pdev.hln"));
            pdev_cmd.addArg("-o");
            const pdev_obj = pdev_cmd.addOutputFileArg(b.fmt("pdev_{s}", .{la.obj_name}));

            const pdev_mod = b.createModule(.{
                .target = lx_target,
                .optimize = optimize,
                .link_libc = true,
                .strip = (optimize != .debug),
            });
            pdev_mod.addObjectFile(pdev_obj);

            const pdev_so = b.addLibrary(.{
                .name = "pdev",
                .root_module = pdev_mod,
                .linkage = .dynamic,
                .version = .{ .major = 1, .minor = 0, .patch = 0 },
            });
            const install_pdev1 = b.addInstallFileWithDir(
                pdev_so.getEmittedBin(),
                .{ .custom = la.lib_dir },
                "libpdev.so.1",
            );
            const install_udev1 = b.addInstallFileWithDir(
                pdev_so.getEmittedBin(),
                .{ .custom = la.lib_dir },
                "libudev.so.1",
            );
            const install_udev0 = b.addInstallFileWithDir(
                pdev_so.getEmittedBin(),
                .{ .custom = la.lib_dir },
                "libudev.so.0",
            );
            b.getInstallStep().dependOn(&install_pdev1.step);
            b.getInstallStep().dependOn(&install_udev1.step);
            b.getInstallStep().dependOn(&install_udev0.step);
            h_step.dependOn(&install_pdev1.step);
            h_step.dependOn(&install_udev1.step);
            h_step.dependOn(&install_udev0.step);
        }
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

    // 8. make_openxr — Pure-Zig OpenXR header & thunk generator (replaces shochuopenxr/make_openxr)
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
    const test_step = b.step("test", "Run Pisco H and Zig unit tests");

    if (with_h) {
        const hlc_bin = resolveHCompiler(b);
        const h_test = b.addSystemCommand(&.{ hlc_bin, "test", "-I", "h", "h/tests" });
        test_step.dependOn(&h_test.step);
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
