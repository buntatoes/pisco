// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes

const std = @import("std");
const common = @import("common");
const fs_util = common.fs_util;
const pe = common.pe;

extern "c" fn fork() c_int;
extern "c" fn waitpid(pid: c_int, status: ?*c_int, options: c_int) c_int;
extern "c" fn execve(pathname: [*:0]const u8, argv: [*:null]const ?[*:0]const u8, envp: [*:null]const ?[*:0]const u8) c_int;
extern "c" fn _exit(status: c_int) noreturn;

const skip_dlls = [_][]const u8{
    "amd_ags_x64.dll",
    "comctl32.dll",
    "comctl32_v6.dll",
};

pub const bitters_dlls = [_][]const u8{
    "dxgi.dll",
    "d3d12.dll",
    "d3d12core.dll",
    "d3d11.dll",
    "d3d10core.dll",
    "d3d9.dll",
    "d3d8.dll",
};

pub const tonic_dlls = [_][]const u8{
    "sapi.dll",
};

const filter_keys = [_][]const u8{
    "Software\\\\Microsoft\\\\Windows\\\\CurrentVersion\\\\Fonts",
    "Software\\\\Microsoft\\\\Windows NT\\\\CurrentVersion\\\\Fonts",
    "Software\\\\Shochu\\\\Fonts\\\\External Fonts",
};

fn isSkippedDll(name: []const u8) bool {
    for (skip_dlls) |s| {
        if (std.mem.eql(u8, name, s)) return true;
    }
    return false;
}

fn isFilteredKey(key: []const u8) bool {
    for (filter_keys) |k| {
        if (std.mem.eql(u8, key, k)) return true;
    }
    return false;
}

fn makeRelativeSymlink(allocator: std.mem.Allocator, target: []const u8, linkname: []const u8) !void {
    const abs_target = try fs_util.normPathAlloc(allocator, target);
    defer allocator.free(abs_target);
    const abs_link = try fs_util.normPathAlloc(allocator, linkname);
    defer allocator.free(abs_link);

    const link_dir = std.fs.path.dirname(abs_link) orelse "/";
    const rel = try fs_util.relativePathAlloc(allocator, abs_target, link_dir);
    defer allocator.free(rel);
    try fs_util.symlinkPath(allocator, rel, linkname);
}

fn setupDllSymlinksWalk(allocator: std.mem.Allocator, dir: []const u8, dist_dir: []const u8, arm64: bool) !void {
    const entries = fs_util.listDirAlloc(allocator, dir) catch return;
    defer fs_util.freeStringSlice(allocator, entries);

    for (entries) |name| {
        const full = try std.fs.path.join(allocator, &.{ dir, name });
        defer allocator.free(full);

        if (!fs_util.isSymlink(allocator, full) and fs_util.isDir(allocator, full)) {
            try setupDllSymlinksWalk(allocator, full, dist_dir, arm64);
            continue;
        }
        if (isSkippedDll(name)) continue;
        if (!fs_util.isRegularFile(allocator, full)) continue;
        if (!pe.isShochuBuiltinDll(allocator, full)) continue;

        const bitness = pe.dllBitness(allocator, full);
        const sublib: []const u8 = switch (bitness) {
            32 => "lib/shochu/i386-windows",
            64 => if (arm64) "lib/shochu/aarch64-windows" else "lib/shochu/x86_64-windows",
            else => continue,
        };

        const target = try std.fs.path.join(allocator, &.{ dist_dir, sublib, name });
        defer allocator.free(target);

        if (fs_util.fileExists(allocator, target, true)) {
            try fs_util.unlinkPath(allocator, full);
            try makeRelativeSymlink(allocator, target, full);
        }
    }
}

pub fn buildShochuDllPath(allocator: std.mem.Allocator, libdir: []const u8) ![]u8 {
    return std.fmt.allocPrint(allocator, "{s}shochu/bitters:{s}shochu/tonic:{s}shochu", .{ libdir, libdir, libdir });
}

fn setupSubdirSymlinks(
    allocator: std.mem.Allocator,
    default_pfx_dir: []const u8,
    dist_dir: []const u8,
    arm64: bool,
    subdir: []const u8,
    dll_names: []const []const u8,
) !void {
    const host_sublib = try std.fmt.allocPrint(allocator, "lib/shochu/{s}/{s}", .{
        subdir,
        if (arm64) "aarch64-windows" else "x86_64-windows",
    });
    defer allocator.free(host_sublib);
    const wow64_sublib = try std.fmt.allocPrint(allocator, "lib/shochu/{s}/i386-windows", .{subdir});
    defer allocator.free(wow64_sublib);

    const sys32_dir = try std.fs.path.join(allocator, &.{ default_pfx_dir, "drive_c/windows/system32" });
    defer allocator.free(sys32_dir);
    const syswow_dir = try std.fs.path.join(allocator, &.{ default_pfx_dir, "drive_c/windows/syswow64" });
    defer allocator.free(syswow_dir);

    for (dll_names) |name| {
        const target64 = try std.fs.path.join(allocator, &.{ dist_dir, host_sublib, name });
        defer allocator.free(target64);
        if (fs_util.fileExists(allocator, target64, true)) {
            fs_util.makedirs(allocator, sys32_dir);
            const dst64 = try std.fs.path.join(allocator, &.{ sys32_dir, name });
            defer allocator.free(dst64);
            if (fs_util.fileExists(allocator, dst64, false)) {
                try fs_util.unlinkPath(allocator, dst64);
            }
            try makeRelativeSymlink(allocator, target64, dst64);
        }

        const target32 = try std.fs.path.join(allocator, &.{ dist_dir, wow64_sublib, name });
        defer allocator.free(target32);
        if (fs_util.fileExists(allocator, target32, true)) {
            fs_util.makedirs(allocator, syswow_dir);
            const dst32 = try std.fs.path.join(allocator, &.{ syswow_dir, name });
            defer allocator.free(dst32);
            if (fs_util.fileExists(allocator, dst32, false)) {
                try fs_util.unlinkPath(allocator, dst32);
            }
            try makeRelativeSymlink(allocator, target32, dst32);
        }
    }
}

/// Symlinks Bitters multi-arch Direct3D/DXGI PE DLLs into the default prefix's
/// `system32` (64-bit host/arm64) and `syswow64` (32-bit i386) directories.
pub fn setupBittersSymlinks(allocator: std.mem.Allocator, default_pfx_dir: []const u8, dist_dir: []const u8, arm64: bool) !void {
    try setupSubdirSymlinks(allocator, default_pfx_dir, dist_dir, arm64, "bitters", &bitters_dlls);
}

/// Symlinks Tonic multi-arch SAPI 5 PE DLLs (`sapi.dll`) into the default prefix's
/// `system32` (64-bit host/arm64) and `syswow64` (32-bit i386) directories.
pub fn setupTonicSymlinks(allocator: std.mem.Allocator, default_pfx_dir: []const u8, dist_dir: []const u8, arm64: bool) !void {
    try setupSubdirSymlinks(allocator, default_pfx_dir, dist_dir, arm64, "tonic", &tonic_dlls);
}

/// Converts a POSIX path like `/a/b/c` into Shochu's escaped registry form `Z:\\a\\b\\c`.
fn posixPathToShochuRegAlloc(allocator: std.mem.Allocator, posix_path: []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);
    try out.appendSlice(allocator, "Z:");
    for (posix_path) |c| {
        if (c == '/') {
            try out.appendSlice(allocator, "\\\\");
        } else {
            try out.append(allocator, c);
        }
    }
    return out.toOwnedSlice(allocator);
}

/// Remove registry values that contain a fully qualified path (drive letter + ':')
/// inside well-known font keys devised on the build machine, as well as any
/// installer source paths referencing the build machine's `dist_dir`.
pub fn filterRegistry(allocator: std.mem.Allocator, filename: []const u8, dist_dir: ?[]const u8) !void {
    const raw = fs_util.readFileAlloc(allocator, filename, 64 * 1024 * 1024) catch return;
    defer allocator.free(raw);

    const shochu_dist_path: ?[]u8 = if (dist_dir) |dd| try posixPathToShochuRegAlloc(allocator, dd) else null;
    defer if (shochu_dist_path) |p| allocator.free(p);

    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(allocator);

    var filtering = false;
    var lines = std.mem.splitScalar(u8, raw, '\n');
    while (lines.next()) |raw_line| {
        const line = std.mem.trim(u8, raw_line, " \t\r\n");

        // Strip any build-machine Z:\<dist_dir> installer source paths (e.g. shochu-mono MSI InstallSource)
        if (shochu_dist_path) |vdp| {
            if (line.len >= 5 and line[0] == '"' and std.mem.indexOf(u8, line, vdp) != null) {
                continue;
            }
        }

        // Match key line: [Key] 123456
        if (line.len > 2 and line[0] == '[') {
            if (std.mem.indexOfScalar(u8, line[1..], ']')) |close_idx| {
                const key = line[1 .. 1 + close_idx];
                const rest = std.mem.trimStart(u8, line[1 + close_idx + 1 ..], " ");
                var digits_only = rest.len > 0;
                for (rest) |c| {
                    if (c < '0' or c > '9') {
                        digits_only = false;
                        break;
                    }
                }
                if (digits_only) {
                    try out.appendSlice(allocator, line);
                    try out.append(allocator, '\n');
                    filtering = isFilteredKey(key);
                    continue;
                }
            }
        }

        // Match value line: "name"="value"
        if (line.len >= 5 and line[0] == '"') {
            if (std.mem.indexOf(u8, line[1..], "\"=\"")) |mid| {
                if (line[line.len - 1] == '"') {
                    const val = line[1 + mid + 3 .. line.len - 1];
                    if (filtering and val.len >= 2 and val[1] == ':') {
                        continue;
                    }
                    try out.appendSlice(allocator, line);
                    try out.append(allocator, '\n');
                    continue;
                }
            }
        }

        try out.appendSlice(allocator, line);
        try out.append(allocator, '\n');
    }

    const tmp = try std.fmt.allocPrint(allocator, "{s}.tmp", .{filename});
    defer allocator.free(tmp);
    try fs_util.writeFileAll(allocator, tmp, out.items);
    try fs_util.renamePath(allocator, tmp, filename);
}

fn fixupDriveLinks(allocator: std.mem.Allocator, default_pfx_dir: []const u8) !void {
    const dosdevices = try std.fs.path.join(allocator, &.{ default_pfx_dir, "dosdevices" });
    defer allocator.free(dosdevices);
    const entries = fs_util.listDirAlloc(allocator, dosdevices) catch return;
    defer fs_util.freeStringSlice(allocator, entries);

    for (entries) |name| {
        if (std.mem.indexOfScalar(u8, name, ':') != null) {
            const full = try std.fs.path.join(allocator, &.{ dosdevices, name });
            defer allocator.free(full);
            fs_util.unlinkPath(allocator, full) catch {};
        }
    }
}

fn runCmdWithEnv(allocator: std.mem.Allocator, argv: []const []const u8, env_map: *std.process.Environ.Map) !c_int {
    var argv_z = try allocator.alloc(?[*:0]const u8, argv.len + 1);
    defer allocator.free(argv_z);
    for (argv, 0..) |a, i| {
        argv_z[i] = (try allocator.dupeSentinel(u8, a, 0)).ptr;
    }
    argv_z[argv.len] = null;

    var env_list: std.ArrayList(?[*:0]const u8) = .empty;
    defer env_list.deinit(allocator);
    var it = env_map.iterator();
    while (it.next()) |entry| {
        const kv = try std.fmt.allocPrintSentinel(allocator, "{s}={s}", .{ entry.key_ptr.*, entry.value_ptr.* }, 0);
        try env_list.append(allocator, kv.ptr);
    }
    try env_list.append(allocator, null);

    const pid = fork();
    if (pid < 0) return error.ForkFailed;
    if (pid == 0) {
        _ = execve(argv_z[0].?, @ptrCast(argv_z.ptr), @ptrCast(env_list.items.ptr));
        _exit(127);
    }
    var status: c_int = 0;
    _ = waitpid(pid, &status, 0);
    return (status >> 8) & 0xff;
}

pub fn main(init: std.process.Init) !u8 {
    const allocator = init.arena.allocator();
    const args = try init.minimal.args.toSlice(allocator);
    if (args.len < 4) return 1;

    const default_pfx_dir = args[1];
    const dist_dir = args[2];
    const arm64 = std.mem.eql(u8, args[3], "1");

    const libdir = try std.fmt.allocPrint(allocator, "{s}/lib/", .{dist_dir});
    const ld_path = if (arm64)
        try std.fmt.allocPrint(allocator, "{s}x86_64-linux-gnu:{s}aarch64-linux-gnu:{s}i386-linux-gnu:/usr/aarch64-linux-gnu/lib", .{ libdir, libdir, libdir })
    else
        try std.fmt.allocPrint(allocator, "{s}x86_64-linux-gnu:{s}aarch64-linux-gnu:{s}i386-linux-gnu", .{ libdir, libdir, libdir });

    var env_map = try init.environ_map.clone(allocator);
    try env_map.put("LD_LIBRARY_PATH", ld_path);
    try env_map.put("SHOCHUPREFIX", default_pfx_dir);
    try env_map.put("SHOCHUDEBUG", "-all");
    try env_map.put("SHOCHUDLLPATH", try buildShochuDllPath(allocator, libdir));

    const bin_dir = try std.fs.path.join(allocator, &.{ dist_dir, if (arm64) "bin-arm64" else "bin" });
    const shochu_bin = try std.fs.path.join(allocator, &.{ bin_dir, "shochu" });
    const shochuboot_bin = try std.fs.path.join(allocator, &.{ bin_dir, "shochuboot" });
    const shochuserver_bin = try std.fs.path.join(allocator, &.{ bin_dir, "shochuserver" });

    const rc1 = if (fs_util.fileExists(allocator, shochuboot_bin, true))
        try runCmdWithEnv(allocator, &.{shochuboot_bin}, &env_map)
    else
        try runCmdWithEnv(allocator, &.{ shochu_bin, "shochuboot" }, &env_map);
    if (rc1 != 0) return @intCast(rc1);
    const rc2 = try runCmdWithEnv(allocator, &.{ shochuserver_bin, "-w" }, &env_map);
    if (rc2 != 0) return @intCast(rc2);

    try setupDllSymlinksWalk(allocator, default_pfx_dir, dist_dir, arm64);
    try setupBittersSymlinks(allocator, default_pfx_dir, dist_dir, arm64);
    try setupTonicSymlinks(allocator, default_pfx_dir, dist_dir, arm64);
    try fixupDriveLinks(allocator, default_pfx_dir);

    const user_reg = try std.fs.path.join(allocator, &.{ default_pfx_dir, "user.reg" });
    const sys_reg = try std.fs.path.join(allocator, &.{ default_pfx_dir, "system.reg" });
    try filterRegistry(allocator, user_reg, dist_dir);
    try filterRegistry(allocator, sys_reg, dist_dir);

    return 0;
}

test "filterRegistry strips build-machine drive font and installer paths" {
    const allocator = std.testing.allocator;
    const reg_path = "/tmp/pisco-test-default-pfx.reg";
    defer fs_util.unlinkPath(allocator, reg_path) catch {};

    const sample =
        \\[Software\\Microsoft\\Windows NT\\CurrentVersion\\Fonts] 123456
        \\"Arial"="arial.ttf"
        \\"BuildFont"="Z:\\usr\\share\\fonts\\build.ttf"
        \\
        \\[Software\\Classes\\Installer\\Products\\ABC\\SourceList] 123456
        \\"LastUsedSource"="n;1;Z:\\tmp\\build\\dist\\files\\share\\shochu\\mono\\"
        \\"PackageName"="shochumono-support.msi"
        \\
        \\[Software\\Other] 123456
        \\"KeepMe"="C:\\keep.txt"
        \\
    ;
    try fs_util.writeFileAll(allocator, reg_path, sample);
    try filterRegistry(allocator, reg_path, "/tmp/build/dist/files");

    const result = try fs_util.readFileAlloc(allocator, reg_path, 4096);
    defer allocator.free(result);

    try std.testing.expect(std.mem.indexOf(u8, result, "\"Arial\"=\"arial.ttf\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, result, "BuildFont") == null);
    try std.testing.expect(std.mem.indexOf(u8, result, "LastUsedSource") == null);
    try std.testing.expect(std.mem.indexOf(u8, result, "\"PackageName\"=\"shochumono-support.msi\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, result, "\"KeepMe\"=\"C:\\\\keep.txt\"") != null);
}

test "buildShochuDllPath includes bitters and tonic directories before shochu" {
    const allocator = std.testing.allocator;
    const p = try buildShochuDllPath(allocator, "/opt/pisco/files/lib/");
    defer allocator.free(p);
    try std.testing.expectEqualStrings("/opt/pisco/files/lib/shochu/bitters:/opt/pisco/files/lib/shochu/tonic:/opt/pisco/files/lib/shochu", p);
}

test "setupBittersSymlinks links multi-arch Bitters DLLs into default prefix" {
    const allocator = std.testing.allocator;
    const tmp_root = "/tmp/pisco_test_default_pfx_bitters";
    fs_util.removeTree(allocator, tmp_root);
    defer fs_util.removeTree(allocator, tmp_root);

    const dist_dir = tmp_root ++ "/dist/files";
    const pfx_dir = tmp_root ++ "/dist/files/share/default_pfx";
    const bit64 = dist_dir ++ "/lib/shochu/bitters/x86_64-windows";
    const bit32 = dist_dir ++ "/lib/shochu/bitters/i386-windows";
    fs_util.makedirs(allocator, bit64);
    fs_util.makedirs(allocator, bit32);

    for (bitters_dlls) |dll| {
        const file64 = try std.fs.path.join(allocator, &.{ bit64, dll });
        defer allocator.free(file64);
        const file32 = try std.fs.path.join(allocator, &.{ bit32, dll });
        defer allocator.free(file32);
        try fs_util.writeFileAll(allocator, file64, "MZ64");
        try fs_util.writeFileAll(allocator, file32, "MZ32");
    }

    try setupBittersSymlinks(allocator, pfx_dir, dist_dir, false);

    for (bitters_dlls) |dll| {
        const dst64 = try std.fs.path.join(allocator, &.{ pfx_dir, "drive_c/windows/system32", dll });
        defer allocator.free(dst64);
        const dst32 = try std.fs.path.join(allocator, &.{ pfx_dir, "drive_c/windows/syswow64", dll });
        defer allocator.free(dst32);

        try std.testing.expect(fs_util.isSymlink(allocator, dst64));
        try std.testing.expect(fs_util.isSymlink(allocator, dst32));

        const link64 = try fs_util.readLinkAlloc(allocator, dst64);
        defer allocator.free(link64);
        const link32 = try fs_util.readLinkAlloc(allocator, dst32);
        defer allocator.free(link32);

        try std.testing.expect(std.mem.indexOf(u8, link64, "lib/shochu/bitters/x86_64-windows/") != null);
        try std.testing.expect(std.mem.indexOf(u8, link32, "lib/shochu/bitters/i386-windows/") != null);
    }
}

test "setupTonicSymlinks links multi-arch Tonic sapi.dll into default prefix" {
    const allocator = std.testing.allocator;
    const tmp_root = "/tmp/pisco_test_default_pfx_tonic";
    fs_util.removeTree(allocator, tmp_root);
    defer fs_util.removeTree(allocator, tmp_root);

    const dist_dir = tmp_root ++ "/dist/files";
    const pfx_dir = tmp_root ++ "/dist/files/share/default_pfx";
    const ton64 = dist_dir ++ "/lib/shochu/tonic/x86_64-windows";
    const ton32 = dist_dir ++ "/lib/shochu/tonic/i386-windows";
    fs_util.makedirs(allocator, ton64);
    fs_util.makedirs(allocator, ton32);

    try fs_util.writeFileAll(allocator, ton64 ++ "/sapi.dll", "MZ64");
    try fs_util.writeFileAll(allocator, ton32 ++ "/sapi.dll", "MZ32");

    try setupTonicSymlinks(allocator, pfx_dir, dist_dir, false);

    const dst64 = pfx_dir ++ "/drive_c/windows/system32/sapi.dll";
    const dst32 = pfx_dir ++ "/drive_c/windows/syswow64/sapi.dll";
    try std.testing.expect(fs_util.isSymlink(allocator, dst64));
    try std.testing.expect(fs_util.isSymlink(allocator, dst32));

    const link64 = try fs_util.readLinkAlloc(allocator, dst64);
    defer allocator.free(link64);
    const link32 = try fs_util.readLinkAlloc(allocator, dst32);
    defer allocator.free(link32);

    try std.testing.expect(std.mem.indexOf(u8, link64, "lib/shochu/tonic/x86_64-windows/sapi.dll") != null);
    try std.testing.expect(std.mem.indexOf(u8, link32, "lib/shochu/tonic/i386-windows/sapi.dll") != null);
}
