// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Pure-Zig TrueType (SFNT) font subsetter, multi-font merger, and name-table renamer.
// Replaces fonts/scripts/merge.py with zero Python or fontTools dependencies.

const std = @import("std");
const common = @import("common");
const fs_util = common.fs_util;

extern "c" fn fprintf(stream: *anyopaque, fmt: [*:0]const u8, ...) c_int;
extern "c" var stderr: *anyopaque;

fn printErr(comptime fmt: []const u8, args: anytype) void {
    var buf: [1024]u8 = undefined;
    const s = std.fmt.bufPrintSentinel(&buf, fmt, args, 0) catch return;
    _ = fprintf(stderr, "%s", s.ptr);
}

fn readU16BE(data: []const u8, off: usize) u16 {
    return std.mem.readInt(u16, data[off..][0..2], .big);
}

fn readI16BE(data: []const u8, off: usize) i16 {
    return std.mem.readInt(i16, data[off..][0..2], .big);
}

fn readU32BE(data: []const u8, off: usize) u32 {
    return std.mem.readInt(u32, data[off..][0..4], .big);
}

fn appendU16BE(allocator: std.mem.Allocator, out: *std.ArrayList(u8), v: u16) !void {
    var b: [2]u8 = undefined;
    std.mem.writeInt(u16, &b, v, .big);
    try out.appendSlice(allocator, &b);
}

fn appendI16BE(allocator: std.mem.Allocator, out: *std.ArrayList(u8), v: i16) !void {
    var b: [2]u8 = undefined;
    std.mem.writeInt(i16, &b, v, .big);
    try out.appendSlice(allocator, &b);
}

fn appendU32BE(allocator: std.mem.Allocator, out: *std.ArrayList(u8), v: u32) !void {
    var b: [4]u8 = undefined;
    std.mem.writeInt(u32, &b, v, .big);
    try out.appendSlice(allocator, &b);
}

const TableSlice = struct {
    tag: [4]u8,
    data: []const u8,
};

const TtfFont = struct {
    raw: []u8,
    head: []const u8,
    hhea: []const u8,
    maxp: []const u8,
    hmtx: []const u8,
    loca: []const u8,
    glyf: []const u8,
    cmap: []const u8,
    os2: []const u8,
    post: ?[]const u8,
    num_glyphs: u16,
    num_h_metrics: u16,
    loca_format: i16,
    codepoint_to_gid: std.AutoHashMap(u32, u16),

    fn load(allocator: std.mem.Allocator, path: []const u8) !TtfFont {
        const raw = try fs_util.readFileAlloc(allocator, path, 64 * 1024 * 1024);
        errdefer allocator.free(raw);
        return parseBytes(allocator, raw);
    }

    fn parseBytes(allocator: std.mem.Allocator, raw: []u8) !TtfFont {
        if (raw.len < 12) return error.InvalidFont;
        const num_tables = readU16BE(raw, 4);
        if (raw.len < 12 + @as(usize, num_tables) * 16) return error.InvalidFont;

        var head_s: ?[]const u8 = null;
        var hhea_s: ?[]const u8 = null;
        var maxp_s: ?[]const u8 = null;
        var hmtx_s: ?[]const u8 = null;
        var loca_s: ?[]const u8 = null;
        var glyf_s: ?[]const u8 = null;
        var cmap_s: ?[]const u8 = null;
        var os2_s: ?[]const u8 = null;
        var post_s: ?[]const u8 = null;

        for (0..num_tables) |i| {
            const rec = 12 + i * 16;
            const tag = raw[rec..][0..4];
            const off: usize = readU32BE(raw, rec + 8);
            const len: usize = readU32BE(raw, rec + 12);
            if (off + len > raw.len) return error.InvalidFont;
            const slice = raw[off .. off + len];

            if (std.mem.eql(u8, tag, "head")) head_s = slice else if (std.mem.eql(u8, tag, "hhea")) hhea_s = slice else if (std.mem.eql(u8, tag, "maxp")) maxp_s = slice else if (std.mem.eql(u8, tag, "hmtx")) hmtx_s = slice else if (std.mem.eql(u8, tag, "loca")) loca_s = slice else if (std.mem.eql(u8, tag, "glyf")) glyf_s = slice else if (std.mem.eql(u8, tag, "cmap")) cmap_s = slice else if (std.mem.eql(u8, tag, "OS/2")) os2_s = slice else if (std.mem.eql(u8, tag, "post")) post_s = slice;
        }

        const head = head_s orelse return error.MissingHeadTable;
        const hhea = hhea_s orelse return error.MissingHheaTable;
        const maxp = maxp_s orelse return error.MissingMaxpTable;
        const hmtx = hmtx_s orelse return error.MissingHmtxTable;
        const loca = loca_s orelse return error.MissingLocaTable;
        const glyf = glyf_s orelse return error.MissingGlyfTable;
        const cmap = cmap_s orelse return error.MissingCmapTable;
        const os2 = os2_s orelse return error.MissingOs2Table;

        if (head.len < 54 or hhea.len < 36 or maxp.len < 6) return error.InvalidFont;

        var font = TtfFont{
            .raw = raw,
            .head = head,
            .hhea = hhea,
            .maxp = maxp,
            .hmtx = hmtx,
            .loca = loca,
            .glyf = glyf,
            .cmap = cmap,
            .os2 = os2,
            .post = post_s,
            .num_glyphs = readU16BE(maxp, 4),
            .num_h_metrics = readU16BE(hhea, 34),
            .loca_format = readI16BE(head, 50),
            .codepoint_to_gid = std.AutoHashMap(u32, u16).init(allocator),
        };
        try font.parseCmap();
        return font;
    }

    fn deinit(self: *TtfFont, allocator: std.mem.Allocator) void {
        self.codepoint_to_gid.deinit();
        allocator.free(self.raw);
    }

    fn parseCmap(self: *TtfFont) !void {
        if (self.cmap.len < 4) return;
        const num_sub = readU16BE(self.cmap, 2);
        var fmt12_off: ?usize = null;
        var fmt4_off: ?usize = null;

        for (0..num_sub) |i| {
            const rec = 4 + i * 8;
            if (rec + 8 > self.cmap.len) break;
            const plat = readU16BE(self.cmap, rec);
            const enc = readU16BE(self.cmap, rec + 2);
            const sub_off: usize = readU32BE(self.cmap, rec + 4);
            if (sub_off + 2 > self.cmap.len) continue;
            const fmt = readU16BE(self.cmap, sub_off);

            if (fmt == 12 and ((plat == 3 and enc == 10) or (plat == 0 and enc == 4) or fmt12_off == null)) {
                fmt12_off = sub_off;
            } else if (fmt == 4 and ((plat == 3 and enc == 1) or (plat == 0 and enc == 3) or fmt4_off == null)) {
                fmt4_off = sub_off;
            }
        }

        if (fmt12_off) |off| {
            if (off + 16 <= self.cmap.len) {
                const n_groups = readU32BE(self.cmap, off + 12);
                for (0..n_groups) |g| {
                    const g_off = off + 16 + g * 12;
                    if (g_off + 12 > self.cmap.len) break;
                    const start_cp = readU32BE(self.cmap, g_off);
                    const end_cp = readU32BE(self.cmap, g_off + 4);
                    const start_gid = readU32BE(self.cmap, g_off + 8);
                    var cp = start_cp;
                    while (cp <= end_cp) : (cp += 1) {
                        const gid = start_gid + (cp - start_cp);
                        if (gid > 0 and gid < self.num_glyphs) {
                            try self.codepoint_to_gid.put(cp, @intCast(gid));
                        }
                        if (cp == 0x10FFFF) break;
                    }
                }
                return;
            }
        }

        if (fmt4_off) |off| {
            if (off + 14 > self.cmap.len) return;
            const seg_count_x2 = readU16BE(self.cmap, off + 6);
            const seg_count: usize = seg_count_x2 / 2;
            const end_off = off + 14;
            const start_off = end_off + seg_count_x2 + 2;
            const delta_off = start_off + seg_count_x2;
            const range_off = delta_off + seg_count_x2;
            if (range_off + seg_count_x2 > self.cmap.len) return;

            for (0..seg_count) |s| {
                const end_c = readU16BE(self.cmap, end_off + s * 2);
                const start_c = readU16BE(self.cmap, start_off + s * 2);
                const id_delta = readI16BE(self.cmap, delta_off + s * 2);
                const id_ro_pos = range_off + s * 2;
                const id_ro = readU16BE(self.cmap, id_ro_pos);
                if (start_c == 0xFFFF and end_c == 0xFFFF) break;

                var cp: u32 = start_c;
                while (cp <= end_c) : (cp += 1) {
                    var gid: u16 = 0;
                    if (id_ro == 0) {
                        gid = @intCast(@as(u16, @truncate(cp)) +% @as(u16, @bitCast(id_delta)));
                    } else {
                        const glyph_idx_pos = id_ro_pos + id_ro + (cp - start_c) * 2;
                        if (glyph_idx_pos + 2 <= self.cmap.len) {
                            const raw_gid = readU16BE(self.cmap, glyph_idx_pos);
                            if (raw_gid != 0) {
                                gid = raw_gid +% @as(u16, @bitCast(id_delta));
                            }
                        }
                    }
                    if (gid > 0 and gid < self.num_glyphs) {
                        try self.codepoint_to_gid.put(cp, gid);
                    }
                }
            }
        }
    }

    fn getGlyphBytes(self: *const TtfFont, gid: u16) []const u8 {
        if (gid >= self.num_glyphs) return &.{};
        var start: usize = 0;
        var end: usize = 0;
        if (self.loca_format == 0) {
            const p = @as(usize, gid) * 2;
            if (p + 4 > self.loca.len) return &.{};
            start = @as(usize, readU16BE(self.loca, p)) * 2;
            end = @as(usize, readU16BE(self.loca, p + 2)) * 2;
        } else {
            const p = @as(usize, gid) * 4;
            if (p + 8 > self.loca.len) return &.{};
            start = readU32BE(self.loca, p);
            end = readU32BE(self.loca, p + 4);
        }
        if (start >= end or end > self.glyf.len) return &.{};
        return self.glyf[start..end];
    }

    fn getHMetric(self: *const TtfFont, gid: u16) struct { advance: u16, lsb: i16 } {
        if (self.num_h_metrics == 0) return .{ .advance = 0, .lsb = 0 };
        if (gid < self.num_h_metrics) {
            const off = @as(usize, gid) * 4;
            if (off + 4 <= self.hmtx.len) {
                return .{
                    .advance = readU16BE(self.hmtx, off),
                    .lsb = readI16BE(self.hmtx, off + 2),
                };
            }
        } else {
            const last_adv_off = (@as(usize, self.num_h_metrics) - 1) * 4;
            const adv = if (last_adv_off + 2 <= self.hmtx.len) readU16BE(self.hmtx, last_adv_off) else 0;
            const lsb_off = @as(usize, self.num_h_metrics) * 4 + (@as(usize, gid - self.num_h_metrics)) * 2;
            const lsb = if (lsb_off + 2 <= self.hmtx.len) readI16BE(self.hmtx, lsb_off) else 0;
            return .{ .advance = adv, .lsb = lsb };
        }
        return .{ .advance = 0, .lsb = 0 };
    }
};

const GlyphKey = struct {
    font_idx: u16,
    old_gid: u16,
};

const MergedGlyph = struct {
    font_idx: u16,
    old_gid: u16,
    glyf_bytes: []u8,
    advance: u16,
    lsb: i16,
};

const Merger = struct {
    allocator: std.mem.Allocator,
    fonts: []TtfFont,
    gid_map: std.AutoHashMap(GlyphKey, u16),
    glyphs: std.ArrayList(MergedGlyph),
    codepoint_map: std.AutoHashMap(u32, u16),

    fn init(allocator: std.mem.Allocator, fonts: []TtfFont) Merger {
        return .{
            .allocator = allocator,
            .fonts = fonts,
            .gid_map = std.AutoHashMap(GlyphKey, u16).init(allocator),
            .glyphs = .empty,
            .codepoint_map = std.AutoHashMap(u32, u16).init(allocator),
        };
    }

    fn deinit(self: *Merger) void {
        for (self.glyphs.items) |g| self.allocator.free(g.glyf_bytes);
        self.glyphs.deinit(self.allocator);
        self.gid_map.deinit();
        self.codepoint_map.deinit();
    }

    fn addGlyphRecursive(self: *Merger, font_idx: u16, old_gid: u16) !u16 {
        const key = GlyphKey{ .font_idx = font_idx, .old_gid = old_gid };
        if (self.gid_map.get(key)) |existing| return existing;
        if (self.glyphs.items.len >= 65535) return error.TooManyGlyphs;

        const new_gid: u16 = @intCast(self.glyphs.items.len);
        try self.gid_map.put(key, new_gid);

        const src_font = &self.fonts[font_idx];
        const orig_bytes = src_font.getGlyphBytes(old_gid);
        const hm = src_font.getHMetric(old_gid);
        const copied = try self.allocator.dupe(u8, orig_bytes);

        // Reserve slot immediately to handle any nested references safely
        try self.glyphs.append(self.allocator, .{
            .font_idx = font_idx,
            .old_gid = old_gid,
            .glyf_bytes = copied,
            .advance = hm.advance,
            .lsb = hm.lsb,
        });

        // If composite glyph (numberOfContours < 0), recursively include and remap component GIDs
        if (copied.len >= 10 and readI16BE(copied, 0) < 0) {
            var pos: usize = 10;
            while (pos + 4 <= copied.len) {
                const flags = readU16BE(copied, pos);
                const comp_old_gid = readU16BE(copied, pos + 2);
                const comp_new_gid = try self.addGlyphRecursive(font_idx, comp_old_gid);
                std.mem.writeInt(u16, copied[pos + 2 ..][0..2], comp_new_gid, .big);
                pos += 4;

                // Skip arguments
                if ((flags & 0x0001) != 0) pos += 4 else pos += 2;
                // Skip optional transform matrix
                if ((flags & 0x0008) != 0) {
                    pos += 2;
                } else if ((flags & 0x0040) != 0) {
                    pos += 4;
                } else if ((flags & 0x0080) != 0) {
                    pos += 8;
                }
                if ((flags & 0x0020) == 0) break; // MORE_COMPONENTS not set
            }
        }

        return new_gid;
    }
};

pub fn parseUnicodeRanges(allocator: std.mem.Allocator, content: []const u8) ![]u32 {
    var list: std.ArrayList(u32) = .empty;
    errdefer list.deinit(allocator);

    var lines = std.mem.splitScalar(u8, content, '\n');
    while (lines.next()) |raw_line| {
        const no_comment = std.mem.sliceTo(raw_line, '#');
        // Normalize separators to space (matching merge.py's regex)
        var cleaned = try allocator.dupe(u8, no_comment);
        defer allocator.free(cleaned);
        var i: usize = 0;
        while (i < cleaned.len) : (i += 1) {
            if (cleaned[i] == '0' and i + 1 < cleaned.len and (cleaned[i + 1] == 'x' or cleaned[i + 1] == 'X')) {
                cleaned[i] = ' ';
                cleaned[i + 1] = ' ';
                i += 1;
                continue;
            }
            switch (cleaned[i]) {
                '<', '+', '>', ',', ';', '&', '\\', 'x', 'X', 'u', 'U', '\r', '\t' => cleaned[i] = ' ',
                else => {},
            }
        }

        var toks = std.mem.tokenizeScalar(u8, cleaned, ' ');
        while (toks.next()) |tok| {
            if (std.mem.indexOfScalar(u8, tok, '-')) |dash| {
                const start_cp = std.fmt.parseInt(u32, tok[0..dash], 16) catch continue;
                const end_cp = std.fmt.parseInt(u32, tok[dash + 1 ..], 16) catch continue;
                var cp = start_cp;
                while (cp <= end_cp and cp <= 0x10FFFF) : (cp += 1) {
                    try list.append(allocator, cp);
                }
            } else {
                const cp = std.fmt.parseInt(u32, tok, 16) catch continue;
                if (cp <= 0x10FFFF) try list.append(allocator, cp);
            }
        }
    }
    return list.toOwnedSlice(allocator);
}

const CpGid = struct { cp: u32, gid: u16 };

fn lessThanCpGid(_: void, a: CpGid, b: CpGid) bool {
    return a.cp < b.cp;
}

fn buildCmapTable(allocator: std.mem.Allocator, cp_map: *const std.AutoHashMap(u32, u16)) ![]u8 {
    var pairs: std.ArrayList(CpGid) = .empty;
    defer pairs.deinit(allocator);
    var it = cp_map.iterator();
    while (it.next()) |e| {
        try pairs.append(allocator, .{ .cp = e.key_ptr.*, .gid = e.value_ptr.* });
    }
    std.mem.sort(CpGid, pairs.items, {}, lessThanCpGid);

    // Build Format 4 (BMP only: <= 0xFFFF)
    const Seg = struct { start: u16, end: u16, delta: i16 };
    var segs: std.ArrayList(Seg) = .empty;
    defer segs.deinit(allocator);

    for (pairs.items) |p| {
        if (p.cp > 0xFFFF) break;
        const cp16: u16 = @intCast(p.cp);
        const delta: i16 = @bitCast(p.gid -% cp16);
        if (segs.items.len > 0) {
            const last = &segs.items[segs.items.len - 1];
            if (cp16 == last.end + 1 and delta == last.delta) {
                last.end = cp16;
                continue;
            }
        }
        try segs.append(allocator, .{ .start = cp16, .end = cp16, .delta = delta });
    }
    try segs.append(allocator, .{ .start = 0xFFFF, .end = 0xFFFF, .delta = 1 });

    var fmt4: std.ArrayList(u8) = .empty;
    defer fmt4.deinit(allocator);
    const seg_count: u16 = @intCast(segs.items.len);
    const seg_count_x2: u16 = seg_count * 2;
    var pow2: u16 = 1;
    var entry_sel: u16 = 0;
    while (pow2 * 2 <= seg_count) {
        pow2 *= 2;
        entry_sel += 1;
    }
    const search_range: u16 = pow2 * 2;
    const range_shift: u16 = seg_count_x2 - search_range;
    const fmt4_len: u16 = @intCast(16 + segs.items.len * 8);

    try appendU16BE(allocator, &fmt4, 4); // format
    try appendU16BE(allocator, &fmt4, fmt4_len);
    try appendU16BE(allocator, &fmt4, 0); // language
    try appendU16BE(allocator, &fmt4, seg_count_x2);
    try appendU16BE(allocator, &fmt4, search_range);
    try appendU16BE(allocator, &fmt4, entry_sel);
    try appendU16BE(allocator, &fmt4, range_shift);
    for (segs.items) |s| try appendU16BE(allocator, &fmt4, s.end);
    try appendU16BE(allocator, &fmt4, 0); // reservedPad
    for (segs.items) |s| try appendU16BE(allocator, &fmt4, s.start);
    for (segs.items) |s| try appendI16BE(allocator, &fmt4, s.delta);
    for (segs.items) |_| try appendU16BE(allocator, &fmt4, 0); // idRangeOffset

    // Build Format 12 (Full Unicode)
    const Group = struct { start: u32, end: u32, start_gid: u32 };
    var groups: std.ArrayList(Group) = .empty;
    defer groups.deinit(allocator);

    for (pairs.items) |p| {
        if (groups.items.len > 0) {
            const last = &groups.items[groups.items.len - 1];
            const expected_gid = last.start_gid + (p.cp - last.start);
            if (p.cp == last.end + 1 and p.gid == expected_gid) {
                last.end = p.cp;
                continue;
            }
        }
        try groups.append(allocator, .{ .start = p.cp, .end = p.cp, .start_gid = p.gid });
    }

    var fmt12: std.ArrayList(u8) = .empty;
    defer fmt12.deinit(allocator);
    const fmt12_len: u32 = @intCast(16 + groups.items.len * 12);
    try appendU16BE(allocator, &fmt12, 12); // format
    try appendU16BE(allocator, &fmt12, 0); // reserved
    try appendU32BE(allocator, &fmt12, fmt12_len);
    try appendU32BE(allocator, &fmt12, 0); // language
    try appendU32BE(allocator, &fmt12, @intCast(groups.items.len));
    for (groups.items) |g| {
        try appendU32BE(allocator, &fmt12, g.start);
        try appendU32BE(allocator, &fmt12, g.end);
        try appendU32BE(allocator, &fmt12, g.start_gid);
    }

    // Header: 4 encoding records (Unicode BMP, Unicode Full, Windows BMP, Windows Full)
    var cmap: std.ArrayList(u8) = .empty;
    errdefer cmap.deinit(allocator);
    const header_len: u32 = 4 + 4 * 8;
    const fmt4_off: u32 = header_len;
    const fmt12_off: u32 = header_len + @as(u32, @intCast(fmt4.items.len));

    try appendU16BE(allocator, &cmap, 0); // version
    try appendU16BE(allocator, &cmap, 4); // numTables
    // (0, 3) -> fmt4
    try appendU16BE(allocator, &cmap, 0);
    try appendU16BE(allocator, &cmap, 3);
    try appendU32BE(allocator, &cmap, fmt4_off);
    // (0, 4) -> fmt12
    try appendU16BE(allocator, &cmap, 0);
    try appendU16BE(allocator, &cmap, 4);
    try appendU32BE(allocator, &cmap, fmt12_off);
    // (3, 1) -> fmt4
    try appendU16BE(allocator, &cmap, 3);
    try appendU16BE(allocator, &cmap, 1);
    try appendU32BE(allocator, &cmap, fmt4_off);
    // (3, 10) -> fmt12
    try appendU16BE(allocator, &cmap, 3);
    try appendU16BE(allocator, &cmap, 10);
    try appendU32BE(allocator, &cmap, fmt12_off);

    try cmap.appendSlice(allocator, fmt4.items);
    try cmap.appendSlice(allocator, fmt12.items);
    return cmap.toOwnedSlice(allocator);
}

fn encodeUtf16BE(allocator: std.mem.Allocator, ascii_str: []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);
    for (ascii_str) |b| {
        try appendU16BE(allocator, &out, b);
    }
    return out.toOwnedSlice(allocator);
}

fn buildNameTable(allocator: std.mem.Allocator, ps_name: []const u8, font_name: []const u8, weight: []const u8) ![]u8 {
    var weight_nospace: std.ArrayList(u8) = .empty;
    defer weight_nospace.deinit(allocator);
    for (weight) |c| {
        if (c != ' ') try weight_nospace.append(allocator, c);
    }

    const full_name = try std.fmt.allocPrint(allocator, "{s} {s}", .{ font_name, weight });
    defer allocator.free(full_name);
    const ps_full = try std.fmt.allocPrint(allocator, "{s}-{s}", .{ ps_name, weight_nospace.items });
    defer allocator.free(ps_full);

    const NameEntry = struct { id: u16, str: []const u8 };
    const entries = [_]NameEntry{
        .{ .id = 1, .str = font_name },
        .{ .id = 2, .str = weight },
        .{ .id = 3, .str = ps_full },
        .{ .id = 4, .str = full_name },
        .{ .id = 5, .str = "Version 1.000" },
        .{ .id = 6, .str = ps_full },
    };

    const Record = struct { plat: u16, enc: u16, lang: u16, id: u16, bytes: []u8 };
    var recs: std.ArrayList(Record) = .empty;
    defer {
        for (recs.items) |r| allocator.free(r.bytes);
        recs.deinit(allocator);
    }

    // Platform 1 (Macintosh Roman) — sorted before Platform 3 per OpenType spec
    for (entries) |e| {
        try recs.append(allocator, .{ .plat = 1, .enc = 0, .lang = 0, .id = e.id, .bytes = try allocator.dupe(u8, e.str) });
    }
    // Platform 3 (Windows Unicode BMP, en-US 0x0409)
    for (entries) |e| {
        try recs.append(allocator, .{ .plat = 3, .enc = 1, .lang = 0x0409, .id = e.id, .bytes = try encodeUtf16BE(allocator, e.str) });
    }

    var table: std.ArrayList(u8) = .empty;
    errdefer table.deinit(allocator);
    const string_offset: u16 = @intCast(6 + recs.items.len * 12);

    try appendU16BE(allocator, &table, 0); // format 0
    try appendU16BE(allocator, &table, @intCast(recs.items.len));
    try appendU16BE(allocator, &table, string_offset);

    var cur_off: u16 = 0;
    for (recs.items) |r| {
        try appendU16BE(allocator, &table, r.plat);
        try appendU16BE(allocator, &table, r.enc);
        try appendU16BE(allocator, &table, r.lang);
        try appendU16BE(allocator, &table, r.id);
        try appendU16BE(allocator, &table, @intCast(r.bytes.len));
        try appendU16BE(allocator, &table, cur_off);
        cur_off += @intCast(r.bytes.len);
    }
    for (recs.items) |r| {
        try table.appendSlice(allocator, r.bytes);
    }
    return table.toOwnedSlice(allocator);
}

fn calcTableChecksum(data: []const u8) u32 {
    var sum: u32 = 0;
    var i: usize = 0;
    while (i < data.len) : (i += 4) {
        var chunk: [4]u8 = .{ 0, 0, 0, 0 };
        const avail = @min(4, data.len - i);
        @memcpy(chunk[0..avail], data[i .. i + avail]);
        sum +%= std.mem.readInt(u32, &chunk, .big);
    }
    return sum;
}

const OutTable = struct {
    tag: [4]u8,
    data: []u8,
};

fn lessThanOutTable(_: void, a: OutTable, b: OutTable) bool {
    return std.mem.order(u8, &a.tag, &b.tag) == .lt;
}

fn assembleSfnt(allocator: std.mem.Allocator, tables: []OutTable) ![]u8 {
    std.mem.sort(OutTable, tables, {}, lessThanOutTable);

    const n: u16 = @intCast(tables.len);
    var pow2: u16 = 1;
    var entry_sel: u16 = 0;
    while (pow2 * 2 <= n) {
        pow2 *= 2;
        entry_sel += 1;
    }
    const search_range: u16 = pow2 * 16;
    const range_shift: u16 = n * 16 - search_range;

    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    try appendU32BE(allocator, &out, 0x00010000); // TrueType sfntVersion
    try appendU16BE(allocator, &out, n);
    try appendU16BE(allocator, &out, search_range);
    try appendU16BE(allocator, &out, entry_sel);
    try appendU16BE(allocator, &out, range_shift);

    var cur_off: u32 = @intCast(12 + tables.len * 16);
    var head_file_off: ?usize = null;

    for (tables) |t| {
        if (std.mem.eql(u8, &t.tag, "head")) {
            // Zero checkSumAdjustment before computing checksum
            std.mem.writeInt(u32, t.data[8..12], 0, .big);
            head_file_off = cur_off;
        }
        const csum = calcTableChecksum(t.data);
        try out.appendSlice(allocator, &t.tag);
        try appendU32BE(allocator, &out, csum);
        try appendU32BE(allocator, &out, cur_off);
        try appendU32BE(allocator, &out, @intCast(t.data.len));
        const padded_len: u32 = @intCast((t.data.len + 3) & ~@as(usize, 3));
        cur_off += padded_len;
    }

    for (tables) |t| {
        try out.appendSlice(allocator, t.data);
        const pad = (4 - (t.data.len % 4)) % 4;
        for (0..pad) |_| try out.append(allocator, 0);
    }

    if (head_file_off) |hoff| {
        const whole_sum = calcTableChecksum(out.items);
        const adj = @as(u32, 0xB1B0AFBA) -% whole_sum;
        std.mem.writeInt(u32, out.items[hoff + 8 ..][0..4], adj, .big);
    }

    return out.toOwnedSlice(allocator);
}

pub fn mergeFonts(
    allocator: std.mem.Allocator,
    input_paths: []const []const u8,
    ps_name: []const u8,
    font_name: []const u8,
    weight: []const u8,
    ranges_path: []const u8,
    output_path: []const u8,
) !void {
    if (input_paths.len == 0) return error.NoInputFonts;

    var fonts = try allocator.alloc(TtfFont, input_paths.len);
    var loaded: usize = 0;
    defer {
        for (0..loaded) |i| fonts[i].deinit(allocator);
        allocator.free(fonts);
    }
    for (input_paths, 0..) |p, idx| {
        fonts[idx] = try TtfFont.load(allocator, p);
        loaded += 1;
    }

    const ranges_raw = try fs_util.readFileAlloc(allocator, ranges_path, 4 * 1024 * 1024);
    defer allocator.free(ranges_raw);
    const requested_cps = try parseUnicodeRanges(allocator, ranges_raw);
    defer allocator.free(requested_cps);

    var merger = Merger.init(allocator, fonts);
    defer merger.deinit();

    // Glyph 0 is always .notdef from base font
    _ = try merger.addGlyphRecursive(0, 0);

    if (requested_cps.len > 0) {
        for (requested_cps) |cp| {
            if (merger.codepoint_map.contains(cp)) continue;
            for (fonts, 0..) |*f, fi| {
                if (f.codepoint_to_gid.get(cp)) |old_gid| {
                    const new_gid = try merger.addGlyphRecursive(@intCast(fi), old_gid);
                    try merger.codepoint_map.put(cp, new_gid);
                    break;
                }
            }
        }
    } else {
        for (fonts, 0..) |*f, fi| {
            var it = f.codepoint_to_gid.iterator();
            while (it.next()) |e| {
                if (merger.codepoint_map.contains(e.key_ptr.*)) continue;
                const new_gid = try merger.addGlyphRecursive(@intCast(fi), e.value_ptr.*);
                try merger.codepoint_map.put(e.key_ptr.*, new_gid);
            }
        }
    }

    const base = &fonts[0];
    const num_glyphs: u16 = @intCast(merger.glyphs.items.len);

    // Build glyf, loca (format 1: 32-bit), hmtx, and recompute bounding boxes / metrics
    var glyf_out: std.ArrayList(u8) = .empty;
    var loca_out: std.ArrayList(u8) = .empty;
    var hmtx_out: std.ArrayList(u8) = .empty;

    var global_xmin: i16 = 32767;
    var global_ymin: i16 = 32767;
    var global_xmax: i16 = -32768;
    var global_ymax: i16 = -32768;
    var max_adv: u16 = 0;
    var min_lsb: i16 = 32767;
    var min_rsb: i16 = 32767;
    var max_extent: i16 = -32768;

    for (merger.glyphs.items) |g| {
        try appendU32BE(allocator, &loca_out, @intCast(glyf_out.items.len));
        try glyf_out.appendSlice(allocator, g.glyf_bytes);
        const pad = (4 - (g.glyf_bytes.len % 4)) % 4;
        for (0..pad) |_| try glyf_out.append(allocator, 0);

        try appendU16BE(allocator, &hmtx_out, g.advance);
        try appendI16BE(allocator, &hmtx_out, g.lsb);

        if (g.advance > max_adv) max_adv = g.advance;
        if (g.glyf_bytes.len >= 10) {
            const xmin = readI16BE(g.glyf_bytes, 2);
            const ymin = readI16BE(g.glyf_bytes, 4);
            const xmax = readI16BE(g.glyf_bytes, 6);
            const ymax = readI16BE(g.glyf_bytes, 8);
            if (xmin < global_xmin) global_xmin = xmin;
            if (ymin < global_ymin) global_ymin = ymin;
            if (xmax > global_xmax) global_xmax = xmax;
            if (ymax > global_ymax) global_ymax = ymax;
            if (g.lsb < min_lsb) min_lsb = g.lsb;
            const rsb_i32: i32 = @as(i32, g.advance) - (@as(i32, g.lsb) + (@as(i32, xmax) - @as(i32, xmin)));
            const rsb: i16 = @intCast(std.math.clamp(rsb_i32, -32768, 32767));
            if (rsb < min_rsb) min_rsb = rsb;
            const ext_i32: i32 = @as(i32, g.lsb) + (@as(i32, xmax) - @as(i32, xmin));
            const ext: i16 = @intCast(std.math.clamp(ext_i32, -32768, 32767));
            if (ext > max_extent) max_extent = ext;
        }
    }
    try appendU32BE(allocator, &loca_out, @intCast(glyf_out.items.len));
    if (glyf_out.items.len == 0) try glyf_out.appendSlice(allocator, &.{ 0, 0, 0, 0 });
    if (global_xmin > global_xmax) {
        global_xmin = 0;
        global_ymin = 0;
        global_xmax = 0;
        global_ymax = 0;
        min_lsb = 0;
        min_rsb = 0;
        max_extent = 0;
    }

    // head (preserving base font flags/upem, setting loca format = 1)
    const head_out = try allocator.dupe(u8, base.head);
    std.mem.writeInt(i16, head_out[36..38], global_xmin, .big);
    std.mem.writeInt(i16, head_out[38..40], global_ymin, .big);
    std.mem.writeInt(i16, head_out[40..42], global_xmax, .big);
    std.mem.writeInt(i16, head_out[42..44], global_ymax, .big);
    std.mem.writeInt(i16, head_out[50..52], 1, .big); // 32-bit loca

    // hhea (preserving base font ascent/descent/lineGap!)
    const hhea_out = try allocator.dupe(u8, base.hhea);
    std.mem.writeInt(u16, hhea_out[10..12], max_adv, .big);
    std.mem.writeInt(i16, hhea_out[12..14], min_lsb, .big);
    std.mem.writeInt(i16, hhea_out[14..16], min_rsb, .big);
    std.mem.writeInt(i16, hhea_out[16..18], max_extent, .big);
    std.mem.writeInt(u16, hhea_out[34..36], num_glyphs, .big);

    // maxp (v1.0: 32 bytes, max of all fields across input fonts)
    const maxp_out = try allocator.alloc(u8, 32);
    @memset(maxp_out, 0);
    if (base.maxp.len >= 32) @memcpy(maxp_out, base.maxp[0..32]);
    std.mem.writeInt(u32, maxp_out[0..4], 0x00010000, .big);
    std.mem.writeInt(u16, maxp_out[4..6], num_glyphs, .big);
    for (fonts) |*f| {
        if (f.maxp.len >= 32) {
            var off: usize = 6;
            while (off < 32) : (off += 2) {
                const cur = readU16BE(maxp_out, off);
                const cand = readU16BE(f.maxp, off);
                if (cand > cur) std.mem.writeInt(u16, maxp_out[off..][0..2], cand, .big);
            }
        }
    }

    // OS/2 (preserving base font line metrics, updating first/last char index)
    const os2_out = try allocator.dupe(u8, base.os2);
    var min_cp: u32 = 0xFFFF;
    var max_cp: u32 = 0;
    var cp_it = merger.codepoint_map.keyIterator();
    while (cp_it.next()) |k| {
        if (k.* < min_cp) min_cp = k.*;
        if (k.* > max_cp) max_cp = k.*;
    }
    if (os2_out.len >= 68 and min_cp <= max_cp) {
        std.mem.writeInt(u16, os2_out[64..66], @intCast(@min(min_cp, 0xFFFF)), .big);
        std.mem.writeInt(u16, os2_out[66..68], @intCast(@min(max_cp, 0xFFFF)), .big);
    }

    // post (clean v3.0 32-byte header)
    const post_out = try allocator.alloc(u8, 32);
    @memset(post_out, 0);
    if (base.post) |bp| {
        const cp_len = @min(bp.len, 32);
        @memcpy(post_out[0..cp_len], bp[0..cp_len]);
    }
    std.mem.writeInt(u32, post_out[0..4], 0x00030000, .big);

    const cmap_out = try buildCmapTable(allocator, &merger.codepoint_map);
    const name_out = try buildNameTable(allocator, ps_name, font_name, weight);

    var tables = [_]OutTable{
        .{ .tag = "OS/2".*, .data = os2_out },
        .{ .tag = "cmap".*, .data = cmap_out },
        .{ .tag = "glyf".*, .data = try glyf_out.toOwnedSlice(allocator) },
        .{ .tag = "head".*, .data = head_out },
        .{ .tag = "hhea".*, .data = hhea_out },
        .{ .tag = "hmtx".*, .data = try hmtx_out.toOwnedSlice(allocator) },
        .{ .tag = "loca".*, .data = try loca_out.toOwnedSlice(allocator) },
        .{ .tag = "maxp".*, .data = maxp_out },
        .{ .tag = "name".*, .data = name_out },
        .{ .tag = "post".*, .data = post_out },
    };
    defer {
        for (tables) |t| allocator.free(t.data);
    }

    const sfnt_bytes = try assembleSfnt(allocator, &tables);
    defer allocator.free(sfnt_bytes);

    if (std.fs.path.dirname(output_path)) |dir| {
        fs_util.makedirs(allocator, dir);
    }
    try fs_util.writeFileAll(allocator, output_path, sfnt_bytes);
}

pub fn main(init: std.process.Init) !u8 {
    const allocator = init.arena.allocator();
    const args = try init.minimal.args.toSlice(allocator);

    // Matches merge.py CLI:
    // font_merge <input1.ttf> [input2.ttf ...] <ps_name> <font_name> <weight> <ranges_file> <output.ttf>
    if (args.len < 7) {
        printErr("Usage: {s} <input1.ttf> [inputN.ttf ...] <ps_name> <font_name> <weight> <ranges_file> <output.ttf>\n", .{
            if (args.len > 0) args[0] else "font_merge",
        });
        return 1;
    }

    const n = args.len;
    const output_path = args[n - 1];
    const ranges_path = args[n - 2];
    const weight = args[n - 3];
    const font_name = args[n - 4];
    const ps_name = args[n - 5];
    const inputs = args[1 .. n - 5];

    mergeFonts(allocator, inputs, ps_name, font_name, weight, ranges_path, output_path) catch |err| {
        printErr("font_merge failed: {s}\n", .{@errorName(err)});
        return 1;
    };
    return 0;
}

test "parseUnicodeRanges handles ranges, single points, comments, and prefixes" {
    const allocator = std.testing.allocator;
    const sample =
        \\# test ranges
        \\0020-0022
        \\0x0041, U+0042 # inline
        \\
    ;
    const cps = try parseUnicodeRanges(allocator, sample);
    defer allocator.free(cps);
    try std.testing.expectEqualSlices(u32, &.{ 0x20, 0x21, 0x22, 0x41, 0x42 }, cps);
}
