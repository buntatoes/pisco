// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes

const std = @import("std");
const builtin = @import("builtin");

const linux = std.os.linux;

pub const Stat = struct {
    mode: u32,
    size: u64,
    dev: u64,
    ino: u64,
    mtime_sec: i64,
    mtime_nsec: u32,
};
const S_IFMT: u32 = 0o170000;
const S_IFDIR: u32 = 0o040000;
const S_IFREG: u32 = 0o100000;
const S_IFLNK: u32 = 0o120000;
pub const S_IWUSR: u32 = 0o200;
pub const S_IWGRP: u32 = 0o020;
pub const S_IWOTH: u32 = 0o002;

const O_RDONLY: c_int = 0;
const O_WRONLY: c_int = 1;
const O_CREAT: c_int = 0o100;
const O_TRUNC: c_int = 0o1000;
const W_OK: c_int = 2;

const EXT2_IOC_GETFLAGS: c_ulong = 0x80086601;
const EXT2_IOC_SETFLAGS: c_ulong = 0x40086602;
const EXT4_CASEFOLD_FL: u32 = 0x40000000;

const DIR = anyopaque;
const Dirent = extern struct {
    d_ino: u64,
    d_off: i64,
    d_reclen: u16,
    d_type: u8,
    d_name: [256]u8,
};

extern "c" fn open(pathname: [*:0]const u8, flags: c_int, ...) c_int;
extern "c" fn close(fd: c_int) c_int;
extern "c" fn read(fd: c_int, buf: [*]u8, count: usize) isize;
extern "c" fn write(fd: c_int, buf: [*]const u8, count: usize) isize;
extern "c" fn chmod(pathname: [*:0]const u8, mode: u32) c_int;
extern "c" fn unlink(pathname: [*:0]const u8) c_int;
extern "c" fn rmdir(pathname: [*:0]const u8) c_int;
extern "c" fn rename(oldpath: [*:0]const u8, newpath: [*:0]const u8) c_int;
extern "c" fn mkdir(pathname: [*:0]const u8, mode: u32) c_int;
extern "c" fn symlink(target: [*:0]const u8, linkpath: [*:0]const u8) c_int;
extern "c" fn readlink(pathname: [*:0]const u8, buf: [*]u8, bufsiz: usize) isize;
extern "c" fn access(pathname: [*:0]const u8, mode: c_int) c_int;
extern "c" fn realpath(path: [*:0]const u8, resolved_path: ?[*]u8) ?[*:0]u8;
extern "c" fn free(ptr: ?*anyopaque) void;
extern "c" fn opendir(name: [*:0]const u8) ?*DIR;
extern "c" fn readdir(dirp: *DIR) ?*Dirent;
extern "c" fn closedir(dirp: *DIR) c_int;
extern "c" fn ioctl(fd: c_int, request: c_ulong, ...) c_int;
extern "c" fn sync() void;
extern "c" fn copy_file_range(fd_in: c_int, off_in: ?*i64, fd_out: c_int, off_out: ?*i64, len: usize, flags: c_uint) isize;

fn statxToStat(stx: linux.Statx) Stat {
    return .{
        .mode = stx.mode,
        .size = stx.size,
        .dev = (@as(u64, stx.dev_major) << 32) | stx.dev_minor,
        .ino = stx.ino,
        .mtime_sec = stx.mtime.sec,
        .mtime_nsec = stx.mtime.nsec,
    };
}

pub fn statPath(allocator: std.mem.Allocator, path: []const u8, follow_symlinks: bool) ?Stat {
    const path_z = allocator.dupeSentinel(u8, path, 0) catch return null;
    defer allocator.free(path_z);
    var stx: linux.Statx = std.mem.zeroes(linux.Statx);
    const flags: u32 = if (follow_symlinks) 0 else linux.AT.SYMLINK_NOFOLLOW;
    const rc = linux.statx(linux.AT.FDCWD, path_z.ptr, flags, linux.STATX.BASIC_STATS, &stx);
    if (linux.errno(rc) != .SUCCESS) return null;
    return statxToStat(stx);
}

pub fn fstatFd(fd: c_int) ?Stat {
    var stx: linux.Statx = std.mem.zeroes(linux.Statx);
    const rc = linux.statx(fd, "", linux.AT.EMPTY_PATH, linux.STATX.BASIC_STATS, &stx);
    if (linux.errno(rc) != .SUCCESS) return null;
    return statxToStat(stx);
}

pub fn fileExists(allocator: std.mem.Allocator, path: []const u8, follow_symlinks: bool) bool {
    return statPath(allocator, path, follow_symlinks) != null;
}

pub fn isDir(allocator: std.mem.Allocator, path: []const u8) bool {
    const st = statPath(allocator, path, true) orelse return false;
    return (st.mode & S_IFMT) == S_IFDIR;
}

pub fn isRegularFile(allocator: std.mem.Allocator, path: []const u8) bool {
    const st = statPath(allocator, path, true) orelse return false;
    return (st.mode & S_IFMT) == S_IFREG;
}

pub fn isSymlink(allocator: std.mem.Allocator, path: []const u8) bool {
    const st = statPath(allocator, path, false) orelse return false;
    return (st.mode & S_IFMT) == S_IFLNK;
}

pub fn isWritable(allocator: std.mem.Allocator, path: []const u8) bool {
    const path_z = allocator.dupeSentinel(u8, path, 0) catch return false;
    defer allocator.free(path_z);
    return access(path_z.ptr, W_OK) == 0;
}

pub fn sameFile(allocator: std.mem.Allocator, a: []const u8, b: []const u8) bool {
    const sa = statPath(allocator, a, true) orelse return false;
    const sb = statPath(allocator, b, true) orelse return false;
    return sa.dev == sb.dev and sa.ino == sb.ino;
}

pub fn readLinkAlloc(allocator: std.mem.Allocator, path: []const u8) ![]u8 {
    const path_z = try allocator.dupeSentinel(u8, path, 0);
    defer allocator.free(path_z);
    var buf: [4096]u8 = undefined;
    const n = readlink(path_z.ptr, &buf, buf.len);
    if (n < 0) return error.ReadLinkFailed;
    return allocator.dupe(u8, buf[0..@intCast(n)]);
}

pub fn realpathAlloc(allocator: std.mem.Allocator, path: []const u8) ![]u8 {
    const path_z = try allocator.dupeSentinel(u8, path, 0);
    defer allocator.free(path_z);
    const res = realpath(path_z.ptr, null) orelse return error.RealpathFailed;
    defer free(res);
    return allocator.dupe(u8, std.mem.span(res));
}

pub fn symlinkPath(allocator: std.mem.Allocator, target: []const u8, linkpath: []const u8) !void {
    const t_z = try allocator.dupeSentinel(u8, target, 0);
    defer allocator.free(t_z);
    const l_z = try allocator.dupeSentinel(u8, linkpath, 0);
    defer allocator.free(l_z);
    if (symlink(t_z.ptr, l_z.ptr) != 0) return error.SymlinkFailed;
}

pub fn unlinkPath(allocator: std.mem.Allocator, path: []const u8) !void {
    const path_z = try allocator.dupeSentinel(u8, path, 0);
    defer allocator.free(path_z);
    if (unlink(path_z.ptr) != 0) return error.UnlinkFailed;
}

pub fn rmdirPath(allocator: std.mem.Allocator, path: []const u8) !void {
    const path_z = try allocator.dupeSentinel(u8, path, 0);
    defer allocator.free(path_z);
    if (rmdir(path_z.ptr) != 0) return error.RmdirFailed;
}

pub fn renamePath(allocator: std.mem.Allocator, old_path: []const u8, new_path: []const u8) !void {
    const old_z = try allocator.dupeSentinel(u8, old_path, 0);
    defer allocator.free(old_z);
    const new_z = try allocator.dupeSentinel(u8, new_path, 0);
    defer allocator.free(new_z);
    if (rename(old_z.ptr, new_z.ptr) != 0) return error.RenameFailed;
}

pub fn chmodPath(allocator: std.mem.Allocator, path: []const u8, mode: u32) !void {
    const path_z = try allocator.dupeSentinel(u8, path, 0);
    defer allocator.free(path_z);
    if (chmod(path_z.ptr, mode) != 0) return error.ChmodFailed;
}

pub fn syncFs() void {
    sync();
}

/// Recursively creates directories like Python os.makedirs(exist_ok=True),
/// also replacing broken symlinks at the target path.
pub fn makedirs(allocator: std.mem.Allocator, path: []const u8) void {
    if (path.len == 0) return;
    if (isSymlink(allocator, path) and !fileExists(allocator, path, true)) {
        unlinkPath(allocator, path) catch {};
    }
    var buf = allocator.dupeSentinel(u8, path, 0) catch return;
    defer allocator.free(buf);

    var i: usize = if (buf[0] == '/') 1 else 0;
    while (i < buf.len) : (i += 1) {
        if (buf[i] == '/') {
            buf[i] = 0;
            _ = mkdir(buf.ptr, 0o777);
            buf[i] = '/';
        }
    }
    _ = mkdir(buf.ptr, 0o777);
}

pub fn removeTree(allocator: std.mem.Allocator, path: []const u8) void {
    const st = statPath(allocator, path, false) orelse return;
    if ((st.mode & S_IFMT) != S_IFDIR) {
        unlinkPath(allocator, path) catch {};
        return;
    }
    const entries = listDirAlloc(allocator, path) catch return;
    defer freeStringSlice(allocator, entries);
    for (entries) |name| {
        const child = std.fs.path.join(allocator, &.{ path, name }) catch continue;
        defer allocator.free(child);
        removeTree(allocator, child);
    }
    rmdirPath(allocator, path) catch {};
}

pub fn listDirAlloc(allocator: std.mem.Allocator, path: []const u8) ![][]u8 {
    const path_z = try allocator.dupeSentinel(u8, path, 0);
    defer allocator.free(path_z);
    const dp = opendir(path_z.ptr) orelse return error.OpenDirFailed;
    defer _ = closedir(dp);

    var list: std.ArrayList([]u8) = .empty;
    errdefer {
        for (list.items) |item| allocator.free(item);
        list.deinit(allocator);
    }

    while (readdir(dp)) |entry| {
        const name = std.mem.sliceTo(&entry.d_name, 0);
        if (std.mem.eql(u8, name, ".") or std.mem.eql(u8, name, "..")) continue;
        try list.append(allocator, try allocator.dupe(u8, name));
    }
    return list.toOwnedSlice(allocator);
}

pub fn freeStringSlice(allocator: std.mem.Allocator, items: [][]u8) void {
    for (items) |item| allocator.free(item);
    allocator.free(items);
}

pub fn readFilePrefix(allocator: std.mem.Allocator, path: []const u8, out: []u8) !usize {
    const path_z = try allocator.dupeSentinel(u8, path, 0);
    defer allocator.free(path_z);
    const fd = open(path_z.ptr, O_RDONLY);
    if (fd < 0) return error.OpenFailed;
    defer _ = close(fd);
    var total: usize = 0;
    while (total < out.len) {
        const n = read(fd, out[total..].ptr, out.len - total);
        if (n < 0) return error.ReadFailed;
        if (n == 0) break;
        total += @intCast(n);
    }
    return total;
}

pub fn readFileAlloc(allocator: std.mem.Allocator, path: []const u8, max_bytes: usize) ![]u8 {
    const path_z = try allocator.dupeSentinel(u8, path, 0);
    defer allocator.free(path_z);
    const fd = open(path_z.ptr, O_RDONLY);
    if (fd < 0) return error.OpenFailed;
    defer _ = close(fd);

    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    var tmp: [8192]u8 = undefined;
    while (true) {
        const n = read(fd, &tmp, tmp.len);
        if (n < 0) return error.ReadFailed;
        if (n == 0) break;
        const count: usize = @intCast(n);
        if (out.items.len + count > max_bytes) return error.FileTooBig;
        try out.appendSlice(allocator, tmp[0..count]);
    }
    return out.toOwnedSlice(allocator);
}

pub fn writeFileAll(allocator: std.mem.Allocator, path: []const u8, data: []const u8) !void {
    const path_z = try allocator.dupeSentinel(u8, path, 0);
    defer allocator.free(path_z);
    const fd = open(path_z.ptr, O_WRONLY | O_CREAT | O_TRUNC, @as(c_uint, 0o644));
    if (fd < 0) return error.OpenFailed;
    defer _ = close(fd);
    try writeAllFd(fd, data);
}

pub fn appendFileAll(allocator: std.mem.Allocator, path: []const u8, data: []const u8) !void {
    const O_APPEND: c_int = 0o2000;
    const path_z = try allocator.dupeSentinel(u8, path, 0);
    defer allocator.free(path_z);
    const fd = open(path_z.ptr, O_WRONLY | O_CREAT | O_APPEND, @as(c_uint, 0o644));
    if (fd < 0) return error.OpenFailed;
    defer _ = close(fd);
    try writeAllFd(fd, data);
}

pub fn writeAllFd(fd: c_int, data: []const u8) !void {
    var written: usize = 0;
    while (written < data.len) {
        const n = write(fd, data[written..].ptr, data.len - written);
        if (n < 0) return error.WriteFailed;
        written += @intCast(n);
    }
}

/// Copies a file using copy_file_range when supported, falling back to buffered read/write.
pub fn copyFile(allocator: std.mem.Allocator, src: []const u8, dst: []const u8) !void {
    const src_z = try allocator.dupeSentinel(u8, src, 0);
    defer allocator.free(src_z);
    const dst_z = try allocator.dupeSentinel(u8, dst, 0);
    defer allocator.free(dst_z);

    const src_fd = open(src_z.ptr, O_RDONLY);
    if (src_fd < 0) return error.FileNotFound;
    defer _ = close(src_fd);

    const st = fstatFd(src_fd) orelse return error.StatFailed;

    const dst_fd = open(dst_z.ptr, O_WRONLY | O_CREAT | O_TRUNC, @as(c_uint, 0o644));
    if (dst_fd < 0) return error.OpenFailed;
    defer _ = close(dst_fd);

    var remaining: usize = @intCast(st.size);
    var used_fallback = false;

    while (remaining > 0) {
        const n = copy_file_range(src_fd, null, dst_fd, null, remaining, 0);
        if (n > 0) {
            remaining -= @intCast(n);
        } else if (n == 0) {
            break;
        } else {
            used_fallback = true;
            break;
        }
    }

    if (used_fallback) {
        // Fallback buffered copy (reopen cleanly from start)
        _ = linux.lseek(src_fd, 0, 0);
        _ = linux.ftruncate(dst_fd, 0);
        _ = linux.lseek(dst_fd, 0, 0);
        var buf: [65536]u8 = undefined;
        while (true) {
            const r = read(src_fd, &buf, buf.len);
            if (r < 0) return error.ReadFailed;
            if (r == 0) break;
            try writeAllFd(dst_fd, buf[0..@intCast(r)]);
        }
    }
}

pub fn filesSameContent(allocator: std.mem.Allocator, a: []const u8, b: []const u8) bool {
    const sa = statPath(allocator, a, true) orelse return false;
    const sb = statPath(allocator, b, true) orelse return false;
    if (sa.size != sb.size) return false;

    const a_z = allocator.dupeSentinel(u8, a, 0) catch return false;
    defer allocator.free(a_z);
    const b_z = allocator.dupeSentinel(u8, b, 0) catch return false;
    defer allocator.free(b_z);

    const fa = open(a_z.ptr, O_RDONLY);
    if (fa < 0) return false;
    defer _ = close(fa);
    const fb = open(b_z.ptr, O_RDONLY);
    if (fb < 0) return false;
    defer _ = close(fb);

    var bufa: [8192]u8 = undefined;
    var bufb: [8192]u8 = undefined;
    while (true) {
        const na = read(fa, &bufa, bufa.len);
        const nb = read(fb, &bufb, bufb.len);
        if (na < 0 or nb < 0 or na != nb) return false;
        if (na == 0) return true;
        if (!std.mem.eql(u8, bufa[0..@intCast(na)], bufb[0..@intCast(nb)])) return false;
    }
}

pub fn copyTree(allocator: std.mem.Allocator, src: []const u8, dst: []const u8) !void {
    makedirs(allocator, dst);
    const entries = try listDirAlloc(allocator, src);
    defer freeStringSlice(allocator, entries);

    for (entries) |name| {
        const s = try std.fs.path.join(allocator, &.{ src, name });
        defer allocator.free(s);
        const d = try std.fs.path.join(allocator, &.{ dst, name });
        defer allocator.free(d);

        if (isSymlink(allocator, s)) {
            const target = try readLinkAlloc(allocator, s);
            defer allocator.free(target);
            if (fileExists(allocator, d, false)) unlinkPath(allocator, d) catch {};
            try symlinkPath(allocator, target, d);
        } else if (isDir(allocator, s)) {
            try copyTree(allocator, s, d);
        } else {
            try copyFile(allocator, s, d);
            if (statPath(allocator, s, true)) |st| {
                chmodPath(allocator, d, st.mode & 0o7777) catch {};
            }
        }
    }
}

/// rsync-like directory sync matching Proton's dir_sync(dst, src).
pub fn dirSync(allocator: std.mem.Allocator, dst: []const u8, src: []const u8) !void {
    if (!fileExists(allocator, dst, true)) {
        makedirs(allocator, dst);
    }
    const src_entries = try listDirAlloc(allocator, src);
    defer freeStringSlice(allocator, src_entries);
    const dst_entries = try listDirAlloc(allocator, dst);
    defer freeStringSlice(allocator, dst_entries);

    var src_set = std.StringHashMap(void).init(allocator);
    defer src_set.deinit();
    for (src_entries) |name| try src_set.put(name, {});

    // Delete right_only entries
    for (dst_entries) |name| {
        if (!src_set.contains(name)) {
            const d = try std.fs.path.join(allocator, &.{ dst, name });
            defer allocator.free(d);
            removeTree(allocator, d);
        }
    }

    // Copy missing or changed entries, recurse into common dirs
    for (src_entries) |name| {
        const s = try std.fs.path.join(allocator, &.{ src, name });
        defer allocator.free(s);
        const d = try std.fs.path.join(allocator, &.{ dst, name });
        defer allocator.free(d);

        const s_is_dir = !isSymlink(allocator, s) and isDir(allocator, s);
        const d_exists = fileExists(allocator, d, false);
        const d_is_dir = d_exists and !isSymlink(allocator, d) and isDir(allocator, d);

        if (s_is_dir and d_is_dir) {
            try dirSync(allocator, d, s);
        } else if (s_is_dir) {
            if (d_exists) unlinkPath(allocator, d) catch {};
            try copyTree(allocator, s, d);
        } else {
            if (d_is_dir) removeTree(allocator, d);
            if (isSymlink(allocator, s)) {
                const target = try readLinkAlloc(allocator, s);
                defer allocator.free(target);
                if (fileExists(allocator, d, false)) unlinkPath(allocator, d) catch {};
                try symlinkPath(allocator, target, d);
            } else if (!d_exists or !filesSameContent(allocator, s, d)) {
                if (fileExists(allocator, d, false)) unlinkPath(allocator, d) catch {};
                try copyFile(allocator, s, d);
                if (statPath(allocator, s, true)) |st| {
                    chmodPath(allocator, d, st.mode & 0o7777) catch {};
                }
            }
        }
    }
}

pub fn setDirCasefoldBit(allocator: std.mem.Allocator, dir_path: []const u8) void {
    const path_z = allocator.dupeSentinel(u8, dir_path, 0) catch return;
    defer allocator.free(path_z);
    const fd = open(path_z.ptr, O_RDONLY);
    if (fd < 0) return;
    defer _ = close(fd);
    var flags: u32 = 0;
    if (ioctl(fd, EXT2_IOC_GETFLAGS, &flags) >= 0) {
        flags |= EXT4_CASEFOLD_FL;
        _ = ioctl(fd, EXT2_IOC_SETFLAGS, &flags);
    }
}

pub fn getMtimeStr(allocator: std.mem.Allocator, path: []const u8) ![]u8 {
    if (statPath(allocator, path, true)) |st| {
        if (st.mtime_nsec == 0) {
            return std.fmt.allocPrint(allocator, "{d}.0", .{st.mtime_sec});
        }
        return std.fmt.allocPrint(allocator, "{d}.{d}", .{ st.mtime_sec, st.mtime_nsec });
    }
    return allocator.dupe(u8, "0");
}

pub fn getMtimeSec(allocator: std.mem.Allocator, path: []const u8) i64 {
    const st = statPath(allocator, path, true) orelse return 0;
    return st.mtime_sec;
}

/// POSIX glob matching supporting '*' and '?' (matching Python fnmatch.fnmatch semantics for DLL patterns).
pub fn fnmatch(name: []const u8, pattern: []const u8) bool {
    var ni: usize = 0;
    var pi: usize = 0;
    var star_pi: ?usize = null;
    var star_ni: usize = 0;

    while (ni < name.len) {
        if (pi < pattern.len and (pattern[pi] == '?' or pattern[pi] == name[ni])) {
            ni += 1;
            pi += 1;
        } else if (pi < pattern.len and pattern[pi] == '*') {
            star_pi = pi;
            star_ni = ni;
            pi += 1;
        } else if (star_pi) |sp| {
            pi = sp + 1;
            star_ni += 1;
            ni = star_ni;
        } else {
            return false;
        }
    }
    while (pi < pattern.len and pattern[pi] == '*') : (pi += 1) {}
    return pi == pattern.len;
}

/// Computes a relative path from `from_dir` to `to_path` (both normalized absolute paths).
pub fn relativePathAlloc(allocator: std.mem.Allocator, to_path: []const u8, from_dir: []const u8) ![]u8 {
    var from_parts: std.ArrayList([]const u8) = .empty;
    defer from_parts.deinit(allocator);
    var to_parts: std.ArrayList([]const u8) = .empty;
    defer to_parts.deinit(allocator);

    var it_from = std.mem.splitScalar(u8, from_dir, '/');
    while (it_from.next()) |p| {
        if (p.len == 0 or std.mem.eql(u8, p, ".")) continue;
        if (std.mem.eql(u8, p, "..")) {
            if (from_parts.items.len > 0) _ = from_parts.pop();
        } else {
            try from_parts.append(allocator, p);
        }
    }
    var it_to = std.mem.splitScalar(u8, to_path, '/');
    while (it_to.next()) |p| {
        if (p.len == 0 or std.mem.eql(u8, p, ".")) continue;
        if (std.mem.eql(u8, p, "..")) {
            if (to_parts.items.len > 0) _ = to_parts.pop();
        } else {
            try to_parts.append(allocator, p);
        }
    }

    var common: usize = 0;
    while (common < from_parts.items.len and common < to_parts.items.len and
        std.mem.eql(u8, from_parts.items[common], to_parts.items[common]))
    {
        common += 1;
    }

    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    var i: usize = common;
    while (i < from_parts.items.len) : (i += 1) {
        if (out.items.len > 0) try out.append(allocator, '/');
        try out.appendSlice(allocator, "..");
    }
    var j: usize = common;
    while (j < to_parts.items.len) : (j += 1) {
        if (out.items.len > 0) try out.append(allocator, '/');
        try out.appendSlice(allocator, to_parts.items[j]);
    }
    if (out.items.len == 0) try out.append(allocator, '.');
    return out.toOwnedSlice(allocator);
}

/// Normalizes a POSIX path collapsing '.' and '..' components.
pub fn normPathAlloc(allocator: std.mem.Allocator, path: []const u8) ![]u8 {
    const is_abs = path.len > 0 and path[0] == '/';
    var parts: std.ArrayList([]const u8) = .empty;
    defer parts.deinit(allocator);

    var it = std.mem.splitScalar(u8, path, '/');
    while (it.next()) |p| {
        if (p.len == 0 or std.mem.eql(u8, p, ".")) continue;
        if (std.mem.eql(u8, p, "..")) {
            if (parts.items.len > 0 and !std.mem.eql(u8, parts.items[parts.items.len - 1], "..")) {
                _ = parts.pop();
            } else if (!is_abs) {
                try parts.append(allocator, "..");
            }
        } else {
            try parts.append(allocator, p);
        }
    }

    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);
    if (is_abs) try out.append(allocator, '/');
    for (parts.items, 0..) |p, idx| {
        if (idx > 0) try out.append(allocator, '/');
        try out.appendSlice(allocator, p);
    }
    if (out.items.len == 0) try out.append(allocator, if (is_abs) '/' else '.');
    return out.toOwnedSlice(allocator);
}

test "fnmatch glob patterns" {
    try std.testing.expect(fnmatch("d3dcompiler_47.dll", "d3dcompiler_*.dll"));
    try std.testing.expect(fnmatch("xinput1_3.dll", "xinput*.dll"));
    try std.testing.expect(!fnmatch("kernel32.dll", "xinput*.dll"));
    try std.testing.expect(fnmatch("msvcr120.dll", "msvcr1*.dll"));
    try std.testing.expect(fnmatch("foo.dll", "f?o.dll"));
}

test "relativePathAlloc and normPathAlloc" {
    const allocator = std.testing.allocator;
    const rel = try relativePathAlloc(allocator, "/a/b/lib/shochu/x86_64-windows/foo.dll", "/a/b/share/default_pfx/drive_c/windows/system32");
    defer allocator.free(rel);
    try std.testing.expectEqualStrings("../../../../../lib/shochu/x86_64-windows/foo.dll", rel);

    const norm = try normPathAlloc(allocator, "/a/b/share/default_pfx/drive_c/windows/system32/../../../../../lib/shochu/x86_64-windows/foo.dll");
    defer allocator.free(norm);
    try std.testing.expectEqualStrings("/a/b/lib/shochu/x86_64-windows/foo.dll", norm);
}
