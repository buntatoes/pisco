// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes

const std = @import("std");
const fs_util = @import("fs_util.zig");

const IMAGE_DOS_SIGNATURE: u16 = 0x5A4D; // "MZ"
const IMAGE_NT_SIGNATURE: u32 = 0x00004550; // "PE\0\0"
const IMAGE_NT_OPTIONAL_HDR32_MAGIC: u16 = 0x010B;
const IMAGE_NT_OPTIONAL_HDR64_MAGIC: u16 = 0x020B;
const IMAGE_DIRECTORY_ENTRY_COM_DESCRIPTOR: usize = 14;

pub const PeSrvInfo = struct {
    timestamp: u32,
    size_of_image: u32,
    is_managed: bool,
};

const shochu_builtin_symlink_suffixes = [_][]const u8{
    "/lib/shochu/i386-unix",
    "/lib/shochu/i386-windows",
    "/lib/shochu/x86_64-unix",
    "/lib/shochu/x86_64-windows",
    "/lib/shochu/aarch64-unix",
    "/lib/shochu/aarch64-windows",
    // legacy paths
    "/lib/shochu",
    "/lib/shochu/fakedlls",
    "/lib64/shochu",
    "/lib64/shochu/fakedlls",
    "/lib64/shochu/x86_64-unix",
    "/lib64/shochu/x86_64-windows",
};

pub fn dirnameEndsWithShochuLibDir(target: []const u8) bool {
    const dir = std.fs.path.dirname(target) orelse "";
    for (shochu_builtin_symlink_suffixes) |suffix| {
        if (std.mem.endsWith(u8, dir, suffix)) return true;
    }
    return false;
}

/// Checks whether a file or symlink is a Shochu builtin/placeholder DLL.
pub fn isShochuBuiltinDll(allocator: std.mem.Allocator, path: []const u8) bool {
    if (fs_util.isSymlink(allocator, path)) {
        if (fs_util.readLinkAlloc(allocator, path)) |target| {
            defer allocator.free(target);
            if (dirnameEndsWithShochuLibDir(target)) return true;
        } else |_| {}
    }

    if (!fs_util.fileExists(allocator, path, true)) return false;

    var buf: [0x40 + 24]u8 = undefined;
    const n = fs_util.readFilePrefix(allocator, path, &buf) catch return false;
    if (n < 0x40 + 17) return false;
    const tag = buf[0x40..n];
    return std.mem.startsWith(u8, tag, "Shochu placeholder DLL") or
        std.mem.startsWith(u8, tag, "Shochu builtin DLL");
}

/// Returns 32 for PE32, 64 for PE32+, or 0 if not a valid PE image.
pub fn dllBitness(allocator: std.mem.Allocator, path: []const u8) u8 {
    if (!fs_util.fileExists(allocator, path, true)) return 0;
    var buf: [1024]u8 = undefined;
    const n = fs_util.readFilePrefix(allocator, path, &buf) catch return 0;
    return parseDllBitness(buf[0..n]);
}

pub fn parseDllBitness(bytes: []const u8) u8 {
    if (bytes.len < 0x40) return 0;
    const e_lfanew: usize = std.mem.readInt(u32, bytes[0x3c..0x40], .little);
    if (e_lfanew + 0x1a > bytes.len) return 0;
    const magic = std.mem.readInt(u16, bytes[e_lfanew + 0x18 ..][0..2], .little);
    return switch (magic) {
        IMAGE_NT_OPTIONAL_HDR32_MAGIC => 32,
        IMAGE_NT_OPTIONAL_HDR64_MAGIC => 64,
        else => 0,
    };
}

/// Parses PE header metadata needed by symstore (TimeDateStamp, SizeOfImage, COM descriptor).
/// Zero external C headers required.
pub fn parsePeSrvInfo(bytes: []const u8) ?PeSrvInfo {
    if (bytes.len < 0x40) return null;
    const dos_magic = std.mem.readInt(u16, bytes[0..2], .little);
    if (dos_magic != IMAGE_DOS_SIGNATURE) return null;

    const e_lfanew_raw = std.mem.readInt(i32, bytes[0x3c..0x40], .little);
    if (e_lfanew_raw < 0) return null;
    const nt_off: usize = @intCast(e_lfanew_raw);

    // Signature (4) + FileHeader (20) + OptionalHeader magic (2)
    if (nt_off + 26 > bytes.len) return null;
    const sig = std.mem.readInt(u32, bytes[nt_off..][0..4], .little);
    if (sig != IMAGE_NT_SIGNATURE) return null;

    // IMAGE_FILE_HEADER starts at nt_off + 4; TimeDateStamp is at +4 within FileHeader
    const timestamp = std.mem.readInt(u32, bytes[nt_off + 8 ..][0..4], .little);

    // OptionalHeader starts at nt_off + 24
    const opt_off = nt_off + 24;
    const opt_magic = std.mem.readInt(u16, bytes[opt_off..][0..2], .little);

    var size_of_image: u32 = 0;
    var num_rva_sizes: u32 = 0;
    var data_dir_off: usize = 0;

    if (opt_magic == IMAGE_NT_OPTIONAL_HDR64_MAGIC) {
        // PE32+: SizeOfImage at opt_off + 56, NumberOfRvaAndSizes at opt_off + 108, DataDirectory at opt_off + 112
        if (opt_off + 112 > bytes.len) return null;
        size_of_image = std.mem.readInt(u32, bytes[opt_off + 56 ..][0..4], .little);
        num_rva_sizes = std.mem.readInt(u32, bytes[opt_off + 108 ..][0..4], .little);
        data_dir_off = opt_off + 112;
    } else if (opt_magic == IMAGE_NT_OPTIONAL_HDR32_MAGIC) {
        // PE32: SizeOfImage at opt_off + 56, NumberOfRvaAndSizes at opt_off + 92, DataDirectory at opt_off + 96
        if (opt_off + 96 > bytes.len) return null;
        size_of_image = std.mem.readInt(u32, bytes[opt_off + 56 ..][0..4], .little);
        num_rva_sizes = std.mem.readInt(u32, bytes[opt_off + 92 ..][0..4], .little);
        data_dir_off = opt_off + 96;
    } else {
        return null;
    }

    var is_managed = false;
    if (IMAGE_DIRECTORY_ENTRY_COM_DESCRIPTOR < num_rva_sizes) {
        const com_off = data_dir_off + IMAGE_DIRECTORY_ENTRY_COM_DESCRIPTOR * 8;
        if (com_off + 8 <= bytes.len) {
            const com_size = std.mem.readInt(u32, bytes[com_off + 4 ..][0..4], .little);
            if (com_size != 0) is_managed = true;
        }
    }

    return .{
        .timestamp = timestamp,
        .size_of_image = size_of_image,
        .is_managed = is_managed,
    };
}

pub fn getPeSrvInfo(allocator: std.mem.Allocator, path: []const u8) ?PeSrvInfo {
    if (path.len > 6 and std.ascii.eqlIgnoreCase(path[path.len - 6 ..], ".debug")) {
        return null;
    }
    var buf: [1024]u8 = undefined;
    const n = fs_util.readFilePrefix(allocator, path, &buf) catch return null;
    return parsePeSrvInfo(buf[0..n]);
}

test "parsePeSrvInfo PE32+ and PE32 with COM descriptor" {
    // Construct synthetic PE32+ header
    var buf: [512]u8 = @splat(0);
    std.mem.writeInt(u16, buf[0..2], IMAGE_DOS_SIGNATURE, .little);
    std.mem.writeInt(u32, buf[0x3c..0x40], 0x80, .little);
    std.mem.writeInt(u32, buf[0x80..0x84], IMAGE_NT_SIGNATURE, .little);
    std.mem.writeInt(u32, buf[0x88..0x8c], 0x65432100, .little); // TimeDateStamp
    const opt = 0x80 + 24;
    std.mem.writeInt(u16, buf[opt..][0..2], IMAGE_NT_OPTIONAL_HDR64_MAGIC, .little);
    std.mem.writeInt(u32, buf[opt + 56 ..][0..4], 0x12000, .little); // SizeOfImage
    std.mem.writeInt(u32, buf[opt + 108 ..][0..4], 16, .little); // NumberOfRvaAndSizes

    try std.testing.expectEqual(@as(u8, 64), parseDllBitness(&buf));
    const info1 = parsePeSrvInfo(&buf).?;
    try std.testing.expectEqual(@as(u32, 0x65432100), info1.timestamp);
    try std.testing.expectEqual(@as(u32, 0x12000), info1.size_of_image);
    try std.testing.expect(!info1.is_managed);

    // Mark COM descriptor non-zero
    const com_off = opt + 112 + IMAGE_DIRECTORY_ENTRY_COM_DESCRIPTOR * 8;
    std.mem.writeInt(u32, buf[com_off + 4 ..][0..4], 72, .little);
    const info2 = parsePeSrvInfo(&buf).?;
    try std.testing.expect(info2.is_managed);
}
