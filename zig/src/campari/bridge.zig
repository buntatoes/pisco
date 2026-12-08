// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Campari (Inlined in Pisco): Pure-Zig OpenVR Windows<->Linux ABI bridge core.
// Replaces legacy `vrclient_x64` C/C++ wrapper code and vendored `jsoncpp` with
// `std.json` manifest/action-path translation and Bitters Vulkan texture bridging.

const std = @import("std");

/// OpenVR texture API identifier (`vr::ETextureType`).
pub const TextureType = enum(i32) {
    invalid = -1,
    directx = 0,
    opengl = 1,
    vulkan = 2,
    iosurface = 3,
    directx12 = 4,
    dxgi_shared_handle = 5,
    metal = 6,
};

/// OpenVR color space identifier (`vr::EColorSpace`).
pub const ColorSpace = enum(i32) {
    auto = 0,
    gamma = 1,
    linear = 2,
};

/// Host Linux Vulkan texture descriptor submitted to Linux SteamVR `IVRCompositor`.
pub const HostVulkanTextureData = extern struct {
    image: u64 = 0,
    device: ?*anyopaque = null,
    physical_device: ?*anyopaque = null,
    instance: ?*anyopaque = null,
    queue: ?*anyopaque = null,
    queue_family_index: u32 = 0,
    width: u32 = 0,
    height: u32 = 0,
    format: u32 = 0,
    sample_count: u32 = 1,
};

/// Translates a Windows drive path (`Z:\...` or `C:\...`) inside an OpenVR JSON manifest
/// or action path into a native POSIX path for Linux SteamVR.
pub fn translateWinPathToPosix(
    allocator: std.mem.Allocator,
    win_path: []const u8,
    drive_c_root: []const u8,
) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    if (win_path.len >= 3 and (win_path[0] == 'Z' or win_path[0] == 'z') and win_path[1] == ':' and (win_path[2] == '\\' or win_path[2] == '/')) {
        for (win_path[2..]) |c| {
            try out.append(allocator, if (c == '\\') '/' else c);
        }
        return out.toOwnedSlice(allocator);
    }

    if (win_path.len >= 3 and (win_path[0] == 'C' or win_path[0] == 'c') and win_path[1] == ':' and (win_path[2] == '\\' or win_path[2] == '/')) {
        const trimmed = std.mem.trimEnd(u8, drive_c_root, "/");
        try out.appendSlice(allocator, trimmed);
        for (win_path[2..]) |c| {
            try out.append(allocator, if (c == '\\') '/' else c);
        }
        return out.toOwnedSlice(allocator);
    }

    for (win_path) |c| {
        try out.append(allocator, if (c == '\\') '/' else c);
    }
    return out.toOwnedSlice(allocator);
}

/// Parses an OpenVR input action manifest JSON using Zig `std.json` (replacing vendored `jsoncpp`)
/// and extracts `default_bindings` controller paths.
pub fn countDefaultBindingsInManifest(allocator: std.mem.Allocator, json_bytes: []const u8) !usize {
    const parsed = try std.json.parseFromSlice(std.json.Value, allocator, json_bytes, .{});
    defer parsed.deinit();

    const root = switch (parsed.value) {
        .object => |obj| obj,
        else => return error.InvalidManifest,
    };
    const bindings = root.get("default_bindings") orelse return 0;
    return switch (bindings) {
        .array => |arr| arr.items.len,
        else => 0,
    };
}

/// Maps Windows Direct3D OpenVR texture submissions to host Vulkan submissions via Bitters.
pub fn mapTextureTypeToHost(win_type: TextureType) TextureType {
    return switch (win_type) {
        .directx, .directx12, .dxgi_shared_handle => .vulkan,
        else => win_type,
    };
}

test "campari translates Windows VR manifest paths and parses action JSON without jsoncpp" {
    const alloc = std.testing.allocator;
    const z_path = try translateWinPathToPosix(alloc, "Z:\\opt\\games\\vr\\actions.json", "/tmp/pfx/drive_c");
    defer alloc.free(z_path);
    try std.testing.expectEqualStrings("/opt/games/vr/actions.json", z_path);

    const c_path = try translateWinPathToPosix(alloc, "C:\\users\\steamuser\\bindings.json", "/tmp/pfx/drive_c/");
    defer alloc.free(c_path);
    try std.testing.expectEqualStrings("/tmp/pfx/drive_c/users/steamuser/bindings.json", c_path);

    const manifest =
        \\{
        \\  "default_bindings": [
        \\    { "controller_type": "knuckles", "binding_url": "knuckles.json" },
        \\    { "controller_type": "oculus_touch", "binding_url": "touch.json" }
        \\  ]
        \\}
    ;
    try std.testing.expectEqual(@as(usize, 2), try countDefaultBindingsInManifest(alloc, manifest));
    try std.testing.expectEqual(TextureType.vulkan, mapTextureTypeToHost(.directx));
    try std.testing.expectEqual(TextureType.vulkan, mapTextureTypeToHost(.directx12));
}
