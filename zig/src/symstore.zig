// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Native Zig Windows symbol store indexer for Pisco.
// Implements the Microsoft SymSrv PE image key format without external C headers or MAX_PATH limits.

const std = @import("std");
const common = @import("common");
const fs_util = common.fs_util;
const pe = common.pe;

extern "c" fn fprintf(stream: *anyopaque, fmt: [*:0]const u8, ...) c_int;
extern "c" fn printf(fmt: [*:0]const u8, ...) c_int;
extern "c" var stderr: *anyopaque;

const CaseMap = enum { as_is, lower, upper };

const State = struct {
    allocator: std.mem.Allocator,
    verbose: u32 = 0,
    skip_managed: bool = false,
    case_map: CaseMap = .as_is,
    skipped_files: u32 = 0,
    inserted_files: u32 = 0,
    conflict_files: u32 = 0,
};

fn printStderr(comptime fmt: []const u8, args: anytype) void {
    var buf: [1024]u8 = undefined;
    const s = std.fmt.bufPrintSentinel(&buf, fmt, args, 0) catch return;
    _ = fprintf(stderr, "%s", s.ptr);
}

fn printStdout(comptime fmt: []const u8, args: anytype) void {
    var buf: [1024]u8 = undefined;
    const s = std.fmt.bufPrintSentinel(&buf, fmt, args, 0) catch return;
    _ = printf("%s", s.ptr);
}

fn usage(err_msg: ?[]const u8) u8 {
    if (err_msg) |m| printStderr("{s}\n", .{m});
    printStderr(
        \\symstore [options] <src> <dst>
        \\  <src> the top of a Proton dist tree
        \\  <dst> the top of a symstore-like tree generated from <src>
        \\options:
        \\  -v             prints verbose information
        \\ --skip-managed  skip managed (.NET) PE binaries
        \\ --lower-case    write every filename in <dst> in lower case
        \\ --upper-case    write every filename in <dst> in upper case
        \\                 (by default, case of filename is preserved)
        \\
    , .{});
    return 1;
}

fn validateProtonDist(allocator: std.mem.Allocator, src: []const u8) bool {
    const version_path = std.fs.path.join(allocator, &.{ src, "version" }) catch return false;
    defer allocator.free(version_path);
    const files_path = std.fs.path.join(allocator, &.{ src, "files" }) catch return false;
    defer allocator.free(files_path);
    return fs_util.isRegularFile(allocator, version_path) and fs_util.isDir(allocator, files_path);
}

fn formatDiscriminant(state: *State, from: []const u8, buf: []u8) ?[]const u8 {
    if (pe.getPeSrvInfo(state.allocator, from)) |info| {
        if (!(state.skip_managed and info.is_managed)) {
            if (info.timestamp != 0 and info.size_of_image != 0) {
                return std.fmt.bufPrint(buf, "{X}{x}", .{ info.timestamp, info.size_of_image }) catch null;
            }
            if (info.timestamp == 0 and info.size_of_image != 0) {
                printStderr("Image {s} has 0-timestamp\n", .{from});
            }
        }
    }
    if (state.verbose > 0) {
        printStderr("Not a MS image or debug file {s}\n", .{from});
    }
    state.skipped_files += 1;
    return null;
}

fn mapCaseAlloc(allocator: std.mem.Allocator, name: []const u8, case_map: CaseMap) ![]u8 {
    const out = try allocator.dupe(u8, name);
    switch (case_map) {
        .as_is => {},
        .lower => for (out) |*c| {
            c.* = std.ascii.toLower(c.*);
        },
        .upper => for (out) |*c| {
            c.* = std.ascii.toUpper(c.*);
        },
    }
    return out;
}

fn insertFile(state: *State, from: []const u8, dst: []const u8) !void {
    var discrim_buf: [64]u8 = undefined;
    const discrim = formatDiscriminant(state, from, &discrim_buf) orelse return;

    const base_raw = std.fs.path.basename(from);
    const base_name = try mapCaseAlloc(state.allocator, base_raw, state.case_map);
    defer state.allocator.free(base_name);

    const out_dir = try std.fs.path.join(state.allocator, &.{ dst, base_name, discrim });
    defer state.allocator.free(out_dir);
    const out_path = try std.fs.path.join(state.allocator, &.{ out_dir, base_name });
    defer state.allocator.free(out_path);

    if (state.verbose > 0) {
        printStdout("Copying {s} into {s}\n", .{ from, out_path });
    }

    fs_util.makedirs(state.allocator, out_dir);
    if (!fs_util.isDir(state.allocator, out_dir)) {
        printStderr("Couldn't create directories for {s}\n", .{out_path});
        return;
    }

    if (!fs_util.fileExists(state.allocator, out_path, true)) {
        fs_util.copyFile(state.allocator, from, out_path) catch {
            printStderr("Conflict for file {s} ({s})\n", .{ out_path, from });
            state.conflict_files += 1;
            return;
        };
        state.inserted_files += 1;
    } else if (fs_util.filesSameContent(state.allocator, from, out_path)) {
        state.inserted_files += 1;
    } else {
        printStderr("Conflict for file {s} ({s})\n", .{ out_path, from });
        state.conflict_files += 1;
    }
}

fn recurseDir(state: *State, cur: []const u8, dst: []const u8) !void {
    if (state.verbose > 1) {
        printStderr("Recursing into {s}\n", .{cur});
    }

    const entries = fs_util.listDirAlloc(state.allocator, cur) catch {
        printStderr("'{s}' doesn't exist\n", .{cur});
        return error.OpenDirFailed;
    };
    defer fs_util.freeStringSlice(state.allocator, entries);

    for (entries) |name| {
        const child = try std.fs.path.join(state.allocator, &.{ cur, name });
        defer state.allocator.free(child);

        if (fs_util.isDir(state.allocator, child)) {
            try recurseDir(state, child, dst);
        } else {
            try insertFile(state, child, dst);
        }
    }
}

pub fn main(init: std.process.Init) !u8 {
    const allocator = init.arena.allocator();
    const args = try init.minimal.args.toSlice(allocator);

    var state = State{ .allocator = allocator };
    var src_opt: ?[]const u8 = null;
    var dst_opt: ?[]const u8 = null;

    for (args[1..]) |arg| {
        if (arg.len > 0 and arg[0] == '-') {
            if (std.mem.eql(u8, arg, "-v")) {
                state.verbose += 1;
            } else if (std.mem.eql(u8, arg, "--skip-managed")) {
                state.skip_managed = true;
            } else if (std.mem.eql(u8, arg, "--lower-case")) {
                state.case_map = .lower;
            } else if (std.mem.eql(u8, arg, "--upper-case")) {
                state.case_map = .upper;
            } else {
                printStderr("Unknown option {s}\n", .{arg});
                return usage(null);
            }
        } else {
            if (src_opt == null) {
                src_opt = arg;
            } else if (dst_opt == null) {
                dst_opt = arg;
            } else {
                printStderr("Incorrect argument {s}\n", .{arg});
                return usage(null);
            }
        }
    }

    const src_raw = src_opt orelse return usage("Missing argument");
    const dst = dst_opt orelse return usage("Missing argument");

    const src = std.mem.trimEnd(u8, src_raw, "/");
    if (!validateProtonDist(allocator, src)) {
        printStderr("{s} isn't a Proton directory\n", .{src});
        return usage(null);
    }

    recurseDir(&state, src, dst) catch return 1;

    printStdout("Status for inserting {s} into {s}\n", .{ src, dst });
    printStdout("  {d: >4} files copied\n", .{state.inserted_files});
    printStdout("  {d: >4} files skipped\n", .{state.skipped_files});
    if (state.conflict_files > 0) {
        printStdout("  {d: >4} files in conflict\n", .{state.conflict_files});
    }
    return 0;
}

test "symstore indexes synthetic PE binary into expected path" {
    const allocator = std.testing.allocator;
    const src = "/tmp/pisco-test-symstore-src";
    const dst = "/tmp/pisco-test-symstore-dst";
    fs_util.removeTree(allocator, src);
    fs_util.removeTree(allocator, dst);
    defer fs_util.removeTree(allocator, src);
    defer fs_util.removeTree(allocator, dst);

    fs_util.makedirs(allocator, src ++ "/files/lib");
    try fs_util.writeFileAll(allocator, src ++ "/version", "123456 Pisco\n");

    // Synthetic PE32+ DLL with TimeDateStamp=0x65432100, SizeOfImage=0x12000
    var pe_buf: [512]u8 = @splat(0);
    std.mem.writeInt(u16, pe_buf[0..2], 0x5A4D, .little);
    std.mem.writeInt(u32, pe_buf[0x3c..0x40], 0x80, .little);
    std.mem.writeInt(u32, pe_buf[0x80..0x84], 0x00004550, .little);
    std.mem.writeInt(u32, pe_buf[0x88..0x8c], 0x65432100, .little);
    const opt = 0x80 + 24;
    std.mem.writeInt(u16, pe_buf[opt..][0..2], 0x020B, .little);
    std.mem.writeInt(u32, pe_buf[opt + 56 ..][0..4], 0x12000, .little);
    std.mem.writeInt(u32, pe_buf[opt + 108 ..][0..4], 16, .little);

    try fs_util.writeFileAll(allocator, src ++ "/files/lib/TestMod.dll", &pe_buf);

    try std.testing.expect(validateProtonDist(allocator, src));
    var state = State{ .allocator = allocator, .skip_managed = true, .case_map = .lower };
    try recurseDir(&state, src, dst);

    try std.testing.expectEqual(@as(u32, 1), state.inserted_files);
    try std.testing.expectEqual(@as(u32, 0), state.conflict_files);
    try std.testing.expect(fs_util.isRegularFile(allocator, dst ++ "/testmod.dll/6543210012000/testmod.dll"));
}
