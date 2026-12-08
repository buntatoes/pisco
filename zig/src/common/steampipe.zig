// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes

const std = @import("std");
const fs_util = @import("fs_util.zig");

pub const DEFAULT_MANIFEST_NAME = "steampipe_fixups.json";

const Manifest = struct {
    empty_dirs: [][]const u8,
    id: []const u8,
    no_write_paths: [][]const u8,
};

fn canonicalize(allocator: std.mem.Allocator, full_path: []const u8, prefix: []const u8) ![]u8 {
    var rel = full_path;
    if (std.mem.startsWith(u8, full_path, prefix)) {
        rel = full_path[prefix.len..];
    }
    rel = std.mem.trimStart(u8, rel, "/");
    return allocator.dupe(u8, rel);
}

fn walkCollect(
    allocator: std.mem.Allocator,
    root: []const u8,
    cur: []const u8,
    empty_dirs: *std.ArrayList([]u8),
    no_write_paths: *std.ArrayList([]u8),
) !void {
    const entries = fs_util.listDirAlloc(allocator, cur) catch return;
    defer fs_util.freeStringSlice(allocator, entries);

    var subdir_count: usize = 0;
    var file_count: usize = 0;

    for (entries) |name| {
        const child = try std.fs.path.join(allocator, &.{ cur, name });
        defer allocator.free(child);

        const st = fs_util.statPath(allocator, child, false) orelse continue;
        const is_dir = (st.mode & 0o170000) == 0o040000;
        if (is_dir) {
            subdir_count += 1;
            try walkCollect(allocator, root, child, empty_dirs, no_write_paths);
        } else {
            file_count += 1;
            if ((st.mode & fs_util.S_IWUSR) == 0) {
                try no_write_paths.append(allocator, try canonicalize(allocator, child, root));
            }
        }
    }

    if (subdir_count == 0 and file_count == 0) {
        try empty_dirs.append(allocator, try canonicalize(allocator, cur, root));
    }
}

fn lessThanStrings(_: void, a: []u8, b: []u8) bool {
    return std.mem.order(u8, a, b) == .lt;
}

extern "c" fn getrandom(buf: [*]u8, buflen: usize, flags: c_uint) isize;

fn randomU32() u32 {
    var bytes: [4]u8 = .{ 0x12, 0x34, 0x56, 0x78 };
    _ = getrandom(&bytes, bytes.len, 0);
    return std.mem.readInt(u32, &bytes, .little);
}

pub fn doProcess(allocator: std.mem.Allocator, path: []const u8, manifest_path: []const u8) !u8 {
    if (fs_util.fileExists(allocator, manifest_path, false)) {
        fs_util.unlinkPath(allocator, manifest_path) catch {};
    }

    var empty_dirs: std.ArrayList([]u8) = .empty;
    defer {
        for (empty_dirs.items) |s| allocator.free(s);
        empty_dirs.deinit(allocator);
    }

    var no_write_paths: std.ArrayList([]u8) = .empty;
    defer {
        for (no_write_paths.items) |s| allocator.free(s);
        no_write_paths.deinit(allocator);
    }

    try walkCollect(allocator, path, path, &empty_dirs, &no_write_paths);

    std.mem.sort([]u8, empty_dirs.items, {}, lessThanStrings);
    std.mem.sort([]u8, no_write_paths.items, {}, lessThanStrings);

    const id_str = try std.fmt.allocPrint(allocator, "{d}", .{randomU32()});
    defer allocator.free(id_str);

    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(allocator);

    try out.appendSlice(allocator, "{\n    \"empty_dirs\": [");
    if (empty_dirs.items.len > 0) {
        try out.append(allocator, '\n');
        for (empty_dirs.items, 0..) |d, idx| {
            try out.appendSlice(allocator, "        ");
            try appendJsonString(allocator, &out, d);
            if (idx + 1 < empty_dirs.items.len) try out.append(allocator, ',');
            try out.append(allocator, '\n');
        }
        try out.appendSlice(allocator, "    ");
    }
    try out.appendSlice(allocator, "],\n    \"id\": ");
    try appendJsonString(allocator, &out, id_str);
    try out.appendSlice(allocator, ",\n    \"no_write_paths\": [");
    if (no_write_paths.items.len > 0) {
        try out.append(allocator, '\n');
        for (no_write_paths.items, 0..) |f, idx| {
            try out.appendSlice(allocator, "        ");
            try appendJsonString(allocator, &out, f);
            if (idx + 1 < no_write_paths.items.len) try out.append(allocator, ',');
            try out.append(allocator, '\n');
        }
        try out.appendSlice(allocator, "    ");
    }
    try out.appendSlice(allocator, "]\n}\n");

    try fs_util.writeFileAll(allocator, manifest_path, out.items);
    return 0;
}

pub fn doRestore(allocator: std.mem.Allocator, path: []const u8, manifest_path: []const u8) !u8 {
    const raw = try fs_util.readFileAlloc(allocator, manifest_path, 32 * 1024 * 1024);
    defer allocator.free(raw);

    const parsed = try std.json.parseFromSlice(Manifest, allocator, raw, .{
        .ignore_unknown_fields = true,
    });
    defer parsed.deinit();

    for (parsed.value.empty_dirs) |empty_dir| {
        if (empty_dir.len == 0) continue;
        const full = try std.fs.path.join(allocator, &.{ path, empty_dir });
        defer allocator.free(full);
        fs_util.makedirs(allocator, full);
    }

    for (parsed.value.no_write_paths) |rel_file| {
        const full = try std.fs.path.join(allocator, &.{ path, rel_file });
        defer allocator.free(full);
        if (fs_util.statPath(allocator, full, false)) |st| {
            const new_mode = (st.mode & 0o7777) & ~(fs_util.S_IWUSR | fs_util.S_IWGRP | fs_util.S_IWOTH);
            fs_util.chmodPath(allocator, full, new_mode) catch {};
        }
    }

    return 0;
}

pub fn appendJsonString(allocator: std.mem.Allocator, out: *std.ArrayList(u8), s: []const u8) !void {
    try out.append(allocator, '"');
    for (s) |c| {
        switch (c) {
            '"' => try out.appendSlice(allocator, "\\\""),
            '\\' => try out.appendSlice(allocator, "\\\\"),
            '\n' => try out.appendSlice(allocator, "\\n"),
            '\r' => try out.appendSlice(allocator, "\\r"),
            '\t' => try out.appendSlice(allocator, "\\t"),
            else => {
                if (c < 0x20) {
                    const esc = try std.fmt.allocPrint(allocator, "\\u{x:0>4}", .{c});
                    defer allocator.free(esc);
                    try out.appendSlice(allocator, esc);
                } else {
                    try out.append(allocator, c);
                }
            },
        }
    }
    try out.append(allocator, '"');
}

test "steampipe process and restore roundtrip" {
    const allocator = std.testing.allocator;
    const base = "/tmp/pisco-test-steampipe";
    fs_util.removeTree(allocator, base);
    defer fs_util.removeTree(allocator, base);

    fs_util.makedirs(allocator, base ++ "/empty_sub");
    fs_util.makedirs(allocator, base ++ "/files");
    try fs_util.writeFileAll(allocator, base ++ "/files/readonly.dll", "hello");
    try fs_util.chmodPath(allocator, base ++ "/files/readonly.dll", 0o444);

    const manifest = base ++ "/steampipe_fixups.json";
    try std.testing.expectEqual(@as(u8, 0), try doProcess(allocator, base, manifest));

    // Simulate SteamPipe stripping empty dir and restoring write bit
    fs_util.removeTree(allocator, base ++ "/empty_sub");
    try fs_util.chmodPath(allocator, base ++ "/files/readonly.dll", 0o644);

    try std.testing.expectEqual(@as(u8, 0), try doRestore(allocator, base, manifest));
    try std.testing.expect(fs_util.isDir(allocator, base ++ "/empty_sub"));
    const st = fs_util.statPath(allocator, base ++ "/files/readonly.dll", false).?;
    try std.testing.expectEqual(@as(u32, 0), st.mode & fs_util.S_IWUSR);
}
