// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes

//! Minimal, allocation-arena-friendly XML DOM parser with ElementTree-compatible
//! `.text` and `.tail` semantics for parsing Khronos OpenXR `xr.xml`.

const std = @import("std");

pub const Attr = struct {
    name: []const u8,
    value: []const u8,
};

pub const Element = struct {
    tag: []const u8,
    attrs: std.ArrayList(Attr) = .empty,
    children: std.ArrayList(*Element) = .empty,
    text: std.ArrayList(u8) = .empty,
    tail: std.ArrayList(u8) = .empty,

    pub fn getAttr(self: *const Element, name: []const u8) ?[]const u8 {
        for (self.attrs.items) |a| {
            if (std.mem.eql(u8, a.name, name)) return a.value;
        }
        return null;
    }

    pub fn hasAttr(self: *const Element, name: []const u8) bool {
        return self.getAttr(name) != null;
    }

    pub fn textSlice(self: *const Element) []const u8 {
        return self.text.items;
    }

    pub fn tailSlice(self: *const Element) []const u8 {
        return self.tail.items;
    }

    pub fn find(self: *const Element, tag: []const u8) ?*Element {
        for (self.children.items) |child| {
            if (std.mem.eql(u8, child.tag, tag)) return child;
        }
        return null;
    }

    pub fn findPath(self: *const Element, path: []const u8) ?*Element {
        var cur: *const Element = self;
        var it = std.mem.splitScalar(u8, path, '/');
        while (it.next()) |seg| {
            if (seg.len == 0 or std.mem.eql(u8, seg, ".")) continue;
            cur = cur.find(seg) orelse return null;
        }
        return @constCast(cur);
    }

    pub fn findText(self: *const Element, path: []const u8) ?[]const u8 {
        const el = self.findPath(path) orelse return null;
        return el.text.items;
    }

    pub fn collectTagRecursive(
        self: *const Element,
        allocator: std.mem.Allocator,
        tag: []const u8,
        out: *std.ArrayList(*Element),
    ) !void {
        for (self.children.items) |child| {
            if (std.mem.eql(u8, child.tag, tag)) {
                try out.append(allocator, child);
            }
            try child.collectTagRecursive(allocator, tag, out);
        }
    }

    pub fn innerTextAlloc(self: *const Element, allocator: std.mem.Allocator) ![]u8 {
        var buf: std.ArrayList(u8) = .empty;
        errdefer buf.deinit(allocator);
        try self.appendInnerText(allocator, &buf, false);
        return buf.toOwnedSlice(allocator);
    }

    pub fn innerTextWithTailAlloc(self: *const Element, allocator: std.mem.Allocator) ![]u8 {
        var buf: std.ArrayList(u8) = .empty;
        errdefer buf.deinit(allocator);
        try self.appendInnerText(allocator, &buf, true);
        return buf.toOwnedSlice(allocator);
    }

    fn appendInnerText(
        self: *const Element,
        allocator: std.mem.Allocator,
        buf: *std.ArrayList(u8),
        include_tail: bool,
    ) !void {
        if (self.text.items.len > 0) {
            try buf.appendSlice(allocator, self.text.items);
        }
        for (self.children.items) |child| {
            try child.appendInnerText(allocator, buf, true);
        }
        if (include_tail and self.tail.items.len > 0) {
            try buf.appendSlice(allocator, self.tail.items);
        }
    }

    pub fn iterTextAlloc(self: *const Element, allocator: std.mem.Allocator) ![][]const u8 {
        var list: std.ArrayList([]const u8) = .empty;
        errdefer list.deinit(allocator);
        try self.appendIterText(allocator, &list);
        return list.toOwnedSlice(allocator);
    }

    fn appendIterText(
        self: *const Element,
        allocator: std.mem.Allocator,
        list: *std.ArrayList([]const u8),
    ) !void {
        if (self.text.items.len > 0) {
            try list.append(allocator, self.text.items);
        }
        for (self.children.items) |child| {
            try child.appendIterText(allocator, list);
            if (child.tail.items.len > 0) {
                try list.append(allocator, child.tail.items);
            }
        }
    }
};

pub const ParseError = error{
    UnexpectedEof,
    MalformedXml,
    MismatchedTag,
    NoRootElement,
    OutOfMemory,
};

pub fn parse(allocator: std.mem.Allocator, input: []const u8) ParseError!*Element {
    var p = Parser{
        .allocator = allocator,
        .src = input,
        .pos = 0,
    };
    return p.parseDocument();
}

const Parser = struct {
    allocator: std.mem.Allocator,
    src: []const u8,
    pos: usize,

    fn eof(self: *const Parser) bool {
        return self.pos >= self.src.len;
    }

    fn peek(self: *const Parser) u8 {
        return self.src[self.pos];
    }

    fn startsWith(self: *const Parser, prefix: []const u8) bool {
        return std.mem.startsWith(u8, self.src[self.pos..], prefix);
    }

    fn skipWhitespace(self: *Parser) void {
        while (!self.eof()) {
            const c = self.peek();
            if (c == ' ' or c == '\t' or c == '\n' or c == '\r') {
                self.pos += 1;
            } else break;
        }
    }

    fn parseDocument(self: *Parser) ParseError!*Element {
        // Strip UTF-8 BOM if present
        if (self.startsWith("\xEF\xBB\xBF")) {
            self.pos += 3;
        }

        var root: ?*Element = null;
        var stack: std.ArrayList(*Element) = .empty;

        while (!self.eof()) {
            if (self.peek() == '<') {
                if (self.startsWith("<!--")) {
                    const end = std.mem.indexOfPos(u8, self.src, self.pos + 4, "-->") orelse
                        return error.UnexpectedEof;
                    self.pos = end + 3;
                } else if (self.startsWith("<?")) {
                    const end = std.mem.indexOfPos(u8, self.src, self.pos + 2, "?>") orelse
                        return error.UnexpectedEof;
                    self.pos = end + 2;
                } else if (self.startsWith("<![CDATA[")) {
                    const end = std.mem.indexOfPos(u8, self.src, self.pos + 9, "]]>") orelse
                        return error.UnexpectedEof;
                    const data = self.src[self.pos + 9 .. end];
                    try self.appendText(&stack, data, false);
                    self.pos = end + 3;
                } else if (self.startsWith("<!")) {
                    try self.skipBangDecl();
                } else if (self.startsWith("</")) {
                    self.pos += 2;
                    const tag = try self.readName();
                    self.skipWhitespace();
                    if (self.eof() or self.peek() != '>') return error.MalformedXml;
                    self.pos += 1;
                    if (stack.items.len == 0) return error.MismatchedTag;
                    const top = stack.pop().?;
                    if (!std.mem.eql(u8, top.tag, tag)) return error.MismatchedTag;
                } else {
                    self.pos += 1; // '<'
                    const elem = try self.parseOpenTag();
                    const self_closing = blk: {
                        self.skipWhitespace();
                        if (self.startsWith("/>")) {
                            self.pos += 2;
                            break :blk true;
                        } else if (!self.eof() and self.peek() == '>') {
                            self.pos += 1;
                            break :blk false;
                        } else {
                            return error.MalformedXml;
                        }
                    };
                    if (stack.items.len > 0) {
                        const parent = stack.items[stack.items.len - 1];
                        try parent.children.append(self.allocator, elem);
                    } else if (root == null) {
                        root = elem;
                    }
                    if (!self_closing) {
                        try stack.append(self.allocator, elem);
                    }
                }
            } else {
                const start = self.pos;
                while (!self.eof() and self.peek() != '<') {
                    self.pos += 1;
                }
                if (stack.items.len > 0) {
                    try self.appendText(&stack, self.src[start..self.pos], true);
                }
            }
        }

        if (stack.items.len != 0) return error.UnexpectedEof;
        return root orelse error.NoRootElement;
    }

    fn skipBangDecl(self: *Parser) ParseError!void {
        // Handle <!DOCTYPE ... [ ... ]> or simple <!...>
        self.pos += 2;
        var depth: usize = 1;
        var in_quote: u8 = 0;
        while (!self.eof() and depth > 0) {
            const c = self.peek();
            self.pos += 1;
            if (in_quote != 0) {
                if (c == in_quote) in_quote = 0;
            } else if (c == '"' or c == '\'') {
                in_quote = c;
            } else if (c == '<') {
                depth += 1;
            } else if (c == '>') {
                depth -= 1;
            }
        }
        if (depth != 0) return error.UnexpectedEof;
    }

    fn parseOpenTag(self: *Parser) ParseError!*Element {
        const tag = try self.readName();
        const elem = try self.allocator.create(Element);
        elem.* = .{ .tag = tag };

        while (true) {
            self.skipWhitespace();
            if (self.eof()) return error.UnexpectedEof;
            const c = self.peek();
            if (c == '>' or c == '/') break;

            const attr_name = try self.readName();
            self.skipWhitespace();
            if (self.eof() or self.peek() != '=') return error.MalformedXml;
            self.pos += 1;
            self.skipWhitespace();
            if (self.eof()) return error.UnexpectedEof;
            const quote = self.peek();
            if (quote != '"' and quote != '\'') return error.MalformedXml;
            self.pos += 1;
            const val_start = self.pos;
            while (!self.eof() and self.peek() != quote) {
                self.pos += 1;
            }
            if (self.eof()) return error.UnexpectedEof;
            const raw_val = self.src[val_start..self.pos];
            self.pos += 1; // closing quote

            const decoded = try decodeEntitiesAlloc(self.allocator, raw_val);
            try elem.attrs.append(self.allocator, .{
                .name = attr_name,
                .value = decoded,
            });
        }
        return elem;
    }

    fn readName(self: *Parser) ParseError![]const u8 {
        const start = self.pos;
        while (!self.eof()) {
            const c = self.peek();
            if (std.ascii.isAlphanumeric(c) or c == '_' or c == '-' or c == ':' or c == '.') {
                self.pos += 1;
            } else break;
        }
        if (self.pos == start) return error.MalformedXml;
        return self.src[start..self.pos];
    }

    fn appendText(
        self: *Parser,
        stack: *const std.ArrayList(*Element),
        raw: []const u8,
        decode: bool,
    ) ParseError!void {
        if (stack.items.len == 0 or raw.len == 0) return;
        const top = stack.items[stack.items.len - 1];
        const target = if (top.children.items.len == 0)
            &top.text
        else
            &top.children.items[top.children.items.len - 1].tail;

        if (decode) {
            try appendDecodedNormalized(self.allocator, target, raw);
        } else {
            try appendNormalized(self.allocator, target, raw);
        }
    }
};

fn appendNormalized(allocator: std.mem.Allocator, dst: *std.ArrayList(u8), src: []const u8) !void {
    var i: usize = 0;
    while (i < src.len) : (i += 1) {
        if (src[i] == '\r') {
            if (i + 1 < src.len and src[i + 1] == '\n') i += 1;
            try dst.append(allocator, '\n');
        } else {
            try dst.append(allocator, src[i]);
        }
    }
}

fn appendDecodedNormalized(allocator: std.mem.Allocator, dst: *std.ArrayList(u8), src: []const u8) !void {
    var i: usize = 0;
    while (i < src.len) {
        const c = src[i];
        if (c == '\r') {
            if (i + 1 < src.len and src[i + 1] == '\n') i += 2 else i += 1;
            try dst.append(allocator, '\n');
            continue;
        }
        if (c == '&') {
            if (std.mem.indexOfScalarPos(u8, src, i + 1, ';')) |semi| {
                const ent = src[i + 1 .. semi];
                if (std.mem.eql(u8, ent, "lt")) {
                    try dst.append(allocator, '<');
                    i = semi + 1;
                    continue;
                } else if (std.mem.eql(u8, ent, "gt")) {
                    try dst.append(allocator, '>');
                    i = semi + 1;
                    continue;
                } else if (std.mem.eql(u8, ent, "amp")) {
                    try dst.append(allocator, '&');
                    i = semi + 1;
                    continue;
                } else if (std.mem.eql(u8, ent, "quot")) {
                    try dst.append(allocator, '"');
                    i = semi + 1;
                    continue;
                } else if (std.mem.eql(u8, ent, "apos")) {
                    try dst.append(allocator, '\'');
                    i = semi + 1;
                    continue;
                } else if (ent.len >= 2 and ent[0] == '#') {
                    const cp_opt: ?u21 = if (ent[1] == 'x' or ent[1] == 'X')
                        std.fmt.parseInt(u21, ent[2..], 16) catch null
                    else
                        std.fmt.parseInt(u21, ent[1..], 10) catch null;
                    if (cp_opt) |cp| {
                        var utf8_buf: [4]u8 = undefined;
                        const n = std.unicode.utf8Encode(cp, &utf8_buf) catch 0;
                        if (n > 0) {
                            try dst.appendSlice(allocator, utf8_buf[0..n]);
                            i = semi + 1;
                            continue;
                        }
                    }
                }
            }
        }
        try dst.append(allocator, c);
        i += 1;
    }
}

fn decodeEntitiesAlloc(allocator: std.mem.Allocator, raw: []const u8) ![]const u8 {
    if (std.mem.indexOfAny(u8, raw, "&\r") == null) return raw;
    var buf: std.ArrayList(u8) = .empty;
    try appendDecodedNormalized(allocator, &buf, raw);
    return buf.toOwnedSlice(allocator);
}

test "xml element text, tail, entities, and comments" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const alloc = arena.allocator();

    const doc =
        \\<?xml version="1.0" encoding="UTF-8"?>
        \\<registry>
        \\  <!-- comment -->
        \\  <param optional="true">const <type>char</type>* <name>pName</name>[<enum>XR_MAX</enum>]</param>
        \\  <define>#define FOO (a &lt; b &amp;&amp; c &gt; d)</define>
        \\</registry>
    ;

    const root = try parse(alloc, doc);
    try std.testing.expectEqualStrings("registry", root.tag);
    const param = root.find("param").?;
    try std.testing.expectEqualStrings("true", param.getAttr("optional").?);
    try std.testing.expectEqualStrings("const ", param.textSlice());
    const ty = param.find("type").?;
    try std.testing.expectEqualStrings("char", ty.textSlice());
    try std.testing.expectEqualStrings("* ", ty.tailSlice());
    const nm = param.find("name").?;
    try std.testing.expectEqualStrings("pName", nm.textSlice());
    try std.testing.expectEqualStrings("[", nm.tailSlice());
    const en = param.find("enum").?;
    try std.testing.expectEqualStrings("XR_MAX", en.textSlice());
    try std.testing.expectEqualStrings("]", en.tailSlice());

    const def = root.find("define").?;
    try std.testing.expectEqualStrings("#define FOO (a < b && c > d)", def.textSlice());
}
