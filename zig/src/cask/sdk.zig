// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Cask (Inlined in Pisco): Zig-native rootless sysroot SDK & reproducible build orchestrator.
// Replaces legacy `docker/` SteamRT4 Dockerfiles, `configure.sh`, and `make/*.mk`.

const std = @import("std");

pub const HostArch = enum {
    x86_64,
    aarch64,

    pub fn linuxTriple(self: HostArch) []const u8 {
        return switch (self) {
            .x86_64 => "x86_64-linux-gnu.2.31",
            .aarch64 => "aarch64-linux-gnu.2.31",
        };
    }

    pub fn windowsTargets(self: HostArch) []const []const u8 {
        return switch (self) {
            .x86_64 => &.{ "x86_64-windows-gnu", "x86-windows-gnu" },
            .aarch64 => &.{ "aarch64-windows-gnu", "x86_64-windows-gnu", "x86-windows-gnu" },
        };
    }
};

pub const ComponentKind = enum {
    pure_zig,
    inlined_zig,
    d_betterc,
    v_c_abi,
    external_kept,
};

pub const StackComponent = struct {
    name: []const u8,
    kind: ComponentKind,
    replaces: []const u8,
};

/// Authoritative Pisco stack build graph managed by Cask.
pub const stack_manifest = [_]StackComponent{
    .{ .name = "shochu", .kind = .pure_zig, .replaces = "wine" },
    .{ .name = "bitters", .kind = .pure_zig, .replaces = "dxvk,vkd3d-proton,vulkan-headers,spirv-headers" },
    .{ .name = "tonic", .kind = .d_betterc, .replaces = "espeak-ng,onnxruntime" },
    .{ .name = "coupe", .kind = .v_c_abi, .replaces = "graphene" },
    .{ .name = "tumbler", .kind = .pure_zig, .replaces = "dav1d" },
    .{ .name = "potato", .kind = .pure_zig, .replaces = "openxr-sdk,wineopenxr" },
    .{ .name = "campari", .kind = .inlined_zig, .replaces = "vrclient_x64" },
    .{ .name = "cask", .kind = .inlined_zig, .replaces = "docker,make" },
    .{ .name = "decant", .kind = .inlined_zig, .replaces = "fontforge,afdko,ttx" },
    .{ .name = "gstreamer", .kind = .external_kept, .replaces = "" },
    .{ .name = "gst-plugins-rs", .kind = .external_kept, .replaces = "" },
    .{ .name = "gst-orc", .kind = .external_kept, .replaces = "" },
    .{ .name = "libsoup", .kind = .external_kept, .replaces = "" },
};

pub fn countByKind(kind: ComponentKind) usize {
    var n: usize = 0;
    for (stack_manifest) |c| {
        if (c.kind == kind) n += 1;
    }
    return n;
}

test "cask manifest tracks stack replacements and SteamRT4 glibc 2.31 ABI triples" {
    try std.testing.expectEqualStrings("x86_64-linux-gnu.2.31", HostArch.x86_64.linuxTriple());
    try std.testing.expectEqualStrings("aarch64-linux-gnu.2.31", HostArch.aarch64.linuxTriple());
    try std.testing.expectEqual(@as(usize, 4), countByKind(.pure_zig));
    try std.testing.expectEqual(@as(usize, 1), countByKind(.d_betterc));
    try std.testing.expectEqual(@as(usize, 1), countByKind(.v_c_abi));
    try std.testing.expectEqual(@as(usize, 3), countByKind(.inlined_zig));
    try std.testing.expectEqual(@as(usize, 4), countByKind(.external_kept));
}
