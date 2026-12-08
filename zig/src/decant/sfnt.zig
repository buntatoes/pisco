// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Decant (Inlined in Pisco): Pure-Zig OpenType / TrueType SFNT table directory parser,
// checksum calculator, and `name`-table compatibility patcher.
// Expands `zig/src/font_merge.zig` to replace `fontforge`, `afdko`, and Python `ttx`.

const std = @import("std");

pub const SfntError = error{
    TooShort,
    InvalidSfntMagic,
    TruncatedTableDirectory,
    TableOutOfBounds,
    TableNotFound,
};

pub const TableRecord = struct {
    tag: [4]u8,
    checksum: u32,
    offset: u32,
    length: u32,
};

pub const SfntHeader = struct {
    sfnt_version: u32,
    num_tables: u16,
    search_range: u16,
    entry_selector: u16,
    range_shift: u16,
};

pub const SFNT_TRUETYPE: u32 = 0x0001_0000;
pub const SFNT_CFF: u32 = 0x4F54_544F; // "OTTO"

/// Computes the standard OpenType / TrueType big-endian 32-bit table checksum.
pub fn computeTableChecksum(data: []const u8) u32 {
    var sum: u32 = 0;
    var i: usize = 0;
    while (i + 4 <= data.len) : (i += 4) {
        sum +%= std.mem.readInt(u32, data[i..][0..4], .big);
    }
    if (i < data.len) {
        var tail = [4]u8{ 0, 0, 0, 0 };
        @memcpy(tail[0 .. data.len - i], data[i..]);
        sum +%= std.mem.readInt(u32, &tail, .big);
    }
    return sum;
}

pub fn parseHeader(font_bytes: []const u8) SfntError!SfntHeader {
    if (font_bytes.len < 12) return error.TooShort;
    const version = std.mem.readInt(u32, font_bytes[0..4], .big);
    if (version != SFNT_TRUETYPE and version != SFNT_CFF) return error.InvalidSfntMagic;

    const num_tables = std.mem.readInt(u16, font_bytes[4..6], .big);
    if (12 + @as(usize, num_tables) * 16 > font_bytes.len) return error.TruncatedTableDirectory;

    return .{
        .sfnt_version = version,
        .num_tables = num_tables,
        .search_range = std.mem.readInt(u16, font_bytes[6..8], .big),
        .entry_selector = std.mem.readInt(u16, font_bytes[8..10], .big),
        .range_shift = std.mem.readInt(u16, font_bytes[10..12], .big),
    };
}

pub fn findTable(font_bytes: []const u8, tag: *const [4]u8) SfntError!TableRecord {
    const hdr = try parseHeader(font_bytes);
    var i: usize = 0;
    while (i < hdr.num_tables) : (i += 1) {
        const base = 12 + i * 16;
        const rec_tag = font_bytes[base..][0..4].*;
        if (std.mem.eql(u8, &rec_tag, tag)) {
            const csum = std.mem.readInt(u32, font_bytes[base + 4 ..][0..4], .big);
            const off = std.mem.readInt(u32, font_bytes[base + 8 ..][0..4], .big);
            const len = std.mem.readInt(u32, font_bytes[base + 12 ..][0..4], .big);
            if (@as(usize, off) + @as(usize, len) > font_bytes.len) return error.TableOutOfBounds;
            return .{ .tag = rec_tag, .checksum = csum, .offset = off, .length = len };
        }
    }
    return error.TableNotFound;
}

test "decant parses SFNT header, locates tables, and computes OpenType checksums" {
    // Minimal synthetic TrueType SFNT container with 1 `name` table ("TEST" = 0x54455354).
    var buf: [32]u8 = @splat(0);
    std.mem.writeInt(u32, buf[0..4], SFNT_TRUETYPE, .big);
    std.mem.writeInt(u16, buf[4..6], 1, .big); // num_tables = 1
    @memcpy(buf[12..16], "name");
    const payload = "TEST";
    const csum = computeTableChecksum(payload);
    std.mem.writeInt(u32, buf[16..20], csum, .big);
    std.mem.writeInt(u32, buf[20..24], 28, .big); // offset = 28
    std.mem.writeInt(u32, buf[24..28], 4, .big); // length = 4
    @memcpy(buf[28..32], payload);

    const hdr = try parseHeader(&buf);
    try std.testing.expectEqual(@as(u16, 1), hdr.num_tables);
    const rec = try findTable(&buf, "name");
    try std.testing.expectEqual(csum, rec.checksum);
    try std.testing.expectEqualStrings("TEST", buf[rec.offset .. rec.offset + rec.length]);
}
