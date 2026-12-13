// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes

//! Pure-Zig OpenXR thunk and header generator for Pisco (`shochuopenxr`).
//!
//! Parses Khronos OpenXR `xr.xml` and generates:
//!   - `shochuopenxr.h`
//!   - `shochuopenxr.json`
//!   - `openxr_thunks.h`
//!   - `openxr_thunks.c`
//!   - `loader_thunks.h`
//!   - `loader_thunks.c`

const std = @import("std");
const common = @import("common");
const fs_util = common.fs_util;
const xml = @import("xml.zig");

pub const XR_XML_VERSION = "1.1.63";

const SHOCHU_OPENXR_H = "shochuopenxr.h";
const SHOCHU_OPENXR_JSON = "shochuopenxr.json";
const SHOCHU_OPENXR_THUNKS_C = "openxr_thunks.c";
const SHOCHU_OPENXR_THUNKS_H = "openxr_thunks.h";
const SHOCHU_OPENXR_LOADER_THUNKS_C = "loader_thunks.c";
const SHOCHU_OPENXR_LOADER_THUNKS_H = "loader_thunks.h";

const EXT_BASE: i128 = 1000000000;
const EXT_BLOCK_SIZE: i128 = 1000;

const INITIAL_UNSUPPORTED_EXTENSIONS = [_][]const u8{
    "XR_EXT_debug_utils",
    "XR_KHR_loader_init",
    "XR_MSFT_perception_anchor_interop",
    "XR_HTC_foveation",
    "XR_META_environment_depth",
    "XR_META_environment_raycast",
    "XR_FB_triangle_mesh",
    "XR_META_spatial_entity_discovery",
    "XR_BD_camera_image",
};

const UNEXPOSED_PLATFORMS = [_][]const u8{
    "macos",
    "metal",
    "wayland",
    "xlib",
};

const USER_DRIVER_FUNCS = [_][]const u8{
    "nothing",
};

const MANUAL_UNIX_THUNKS = [_][]const u8{
    "xrCreateInstance",
    "xrCreateSession",
    "xrDestroySession",
    "xrCreateSwapchain",
    "xrGetInstanceProcAddr",
    "xrEnumerateInstanceExtensionProperties",
    "xrConvertTimeToWin32PerformanceCounterKHR",
    "xrConvertWin32PerformanceCounterToTimeKHR",
    "xrGetD3D11GraphicsRequirementsKHR",
    "xrGetD3D12GraphicsRequirementsKHR",
    "xrGetVulkanGraphicsDeviceKHR",
    "xrGetVulkanGraphicsDevice2KHR",
    "xrGetVulkanInstanceExtensionsKHR",
};

const MANUAL_LOADER_FUNCTIONS = [_][]const u8{
    "xrGetD3D11GraphicsRequirementsKHR",
    "xrGetD3D12GraphicsRequirementsKHR",
    "xrCreateApiLayerInstance",
    "xrGetInstanceProcAddr",
    "xrNegotiateLoaderRuntimeInterface",
    "xrNegotiateLoaderApiLayerInterface",
    "xrCreateVulkanInstanceKHR",
    "xrCreateVulkanDeviceKHR",
};

const MANUAL_LOADER_THUNKS = [_][]const u8{
    "xrCreateInstance",
    "xrDestroyInstance",
    "xrCreateSession",
    "xrDestroySession",
    "xrGetSystem",
    "xrEnumerateSwapchainFormats",
    "xrCreateSwapchain",
    "xrDestroySwapchain",
    "xrEnumerateSwapchainImages",
    "xrAcquireSwapchainImage",
    "xrReleaseSwapchainImage",
    "xrBeginFrame",
    "xrEndFrame",
    "xrGetVulkanDeviceExtensionsKHR",
};

const ALLOWED_PROTECTS = [_][]const u8{
    "XR_USE_PLATFORM_WIN32",
    "XR_USE_GRAPHICS_API_VULKAN",
    "XR_USE_GRAPHICS_API_OPENGL",
    "XR_USE_GRAPHICS_API_D3D11",
    "XR_USE_GRAPHICS_API_D3D12",
};

const NOT_OUR_FUNCTIONS = [_][]const u8{
    "xrNegotiateLoaderApiLayerInterface",
};

const STRUCT_CHAIN_CONVERSIONS_KEYS = [_][]const u8{
    "XrInstanceCreateInfo",
};

const Direction = enum {
    input,
    output,
};

const Unwrap = enum {
    none,
    host,
    driver,
};

fn sliceContains(list: []const []const u8, needle: []const u8) bool {
    for (list) |item| {
        if (std.mem.eql(u8, item, needle)) return true;
    }
    return false;
}

fn isApiSupported(elem: *const xml.Element) bool {
    if (elem.getAttr("protect")) |protect| {
        if (!sliceContains(&ALLOWED_PROTECTS, protect)) return false;
    }
    const api = elem.getAttr("api") orelse "openxr";
    var it = std.mem.splitScalar(u8, api, ',');
    while (it.next()) |part| {
        if (std.mem.eql(u8, part, "openxr")) return true;
    }
    return false;
}

fn snakeCaseAlloc(allocator: std.mem.Allocator, value: []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);
    var i: usize = 0;
    while (i < value.len) {
        if (i + 1 < value.len) {
            const c0 = value[i];
            const c1 = value[i + 1];
            const m0 = (c0 >= '0' and c0 <= '9') or (c0 >= 'a' and c0 <= 'z') or c0 == '_';
            const m1 = (c1 >= 'A' and c1 <= 'Z') or (c1 >= '0' and c1 <= '9');
            if (m0 and m1) {
                try out.append(allocator, c0);
                try out.append(allocator, '_');
                try out.append(allocator, c1);
                i += 2;
                continue;
            }
        }
        try out.append(allocator, value[i]);
        i += 1;
    }
    return out.toOwnedSlice(allocator);
}

fn convertSuffix(direction: Direction, win_type: []const u8, unwrap: Unwrap, is_wrapped: bool, allocator: std.mem.Allocator) ![]u8 {
    if (direction == .output) {
        if (!is_wrapped) {
            return std.fmt.allocPrint(allocator, "host_to_{s}", .{win_type});
        }
        if (unwrap == .none) {
            return std.fmt.allocPrint(allocator, "unwrapped_host_to_{s}", .{win_type});
        }
        return std.fmt.allocPrint(allocator, "host_to_{s}", .{win_type});
    } else {
        if (!is_wrapped) {
            return std.fmt.allocPrint(allocator, "{s}_to_host", .{win_type});
        }
        if (unwrap == .none) {
            return std.fmt.allocPrint(allocator, "{s}_to_unwrapped_host", .{win_type});
        }
        return std.fmt.allocPrint(allocator, "{s}_to_host", .{win_type});
    }
}

fn parseArrayLens(allocator: std.mem.Allocator, element: *const xml.Element) ![][]const u8 {
    var text: std.ArrayList(u8) = .empty;
    for (element.children.items) |e| {
        if (std.mem.eql(u8, e.tag, "name")) {
            if (e.tailSlice().len > 0) {
                try text.appendSlice(allocator, e.tailSlice());
            }
        } else if (std.mem.eql(u8, e.tag, "enum")) {
            try text.appendSlice(allocator, e.textSlice());
            try text.appendSlice(allocator, e.tailSlice());
        }
    }

    var lens: std.ArrayList([]const u8) = .empty;
    const s = text.items;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        if (s[i] == '[') {
            var j = i + 1;
            while (j < s.len and (std.ascii.isAlphanumeric(s[j]) or s[j] == '_')) : (j += 1) {}
            if (j > i + 1 and j < s.len and s[j] == ']') {
                try lens.append(allocator, try allocator.dupe(u8, s[i + 1 .. j]));
                i = j;
            }
        }
    }
    return lens.toOwnedSlice(allocator);
}

fn parseIntAuto(raw: []const u8) !i128 {
    const s = std.mem.trim(u8, raw, " \t\r\n");
    if (s.len == 0) return error.InvalidInt;
    var neg = false;
    var slice = s;
    if (slice[0] == '-') {
        neg = true;
        slice = slice[1..];
    } else if (slice[0] == '+') {
        slice = slice[1..];
    }
    const base: u8 = if (std.mem.startsWith(u8, slice, "0x") or std.mem.startsWith(u8, slice, "0X")) blk: {
        slice = slice[2..];
        break :blk 16;
    } else 10;
    const v = try std.fmt.parseInt(u128, slice, base);
    const iv: i128 = @intCast(v);
    return if (neg) -iv else iv;
}

const Extension = struct {
    name: []const u8,
    ext_type: ?[]const u8,
    is_supported: bool,
    is_exposed: bool,
    is_core: bool,
};

const EnumValue = struct {
    name: []const u8,
    alias: ?[]const u8 = null,
    hex: bool = false,
    value: i128 = 0,

    fn init(name: []const u8, value_str: ?[]const u8, bitpos_str: ?[]const u8, alias: ?[]const u8) !EnumValue {
        if (alias) |al| {
            return .{
                .name = name,
                .alias = al,
                .hex = false,
                .value = @as(i128, std.math.maxInt(u64)),
            };
        } else if (bitpos_str) |bp| {
            const shift: u7 = @intCast(try std.fmt.parseInt(u32, std.mem.trim(u8, bp, " \t\r\n"), 10));
            return .{
                .name = name,
                .alias = null,
                .hex = true,
                .value = @as(i128, 1) << shift,
            };
        } else if (value_str) |vs| {
            const is_hex = std.mem.indexOf(u8, vs, "0x") != null;
            const v = try parseIntAuto(vs);
            return .{
                .name = name,
                .alias = null,
                .hex = is_hex,
                .value = v,
            };
        }
        return error.MissingEnumValue;
    }

    fn fromXml(elem: *const xml.Element, ext_elem: ?*const xml.Element) !EnumValue {
        const name = elem.getAttr("name") orelse return error.MissingAttr;
        if (elem.getAttr("offset")) |off_str| {
            const num_str = elem.getAttr("extnumber") orelse
                (if (ext_elem) |ee| ee.getAttr("number") else null) orelse return error.MissingExtNumber;
            const number = try parseIntAuto(num_str);
            const offset = try parseIntAuto(off_str);
            var val: i128 = EXT_BASE + (number - 1) * EXT_BLOCK_SIZE + offset;
            if (elem.getAttr("dir")) |dir| {
                if (std.mem.eql(u8, dir, "-")) val = -val;
            }
            return .{
                .name = name,
                .alias = elem.getAttr("alias"),
                .hex = false,
                .value = val,
            };
        }
        return EnumValue.init(
            name,
            elem.getAttr("value"),
            elem.getAttr("bitpos"),
            elem.getAttr("alias"),
        );
    }

    fn isAlias(self: *const EnumValue) bool {
        return self.alias != null;
    }

    fn appendDefinition(self: *const EnumValue, allocator: std.mem.Allocator, out: *std.ArrayList(u8), size: u8) !void {
        if (self.alias) |al| {
            try out.print(allocator, "{s} = {s}", .{ self.name, al });
            return;
        }
        const suffix: []const u8 = if (size == 8) "ull" else "";
        if (self.hex) {
            const uv: u64 = @intCast(self.value);
            try out.print(allocator, "{s} = 0x{x:0>8}{s}", .{ self.name, uv, suffix });
        } else {
            try out.print(allocator, "{s} = {d}{s}", .{ self.name, self.value, suffix });
        }
    }
};

const DynArrayLen = union(enum) {
    none,
    fixed: usize,
    expr: []const u8,
};

const Variable = struct {
    const_str: []const u8, // "" or "const "
    type_name: []const u8,
    name: []const u8,
    pointer: ?[]const u8 = null,
    array_lens: [][]const u8 = &.{},
    dyn_array_len: DynArrayLen = .none,
    pointer_array: bool = false,
    object_type: ?[]const u8 = null,
    optional: bool = false,
    returnedonly: bool = false,
    selection: [][]const u8 = &.{},
    selector: ?[]const u8 = null,

    // Member-specific fields
    struct_fwd_decl: bool = false,
    values: ?[]const u8 = null,
    bit_width: ?u32 = null,
    parent_record: ?*TypeEntry = null,

    // Param-specific trace fields
    format_str: []const u8 = "",
    format_conv: ?[]const u8 = null,

    fn isConst(self: *const Variable) bool {
        return std.mem.indexOf(u8, self.const_str, "const") != null;
    }

    fn isPointer(self: *const Variable) bool {
        return self.pointer != null;
    }

    fn isPointerPointer(self: *const Variable) bool {
        const p = self.pointer orelse return false;
        return std.mem.count(u8, p, "*") > 1;
    }

    fn isDynamicArray(self: *const Variable) bool {
        return self.dyn_array_len != .none and self.array_lens.len == 0;
    }

    fn isStaticArray(self: *const Variable) bool {
        return self.array_lens.len > 0;
    }

    fn isGenericHandle(self: *const Variable) bool {
        return self.object_type != null and std.mem.eql(u8, self.type_name, "uint64_t");
    }

    fn resolveType(self: *const Variable, reg: *Registry) ?*TypeEntry {
        return reg.getType(self.type_name);
    }

    fn isHandle(self: *const Variable, reg: *Registry) bool {
        const t = self.resolveType(reg) orelse return false;
        return t.data == .handle;
    }

    fn isStruct(self: *const Variable, reg: *Registry) bool {
        const t = self.resolveType(reg) orelse return false;
        return t.data == .record and !t.data.record.is_union;
    }

    fn isUnion(self: *const Variable, reg: *Registry) bool {
        const t = self.resolveType(reg) orelse return false;
        return t.data == .record and t.data.record.is_union;
    }

    fn isFlags(self: *const Variable, reg: *Registry) bool {
        const t = self.resolveType(reg) orelse return false;
        return t.data == .flags;
    }

    fn isEnum(self: *const Variable, reg: *Registry) bool {
        const t = self.resolveType(reg) orelse return false;
        return t.data == .enum_type;
    }

    fn isPointerSize(self: *const Variable, reg: *Registry) bool {
        const ptr_types = [_][]const u8{
            "size_t",     "HWND",             "HINSTANCE", "HANDLE",
            "LPCWSTR",    "VkInstance",       "VkPhysicalDevice",
            "VkDevice",   "VkQueue",
        };
        if (sliceContains(&ptr_types, self.type_name)) return true;
        if (std.mem.startsWith(u8, self.type_name, "PFN")) return true;
        if (self.isHandle(reg)) {
            if (self.resolveType(reg).?.data.handle.isDispatchable()) return true;
        }
        return self.isPointerPointer();
    }

    fn needsAlignment(self: *const Variable, reg: *Registry) bool {
        if (self.isPointer()) return false;
        if (std.mem.eql(u8, self.type_name, "size_t")) return false;
        if (std.mem.eql(u8, self.type_name, "uint64_t") or
            std.mem.eql(u8, self.type_name, "int64_t") or
            std.mem.eql(u8, self.type_name, "double"))
        {
            return true;
        }
        if (self.isFlags(reg)) {
            const ft = self.resolveType(reg).?.data.flags.base_type orelse return false;
            return std.mem.eql(u8, ft, "XrFlags64");
        }
        if (self.isEnum(reg)) {
            return self.resolveType(reg).?.data.enum_type.bitwidth == 64;
        }
        if (self.isStruct(reg) or self.isUnion(reg)) {
            return reg.recordNeedsAlignment(self.resolveType(reg).?);
        }
        if (self.isHandle(reg)) {
            return !self.resolveType(reg).?.data.handle.isDispatchable();
        }
        if (self.resolveType(reg)) |t| {
            const aligned_reqs = [_][]const u8{
                "int64_t", "uint64_t", "double", "XR_DEFINE_ATOM", "XR_DEFINE_OPAQUE_64",
            };
            for (t.requires.items) |req| {
                if (sliceContains(&aligned_reqs, req)) return true;
            }
        }
        return false;
    }

    fn isWrapped(self: *const Variable, reg: *Registry) bool {
        if (self.isStruct(reg)) return reg.recordIsWrapped(self.resolveType(reg).?);
        if (self.isHandle(reg)) return self.resolveType(reg).?.data.handle.isWrapped();
        if (self.isGenericHandle()) return true;
        return false;
    }

    fn needsWin32Type(self: *const Variable, reg: *Registry) bool {
        if (self.isStruct(reg) or (self.isUnion(reg) and self.selector != null)) {
            return reg.recordNeedsWin32Type(self.resolveType(reg).?);
        }
        return false;
    }

    fn needsPtr32Type(self: *const Variable, reg: *Registry) bool {
        return self.isPointer() or self.isPointerSize(reg) or self.isStaticArray();
    }

    fn needsAlloc(self: *const Variable, reg: *Registry, conv: bool, unwrap: Unwrap, is_param: bool) bool {
        if (self.isDynamicArray()) {
            if (is_param) {
                return reg.paramNeedsConversion(self, conv, unwrap, .input) or
                    reg.paramNeedsConversion(self, conv, unwrap, .output);
            } else {
                return reg.memberNeedsConversion(self, conv, unwrap, .input, false) or
                    reg.memberNeedsConversion(self, conv, unwrap, .output, false);
            }
        }
        if (self.isStruct(reg) or (self.isUnion(reg) and self.selector != null)) {
            return reg.recordNeedsAlloc(self.resolveType(reg).?, conv, unwrap);
        }
        return false;
    }

    fn valueAlloc(self: *const Variable, reg: *Registry, allocator: std.mem.Allocator, prefix: []const u8, conv: bool, deref: bool) ![]u8 {
        if (!conv or !self.needsPtr32Type(reg) or (!self.isPointer() and std.mem.eql(u8, self.type_name, "size_t"))) {
            return std.fmt.allocPrint(allocator, "{s}{s}", .{ prefix, self.name });
        }

        var cast_type: std.ArrayList(u8) = .empty;
        try cast_type.appendSlice(allocator, self.const_str);

        if (self.pointer_array or ((self.isPointer() or self.isStaticArray()) and self.isPointerSize(reg))) {
            try cast_type.appendSlice(allocator, "PTR32 *");
        } else {
            try cast_type.appendSlice(allocator, self.type_name);
            if (self.needsWin32Type(reg)) {
                try cast_type.appendSlice(allocator, "32");
            }
            if (self.pointer) |p| {
                try cast_type.print(allocator, " {s}", .{p});
            } else if (self.isStaticArray()) {
                try cast_type.appendSlice(allocator, " *");
            }
        }

        const ptr: []const u8 = if (self.pointer) |p|
            (if (deref) p else "")
        else if (self.isStaticArray())
            (if (deref) "*" else "")
        else
            "";

        return std.fmt.allocPrint(allocator, "{s}({s})UlongToPtr({s}{s})", .{ ptr, cast_type.items, prefix, self.name });
    }

    fn setFormatString(self: *Variable, reg: *Registry) void {
        self.format_conv = null;
        if (self.isStaticArray() or self.isPointer()) {
            self.format_str = "%p";
            return;
        }
        if (self.isFlags(reg)) {
            const bt = self.resolveType(reg).?.data.flags.base_type orelse "";
            if (std.mem.eql(u8, bt, "XrFlags64")) {
                self.format_str = "0x%s";
                self.format_conv = "shochu_dbgstr_longlong({0})";
            } else {
                self.format_str = "%#x";
            }
        } else if (self.isEnum(reg)) {
            self.format_str = "%#x";
        } else if (self.isHandle(reg) or std.mem.eql(u8, self.type_name, "XrFutureEXT")) {
            if (self.isHandle(reg) and self.resolveType(reg).?.data.handle.isDispatchable()) {
                self.format_str = "%p";
            } else {
                self.format_str = "0x%s";
                self.format_conv = "shochu_dbgstr_longlong(uint64_from_xr_handle({0}))";
            }
        } else if (std.mem.eql(u8, self.type_name, "float")) {
            self.format_str = "%f";
        } else if (std.mem.eql(u8, self.type_name, "double")) {
            self.format_str = "%lf";
        } else if (std.mem.eql(u8, self.type_name, "int") or std.mem.eql(u8, self.type_name, "int32_t")) {
            self.format_str = "%d";
        } else if (std.mem.eql(u8, self.type_name, "char")) {
            self.format_str = "%u";
        } else if (std.mem.eql(u8, self.type_name, "size_t")) {
            self.format_str = "0x%s";
            self.format_conv = "shochu_dbgstr_longlong({0})";
        } else if (sliceContains(&.{ "uint16_t", "uint32_t", "XrBool32" }, self.type_name)) {
            self.format_str = "%u";
        } else if (sliceContains(&.{
            "uint64_t",
            "XrAsyncRequestIdFB",
            "XrSystemId",
            "XrPath",
            "XrTime",
            "XrDuration",
            "XrControllerModelKeyMSFT",
            "XrMarkerML",
            "XrSpatialEntityIdBD",
            "XrCameraImageIdBD",
        }, self.type_name)) {
            self.format_str = "0x%s";
            self.format_conv = "shochu_dbgstr_longlong({0})";
        } else if (sliceContains(&.{ "HANDLE", "VkInstance" }, self.type_name)) {
            self.format_str = "%p";
        } else if (std.mem.eql(u8, self.type_name, "XrVector2f")) {
            self.format_str = "%f, %f";
            self.format_conv = "{0}.x, {0}.y";
        } else if (std.mem.eql(u8, self.type_name, "XrPosef")) {
            self.format_str = "{{%f, %f, %f, %f}, {%f %f %f}}";
            self.format_conv = "{0}.orientation.x, {0}.orientation.y, {0}.orientation.z, {0}.orientation.w, {0}.position.x, {0}.position.y, {0}.position.z";
        } else if (sliceContains(&.{
            "VisualID",
            "xcb_visualid_t",
            "RROutput",
            "zx_handle_t",
            "NvSciBufObj",
            "NvSciBufAttrList",
            "NvSciSyncAttrList",
        }, self.type_name)) {
            self.format_str = "";
        } else {
            self.format_str = "";
        }
    }

    fn formatString(self: *const Variable, reg: *Registry, conv: bool) []const u8 {
        if (conv and self.needsPtr32Type(reg) and (!std.mem.eql(u8, self.type_name, "size_t") or self.isPointer())) {
            return "%#x";
        }
        return self.format_str;
    }

    fn appendAsParam(self: *const Variable, allocator: std.mem.Allocator, out: *std.ArrayList(u8)) !void {
        const ptr = self.pointer orelse "";
        try out.print(allocator, "{s}{s} {s}{s}", .{ self.const_str, self.type_name, ptr, self.name });
        for (self.array_lens) |l| {
            try out.print(allocator, "[{s}]", .{l});
        }
    }

    fn appendAsMember(self: *const Variable, reg: *Registry, allocator: std.mem.Allocator, out: *std.ArrayList(u8), wow64: bool) !void {
        if (wow64 and self.needsPtr32Type(reg)) {
            try out.print(allocator, "PTR32 {s}", .{self.name});
            return;
        }
        const ptr: []const u8 = if (self.pointer) |p| p else if (self.isStaticArray()) "*" else "";
        const align_str: []const u8 = if (self.needsAlignment(reg)) " DECLSPEC_ALIGN(8)" else "";
        const const_s: []const u8 = if (self.isPointer() or self.isStaticArray()) self.const_str else "";
        try out.print(allocator, "{s}{s}{s} {s}{s}", .{ const_s, self.type_name, align_str, ptr, self.name });
    }

    fn appendMemberDefinition(self: *const Variable, reg: *Registry, allocator: std.mem.Allocator, out: *std.ArrayList(u8), suffix: []const u8) !void {
        if (suffix.len > 0 and (self.isPointer() or self.isPointerSize(reg))) {
            try out.print(allocator, "PTR32 {s}", .{self.name});
            for (self.array_lens) |l| {
                try out.print(allocator, "[{s}]", .{l});
            }
            return;
        }
        if (self.isConst()) try out.appendSlice(allocator, "const ");
        if (self.struct_fwd_decl) try out.appendSlice(allocator, "struct ");
        try out.appendSlice(allocator, self.type_name);
        if (suffix.len > 0 and self.needsWin32Type(reg)) {
            try out.appendSlice(allocator, "32");
        }
        if (self.pointer) |p| {
            try out.print(allocator, " {s}{s}", .{ p, self.name });
        } else {
            if (self.needsAlignment(reg)) {
                if (suffix.len > 0) {
                    try out.print(allocator, " DECLSPEC_ALIGN(8) {s}", .{self.name});
                } else {
                    try out.print(allocator, " SHOCHU_XR_ALIGN(8) {s}", .{self.name});
                }
            } else {
                try out.print(allocator, " {s}", .{self.name});
            }
        }
        for (self.array_lens) |l| {
            try out.print(allocator, "[{s}]", .{l});
        }
        if (self.bit_width) |bw| {
            try out.print(allocator, ":{d}", .{bw});
        }
    }
};

const HandleData = struct {
    name: []const u8,
    def_macro: []const u8,
    parent: ?[]const u8,
    object_type: ?[]const u8 = null,

    fn isDispatchable(_: *const HandleData) bool {
        return false;
    }

    fn hostHandleAlloc(self: *const HandleData, allocator: std.mem.Allocator, var_name: []const u8) !?[]u8 {
        if (std.mem.eql(u8, self.name, "XrInstance")) {
            return try std.fmt.allocPrint(allocator, "shochu_instance_from_handle({s})->host_instance", .{var_name});
        }
        if (std.mem.eql(u8, self.name, "XrSession")) {
            return try std.fmt.allocPrint(allocator, "shochu_session_from_handle({s})->host_session", .{var_name});
        }
        if (std.mem.eql(u8, self.name, "XrSwapchain")) {
            return try std.fmt.allocPrint(allocator, "shochu_swapchain_from_handle({s})->host_swapchain", .{var_name});
        }
        return null;
    }

    fn unwrapHandleAlloc(self: *const HandleData, allocator: std.mem.Allocator, var_name: []const u8, unwrap: Unwrap) !?[]u8 {
        if (unwrap == .host) {
            return self.hostHandleAlloc(allocator, var_name);
        }
        return null;
    }

    fn isWrapped(self: *const HandleData) bool {
        return std.mem.eql(u8, self.name, "XrInstance") or
            std.mem.eql(u8, self.name, "XrSession") or
            std.mem.eql(u8, self.name, "XrSwapchain");
    }
};

const FlagsData = struct {
    base_type: ?[]const u8,
};

const DefineData = struct {
    value: []const u8,
};

const EnumData = struct {
    bitwidth: u32,
    values: std.ArrayList(EnumValue) = .empty,

    fn addValue(self: *EnumData, allocator: std.mem.Allocator, val: EnumValue) !void {
        for (self.values.items) |prev| {
            if (!val.isAlias() and val.value == prev.value) return;
        }
        for (self.values.items) |prev| {
            if (std.mem.eql(u8, prev.name, val.name)) return;
        }
        try self.values.append(allocator, val);
    }

    fn fixup64BitAliases(self: *EnumData) void {
        if (self.bitwidth != 64) return;
        for (self.values.items) |*v| {
            if (v.alias) |al_name| {
                for (self.values.items) |other| {
                    if (std.mem.eql(u8, other.name, al_name)) {
                        v.hex = other.hex;
                        v.value = other.value;
                        v.alias = null;
                        break;
                    }
                }
            }
        }
    }
};

const FunctionData = struct {
    ret_type: []const u8,
    params: std.ArrayList(Variable) = .empty,
    params_text: ?[]const u8 = null,
    dispatch: bool = true,
    unwrap: Unwrap = .host,
};

const RecordData = struct {
    is_union: bool,
    members: std.ArrayList(Variable) = .empty,
    structextends: [][]const u8 = &.{},
    parentstruct: ?[]const u8 = null,
    struct_extensions: ?std.ArrayList(*TypeEntry) = null,
    struct_children: ?std.ArrayList(*TypeEntry) = null,
    chain_type_idx: ?usize = null,
    chain_next_idx: ?usize = null,

    fn returnedOnly(self: *const RecordData) bool {
        for (self.members.items) |m| {
            if (!m.returnedonly) return false;
        }
        return true;
    }
};

const TypeData = union(enum) {
    plain: void,
    flags: FlagsData,
    define: DefineData,
    constant: DefineData,
    enum_type: EnumData,
    function: FunctionData,
    func_pointer: FunctionData,
    handle: HandleData,
    record: RecordData,
};

const TypeEntry = struct {
    name: []const u8,
    order: i32 = 0,
    required: bool = false,
    extensions: std.ArrayList(*Extension) = .empty,
    requires: std.ArrayList([]const u8) = .empty,
    data: TypeData,

    fn addExtension(self: *TypeEntry, allocator: std.mem.Allocator, ext: *Extension) !void {
        for (self.extensions.items) |e| {
            if (e == ext) return;
        }
        try self.extensions.append(allocator, ext);
    }

    fn isGlobal(self: *const TypeEntry) bool {
        return std.mem.eql(u8, self.name, "xrGetInstanceProcAddr") or
            std.mem.eql(u8, self.name, "xrCreateInstance");
    }

    fn needsExposing(self: *const TypeEntry) bool {
        if (self.extensions.items.len == 0) return true;
        for (self.extensions.items) |ext| {
            if (ext.is_exposed) return true;
        }
        return false;
    }

    fn needsThunk(self: *const TypeEntry) bool {
        return self.needsExposing() and !sliceContains(&MANUAL_LOADER_FUNCTIONS, self.name);
    }

    fn needsPrivateThunk(self: *const TypeEntry) bool {
        return self.needsThunk() and sliceContains(&MANUAL_UNIX_THUNKS, self.name);
    }

    fn needsLoaderThunk(self: *const TypeEntry) bool {
        return self.needsThunk() and !sliceContains(&MANUAL_LOADER_THUNKS, self.name);
    }

    fn isHostInstance(self: *const TypeEntry) bool {
        return !self.isGlobal() and !sliceContains(&NOT_OUR_FUNCTIONS, self.name);
    }

    fn isClientInstance(self: *const TypeEntry) bool {
        return self.needsExposing() and !sliceContains(&NOT_OUR_FUNCTIONS, self.name);
    }

    fn isPerfCritical(self: *const TypeEntry) bool {
        if (self.data == .function) {
            if (std.mem.startsWith(u8, self.name, "vkCmd") and std.mem.eql(u8, self.data.function.ret_type, "void")) {
                return true;
            }
        }
        return false;
    }
};

const ConversionKind = union(enum) {
    struct_conv: struct {
        record: *TypeEntry,
        direction: Direction,
        conv: bool,
        unwrap: Unwrap,
        is_const: bool,
    },
    array_conv: struct {
        variable: *const Variable,
        direction: Direction,
        conv: bool,
        unwrap: Unwrap,
    },
};

const ConversionJob = struct {
    name: []const u8,
    kind: ConversionKind,
};

const Registry = struct {
    allocator: std.mem.Allocator,
    types: std.StringHashMap(*TypeEntry),
    alias_to_target: std.StringHashMap([]const u8),
    target_aliases: std.StringHashMap(std.ArrayList([]const u8)),
    unsupported_extensions: std.StringHashMap(void),
    extensions: std.ArrayList(*Extension),
    copyright: []const u8 = "",

    fn init(allocator: std.mem.Allocator) !Registry {
        var r = Registry{
            .allocator = allocator,
            .types = std.StringHashMap(*TypeEntry).init(allocator),
            .alias_to_target = std.StringHashMap([]const u8).init(allocator),
            .target_aliases = std.StringHashMap(std.ArrayList([]const u8)).init(allocator),
            .unsupported_extensions = std.StringHashMap(void).init(allocator),
            .extensions = .empty,
        };
        for (INITIAL_UNSUPPORTED_EXTENSIONS) |e| {
            try r.unsupported_extensions.put(e, {});
        }
        return r;
    }

    fn registerType(self: *Registry, name: []const u8, data: TypeData, requires: []const []const u8) !*TypeEntry {
        const entry = try self.allocator.create(TypeEntry);
        entry.* = .{
            .name = name,
            .data = data,
        };
        for (requires) |req| {
            try entry.requires.append(self.allocator, req);
        }
        try self.types.put(name, entry);
        if (!self.target_aliases.contains(name)) {
            try self.target_aliases.put(name, .empty);
        }
        return entry;
    }

    fn registerAlias(self: *Registry, name: []const u8, alias: []const u8) !void {
        try self.alias_to_target.put(name, alias);
        const gop = try self.target_aliases.getOrPut(alias);
        if (!gop.found_existing) {
            gop.value_ptr.* = .empty;
        }
        try gop.value_ptr.append(self.allocator, name);
    }

    fn getType(self: *const Registry, name: []const u8) ?*TypeEntry {
        if (self.types.get(name)) |t| return t;
        if (self.alias_to_target.get(name)) |target| {
            return self.getType(target);
        }
        return null;
    }

    fn requireType(self: *Registry, t: *TypeEntry) void {
        if (t.required) return;
        t.required = true;
        for (t.requires.items) |req_name| {
            if (self.getType(req_name)) |dep| {
                if (dep != t) self.requireType(dep);
            }
        }
    }

    fn setOrder(self: *Registry, t: *TypeEntry, order: i32) void {
        if (order < t.order) return;
        t.order = order + 1;
        for (t.requires.items) |req_name| {
            if (self.getType(req_name)) |dep| {
                if (dep != t) self.setOrder(dep, t.order);
            }
        }
    }

    const TypeFilter = enum {
        all_types,
        constants_and_defines,
        handles,
        flags,
        enums,
        records_and_funcptrs,
        records_only,
        functions_only,
    };

    fn collectTypes(
        self: *const Registry,
        filter_kind: TypeFilter,
        by_name: bool,
        required_only: bool,
    ) ![]*TypeEntry {
        var list: std.ArrayList(*TypeEntry) = .empty;
        var it = self.types.valueIterator();
        while (it.next()) |ptr| {
            const t = ptr.*;
            if (required_only and !t.required) continue;
            const match = switch (filter_kind) {
                .all_types => true,
                .constants_and_defines => t.data == .constant or t.data == .define,
                .handles => t.data == .handle,
                .flags => t.data == .flags,
                .enums => t.data == .enum_type,
                .records_and_funcptrs => t.data == .record or t.data == .func_pointer,
                .records_only => t.data == .record,
                .functions_only => t.data == .function,
            };
            if (match) try list.append(self.allocator, t);
        }

        const SortCtx = struct {
            by_name: bool,
            fn lessThan(ctx: @This(), a: *TypeEntry, b: *TypeEntry) bool {
                if (!ctx.by_name and a.order != b.order) {
                    return a.order > b.order; // descending order (-type.order)
                }
                return std.mem.order(u8, a.name, b.name) == .lt;
            }
        };
        std.mem.sort(*TypeEntry, list.items, SortCtx{ .by_name = by_name }, SortCtx.lessThan);
        return list.toOwnedSlice(self.allocator);
    }

    fn appendTypeAliases(self: *const Registry, out: *std.ArrayList(u8), name: []const u8, suffix: []const u8) !void {
        const list = self.target_aliases.get(name) orelse return;
        if (list.items.len == 0) return;
        try out.print(self.allocator, "typedef {s}{s} ", .{ name, suffix });
        for (list.items, 0..) |al, i| {
            if (i > 0) try out.appendSlice(self.allocator, ", ");
            try out.print(self.allocator, "{s}{s}", .{ al, suffix });
        }
        try out.appendSlice(self.allocator, ";\n");
    }

    // ---- Record queries ----

    fn getStructExtensions(self: *Registry, rec_entry: *TypeEntry) ![]*TypeEntry {
        const rec = &rec_entry.data.record;
        if (rec.struct_extensions) |list| return list.items;
        var list: std.ArrayList(*TypeEntry) = .empty;
        const all_recs = try self.collectTypes(.records_only, true, true);
        for (all_recs) |cand| {
            if (cand.needsExposing()) {
                if (sliceContains(cand.data.record.structextends, rec_entry.name)) {
                    try list.append(self.allocator, cand);
                }
            }
        }
        rec.struct_extensions = list;
        return rec.struct_extensions.?.items;
    }

    fn getStructChildren(self: *Registry, rec_entry: *TypeEntry) ![]*TypeEntry {
        const rec = &rec_entry.data.record;
        if (rec.struct_children) |list| return list.items;
        var list: std.ArrayList(*TypeEntry) = .empty;
        const all_recs = try self.collectTypes(.records_only, true, true);
        for (all_recs) |cand| {
            if (cand.needsExposing()) {
                if (cand.data.record.parentstruct) |ps| {
                    if (std.mem.eql(u8, ps, rec_entry.name)) {
                        try list.append(self.allocator, cand);
                    }
                }
            }
        }
        rec.struct_children = list;
        return rec.struct_children.?.items;
    }

    fn isPolymorphic(self: *Registry, entry: *TypeEntry) bool {
        if (entry.data != .record) return false;
        const children = self.getStructChildren(entry) catch return false;
        return children.len > 0;
    }

    fn recordNeedsAlignment(self: *Registry, entry: *TypeEntry) bool {
        for (entry.data.record.members.items) |*m| {
            if (std.mem.eql(u8, entry.name, m.type_name)) continue;
            if (m.needsAlignment(self)) return true;
        }
        return false;
    }

    fn recordIsWrapped(self: *Registry, entry: *TypeEntry) bool {
        for (entry.data.record.members.items) |*m| {
            if (std.mem.eql(u8, entry.name, m.type_name)) continue;
            if (m.isWrapped(self)) return true;
        }
        return false;
    }

    fn recordNeedsWin32Type(self: *Registry, entry: *TypeEntry) bool {
        if (std.mem.eql(u8, entry.name, "VkAllocationCallbacks")) return false;
        for (entry.data.record.members.items) |*m| {
            if (std.mem.eql(u8, entry.name, m.type_name)) continue;
            if (m.isPointer() or m.isPointerSize(self)) return true;
            if (m.needsAlignment(self)) return true;
            if (m.isStruct(self) or m.isUnion(self)) {
                if (self.recordNeedsWin32Type(m.resolveType(self).?)) return true;
            }
        }
        return false;
    }

    fn recordNeedsExtensionsConversion(self: *Registry, entry: *TypeEntry, conv: bool, direction: Direction) bool {
        const exts = self.getStructExtensions(entry) catch return false;
        if (direction == .input and sliceContains(&STRUCT_CHAIN_CONVERSIONS_KEYS, entry.name)) {
            return exts.len > 0;
        }
        const next_idx = entry.data.record.chain_next_idx orelse return false;
        var is_const = entry.data.record.members.items[next_idx].isConst();
        if (std.mem.eql(u8, entry.name, "VkOpticalFlowSessionCreateInfoNV") or
            std.mem.eql(u8, entry.name, "VkDescriptorBufferBindingInfoEXT"))
        {
            is_const = true;
        }
        for (exts) |e| {
            if (self.recordNeedsConversion(e, conv, .host, direction, is_const, false)) return true;
            if (direction == .input) {
                if (self.recordNeedsConversion(e, conv, .host, .output, is_const, false)) return true;
            }
        }
        return false;
    }

    fn recordNeedsChildrenConversion(self: *Registry, entry: *TypeEntry, conv: bool, direction: Direction, is_const: bool) bool {
        const children = self.getStructChildren(entry) catch return false;
        for (children) |c| {
            if (self.recordNeedsConversion(c, conv, .host, direction, is_const, false)) return true;
        }
        return false;
    }

    fn recordNeedsConversion(self: *Registry, entry: *TypeEntry, conv: bool, unwrap: Unwrap, direction: Direction, is_const: bool, check_extensions: bool) bool {
        if (std.mem.eql(u8, entry.name, "VkAllocationCallbacks")) return false;
        if (direction == .input and std.mem.eql(u8, entry.name, "VkPerformanceValueDataINTEL")) return false;
        if (direction == .output and std.mem.startsWith(u8, entry.name, "VkClusterAccelerationStructure")) return false;

        var needs_output_copy = false;
        for (entry.data.record.members.items) |*m| {
            if (std.mem.eql(u8, entry.name, m.type_name)) continue;
            if (m.isGenericHandle() and !check_extensions) continue;

            if (std.mem.eql(u8, m.name, "next")) {
                if (conv and direction == .input) return true;
                if (direction == .input and self.recordNeedsConversion(entry, conv, unwrap, .output, is_const, true)) {
                    return true;
                }
                continue;
            }

            if (!m.isPointer() or std.mem.eql(u8, m.type_name, "void")) {
                if (direction == .input) {
                    if (m.returnedonly) continue;
                } else {
                    if (is_const or m.isConst()) continue;
                }
            }

            if (conv and (direction == .input or !is_const)) {
                if (m.isPointer() or m.isPointerSize(self)) return true;
                if (!m.isStruct(self) and m.needsAlignment(self)) return true;
            }

            if (self.memberNeedsConversion(m, conv, unwrap, direction, is_const)) return true;

            if (direction == .output and !m.isPointer() and !is_const and !m.isConst()) {
                needs_output_copy = true;
            }
        }

        if (needs_output_copy and self.recordNeedsConversion(entry, conv, unwrap, .input, check_extensions, true)) {
            return true;
        }
        if (check_extensions and self.recordNeedsChildrenConversion(entry, conv, direction, is_const)) {
            return true;
        }
        return check_extensions and self.recordNeedsExtensionsConversion(entry, conv, direction);
    }

    fn recordNeedsAlloc(self: *Registry, entry: *TypeEntry, conv: bool, unwrap: Unwrap) bool {
        if (self.isPolymorphic(entry)) return true;
        if (self.recordNeedsExtensionsConversion(entry, conv, .input)) return true;
        for (entry.data.record.members.items) |*m| {
            if (std.mem.eql(u8, entry.name, m.type_name)) continue;
            if (m.needsAlloc(self, conv, unwrap, false)) return true;
        }
        return false;
    }

    fn memberNeedsConversion(self: *Registry, m: *const Variable, conv: bool, unwrap: Unwrap, direction: Direction, struct_const: bool) bool {
        if (m.isUnion(self) and m.selector == null) return false;
        const is_const = if (m.isPointer()) m.isConst() else struct_const;

        if (direction == .output and is_const and !m.isStruct(self)) return false;

        if (direction == .input) {
            if (!m.isPointer() and m.returnedonly) return false;
            if (conv and m.isDynamicArray() and m.pointer_array) return true;
        }

        if (m.isHandle(self)) {
            const h = &m.resolveType(self).?.data.handle;
            if (h.isWrapped() and m.isDynamicArray()) return true;
            if (conv and h.isDispatchable() and m.isStaticArray()) return true;
            return unwrap != .none and h.isWrapped();
        } else if (m.isGenericHandle()) {
            return unwrap != .none;
        } else if (m.isStruct(self) or m.isUnion(self)) {
            if (self.recordNeedsConversion(m.resolveType(self).?, conv, unwrap, direction, is_const, true)) {
                return true;
            }
        }

        if (direction == .input and m.isPointer() and
            self.memberNeedsConversion(m, conv, unwrap, .output, struct_const))
        {
            return true;
        }
        return false;
    }

    fn paramNeedsConversion(self: *Registry, p: *const Variable, conv: bool, unwrap: Unwrap, direction: Direction) bool {
        if (p.isPointerPointer() and !std.mem.eql(u8, p.type_name, "void")) {
            if (direction == .input or !p.isConst()) return conv;
        }
        if (p.isStruct(self)) {
            return self.recordNeedsConversion(p.resolveType(self).?, conv, unwrap, direction, p.isConst(), true);
        }
        if (p.isHandle(self)) {
            const h = &p.resolveType(self).?.data.handle;
            if (!p.isDynamicArray() and !p.isStaticArray()) {
                return conv and p.isPointer() and h.isDispatchable();
            }
            var param_dir: Direction = if (p.isConst()) .input else .output;
            if (std.mem.eql(u8, p.name, "pCommandBuffers")) param_dir = .input;
            if (direction != param_dir) return false;
            if (unwrap != .none and h.isWrapped()) return true;
            if (conv and h.isDispatchable()) return true;
        } else if (p.isPointer() and p.isPointerSize(self)) {
            return conv;
        }
        return false;
    }

    fn paramNeedsVariable(self: *Registry, p: *const Variable, conv: bool, unwrap: Unwrap) bool {
        return self.paramNeedsConversion(p, conv, unwrap, .input) or
            self.paramNeedsConversion(p, conv, unwrap, .output);
    }

    // ---- XML Parsing ----

    fn parseXml(self: *Registry, root: *const xml.Element) !void {
        if (root.find("comment")) |c| {
            self.copyright = c.textSlice();
        }
        try self.parseEnums(root);
        try self.parseTypes(root);
        try self.parseCommands(root);
        try self.parseFeatures(root);
        try self.parseExtensions(root);

        const all_enums = try self.collectTypes(.enums, false, true);
        for (all_enums) |e| {
            e.data.enum_type.fixup64BitAliases();
        }
        try self.matchObjectTypes();
    }

    fn parseEnums(self: *Registry, root: *const xml.Element) !void {
        for (root.children.items) |child| {
            if (!std.mem.eql(u8, child.tag, "enums")) continue;
            if (!isApiSupported(child)) continue;

            const name = child.getAttr("name") orelse continue;
            const kind = child.getAttr("type");
            if (kind != null and (std.mem.eql(u8, kind.?, "enum") or std.mem.eql(u8, kind.?, "bitmask"))) {
                const bw_str = child.getAttr("bitwidth") orelse "32";
                const bw = try std.fmt.parseInt(u32, bw_str, 10);
                var ed = EnumData{ .bitwidth = bw };
                var has_max = false;
                for (child.children.items) |en| {
                    if (!std.mem.eql(u8, en.tag, "enum")) continue;
                    if (!isApiSupported(en)) continue;
                    const ev = try EnumValue.fromXml(en, null);
                    if (ev.value == 0x7fffffff) has_max = true;
                    try ed.values.append(self.allocator, ev);
                }
                if (bw == 32 and !has_max) {
                    const sc = try snakeCaseAlloc(self.allocator, name);
                    var upper = try self.allocator.alloc(u8, sc.len + "_MAX_ENUM".len);
                    for (sc, 0..) |ch, idx| upper[idx] = std.ascii.toUpper(ch);
                    @memcpy(upper[sc.len..], "_MAX_ENUM");
                    try ed.addValue(self.allocator, try EnumValue.init(upper, "0x7fffffff", null, null));
                }
                _ = try self.registerType(name, .{ .enum_type = ed }, &.{});
            } else {
                for (child.children.items) |en| {
                    if (!std.mem.eql(u8, en.tag, "enum")) continue;
                    const cname = en.getAttr("name") orelse continue;
                    const cval = en.getAttr("alias") orelse en.getAttr("value") orelse continue;
                    const def_val = try std.fmt.allocPrint(self.allocator, "#define {s} {s}", .{ cname, cval });
                    _ = try self.registerType(cname, .{ .constant = .{ .value = def_val } }, &.{});
                }
            }
        }
    }

    fn parseDefine(self: *Registry, def_elem: *const xml.Element) !void {
        const raw = try def_elem.innerTextWithTailAlloc(self.allocator);
        // Strip // comments including preceding whitespace (matching Python re.sub(r"\s*//.*$", "", value, flags=re.M))
        var cleaned: std.ArrayList(u8) = .empty;
        var i: usize = 0;
        while (i < raw.len) {
            if (i + 1 < raw.len and raw[i] == '/' and raw[i + 1] == '/') {
                while (cleaned.items.len > 0) {
                    const last = cleaned.items[cleaned.items.len - 1];
                    if (last == ' ' or last == '\t' or last == '\r' or last == '\n') {
                        _ = cleaned.pop();
                    } else break;
                }
                while (i < raw.len and raw[i] != '\n') : (i += 1) {}
            } else {
                try cleaned.append(self.allocator, raw[i]);
                i += 1;
            }
        }
        var value = std.mem.trim(u8, cleaned.items, " \t\r\n");
        if (std.mem.indexOf(u8, value, "#define XR_USE_64_BIT_PTR_DEFINES") != null) {
            value = "#define XR_USE_64_BIT_PTR_DEFINES 0";
        }

        const name_from_tag = def_elem.findText("name");
        const name = if (name_from_tag != null and name_from_tag.?.len > 0)
            name_from_tag.?
        else
            try extractDefineName(self.allocator, value);

        var req_elems: std.ArrayList(*xml.Element) = .empty;
        try def_elem.collectTagRecursive(self.allocator, "type", &req_elems);
        var reqs: std.ArrayList([]const u8) = .empty;
        for (req_elems.items) |re| {
            try reqs.append(self.allocator, re.textSlice());
        }

        _ = try self.registerType(name, .{ .define = .{ .value = try self.allocator.dupe(u8, value) } }, reqs.items);
    }

    fn extractDefineName(allocator: std.mem.Allocator, value: []const u8) ![]const u8 {
        var flat: std.ArrayList(u8) = .empty;
        for (value) |c| {
            if (c != '\n') try flat.append(allocator, c);
        }
        const s = flat.items;
        // #define <name>
        if (std.mem.indexOf(u8, s, "#define")) |pos| {
            var p = pos + "#define".len;
            while (p < s.len and std.ascii.isWhitespace(s[p])) : (p += 1) {}
            const start = p;
            while (p < s.len and (std.ascii.isAlphanumeric(s[p]) or s[p] == '_')) : (p += 1) {}
            if (p > start) return allocator.dupe(u8, s[start..p]);
        }
        // typedef ... <name>;
        if (std.mem.indexOf(u8, s, "typedef")) |pos| {
            if (std.mem.indexOfScalarPos(u8, s, pos, ';')) |semi| {
                var end = semi;
                while (end > pos and !(std.ascii.isAlphanumeric(s[end - 1]) or s[end - 1] == '_')) : (end -= 1) {}
                var start = end;
                while (start > pos and (std.ascii.isAlphanumeric(s[start - 1]) or s[start - 1] == '_')) : (start -= 1) {}
                if (end > start) return allocator.dupe(u8, s[start..end]);
            }
        }
        // struct <name>;
        if (std.mem.indexOf(u8, s, "struct")) |pos| {
            var p = pos + "struct".len;
            while (p < s.len and std.ascii.isWhitespace(s[p])) : (p += 1) {}
            const start = p;
            while (p < s.len and (std.ascii.isAlphanumeric(s[p]) or s[p] == '_')) : (p += 1) {}
            if (p > start and p < s.len and s[p] == ';') return allocator.dupe(u8, s[start..p]);
        }
        return allocator.dupe(u8, s);
    }

    fn parseMember(self: *Registry, member: *const xml.Element, returnedonly: bool) !Variable {
        const name_elem = member.find("name") orelse return error.MissingMemberName;
        const type_elem = member.find("type");

        var const_str: []const u8 = "";
        var struct_fwd_decl = false;
        if (member.textSlice().len > 0) {
            if (std.mem.indexOf(u8, member.textSlice(), "const") != null) const_str = "const ";
            if (std.mem.indexOf(u8, member.textSlice(), "struct") != null) struct_fwd_decl = true;
        }

        var member_type: []const u8 = "";
        var pointer: ?[]const u8 = null;
        if (type_elem) |te| {
            member_type = te.textSlice();
            const trimmed = std.mem.trim(u8, te.tailSlice(), " \t\r\n");
            if (trimmed.len > 0) pointer = trimmed;
        }

        const name_tail = std.mem.trim(u8, name_elem.tailSlice(), " \t\r\n");
        var bit_width: ?u32 = null;
        if (name_tail.len > 0 and name_tail[0] == ':') {
            bit_width = try std.fmt.parseInt(u32, name_tail[1..], 10);
        }

        var dyn_array_len: DynArrayLen = .none;
        var pointer_array = false;
        if (member.getAttr("len")) |len_attr| {
            if (std.mem.indexOfScalar(u8, len_attr, ',')) |comma| {
                dyn_array_len = .{ .expr = len_attr[0..comma] };
                pointer_array = true;
            } else {
                dyn_array_len = .{ .expr = len_attr };
            }
        } else if (pointer != null) {
            dyn_array_len = .{ .fixed = 1 };
        }

        const array_lens = try parseArrayLens(self.allocator, member);

        var selection: std.ArrayList([]const u8) = .empty;
        if (member.getAttr("selection")) |sel_str| {
            var it = std.mem.splitScalar(u8, sel_str, ',');
            while (it.next()) |s| try selection.append(self.allocator, s);
        }

        return .{
            .const_str = const_str,
            .type_name = member_type,
            .name = name_elem.textSlice(),
            .pointer = pointer,
            .array_lens = array_lens,
            .dyn_array_len = dyn_array_len,
            .pointer_array = pointer_array,
            .object_type = member.getAttr("objecttype"),
            .optional = member.getAttr("optional") != null,
            .returnedonly = returnedonly,
            .selection = try selection.toOwnedSlice(self.allocator),
            .selector = member.getAttr("selector"),
            .struct_fwd_decl = struct_fwd_decl,
            .values = member.getAttr("values"),
            .bit_width = bit_width,
        };
    }

    fn parseRecord(self: *Registry, struct_elem: *const xml.Element) !void {
        const name = struct_elem.getAttr("name") orelse return error.MissingRecordName;
        const category = struct_elem.getAttr("category") orelse "struct";
        var returnedonly = struct_elem.hasAttr("returnedonly");
        if (!returnedonly and std.mem.eql(u8, name, "XrEventDataBuffer")) {
            returnedonly = true;
        }

        var members: std.ArrayList(Variable) = .empty;
        for (struct_elem.children.items) |ch| {
            if (!std.mem.eql(u8, ch.tag, "member")) continue;
            if (!isApiSupported(ch)) continue;
            try members.append(self.allocator, try self.parseMember(ch, returnedonly));
        }

        // Don't flag dynamic arrays with input/output lengths as returnedonly
        for (members.items) |*m| {
            if (m.returnedonly) {
                if (m.dyn_array_len == .expr) {
                    const target_len = m.dyn_array_len.expr;
                    for (members.items) |*other| {
                        if (std.mem.eql(u8, other.name, target_len)) {
                            other.returnedonly = false;
                        }
                    }
                }
                if (m.isDynamicArray()) {
                    m.returnedonly = false;
                }
            }
        }

        var structextends: std.ArrayList([]const u8) = .empty;
        if (struct_elem.getAttr("structextends")) |se| {
            var it = std.mem.splitScalar(u8, se, ',');
            while (it.next()) |s| try structextends.append(self.allocator, s);
        }

        var parentstruct = struct_elem.getAttr("parentstruct");
        if (parentstruct) |ps| {
            if (std.mem.eql(u8, ps, "XrEventDataBaseHeader")) {
                parentstruct = "XrEventDataBuffer";
            }
        }

        var reqs: std.ArrayList([]const u8) = .empty;
        var chain_type_idx: ?usize = null;
        var chain_next_idx: ?usize = null;
        for (members.items, 0..) |m, idx| {
            try reqs.append(self.allocator, m.type_name);
            if (std.mem.eql(u8, m.name, "type")) chain_type_idx = idx;
            if (std.mem.eql(u8, m.name, "next")) chain_next_idx = idx;
        }

        const entry = try self.registerType(name, .{
            .record = .{
                .is_union = std.mem.eql(u8, category, "union"),
                .members = members,
                .structextends = try structextends.toOwnedSlice(self.allocator),
                .parentstruct = parentstruct,
                .chain_type_idx = chain_type_idx,
                .chain_next_idx = chain_next_idx,
            },
        }, reqs.items);

        for (entry.data.record.members.items) |*m| {
            m.parent_record = entry;
        }
    }

    fn parseParameter(self: *Registry, param: *const xml.Element) !Variable {
        const name_elem = param.find("name") orelse return error.MissingParamName;
        const type_elem = param.find("type") orelse return error.MissingParamType;
        const array_lens = try parseArrayLens(self.allocator, param);

        var dyn_array_len: DynArrayLen = .none;
        var pointer_array = false;
        if (param.getAttr("len")) |len_attr| {
            if (std.mem.indexOfScalar(u8, len_attr, ',')) |comma| {
                dyn_array_len = .{ .expr = len_attr[0..comma] };
                pointer_array = true;
            } else {
                dyn_array_len = .{ .expr = len_attr };
            }
        }

        const const_str: []const u8 = if (param.textSlice().len > 0) blk: {
            const tr = std.mem.trim(u8, param.textSlice(), " \t\r\n");
            break :blk try std.fmt.allocPrint(self.allocator, "{s} ", .{tr});
        } else "";

        const tail_trim = std.mem.trim(u8, type_elem.tailSlice(), " \t\r\n");
        const pointer: ?[]const u8 = if (tail_trim.len > 0) tail_trim else null;
        const opt_attr = param.getAttr("optional");
        const optional = opt_attr != null and std.mem.startsWith(u8, opt_attr.?, "true");

        var v = Variable{
            .const_str = const_str,
            .type_name = type_elem.textSlice(),
            .name = name_elem.textSlice(),
            .pointer = pointer,
            .array_lens = array_lens,
            .dyn_array_len = dyn_array_len,
            .pointer_array = pointer_array,
            .object_type = param.getAttr("objecttype"),
            .optional = optional,
        };
        v.setFormatString(self);
        return v;
    }

    fn parseFunction(self: *Registry, elem: *const xml.Element, is_pointer: bool) !void {
        var params: std.ArrayList(Variable) = .empty;
        var params_text: ?[]const u8 = null;
        var func_name: []const u8 = undefined;
        var func_type: []const u8 = undefined;

        const proto = elem.find("proto");
        if (proto == null and is_pointer) {
            var begin: ?[]const u8 = null;
            for (elem.children.items) |ch| {
                if (!std.mem.eql(u8, ch.tag, "type")) continue;
                const is_const = begin != null and std.mem.indexOf(u8, begin.?, "const") != null;
                const t_name = ch.textSlice();
                const tail = ch.tailSlice();

                var line0 = tail;
                var line1: ?[]const u8 = null;
                if (std.mem.indexOf(u8, tail, ",\n")) |sep| {
                    line0 = tail[0..sep];
                    line1 = std.mem.trim(u8, tail[sep + 2 ..], " \t\r\n");
                }

                var pointer_str: ?[]const u8 = null;
                var pname: []const u8 = undefined;
                if (line0.len > 0 and line0[0] == '*') {
                    pointer_str = "*";
                    pname = std.mem.trim(u8, line0[1..], " \t\r\n");
                } else {
                    pname = std.mem.trim(u8, line0, " \t\r\n");
                }
                if (std.mem.indexOf(u8, pname, ");")) |end_idx| {
                    pname = pname[0..end_idx];
                }
                begin = line1;

                var v = Variable{
                    .const_str = if (is_const) "const " else "",
                    .type_name = t_name,
                    .name = pname,
                    .pointer = pointer_str,
                };
                v.setFormatString(self);
                try params.append(self.allocator, v);
            }

            func_type = elem.textSlice();
            func_name = elem.findText("name") orelse return error.MissingFuncPtrName;
            if (params.items.len == 0) {
                const chunks = try elem.iterTextAlloc(self.allocator);
                if (chunks.len >= 3) {
                    const chunk = chunks[2];
                    if (std.mem.indexOfScalar(u8, chunk, '(')) |lp| {
                        if (std.mem.indexOfScalarPos(u8, chunk, lp + 1, ')')) |rp| {
                            params_text = chunk[lp + 1 .. rp];
                        }
                    }
                }
            }
        } else {
            const pr = proto.?;
            func_name = pr.findText("name") orelse return error.MissingProtoName;
            const inner = try pr.innerTextWithTailAlloc(self.allocator);
            // Replace func_name with "", remove '\n', strip
            var ft_buf: std.ArrayList(u8) = .empty;
            var pos: usize = 0;
            while (pos < inner.len) {
                if (std.mem.startsWith(u8, inner[pos..], func_name)) {
                    pos += func_name.len;
                } else if (inner[pos] == '\n') {
                    pos += 1;
                } else {
                    try ft_buf.append(self.allocator, inner[pos]);
                    pos += 1;
                }
            }
            func_type = std.mem.trim(u8, ft_buf.items, " \t\r\n");

            for (elem.children.items) |ch| {
                if (!std.mem.eql(u8, ch.tag, "param")) continue;
                if (!isApiSupported(ch)) continue;
                try params.append(self.allocator, try self.parseParameter(ch));
            }
        }

        try self.registerFunction(func_name, func_type, params, params_text, is_pointer);
    }

    fn registerFunction(
        self: *Registry,
        func_name: []const u8,
        func_type: []const u8,
        params: std.ArrayList(Variable),
        params_text: ?[]const u8,
        is_pointer: bool,
    ) !void {
        var reqs: std.ArrayList([]const u8) = .empty;
        try reqs.append(self.allocator, func_type);
        for (params.items) |p| try reqs.append(self.allocator, p.type_name);
        if (std.mem.eql(u8, func_name, "PFN_xrCreateApiLayerInstance")) {
            try reqs.append(self.allocator, "XrInstanceCreateInfo");
        } else if (std.mem.eql(u8, func_name, "PFN_xrGetInstanceProcAddr")) {
            try reqs.append(self.allocator, "PFN_xrVoidFunction");
        }

        const unwrap: Unwrap = if (sliceContains(&MANUAL_UNIX_THUNKS, func_name) or
            sliceContains(&USER_DRIVER_FUNCS, func_name))
            .none
        else
            .host;

        const fd = FunctionData{
            .ret_type = func_type,
            .params = params,
            .params_text = params_text,
            .dispatch = true,
            .unwrap = unwrap,
        };
        const td: TypeData = if (is_pointer) .{ .func_pointer = fd } else .{ .function = fd };
        _ = try self.registerType(func_name, td, reqs.items);
    }

    fn parseTypes(self: *Registry, root: *const xml.Element) !void {
        for (root.children.items) |types_elem| {
            if (!std.mem.eql(u8, types_elem.tag, "types")) continue;
            for (types_elem.children.items) |t| {
                if (!std.mem.eql(u8, t.tag, "type")) continue;
                if (!isApiSupported(t)) continue;

                const category = t.getAttr("category");
                const requires = t.getAttr("requires");
                const name_opt = t.findText("name") orelse t.findText("proto/name") orelse t.getAttr("name");
                const name = name_opt orelse "";

                if (std.mem.eql(u8, name, "CAMetalLayer")) {
                    _ = try self.registerType(name, .{
                        .define = .{ .value = "#ifdef __OBJC__\n@class CAMetalLayer;\n#else\ntypedef struct __CAMetalLayer CAMetalLayer;\n#endif" },
                    }, &.{});
                    continue;
                }
                if (t.getAttr("alias")) |alias| {
                    try self.registerAlias(name, alias);
                    continue;
                }

                if (category) |cat| {
                    if (std.mem.eql(u8, cat, "basetype") or std.mem.eql(u8, cat, "define")) {
                        try self.parseDefine(t);
                    } else if (std.mem.eql(u8, cat, "bitmask")) {
                        const req_slice: []const []const u8 = if (requires) |r| &.{r} else &.{};
                        _ = try self.registerType(name, .{
                            .flags = .{ .base_type = t.findText("type") },
                        }, req_slice);
                    } else if (std.mem.eql(u8, cat, "funcpointer")) {
                        try self.parseFunction(t, true);
                    } else if (std.mem.eql(u8, cat, "handle")) {
                        const hname = t.findText("name") orelse return error.MissingHandleName;
                        const htype = t.findText("type") orelse return error.MissingHandleType;
                        _ = try self.registerType(hname, .{
                            .handle = .{
                                .name = hname,
                                .def_macro = htype,
                                .parent = t.getAttr("parent"),
                            },
                        }, &.{});
                    } else if (std.mem.eql(u8, cat, "struct") or std.mem.eql(u8, cat, "union")) {
                        try self.parseRecord(t);
                    } else if (name.len > 0 and !self.types.contains(name)) {
                        _ = try self.registerType(name, .{ .plain = {} }, &.{});
                    }
                } else if (name.len > 0 and !self.types.contains(name)) {
                    _ = try self.registerType(name, .{ .plain = {} }, &.{});
                }
            }
        }

        // Refresh format strings for any funcpointer params now that all types are registered
        var it = self.types.valueIterator();
        while (it.next()) |ptr| {
            const entry = ptr.*;
            self.setOrder(entry, 0);
            if (entry.data == .func_pointer) {
                for (entry.data.func_pointer.params.items) |*p| p.setFormatString(self);
            }
        }
    }

    fn parseCommands(self: *Registry, root: *const xml.Element) !void {
        var alias_cmds: std.ArrayList(*xml.Element) = .empty;

        for (root.children.items) |cmds_elem| {
            if (!std.mem.eql(u8, cmds_elem.tag, "commands")) continue;
            for (cmds_elem.children.items) |cmd| {
                if (!isApiSupported(cmd)) continue;
                if (cmd.getAttr("alias") != null) {
                    try alias_cmds.append(self.allocator, cmd);
                    continue;
                }
                try self.parseFunction(cmd, false);
            }
        }

        for (alias_cmds.items) |cmd| {
            const alias_name = cmd.getAttr("alias").?;
            const func_name = cmd.getAttr("name").?;
            const target = self.getType(alias_name) orelse continue;
            var cloned_params: std.ArrayList(Variable) = .empty;
            for (target.data.function.params.items) |p| {
                try cloned_params.append(self.allocator, p);
            }
            try self.registerFunction(func_name, target.data.function.ret_type, cloned_params, null, false);
        }
    }

    fn processEnumAlias(self: *Registry, enum_elem: *const xml.Element, ext_elem: *const xml.Element) !void {
        if (enum_elem.getAttr("extends")) |extends_name| {
            const ename = enum_elem.getAttr("name") orelse return;
            const all_enums = try self.collectTypes(.enums, false, true);
            var referenced = false;
            outer: for (all_enums) |en| {
                for (en.data.enum_type.values.items) |v| {
                    if (v.alias) |al| {
                        if (std.mem.eql(u8, al, ename)) {
                            referenced = true;
                            break :outer;
                        }
                    }
                }
            }
            if (referenced) {
                if (self.getType(extends_name)) |target| {
                    try target.data.enum_type.addValue(self.allocator, try EnumValue.fromXml(enum_elem, ext_elem));
                }
            }
        } else if (enum_elem.getAttr("alias")) |alias| {
            const cname = enum_elem.getAttr("name") orelse return;
            const def_val = try std.fmt.allocPrint(self.allocator, "#define {s} {s}", .{ cname, alias });
            _ = try self.registerType(cname, .{ .constant = .{ .value = def_val } }, &.{});
        }
    }

    fn processEnumValue(self: *Registry, enum_elem: *const xml.Element, ext_elem: ?*const xml.Element) !void {
        if (enum_elem.getAttr("extends")) |extends_name| {
            if (self.getType(extends_name)) |target| {
                try target.data.enum_type.addValue(self.allocator, try EnumValue.fromXml(enum_elem, ext_elem));
            }
        } else if (enum_elem.getAttr("value")) |val| {
            const cname = enum_elem.getAttr("name") orelse return;
            const def_val = try std.fmt.allocPrint(self.allocator, "#define {s} {s}", .{ cname, val });
            _ = try self.registerType(cname, .{ .constant = .{ .value = def_val } }, &.{});
        }
    }

    fn parseFeatures(self: *Registry, root: *const xml.Element) !void {
        for (root.children.items) |feat| {
            if (!std.mem.eql(u8, feat.tag, "feature")) continue;
            if (!isApiSupported(feat)) continue;
            for (feat.children.items) |req| {
                if (!std.mem.eql(u8, req.tag, "require")) continue;
                for (req.children.items) |tag| {
                    if (std.mem.eql(u8, tag.tag, "comment")) continue;
                    if (tag.getAttr("name")) |n| {
                        if (self.getType(n)) |t| self.requireType(t);
                    }
                    if (std.mem.eql(u8, tag.tag, "enum")) {
                        try self.processEnumValue(tag, null);
                    }
                }
            }
        }
    }

    fn parseExtensions(self: *Registry, root: *const xml.Element) !void {
        var exts_map = std.StringHashMap(*xml.Element).init(self.allocator);
        var exts_order: std.ArrayList([]const u8) = .empty;

        for (root.children.items) |exts_parent| {
            if (!std.mem.eql(u8, exts_parent.tag, "extensions")) continue;
            for (exts_parent.children.items) |ext| {
                if (!std.mem.eql(u8, ext.tag, "extension")) continue;
                const name = ext.getAttr("name") orelse continue;
                try exts_map.put(name, ext);
                try exts_order.append(self.allocator, name);
            }
        }

        // Transitive unsupported-extension propagation (post-order DFS over depends/requires/features)
        var seen = std.StringHashMap(void).init(self.allocator);
        for (exts_order.items) |name| {
            try self.visitExtensionDeps(name, &exts_map, &seen);
        }

        // Process each extension in XML order
        for (exts_order.items) |name| {
            const ext_elem = exts_map.get(name).?;
            const protect = ext_elem.getAttr("protect");
            const platform = ext_elem.getAttr("platform");

            const is_supported = !self.unsupported_extensions.contains(name) and
                (protect == null or sliceContains(&ALLOWED_PROTECTS, protect.?));
            const is_exposed = (platform == null or !sliceContains(&UNEXPOSED_PLATFORMS, platform.?));

            const ext_obj = try self.allocator.create(Extension);
            ext_obj.* = .{
                .name = name,
                .ext_type = ext_elem.getAttr("type"),
                .is_supported = is_supported,
                .is_exposed = is_exposed,
                .is_core = false,
            };

            for (ext_elem.children.items) |req| {
                if (!std.mem.eql(u8, req.tag, "require")) continue;
                for (req.children.items) |cmd| {
                    if (!std.mem.eql(u8, cmd.tag, "command")) continue;
                    if (cmd.getAttr("name")) |cname| {
                        if (self.getType(cname)) |ct| {
                            try ct.addExtension(self.allocator, ext_obj);
                        }
                    }
                }
            }

            if (!ext_obj.is_supported) continue;

            for (ext_elem.children.items) |req| {
                if (!std.mem.eql(u8, req.tag, "require")) continue;
                for (req.children.items) |en| {
                    if (!std.mem.eql(u8, en.tag, "enum")) continue;
                    try self.processEnumAlias(en, ext_elem);
                }
            }

            for (ext_elem.children.items) |req| {
                if (!std.mem.eql(u8, req.tag, "require")) continue;
                for (req.children.items) |en| {
                    if (std.mem.eql(u8, en.tag, "enum")) {
                        try self.processEnumValue(en, ext_elem);
                    }
                }
                for (req.children.items) |ty| {
                    if (!std.mem.eql(u8, ty.tag, "type")) continue;
                    if (ty.getAttr("name")) |tname| {
                        if (self.getType(tname)) |t| {
                            try t.addExtension(self.allocator, ext_obj);
                            self.requireType(t);
                        }
                    }
                }
                for (req.children.items) |cmd| {
                    if (!std.mem.eql(u8, cmd.tag, "command")) continue;
                    if (cmd.getAttr("name")) |cname| {
                        if (self.getType(cname)) |t| self.requireType(t);
                    }
                }
            }

            if (ext_elem.hasAttr("type")) {
                try self.extensions.append(self.allocator, ext_obj);
            }
        }

        // Sort extensions alphabetically by name
        const ExtSort = struct {
            fn lessThan(_: void, a: *Extension, b: *Extension) bool {
                return std.mem.order(u8, a.name, b.name) == .lt;
            }
        };
        std.mem.sort(*Extension, self.extensions.items, {}, ExtSort.lessThan);
    }

    fn visitExtensionDeps(
        self: *Registry,
        name: []const u8,
        exts_map: *const std.StringHashMap(*xml.Element),
        seen: *std.StringHashMap(void),
    ) !void {
        if (seen.contains(name)) return;
        try seen.put(name, {});

        const ext = exts_map.get(name) orelse return;
        var deps: std.ArrayList([]const u8) = .empty;

        if (ext.getAttr("requires")) |req_str| {
            var it = std.mem.splitScalar(u8, req_str, ',');
            while (it.next()) |tok| {
                if (exts_map.contains(tok)) try deps.append(self.allocator, tok);
            }
        }
        if (ext.getAttr("depends")) |dep_str| {
            var i: usize = 0;
            while (i < dep_str.len) {
                while (i < dep_str.len and !(std.ascii.isAlphanumeric(dep_str[i]) or dep_str[i] == '_')) : (i += 1) {}
                const start = i;
                while (i < dep_str.len and (std.ascii.isAlphanumeric(dep_str[i]) or dep_str[i] == '_')) : (i += 1) {}
                if (i > start) {
                    const tok = dep_str[start..i];
                    if (exts_map.contains(tok)) try deps.append(self.allocator, tok);
                }
            }
        }
        for (ext.children.items) |req| {
            if (!std.mem.eql(u8, req.tag, "require")) continue;
            if (req.getAttr("feature")) |feat| {
                if (exts_map.contains(feat)) try deps.append(self.allocator, feat);
            }
        }

        for (deps.items) |d| {
            try self.visitExtensionDeps(d, exts_map, seen);
        }

        var dep_unsupported = false;
        for (deps.items) |d| {
            if (self.unsupported_extensions.contains(d)) {
                dep_unsupported = true;
                break;
            }
        }

        if (dep_unsupported) {
            try self.unsupported_extensions.put(name, {});
        } else {
            const plat = ext.getAttr("platform") orelse "win32";
            if (!std.mem.eql(u8, plat, "win32") and !sliceContains(&UNEXPOSED_PLATFORMS, plat)) {
                try self.unsupported_extensions.put(name, {});
            } else {
                const sup = ext.getAttr("supported") orelse "";
                var has_openxr = false;
                var sit = std.mem.splitScalar(u8, sup, ',');
                while (sit.next()) |s| {
                    if (std.mem.eql(u8, s, "openxr")) {
                        has_openxr = true;
                        break;
                    }
                }
                if (!has_openxr) {
                    try self.unsupported_extensions.put(name, {});
                }
            }
        }
    }

    fn matchObjectTypes(self: *Registry) !void {
        const obj_enum = self.getType("XrObjectType") orelse return;
        var map = std.StringHashMap([]const u8).init(self.allocator);
        const prefix = "XR_OBJECT_TYPE";
        for (obj_enum.data.enum_type.values.items) |v| {
            if (v.name.len <= prefix.len) continue;
            var key: std.ArrayList(u8) = .empty;
            try key.appendSlice(self.allocator, "XR");
            for (v.name[prefix.len..]) |c| {
                if (c != '_') try key.append(self.allocator, c);
            }
            try map.put(try key.toOwnedSlice(self.allocator), v.name);
        }

        const handles = try self.collectTypes(.handles, false, true);
        for (handles) |h| {
            var upper = try self.allocator.alloc(u8, h.name.len);
            for (h.name, 0..) |c, i| upper[i] = std.ascii.toUpper(c);
            h.data.handle.object_type = map.get(upper);
        }
    }

    // ---- Code Generation Helpers ----

    fn appendCopyright(self: *const Registry, out: *std.ArrayList(u8)) !void {
        try out.appendSlice(self.allocator, "/* Automatically generated from OpenXR xr.xml; DO NOT EDIT!\n");
        try out.appendSlice(self.allocator, " *\n");
        try out.appendSlice(self.allocator, " * This file is generated from OpenXR xr.xml file covered\n");
        try out.appendSlice(self.allocator, " * by the following copyright and permission notice:\n");
        var it = std.mem.splitScalar(u8, self.copyright, '\n');
        // Python splitlines() drops a trailing empty element if string ends with '\n'
        var lines: std.ArrayList([]const u8) = .empty;
        while (it.next()) |line| {
            try lines.append(self.allocator, std.mem.trimEnd(u8, line, " \r"));
        }
        if (lines.items.len > 0 and self.copyright.len > 0 and self.copyright[self.copyright.len - 1] == '\n') {
            _ = lines.pop();
        }
        for (lines.items) |line| {
            if (line.len == 0) {
                try out.appendSlice(self.allocator, " *\n");
            } else {
                try out.print(self.allocator, " * {s}\n", .{line});
            }
        }
        try out.appendSlice(self.allocator, " */\n\n");
    }

    fn appendRecordDefinition(self: *Registry, out: *std.ArrayList(u8), entry: *TypeEntry, suffix: []const u8) !void {
        const rec = &entry.data.record;
        const kind: []const u8 = if (rec.is_union) "union" else "struct";
        try out.print(self.allocator, "typedef {s} {s}{s}\n{{\n", .{ kind, entry.name, suffix });
        for (rec.members.items) |*m| {
            try out.appendSlice(self.allocator, "    ");
            try m.appendMemberDefinition(self, self.allocator, out, suffix);
            try out.appendSlice(self.allocator, ";\n");
        }
        try out.print(self.allocator, "}} {s}{s};\n", .{ entry.name, suffix });
        try self.appendTypeAliases(out, entry.name, suffix);
        try out.append(self.allocator, '\n');
    }

    fn appendPolymorphicUnion(self: *Registry, out: *std.ArrayList(u8), entry: *TypeEntry, suffix: []const u8) !void {
        if (!self.isPolymorphic(entry)) return;
        const children = try self.getStructChildren(entry);
        try out.print(self.allocator, "typedef union {s}{s}_any\n{{\n", .{ entry.name, suffix });
        try out.print(self.allocator, "    {s}{s} base;\n", .{ entry.name, suffix });
        for (children) |m| {
            try out.print(self.allocator, "    {s}{s} _{s}{s};\n", .{ m.name, suffix, m.name, suffix });
        }
        try out.print(self.allocator, "}} {s}{s}_any;\n\n", .{ entry.name, suffix });
    }

    fn appendPolymorphicElemSize(
        self: *Registry,
        out: *std.ArrayList(u8),
        entry: *TypeEntry,
        srcvar: []const u8,
        destvar1: []const u8,
        win32_1: bool,
        destvar2: ?[]const u8,
        win32_2: bool,
    ) !void {
        const rec = &entry.data.record;
        const chain_type_name = rec.members.items[rec.chain_type_idx.?].name;
        const s1: []const u8 = if (win32_1) "32" else "";
        const s2: []const u8 = if (win32_2) "32" else "";
        const children = try self.getStructChildren(entry);

        try out.print(self.allocator, "    switch({s}{s})\n    {{\n", .{ srcvar, chain_type_name });
        for (children) |m| {
            const ct_vals = m.data.record.members.items[m.data.record.chain_type_idx.?].values orelse "";
            try out.print(self.allocator, "    case {s}:\n", .{ct_vals});
            try out.print(self.allocator, "        {s} = sizeof({s}{s});\n", .{ destvar1, m.name, s1 });
            if (destvar2) |d2| {
                try out.print(self.allocator, "        {s} = sizeof({s}{s});\n", .{ d2, m.name, s2 });
            }
            try out.appendSlice(self.allocator, "        break;\n");
        }
        try out.appendSlice(self.allocator, "    default:\n");
        try out.print(self.allocator, "        {s} = sizeof({s}{s});\n", .{ destvar1, entry.name, s1 });
        if (destvar2) |d2| {
            try out.print(self.allocator, "        {s} = sizeof({s}{s});\n", .{ d2, entry.name, s2 });
        }
        try out.appendSlice(self.allocator, "        break;\n    }\n\n");
    }

    fn appendFuncParams(self: *const Registry, out: *std.ArrayList(u8), params: []const Variable) !void {
        if (params.len == 0) {
            try out.appendSlice(self.allocator, "void");
            return;
        }
        for (params, 0..) |*p, i| {
            if (i > 0) try out.appendSlice(self.allocator, ", ");
            try p.appendAsParam(self.allocator, out);
        }
    }

    fn appendFuncPointer(self: *const Registry, out: *std.ArrayList(u8), entry: *const TypeEntry, fd: *const FunctionData) !void {
        const name = if (std.mem.startsWith(u8, entry.name, "PFN_")) entry.name[4..] else entry.name;
        if (fd.params_text) |pt| {
            try out.print(self.allocator, "{s} PFN_{s})({s});\n", .{ fd.ret_type, name, pt });
            return;
        }
        try out.print(self.allocator, "typedef {s} (XRAPI_PTR *PFN_{s})(", .{ fd.ret_type, name });
        try self.appendFuncParams(out, fd.params.items);
        try out.appendSlice(self.allocator, ");\n");
    }

    fn appendFuncPrototype(self: *const Registry, out: *std.ArrayList(u8), entry: *const TypeEntry, fd: *const FunctionData) !void {
        try out.print(self.allocator, "{s} XRAPI_CALL {s}(", .{ fd.ret_type, entry.name });
        try self.appendFuncParams(out, fd.params.items);
        try out.appendSlice(self.allocator, ");\n");
    }

    fn appendFuncWrapper(self: *const Registry, out: *std.ArrayList(u8), entry: *const TypeEntry, fd: *const FunctionData) !void {
        try out.print(self.allocator, "{s} shochu_{s}(", .{ fd.ret_type, entry.name });
        try self.appendFuncParams(out, fd.params.items);
        try out.appendSlice(self.allocator, ");\n");
    }

    fn makeStructConvJob(self: *Registry, rec: *TypeEntry, direction: Direction, conv: bool, unwrap: Unwrap, is_const: bool) !ConversionJob {
        const win_type: []const u8 = if (conv) "win32" else "win64";
        const suffix = try convertSuffix(direction, win_type, unwrap, self.recordIsWrapped(rec), self.allocator);
        const name = try std.fmt.allocPrint(self.allocator, "convert_{s}_{s}", .{ rec.name, suffix });
        return .{
            .name = name,
            .kind = .{ .struct_conv = .{
                .record = rec,
                .direction = direction,
                .conv = conv,
                .unwrap = unwrap,
                .is_const = is_const,
            } },
        };
    }

    fn makeArrayConvJob(self: *Registry, v: *const Variable, direction: Direction, conv: bool, unwrap: Unwrap) !ConversionJob {
        const win_type: []const u8 = if (conv) "win32" else "win64";
        const ptr: []const u8 = if (v.pointer_array or v.isPointerPointer()) "pointer_" else "";
        const suffix = try convertSuffix(direction, win_type, unwrap, v.isWrapped(self), self.allocator);
        const name = try std.fmt.allocPrint(self.allocator, "convert_{s}_{s}array_{s}", .{ v.type_name, ptr, suffix });
        return .{
            .name = name,
            .kind = .{ .array_conv = .{
                .variable = v,
                .direction = direction,
                .conv = conv,
                .unwrap = unwrap,
            } },
        };
    }

    fn getMemberDynArrayLenAlloc(self: *Registry, m: *const Variable, prefix: []const u8, conv: bool) ![]u8 {
        switch (m.dyn_array_len) {
            .fixed => |n| return std.fmt.allocPrint(self.allocator, "{d}", .{n}),
            .expr => |len_name| {
                const parent = m.parent_record.?;
                for (parent.data.record.members.items) |*other| {
                    if (std.mem.eql(u8, other.name, len_name)) {
                        return other.valueAlloc(self, self.allocator, prefix, conv, true);
                    }
                }
                return std.fmt.allocPrint(self.allocator, "{s}{s}", .{ prefix, len_name });
            },
            .none => return self.allocator.dupe(u8, "0"),
        }
    }

    fn getParamDynArrayLenAlloc(self: *Registry, p: *const Variable, params: []const Variable, prefix: []const u8, conv: bool) ![]u8 {
        switch (p.dyn_array_len) {
            .fixed => |n| return std.fmt.allocPrint(self.allocator, "{d}", .{n}),
            .expr => |len_expr| {
                if (std.mem.indexOf(u8, len_expr, "->")) |arrow| {
                    const param_name = len_expr[0..arrow];
                    const member_name = len_expr[arrow + 2 ..];
                    for (params) |*other| {
                        if (std.mem.eql(u8, other.name, param_name)) {
                            const pval = try other.valueAlloc(self, self.allocator, prefix, conv, false);
                            const rec = other.resolveType(self).?;
                            for (rec.data.record.members.items) |*rm| {
                                if (std.mem.eql(u8, rm.name, member_name)) {
                                    const sub_prefix = try std.fmt.allocPrint(self.allocator, "({s})->", .{pval});
                                    return rm.valueAlloc(self, self.allocator, sub_prefix, conv, true);
                                }
                            }
                        }
                    }
                }
                for (params) |*other| {
                    if (std.mem.eql(u8, other.name, len_expr)) {
                        return other.valueAlloc(self, self.allocator, prefix, conv, true);
                    }
                }
                return std.fmt.allocPrint(self.allocator, "{s}{s}", .{ prefix, len_expr });
            },
            .none => return self.allocator.dupe(u8, "0"),
        }
    }

    fn appendMemberCopy(
        self: *Registry,
        out: *std.ArrayList(u8),
        m: *const Variable,
        input: []const u8,
        output: []const u8,
        direction: Direction,
        conv: bool,
        unwrap: Unwrap,
        parent_const: bool,
        conversions: *std.ArrayList(ConversionJob),
    ) !void {
        const is_const = if (m.isPointer()) m.isConst() else parent_const;
        if (self.memberNeedsConversion(m, conv, unwrap, direction, false)) {
            if (m.isDynamicArray()) {
                const job = try self.makeArrayConvJob(m, direction, conv, unwrap);
                try conversions.append(self.allocator, job);
                const count = try self.getMemberDynArrayLenAlloc(m, input, conv);
                if (direction == .output) {
                    const val = try m.valueAlloc(self, self.allocator, output, conv, false);
                    try out.print(self.allocator, "{s}({s}{s}, {s}, {s});\n", .{ job.name, input, m.name, val, count });
                } else {
                    const val = try m.valueAlloc(self, self.allocator, input, conv, false);
                    try out.print(self.allocator, "{s}{s} = {s}(ctx, {s}, {s});\n", .{ output, m.name, job.name, val, count });
                }
            } else if (m.isStaticArray()) {
                const job = try self.makeArrayConvJob(m, direction, conv, unwrap);
                try conversions.append(self.allocator, job);
                const count = m.array_lens[0];
                if (direction == .output and m.array_lens.len == 1) {
                    try out.print(self.allocator, "{s}({s}{s}, {s}{s}, {s});\n", .{ job.name, input, m.name, output, m.name, count });
                } else {
                    try out.appendSlice(self.allocator, "convert_static_array_unsupported();\n");
                }
            } else if (m.isHandle(self) and m.isWrapped(self)) {
                const h = &m.resolveType(self).?.data.handle;
                if (direction == .output) {
                    if (std.mem.eql(u8, m.type_name, "XrSession")) {
                        try out.print(self.allocator, "{s}{s} = xr_wrap_host_session( {s}{s} );\n", .{ output, m.name, input, m.name });
                    }
                } else {
                    const iv = try m.valueAlloc(self, self.allocator, input, conv, false);
                    const uw = (try h.unwrapHandleAlloc(self.allocator, iv, unwrap)) orelse iv;
                    if (m.optional) {
                        try out.print(self.allocator, "{s}{s} = {s} ? {s} : 0;\n", .{ output, m.name, iv, uw });
                    } else {
                        try out.print(self.allocator, "{s}{s} = {s};\n", .{ output, m.name, uw });
                    }
                }
            } else if (m.isGenericHandle()) {
                try out.print(self.allocator, "{s}{s} = shochu_xr_unwrap_handle({s}{s}, {s}{s});\n", .{
                    output, m.name, input, m.object_type.?, input, m.name,
                });
            } else {
                const rec = m.resolveType(self).?;
                const job = try self.makeStructConvJob(rec, direction, conv, unwrap, is_const);
                try conversions.append(self.allocator, job);
                const sel = if (m.selector) |s| try std.fmt.allocPrint(self.allocator, ", {s}{s}", .{ input, s }) else "";
                const ctx_s: []const u8 = if (m.needsAlloc(self, conv, unwrap, false)) "ctx, " else "";
                if (direction == .output) {
                    try out.print(self.allocator, "{s}(&{s}{s}, &{s}{s}{s});\n", .{ job.name, input, m.name, output, m.name, sel });
                } else {
                    try out.print(self.allocator, "{s}({s}&{s}{s}, &{s}{s}{s});\n", .{ job.name, ctx_s, input, m.name, output, m.name, sel });
                }
            }
        } else if (m.isStaticArray()) {
            try out.print(self.allocator, "memcpy({s}{s}, {s}{s}, ", .{ output, m.name, input, m.name });
            for (m.array_lens) |l| {
                try out.print(self.allocator, "{s} * ", .{l});
            }
            try out.print(self.allocator, "sizeof({s}));\n", .{m.type_name});
        } else if (conv and direction == .output and m.isPointer()) {
            try out.print(self.allocator, "{s}{s} = PtrToUlong({s}{s});\n", .{ output, m.name, input, m.name });
        } else if (conv and direction == .input and m.isPointer()) {
            try out.print(self.allocator, "{s}{s} = UlongToPtr({s}{s});\n", .{ output, m.name, input, m.name });
        } else if (direction == .input) {
            const iv = try m.valueAlloc(self, self.allocator, input, conv, false);
            try out.print(self.allocator, "{s}{s} = {s};\n", .{ output, m.name, iv });
        } else {
            try out.print(self.allocator, "{s}{s} = {s}{s};\n", .{ output, m.name, input, m.name });
        }
    }

    fn memberNeedsCopy(self: *Registry, rec: *TypeEntry, m: *const Variable, direction: Direction, conv: bool, unwrap: Unwrap, is_const: bool) bool {
        if (direction == .output) {
            const is_type = std.mem.eql(u8, m.name, "type");
            const is_next = std.mem.eql(u8, m.name, "next");
            if ((is_type and !(self.isPolymorphic(rec) or rec.data.record.parentstruct != null)) or is_next) {
                return false;
            }
            if (is_const and !m.isPointer()) return false;
            if (m.isConst() and !self.memberNeedsConversion(m, conv, unwrap, .output, is_const)) return false;
        } else {
            if (std.mem.eql(u8, m.name, "type") or std.mem.eql(u8, m.name, "next")) return true;
            if (m.returnedonly and !self.memberNeedsConversion(m, conv, unwrap, .input, is_const)) return false;
        }
        return true;
    }

    fn generateStructConvDef(
        self: *Registry,
        rec: *TypeEntry,
        direction: Direction,
        conv: bool,
        unwrap: Unwrap,
        is_const: bool,
        name: []const u8,
        deps: *std.ArrayList(ConversionJob),
    ) ![]u8 {
        var body: std.ArrayList(u8) = .empty;
        if (!conv) try body.appendSlice(self.allocator, "#ifdef _WIN64\n");
        if (self.isPolymorphic(rec)) try body.appendSlice(self.allocator, "/* polymorphic. */\n");

        const needs_alloc = direction != .output and self.recordNeedsAlloc(rec, conv, unwrap);
        const win_type_base = if (conv and self.recordNeedsWin32Type(rec))
            try std.fmt.allocPrint(self.allocator, "{s}32", .{rec.name})
        else
            rec.name;
        const win_type = if (direction == .output and is_const)
            try std.fmt.allocPrint(self.allocator, "const {s}", .{win_type_base})
        else
            win_type_base;

        try body.print(self.allocator, "static void {s}(", .{name});
        if (needs_alloc) try body.appendSlice(self.allocator, "struct conversion_context *ctx, ");
        if (conv) {
            if (direction == .output) {
                try body.print(self.allocator, "const {s} *in, {s} *out", .{ rec.name, win_type });
            } else {
                try body.print(self.allocator, "const {s} *in, {s} *out", .{ win_type, rec.name });
            }
        } else {
            try body.print(self.allocator, "const {s} *in, {s} *out", .{ rec.name, rec.name });
        }
        if (rec.data.record.is_union) {
            try body.appendSlice(self.allocator, ", XrFlags selector");
        }
        try body.appendSlice(self.allocator, ")\n");

        const exts = try self.getStructExtensions(rec);
        var needs_extensions = self.recordNeedsExtensionsConversion(rec, conv, direction);
        if (direction == .output) {
            var any_ext_copy = false;
            outer_ext: for (exts) |ext| {
                for (ext.data.record.members.items) |*em| {
                    if (self.memberNeedsCopy(rec, em, direction, conv, unwrap, is_const)) {
                        any_ext_copy = true;
                        break :outer_ext;
                    }
                }
            }
            if (!any_ext_copy) needs_extensions = false;
        }
        if (exts.len == 0) needs_extensions = false;

        try body.appendSlice(self.allocator, "{\n");
        if (needs_extensions) {
            if (direction == .input) {
                if (conv) {
                    try body.appendSlice(self.allocator, "    const XrBaseInStructure32 *in_header;\n");
                } else {
                    try body.appendSlice(self.allocator, "    const XrBaseInStructure *in_header;\n");
                }
                try body.appendSlice(self.allocator, "    XrBaseOutStructure *out_header = (void *)out;\n\n");
            } else {
                try body.appendSlice(self.allocator, "    const XrBaseInStructure *in_header;\n");
                if (conv) {
                    try body.appendSlice(self.allocator, "    XrBaseOutStructure32 *out_header = (void *)out;\n\n");
                } else {
                    try body.appendSlice(self.allocator, "    XrBaseOutStructure *out_header = (void *)out;\n\n");
                }
            }
        }

        try body.appendSlice(self.allocator, "    if (!in) return;\n\n");

        var have_child_extensions = false;
        if (self.isPolymorphic(rec) and !(direction == .input and std.mem.eql(u8, rec.name, "XrEventDataBuffer"))) {
            const chain_type_name = rec.data.record.members.items[rec.data.record.chain_type_idx.?].name;
            const children = try self.getStructChildren(rec);
            try body.print(self.allocator, "    switch (in->{s})\n    {{\n", .{chain_type_name});
            for (children) |child| {
                const cexts = try self.getStructExtensions(child);
                if (cexts.len > 0) have_child_extensions = true;
                const cjob = try self.makeStructConvJob(child, direction, conv, unwrap, is_const);
                try deps.append(self.allocator, cjob);
                const ctx_s: []const u8 = if (direction == .input and self.recordNeedsAlloc(child, conv, unwrap)) "ctx, " else "";
                const ct_val = child.data.record.members.items[child.data.record.chain_type_idx.?].values orelse "";
                try body.print(self.allocator, "    case {s}: {s}({s}(const void *)in, (void *)out); break;\n", .{ ct_val, cjob.name, ctx_s });
            }
            try body.appendSlice(self.allocator, "    default:\n");
            try body.print(self.allocator, "        TRACE(\"Unhandled {s} %u.\\n\", in->{s});\n", .{ chain_type_name, chain_type_name });
            try self.appendCopyOperands(&body, rec, direction, conv, unwrap, is_const, needs_extensions, deps, "    ");
            try body.appendSlice(self.allocator, "        break;\n    }\n");
            if (needs_extensions and have_child_extensions and exts.len > 0) {
                const next_name = rec.data.record.members.items[rec.data.record.chain_next_idx.?].name;
                try body.print(self.allocator, "    while (out_header->{s}) out_header = out_header->{s};\n", .{ next_name, next_name });
            }
        } else {
            try self.appendCopyOperands(&body, rec, direction, conv, unwrap, is_const, needs_extensions, deps, "");
        }

        const log_func: []const u8 = if (have_child_extensions or rec.data.record.parentstruct != null) "TRACE" else "FIXME";

        if (needs_extensions) {
            const next_name = rec.data.record.members.items[rec.data.record.chain_next_idx.?].name;
            const type_name = rec.data.record.members.items[rec.data.record.chain_type_idx.?].name;
            if (conv and direction == .input) {
                try body.print(self.allocator, "\n    for (in_header = UlongToPtr(in->{s}); in_header; in_header = UlongToPtr(in_header->{s}))\n", .{ next_name, next_name });
            } else {
                try body.print(self.allocator, "\n    for (in_header = (void *)in->{s}; in_header; in_header = (void *)in_header->{s})\n", .{ next_name, next_name });
            }
            try body.appendSlice(self.allocator, "    {\n");
            try body.print(self.allocator, "        switch (in_header->{s})\n        {{\n", .{type_name});

            const ident = "            ";
            for (exts) |ext| {
                if (direction == .output) {
                    var any_m = false;
                    for (ext.data.record.members.items) |*em| {
                        if (self.memberNeedsCopy(rec, em, direction, conv, unwrap, is_const)) {
                            any_m = true;
                            break;
                        }
                    }
                    if (!any_m) continue;
                }

                const ext_win_type = if (conv and self.recordNeedsWin32Type(ext))
                    try std.fmt.allocPrint(self.allocator, "{s}32", .{ext.name})
                else
                    ext.name;
                const in_type = if (direction == .input)
                    try std.fmt.allocPrint(self.allocator, "const {s}", .{ext_win_type})
                else
                    try std.fmt.allocPrint(self.allocator, "const {s}", .{ext.name});
                const out_type = if (direction == .input) ext.name else ext_win_type;
                const ext_ct_val = ext.data.record.members.items[ext.data.record.chain_type_idx.?].values orelse "";

                try body.print(self.allocator, "        case {s}:\n        {{\n", .{ext_ct_val});
                if (direction == .input) {
                    try body.print(self.allocator, "            {s} *out_ext = conversion_context_alloc(ctx, sizeof(*out_ext));\n", .{out_type});
                } else if (conv) {
                    try body.print(self.allocator, "            {s} *out_ext = find_next_struct32(out_header, {s});\n", .{ out_type, ext_ct_val });
                } else {
                    try body.print(self.allocator, "            {s} *out_ext = find_next_struct(out_header, {s});\n", .{ out_type, ext_ct_val });
                }

                var needs_in_ext = false;
                for (ext.data.record.members.items) |*em| {
                    if (!std.mem.eql(u8, em.name, "type") and !std.mem.eql(u8, em.name, "next") and
                        self.memberNeedsCopy(rec, em, direction, conv, unwrap, is_const))
                    {
                        needs_in_ext = true;
                        break;
                    }
                }
                if (needs_in_ext) {
                    try body.print(self.allocator, "            {s} *in_ext = ({s} *)in_header;\n", .{ in_type, in_type });
                }

                for (ext.data.record.members.items) |*em| {
                    if (std.mem.eql(u8, em.name, "type")) {
                        try body.print(self.allocator, "            out_ext->{s} = {s};\n", .{ em.name, ext_ct_val });
                        continue;
                    }
                    if (!self.memberNeedsCopy(rec, em, direction, conv, unwrap, is_const)) continue;
                    if (std.mem.eql(u8, em.name, "next")) {
                        try body.print(self.allocator, "            out_ext->{s} = NULL;\n", .{em.name});
                        continue;
                    }
                    if (em.isGenericHandle()) {
                        try body.print(self.allocator, "            out_ext->{s} = in_ext->{s};\n", .{ em.name, em.name });
                        continue;
                    }
                    try body.appendSlice(self.allocator, ident);
                    try self.appendMemberCopy(&body, em, "in_ext->", "out_ext->", direction, conv, .host, is_const, deps);
                }

                if (direction == .input) {
                    const ext_next_name = ext.data.record.members.items[ext.data.record.chain_next_idx.?].name;
                    try body.print(self.allocator, "{s}out_header->{s} = (void *)out_ext;\n", .{ ident, ext_next_name });
                }
                try body.print(self.allocator, "{s}out_header = (void *)out_ext;\n", .{ident});
                try body.print(self.allocator, "{s}break;\n", .{ident});
                try body.appendSlice(self.allocator, "        }\n");
            }

            try body.appendSlice(self.allocator, "        default:\n");
            if (direction == .input) {
                try body.print(self.allocator, "            {s}(\"Unhandled {s} %u.\\n\", in_header->{s});\n", .{ log_func, type_name, type_name });
            }
            try body.appendSlice(self.allocator, "            break;\n        }\n    }\n");
        } else if (conv and direction == .input and rec.data.record.chain_next_idx != null) {
            const next_name = rec.data.record.members.items[rec.data.record.chain_next_idx.?].name;
            try body.print(self.allocator, "    if (in->{s})\n", .{next_name});
            try body.print(self.allocator, "        {s}(\"Unexpected {s}\\n\");\n", .{ log_func, next_name });
        }

        try body.appendSlice(self.allocator, "}\n");
        if (!conv) try body.appendSlice(self.allocator, "#endif /* _WIN64 */\n");
        try body.append(self.allocator, '\n');
        return body.toOwnedSlice(self.allocator);
    }

    fn appendCopyOperands(
        self: *Registry,
        body: *std.ArrayList(u8),
        rec: *TypeEntry,
        direction: Direction,
        conv: bool,
        unwrap: Unwrap,
        is_const: bool,
        needs_extensions: bool,
        deps: *std.ArrayList(ConversionJob),
        indent: []const u8,
    ) !void {
        for (rec.data.record.members.items) |*m| {
            if (!self.memberNeedsCopy(rec, m, direction, conv, unwrap, is_const)) continue;
            if (std.mem.eql(u8, m.name, "next") and (needs_extensions or conv)) {
                try body.print(self.allocator, "{s}    out->{s} = NULL;\n", .{ indent, m.name });
                continue;
            }
            if (m.selection.len > 0) {
                try body.print(self.allocator, "{s}    if ({s}", .{ indent, indent });
                for (m.selection, 0..) |s, i| {
                    if (i > 0) try body.appendSlice(self.allocator, " || ");
                    try body.print(self.allocator, "selector == {s}", .{s});
                }
                try body.print(self.allocator, "{s})\n    ", .{indent});
            }
            try body.print(self.allocator, "{s}    ", .{indent});
            try self.appendMemberCopy(body, m, "in->", "out->", direction, conv, unwrap, is_const, deps);
        }
    }

    fn generateArrayConvDef(
        self: *Registry,
        arr: *const Variable,
        direction: Direction,
        conv: bool,
        unwrap: Unwrap,
        name: []const u8,
        deps: *std.ArrayList(ConversionJob),
    ) ![]u8 {
        var body: std.ArrayList(u8) = .empty;
        if (!conv) try body.appendSlice(self.allocator, "#ifdef _WIN64\n");

        const is_param = (arr.parent_record == null);
        const needs_alloc = direction != .output and arr.needsAlloc(self, conv, unwrap, is_param);
        const pointer_array = arr.pointer_array or arr.isPointerPointer();

        var win_type: []const u8 = arr.type_name;
        if (conv) {
            if (arr.needsWin32Type(self)) {
                win_type = try std.fmt.allocPrint(self.allocator, "{s}32", .{arr.type_name});
            } else if (arr.isHandle(self) and arr.resolveType(self).?.data.handle.isDispatchable()) {
                win_type = "PTR32";
            }
        }
        if (direction == .output and arr.isConst()) {
            win_type = try std.fmt.allocPrint(self.allocator, "const {s}", .{win_type});
        }
        const pointer_part = arr.pointer orelse "*";

        const has_return = (direction != .output);
        var needs_copy = true;
        if (arr.isStruct(self) and direction == .input) {
            const st = &arr.resolveType(self).?.data.record;
            if (st.returnedOnly() and st.chain_next_idx == null) {
                needs_copy = false;
            }
        }

        if (has_return) {
            const c_prefix: []const u8 = if (arr.isConst()) "const " else "";
            try body.print(self.allocator, "static {s}{s} {s}{s}(", .{ c_prefix, arr.type_name, pointer_part, name });
        } else {
            try body.print(self.allocator, "static void {s}(", .{name});
        }
        if (needs_alloc) try body.appendSlice(self.allocator, "struct conversion_context *ctx, ");

        if (direction == .output) {
            if (conv and pointer_array) {
                try body.print(self.allocator, "const {s} {s}in, PTR32 *out, uint32_t count", .{ arr.type_name, pointer_part });
            } else {
                try body.print(self.allocator, "const {s} {s}in, {s} {s}out, uint32_t count", .{ arr.type_name, pointer_part, win_type, pointer_part });
            }
        } else if (conv and pointer_array) {
            try body.appendSlice(self.allocator, "const PTR32 *in, uint32_t count");
        } else {
            try body.print(self.allocator, "const {s} {s}in, uint32_t count", .{ win_type, pointer_part });
        }
        try body.appendSlice(self.allocator, ")\n{\n");

        if (has_return) {
            var ptr_clean: []const u8 = "";
            if (arr.pointer) |p| {
                // replace 'const*' -> '*', replace ' *' -> '*'
                var tmp: std.ArrayList(u8) = .empty;
                var idx: usize = 0;
                while (idx < p.len) {
                    if (std.mem.startsWith(u8, p[idx..], "const*")) {
                        try tmp.append(self.allocator, '*');
                        idx += "const*".len;
                    } else {
                        try tmp.append(self.allocator, p[idx]);
                        idx += 1;
                    }
                }
                var tmp2: std.ArrayList(u8) = .empty;
                idx = 0;
                while (idx < tmp.items.len) {
                    if (std.mem.startsWith(u8, tmp.items[idx..], " *")) {
                        try tmp2.append(self.allocator, '*');
                        idx += 2;
                    } else {
                        try tmp2.append(self.allocator, tmp.items[idx]);
                        idx += 1;
                    }
                }
                ptr_clean = tmp2.items;
            }
            try body.print(self.allocator, "    {s} {s}out;\n", .{ arr.type_name, ptr_clean });
        }

        const is_poly_struct = arr.isStruct(self) and self.isPolymorphic(arr.resolveType(self).?);
        if (needs_copy) {
            try body.appendSlice(self.allocator, "    unsigned int i;\n");
            if (is_poly_struct) {
                try body.appendSlice(self.allocator, "    unsigned int out_elem_size;\n");
                if (!pointer_array) {
                    try body.appendSlice(self.allocator, "    unsigned int in_elem_size;\n");
                }
            }
            try body.append(self.allocator, '\n');
        }

        if (has_return) {
            try body.appendSlice(self.allocator, "    if (!in || !count) return NULL;\n");
        } else {
            try body.appendSlice(self.allocator, "    if (!in) return;\n");
        }

        if (needs_copy and is_poly_struct) {
            const win32 = direction == .output and conv;
            const inp = if (pointer_array and conv and direction == .input)
                try std.fmt.allocPrint(self.allocator, "(({s} *)UlongToPtr(in[0]))->", .{win_type})
            else if (pointer_array)
                "in[0]->"
            else
                "in->";
            const dstvar2: ?[]const u8 = if (!pointer_array) "in_elem_size" else null;
            const win32_2 = !pointer_array and (direction == .input and conv);
            try self.appendPolymorphicElemSize(&body, arr.resolveType(self).?, inp, "out_elem_size", win32, dstvar2, win32_2);
        }

        if (direction == .input) {
            if (!pointer_array and is_poly_struct) {
                try body.appendSlice(self.allocator, "    out = conversion_context_alloc(ctx, count * out_elem_size);\n");
            } else {
                try body.appendSlice(self.allocator, "    out = conversion_context_alloc(ctx, count * sizeof(*out));\n");
            }
        }

        if (needs_copy) {
            try body.appendSlice(self.allocator, "    for (i = 0; i < count; i++)\n    {\n");
            if (arr.isStruct(self)) {
                const st_entry = arr.resolveType(self).?;
                const is_const = if (arr.isPointer()) arr.isConst() else false;
                const sjob = try self.makeStructConvJob(st_entry, direction, conv, unwrap, is_const);
                const ctx_s: []const u8 = if (direction == .input and self.recordNeedsAlloc(st_entry, conv, unwrap)) "ctx, " else "";
                const inp = if (conv)
                    try std.fmt.allocPrint(self.allocator, "({s} *)UlongToPtr(in[i])", .{win_type})
                else
                    "in[i]";

                if (!pointer_array) {
                    try deps.append(self.allocator, sjob);
                    if (self.isPolymorphic(st_entry)) {
                        try body.appendSlice(self.allocator, "        void *in_p = (char *)in + i * in_elem_size;\n");
                        try body.appendSlice(self.allocator, "        void *out_p = (char *)out + i * out_elem_size;\n");
                        try body.print(self.allocator, "        {s}({s}in_p, out_p);\n", .{ sjob.name, ctx_s });
                    } else {
                        try body.print(self.allocator, "        {s}({s}&in[i], &out[i]);\n", .{ sjob.name, ctx_s });
                    }
                } else if (self.recordNeedsConversion(st_entry, conv, unwrap, direction, false, true)) {
                    try deps.append(self.allocator, sjob);
                    try body.appendSlice(self.allocator, "        if (in[i])\n        {\n");
                    if (self.isPolymorphic(st_entry)) {
                        try body.appendSlice(self.allocator, "            out[i] = conversion_context_alloc(ctx, out_elem_size);\n");
                    } else {
                        try body.appendSlice(self.allocator, "            out[i] = conversion_context_alloc(ctx, sizeof(*out[i]));\n");
                    }
                    try body.print(self.allocator, "            {s}({s}{s}, out[i]);\n", .{ sjob.name, ctx_s, inp });
                    try body.appendSlice(self.allocator, "        }\n        else\n            out[i] = NULL;\n");
                } else {
                    try body.appendSlice(self.allocator, "        out[i] = UlongToPtr(in[i]);\n");
                }
            } else if (arr.isHandle(self)) {
                const h = &arr.resolveType(self).?.data.handle;
                const inp: []const u8 = if (!conv or !h.isDispatchable())
                    "in[i]"
                else if (direction == .input)
                    "UlongToPtr(in[i])"
                else
                    "PtrToUlong(in[i])";

                if (unwrap == .none or !h.isWrapped()) {
                    try body.print(self.allocator, "        out[i] = {s};\n", .{inp});
                } else if (direction == .input) {
                    const uw = (try h.unwrapHandleAlloc(self.allocator, inp, unwrap)) orelse inp;
                    try body.print(self.allocator, "        out[i] = {s};\n", .{uw});
                }
            } else if (pointer_array) {
                if (direction == .input) {
                    try body.appendSlice(self.allocator, "        out[i] = UlongToPtr(in[i]);\n");
                } else {
                    try body.appendSlice(self.allocator, "        out[i] = PtrToUlong(in[i]);\n");
                }
            } else {
                try body.appendSlice(self.allocator, "        out[i] = in[i];\n");
            }
            try body.appendSlice(self.allocator, "    }\n");
        }

        if (has_return) {
            const cast: []const u8 = if (pointer_array) "(void *)" else "";
            try body.print(self.allocator, "\n    return {s}out;\n", .{cast});
        }
        try body.appendSlice(self.allocator, "}\n");
        if (!conv) try body.appendSlice(self.allocator, "#endif /* _WIN64 */\n");
        try body.append(self.allocator, '\n');
        return body.toOwnedSlice(self.allocator);
    }

    fn appendParamCopy(
        self: *Registry,
        body: *std.ArrayList(u8),
        p: *const Variable,
        direction: Direction,
        conv: bool,
        unwrap: Unwrap,
        conversions: *std.ArrayList(ConversionJob),
        params: []const Variable,
        prefix: []const u8,
    ) !void {
        const val = try p.valueAlloc(self, self.allocator, prefix, conv, false);
        const is_const = if (p.isPointer()) p.isConst() else false;

        if (direction == .input) {
            const ctx_param: []const u8 = if (p.needsAlloc(self, conv, unwrap, true)) "ctx, " else "";
            if (p.isDynamicArray()) {
                const job = try self.makeArrayConvJob(p, direction, conv, unwrap);
                try conversions.append(self.allocator, job);
                const len_str = try self.getParamDynArrayLenAlloc(p, params, prefix, conv);
                try body.print(self.allocator, "    {s}_host = {s}({s}{s}, {s});\n", .{ p.name, job.name, ctx_param, val, len_str });
            } else if (p.optional) {
                const job = try self.makeStructConvJob(p.resolveType(self).?, direction, conv, unwrap, is_const);
                try conversions.append(self.allocator, job);
                try body.print(self.allocator, "    if ({s}{s})\n    {{\n", .{ prefix, p.name });
                try body.print(self.allocator, "        {s}_host = conversion_context_alloc(ctx, sizeof(*{s}_host));\n", .{ p.name, p.name });
                try body.print(self.allocator, "        {s}({s}{s}, {s}_host);\n", .{ job.name, ctx_param, val, p.name });
                try body.appendSlice(self.allocator, "    }\n");
            } else if (p.isStruct(self)) {
                const st = p.resolveType(self).?;
                const job = try self.makeStructConvJob(st, direction, conv, unwrap, is_const);
                try conversions.append(self.allocator, job);
                const base_suffix: []const u8 = if (self.isPolymorphic(st)) ".base" else "";
                try body.print(self.allocator, "    {s}({s}{s}, &{s}_host{s});\n", .{ job.name, ctx_param, val, p.name, base_suffix });
            } else if (p.isPointerSize(self) and !std.mem.eql(u8, p.type_name, "size_t")) {
                try body.print(self.allocator, "    {s}_host = UlongToPtr(*{s});\n", .{ p.name, val });
            } else {
                try body.print(self.allocator, "    {s}_host = *{s};\n", .{ p.name, val });
            }
        } else {
            if (p.isDynamicArray()) {
                const job = try self.makeArrayConvJob(p, direction, conv, unwrap);
                try conversions.append(self.allocator, job);
                // value.replace('const ', '')
                var val_no_const: std.ArrayList(u8) = .empty;
                var idx: usize = 0;
                while (idx < val.len) {
                    if (std.mem.startsWith(u8, val[idx..], "const ")) {
                        idx += "const ".len;
                    } else {
                        try val_no_const.append(self.allocator, val[idx]);
                        idx += 1;
                    }
                }
                const len_str = try self.getParamDynArrayLenAlloc(p, params, prefix, conv);
                try body.print(self.allocator, "    {s}({s}_host, {s}, {s});\n", .{ job.name, p.name, val_no_const.items, len_str });
            } else if (p.isStruct(self)) {
                const st = p.resolveType(self).?;
                const job = try self.makeStructConvJob(st, direction, conv, unwrap, is_const);
                try conversions.append(self.allocator, job);
                const ref_part: []const u8 = if (p.optional) "" else "&";
                const base_suffix: []const u8 = if (self.isPolymorphic(st) and !p.optional) ".base" else "";
                try body.print(self.allocator, "    {s}({s}{s}_host{s}, {s});\n", .{ job.name, ref_part, p.name, base_suffix, val });
            } else if (p.isPointerSize(self) and !std.mem.eql(u8, p.type_name, "size_t")) {
                try body.print(self.allocator, "    *{s} = PtrToUlong({s}_host);\n", .{ val, p.name });
            } else {
                try body.print(self.allocator, "    *{s} = {s}_host;\n", .{ val, p.name });
            }
        }
    }

    fn paramVariableAlloc(self: *Registry, p: *const Variable, conv: bool, unwrap: Unwrap, params_prefix: []const u8) ![]u8 {
        if (unwrap != .none and std.mem.indexOf(u8, p.type_name, "VkAllocationCallbacks") != null) {
            return self.allocator.dupe(u8, "NULL");
        }
        if (self.paramNeedsVariable(p, conv, unwrap)) {
            if (p.isDynamicArray() or p.optional) {
                return std.fmt.allocPrint(self.allocator, "{s}_host", .{p.name});
            } else {
                const poly = if (p.resolveType(self)) |t| self.isPolymorphic(t) else false;
                const base_suffix: []const u8 = if (poly) ".base" else "";
                return std.fmt.allocPrint(self.allocator, "&{s}_host{s}", .{ p.name, base_suffix });
            }
        }
        const pval = try p.valueAlloc(self, self.allocator, params_prefix, conv, false);
        if (unwrap != .none) {
            var uw_opt: ?[]u8 = null;
            if (p.object_type != null and std.mem.eql(u8, p.type_name, "uint64_t")) {
                uw_opt = try std.fmt.allocPrint(self.allocator, "shochu_xr_unwrap_handle({s}{s}, {s}{s})", .{
                    params_prefix, p.object_type.?, params_prefix, p.name,
                });
            } else if (p.isHandle(self)) {
                uw_opt = try p.resolveType(self).?.data.handle.unwrapHandleAlloc(self.allocator, pval, unwrap);
            }
            if (uw_opt) |uw| {
                if (p.optional) {
                    return std.fmt.allocPrint(self.allocator, "{s}{s} ? {s} : 0", .{ params_prefix, p.name, uw });
                }
                return uw;
            }
        }
        return pval;
    }

    fn appendTrace(self: *Registry, out: *std.ArrayList(u8), params: []const Variable, params_prefix: []const u8, conv: bool) !void {
        try out.appendSlice(self.allocator, "TRACE(\"");
        for (params, 0..) |*p, i| {
            if (i > 0) try out.appendSlice(self.allocator, ", ");
            try out.appendSlice(self.allocator, p.formatString(self, conv));
        }
        try out.appendSlice(self.allocator, "\\n\"");
        for (params) |*p| {
            const full_name = try std.fmt.allocPrint(self.allocator, "{s}{s}", .{ params_prefix, p.name });
            if (p.format_conv) |fc| {
                try out.appendSlice(self.allocator, ", ");
                // Replace all occurrences of "{0}" with full_name
                var idx: usize = 0;
                while (idx < fc.len) {
                    if (std.mem.startsWith(u8, fc[idx..], "{0}")) {
                        try out.appendSlice(self.allocator, full_name);
                        idx += 3;
                    } else {
                        try out.append(self.allocator, fc[idx]);
                        idx += 1;
                    }
                }
            } else {
                try out.print(self.allocator, ", {s}", .{full_name});
            }
        }
        try out.appendSlice(self.allocator, ");\n");
    }

    fn appendFuncBody(
        self: *Registry,
        out: *std.ArrayList(u8),
        func_entry: *TypeEntry,
        conv: bool,
        conversions: *std.ArrayList(ConversionJob),
        params_prefix: []const u8,
    ) !void {
        const fd = &func_entry.data.function;
        var needs_alloc = false;
        var deferred_op: ?[]const u8 = null;

        for (fd.params.items) |*p| {
            if (self.paramNeedsVariable(p, conv, fd.unwrap)) {
                if (p.isDynamicArray()) {
                    const c_str: []const u8 = if (p.isConst()) "const " else "";
                    const ptr_s: []const u8 = if (p.pointer) |pt| pt[0 .. pt.len - 1] else "";
                    try out.print(self.allocator, "    {s}{s}{s} *{s}_host;\n", .{ c_str, p.type_name, ptr_s, p.name });
                } else if (p.optional) {
                    try out.print(self.allocator, "    {s} *{s}_host = NULL;\n", .{ p.type_name, p.name });
                    needs_alloc = true;
                } else if (p.pointer) |pt| {
                    const poly = if (p.resolveType(self)) |t| self.isPolymorphic(t) else false;
                    const any_suffix: []const u8 = if (poly) "_any" else "";
                    try out.print(self.allocator, "    {s}{s} {s}{s}_host;\n", .{ p.type_name, any_suffix, pt[0 .. pt.len - 1], p.name });
                } else {
                    try out.print(self.allocator, "    {s} {s}_host;\n", .{ p.type_name, p.name });
                }
            }
            if (p.needsAlloc(self, conv, fd.unwrap, true)) {
                needs_alloc = true;
            }
            if (std.mem.eql(u8, p.type_name, "VkDeferredOperationKHR") and !p.isPointer()) {
                deferred_op = p.name;
            }
        }

        if (needs_alloc) {
            try out.appendSlice(self.allocator, "    struct conversion_context local_ctx;\n");
            try out.appendSlice(self.allocator, "    struct conversion_context *ctx = &local_ctx;\n");
        }
        try out.append(self.allocator, '\n');

        if (!func_entry.isPerfCritical()) {
            try out.appendSlice(self.allocator, "    ");
            try self.appendTrace(out, fd.params.items, params_prefix, conv);
            try out.append(self.allocator, '\n');
        }

        if (fd.params.items.len > 0 and fd.params.items[0].optional and fd.params.items[0].isHandle(self)) {
            try out.print(self.allocator, "    if (!{s}{s})\n        return STATUS_SUCCESS;\n\n", .{ params_prefix, fd.params.items[0].name });
        }

        if (needs_alloc) {
            if (deferred_op) |dop| {
                try out.print(self.allocator, "    if (params->{s} == XR_NULL_HANDLE)\n    ", .{dop});
            }
            try out.appendSlice(self.allocator, "    init_conversion_context(ctx);\n");
            if (deferred_op) |dop| {
                try out.print(self.allocator, "    else\n        ctx = &shochu_deferred_operation_from_handle(params->{s})->ctx;\n", .{dop});
            }
        }

        for (fd.params.items) |*p| {
            if (self.paramNeedsConversion(p, conv, fd.unwrap, .input)) {
                try self.appendParamCopy(out, p, .input, conv, fd.unwrap, conversions, fd.params.items, params_prefix);
            } else if (p.isDynamicArray() and self.paramNeedsConversion(p, conv, fd.unwrap, .output)) {
                const len_str = try self.getParamDynArrayLenAlloc(p, fd.params.items, params_prefix, conv);
                try out.print(self.allocator, "    {s}_host = ({s}{s} && {s}) ? conversion_context_alloc(ctx, sizeof(*{s}_host) * {s}) : NULL;\n", .{
                    p.name, params_prefix, p.name, len_str, p.name, len_str,
                });
            }
        }

        const unwrap: Unwrap = if (sliceContains(&MANUAL_UNIX_THUNKS, func_entry.name)) .none else fd.unwrap;
        var call_args: std.ArrayList(u8) = .empty;
        for (fd.params.items, 0..) |*p, i| {
            if (i > 0) try call_args.appendSlice(self.allocator, ", ");
            const vstr = try self.paramVariableAlloc(p, conv, unwrap, params_prefix);
            try call_args.appendSlice(self.allocator, vstr);
        }

        const func_prefix: []const u8 = if (sliceContains(&MANUAL_UNIX_THUNKS, func_entry.name))
            "shochu_"
        else if (sliceContains(&USER_DRIVER_FUNCS, func_entry.name))
            "xr_funcs->p_"
        else
            "g_xr_host_instance_dispatch_table.p_";

        if (std.mem.eql(u8, fd.ret_type, "void")) {
            try out.print(self.allocator, "    {s}{s}({s});\n", .{ func_prefix, func_entry.name, call_args.items });
        } else {
            try out.print(self.allocator, "    {s}result = {s}{s}({s});\n", .{ params_prefix, func_prefix, func_entry.name, call_args.items });
        }

        for (fd.params.items) |*p| {
            if (self.paramNeedsConversion(p, conv, fd.unwrap, .output)) {
                try self.appendParamCopy(out, p, .output, conv, fd.unwrap, conversions, fd.params.items, params_prefix);
            }
        }

        if (needs_alloc) {
            if (deferred_op) |dop| {
                try out.print(self.allocator, "    if (params->{s} == XR_NULL_HANDLE)\n    ", .{dop});
            }
            try out.appendSlice(self.allocator, "    free_conversion_context(ctx);\n");
        }

        if (!func_entry.isPerfCritical()) {
            try out.appendSlice(self.allocator, "    return STATUS_SUCCESS;\n");
        }
    }

    fn appendUnixThunk(
        self: *Registry,
        out: *std.ArrayList(u8),
        func_entry: *TypeEntry,
        conversions: *std.ArrayList(ConversionJob),
        prefix: []const u8,
        conv: bool,
    ) !void {
        const fd = &func_entry.data.function;
        if (!conv) try out.appendSlice(self.allocator, "#ifdef _WIN64\n");
        if (func_entry.isPerfCritical()) {
            try out.print(self.allocator, "static void {s}{s}(void *args)\n", .{ prefix, func_entry.name });
        } else {
            try out.print(self.allocator, "static NTSTATUS {s}{s}(void *args)\n", .{ prefix, func_entry.name });
        }
        try out.appendSlice(self.allocator, "{\n");
        if (conv) {
            try out.appendSlice(self.allocator, "    struct\n    {\n");
            for (fd.params.items) |*p| {
                try out.appendSlice(self.allocator, "        ");
                try p.appendAsMember(self, self.allocator, out, true);
                try out.appendSlice(self.allocator, ";\n");
            }
            if (!std.mem.eql(u8, fd.ret_type, "void")) {
                try out.print(self.allocator, "        {s} result;\n", .{fd.ret_type});
            }
            try out.appendSlice(self.allocator, "    } *params = args;\n");
        } else {
            try out.print(self.allocator, "    struct {s}_params *params = args;\n", .{func_entry.name});
        }
        try self.appendFuncBody(out, func_entry, conv, conversions, "params->");
        try out.appendSlice(self.allocator, "}\n");
        if (!conv) try out.appendSlice(self.allocator, "#endif /* _WIN64 */\n");
        try out.append(self.allocator, '\n');
    }

    const ResolvedConv = struct {
        definition: []const u8,
        job: ConversionJob,
    };

    fn resolveConversionsPostOrder(
        self: *Registry,
        jobs: []const ConversionJob,
        seen: *std.StringHashMap(void),
        results: *std.ArrayList(ResolvedConv),
    ) !void {
        for (jobs) |job| {
            if (seen.contains(job.name)) continue;
            try seen.put(job.name, {});

            var deps: std.ArrayList(ConversionJob) = .empty;
            const def = switch (job.kind) {
                .struct_conv => |sc| try self.generateStructConvDef(
                    sc.record,
                    sc.direction,
                    sc.conv,
                    sc.unwrap,
                    sc.is_const,
                    job.name,
                    &deps,
                ),
                .array_conv => |ac| try self.generateArrayConvDef(
                    ac.variable,
                    ac.direction,
                    ac.conv,
                    ac.unwrap,
                    job.name,
                    &deps,
                ),
            };
            try self.resolveConversionsPostOrder(deps.items, seen, results);
            try results.append(self.allocator, .{ .definition = def, .job = job });
        }
    }

    // ---- Top-Level File Generators ----

    fn generateShochuOpenxrH(self: *Registry) ![]u8 {
        var out: std.ArrayList(u8) = .empty;
        try self.appendCopyright(&out);
        try out.appendSlice(self.allocator,
            \\#ifndef __SHOCHU_OPENXR_H
            \\#define __SHOCHU_OPENXR_H
            \\
            \\#include <windef.h>
            \\#include <stdint.h>
            \\
            \\/* Define SHOCHU_XR_HOST to get 'host' headers. */
            \\#ifdef SHOCHU_XR_HOST
            \\#define XRAPI_CALL
            \\#define SHOCHU_XR_ALIGN(x)
            \\#endif
            \\
            \\#ifndef XRAPI_CALL
            \\#define XRAPI_CALL __stdcall
            \\#endif
            \\
            \\#ifndef XRAPI_PTR
            \\#define XRAPI_PTR XRAPI_CALL
            \\#endif
            \\
            \\#ifndef SHOCHU_XR_ALIGN
            \\#define SHOCHU_XR_ALIGN DECLSPEC_ALIGN
            \\#endif
            \\
            \\#if defined(__x86_64__) || defined(__aarch64__)
            \\#define XR_PTR_SIZE 8
            \\#endif
            \\
            \\
        );

        const const_defs = try self.collectTypes(.constants_and_defines, false, false);
        for (const_defs) |t| {
            const val = switch (t.data) {
                .define => |d| d.value,
                .constant => |c| c.value,
                else => unreachable,
            };
            try out.print(self.allocator, "{s}\n", .{val});
        }
        try out.append(self.allocator, '\n');

        const handles = try self.collectTypes(.handles, true, true);
        for (handles) |h| {
            try out.print(self.allocator, "{s}({s})\n", .{ h.data.handle.def_macro, h.name });
            try self.appendTypeAliases(&out, h.name, "");
        }
        try out.append(self.allocator, '\n');

        const flags = try self.collectTypes(.flags, false, true);
        for (flags) |fl| {
            if (fl.data.flags.base_type) |bt| {
                try out.print(self.allocator, "typedef {s} {s};\n", .{ bt, fl.name });
            } else {
                try out.print(self.allocator, "struct {s};\n", .{fl.name});
            }
            try self.appendTypeAliases(&out, fl.name, "");
        }
        try out.append(self.allocator, '\n');

        const enums = try self.collectTypes(.enums, true, true);
        for (enums) |en| {
            const ed = &en.data.enum_type;
            const sorted_vals = try self.allocator.dupe(EnumValue, ed.values.items);
            const EvSort = struct {
                fn lessThan(_: void, a: EnumValue, b: EnumValue) bool {
                    return a.value < b.value;
                }
            };
            std.mem.sort(EnumValue, sorted_vals, {}, EvSort.lessThan);

            if (ed.bitwidth == 32) {
                try out.print(self.allocator, "typedef enum {s}\n{{\n", .{en.name});
                for (sorted_vals) |*v| {
                    try out.appendSlice(self.allocator, "    ");
                    try v.appendDefinition(self.allocator, &out, 4);
                    try out.appendSlice(self.allocator, ",\n");
                }
                try out.print(self.allocator, "}} {s};\n", .{en.name});
            } else {
                try out.print(self.allocator, "typedef XrFlags64 {s};\n\n", .{en.name});
                for (sorted_vals) |*v| {
                    try out.print(self.allocator, "static const {s} ", .{en.name});
                    try v.appendDefinition(self.allocator, &out, 8);
                    try out.appendSlice(self.allocator, ";\n");
                }
            }
            try self.appendTypeAliases(&out, en.name, "");
            try out.append(self.allocator, '\n');
        }

        const recs_and_fps = try self.collectTypes(.records_and_funcptrs, false, true);
        for (recs_and_fps) |t| {
            if (std.mem.eql(u8, t.name, "SECURITY_ATTRIBUTES")) continue;
            switch (t.data) {
                .record => try self.appendRecordDefinition(&out, t, ""),
                .func_pointer => |*fp| {
                    try self.appendFuncPointer(&out, t, fp);
                    try out.append(self.allocator, '\n');
                },
                else => unreachable,
            }
        }

        const recs = try self.collectTypes(.records_only, false, true);
        for (recs) |r| {
            try self.appendPolymorphicUnion(&out, r, "");
        }

        const funcs = try self.collectTypes(.functions_only, false, true);
        for (funcs) |f| {
            try self.appendFuncPointer(&out, f, &f.data.function);
        }
        try out.append(self.allocator, '\n');

        try out.appendSlice(self.allocator, "#ifndef XR_NO_PROTOTYPES\n");
        for (funcs) |f| {
            try self.appendFuncPrototype(&out, f, &f.data.function);
        }
        try out.appendSlice(self.allocator, "#endif /* XR_NO_PROTOTYPES */\n\n");
        try out.appendSlice(self.allocator, "#endif /* __SHOCHU_OPENXR_H */\n");
        return out.toOwnedSlice(self.allocator);
    }

    fn generateThunksH(self: *Registry) ![]u8 {
        var out: std.ArrayList(u8) = .empty;
        try self.appendCopyright(&out);

        var ver_it = std.mem.splitScalar(u8, XR_XML_VERSION, '.');
        const major = ver_it.next() orelse "1";
        const minor = ver_it.next() orelse "1";

        try out.print(self.allocator,
            \\#ifndef __SHOCHU_OPENXR_THUNKS_H
            \\#define __SHOCHU_OPENXR_THUNKS_H
            \\
            \\#define SHOCHU_XR_VERSION XR_API_VERSION_{s}_{s}
            \\
            \\/* Functions for which we have custom implementations outside of the thunks. */
            \\
        , .{ major, minor });

        const funcs = try self.collectTypes(.functions_only, false, true);
        for (funcs) |f| {
            if (f.needsPrivateThunk()) {
                try self.appendFuncWrapper(&out, f, &f.data.function);
            }
        }
        try out.append(self.allocator, '\n');

        try out.appendSlice(self.allocator, "#define ALL_XR_INSTANCE_FUNCS()");
        for (funcs) |f| {
            if (f.isHostInstance()) {
                try out.print(self.allocator, " \\\n    USE_XR_FUNC({s})", .{f.name});
            }
        }
        try out.appendSlice(self.allocator,
            \\
            \\
            \\#endif /* __SHOCHU_OPENXR_THUNKS_H */
            \\/* For use by xrInstance and children */
            \\struct openxr_instance_funcs
            \\{
            \\#define USE_XR_FUNC(x) PFN_ ## x p_ ## x;
            \\    ALL_XR_INSTANCE_FUNCS()
            \\#undef USE_XR_FUNC
            \\};
            \\
            \\
        );
        return out.toOwnedSlice(self.allocator);
    }

    fn generateThunksC(self: *Registry) ![]u8 {
        var out: std.ArrayList(u8) = .empty;
        try self.appendCopyright(&out);
        try out.appendSlice(self.allocator,
            \\#if 0
            \\#pragma makedep unix
            \\#endif
            \\
            \\#include "config.h"
            \\
            \\#include <stdlib.h>
            \\
            \\#include "openxr_private.h"
            \\
            \\SHOCHU_DEFAULT_DEBUG_CHANNEL(openxr);
            \\
            \\
        );

        var thunks: std.ArrayList(u8) = .empty;
        var conversions: std.ArrayList(ConversionJob) = .empty;
        const funcs = try self.collectTypes(.functions_only, false, true);
        for (funcs) |f| {
            if (!f.needsThunk()) continue;
            try self.appendUnixThunk(&thunks, f, &conversions, "thunk64_", false);
            try self.appendUnixThunk(&thunks, f, &conversions, "thunk32_", true);
        }

        var seen_convs = std.StringHashMap(void).init(self.allocator);
        var resolved: std.ArrayList(ResolvedConv) = .empty;
        try self.resolveConversionsPostOrder(conversions.items, &seen_convs, &resolved);

        var conv_helpers: std.ArrayList(u8) = .empty;
        var win32_structs: std.ArrayList(*TypeEntry) = .empty;

        for (resolved.items) |rc| {
            if (rc.job.kind == .struct_conv) {
                const op = rc.job.kind.struct_conv.record;
                const exts = try self.getStructExtensions(op);
                for (exts) |e| {
                    if (self.recordNeedsWin32Type(e)) try win32_structs.append(self.allocator, e);
                }
                const children = try self.getStructChildren(op);
                for (children) |e| {
                    if (self.recordNeedsWin32Type(e)) try win32_structs.append(self.allocator, e);
                }
                if (self.recordNeedsWin32Type(op)) {
                    try win32_structs.append(self.allocator, op);
                }
            }
            try conv_helpers.appendSlice(self.allocator, rc.definition);
        }

        const W32Sort = struct {
            fn lessThan(_: void, a: *TypeEntry, b: *TypeEntry) bool {
                if (a.order != b.order) return a.order > b.order;
                return std.mem.order(u8, a.name, b.name) == .lt;
            }
        };
        std.mem.sort(*TypeEntry, win32_structs.items, {}, W32Sort.lessThan);

        var seen_defs = std.StringHashMap(void).init(self.allocator);
        for (win32_structs.items) |st| {
            if (seen_defs.contains(st.name)) continue;
            try seen_defs.put(st.name, {});
            try self.appendRecordDefinition(&out, st, "32");
        }

        var seen_unions = std.StringHashMap(void).init(self.allocator);
        for (win32_structs.items) |st| {
            if (seen_unions.contains(st.name)) continue;
            try seen_unions.put(st.name, {});
            try self.appendPolymorphicUnion(&out, st, "32");
        }

        try out.appendSlice(self.allocator, conv_helpers.items);
        try out.appendSlice(self.allocator, thunks.items);

        try out.appendSlice(self.allocator, "static const char * const xr_extensions[] =\n{\n");
        for (self.extensions.items) |ext| {
            if (!ext.is_exposed) continue;
            try out.print(self.allocator, "    \"{s}\",\n", .{ext.name});
        }
        try out.appendSlice(self.allocator,
            \\};
            \\
            \\BOOL shochu_xr_extension_supported(const char *name)
            \\{
            \\    unsigned int i;
            \\    for (i = 0; i < ARRAY_SIZE(xr_extensions); i++)
            \\    {
            \\        if (strcmp(xr_extensions[i], name) == 0)
            \\            return TRUE;
            \\    }
            \\    return FALSE;
            \\}
            \\
            \\BOOL shochu_xr_is_type_wrapped(XrObjectType type)
            \\{
            \\    return FALSE
        );

        const handles = try self.collectTypes(.handles, true, true);
        for (handles) |h| {
            if (h.data.handle.isWrapped()) {
                try out.print(self.allocator, " ||\n        type == {s}", .{h.data.handle.object_type.?});
            }
        }
        try out.appendSlice(self.allocator,
            \\;
            \\}
            \\
            \\#ifdef _WIN64
            \\
            \\const unixlib_entry_t shochu_unix_call_funcs[] =
            \\{
            \\    init_openxr,
            \\    is_available_instance_function_openxr,
            \\
        );

        for (funcs) |f| {
            if (!f.needsThunk()) continue;
            const cast: []const u8 = if (f.isPerfCritical()) "(void *)" else "";
            try out.print(self.allocator, "    {s}thunk64_{s},\n", .{ cast, f.name });
        }
        try out.appendSlice(self.allocator,
            \\};
            \\C_ASSERT(ARRAYSIZE(shochu_unix_call_funcs) == unix_count);
            \\
            \\#endif /* _WIN64 */
            \\
            \\#ifdef _WIN64
            \\const unixlib_entry_t shochu_unix_call_wow64_funcs[] =
            \\#else
            \\const unixlib_entry_t shochu_unix_call_funcs[] =
            \\#endif
            \\{
            \\    wow64_init_openxr,
            \\    is_available_instance_function_openxr32,
            \\
        );
        for (funcs) |f| {
            if (!f.needsThunk()) continue;
            const cast: []const u8 = if (f.isPerfCritical()) "(void *)" else "";
            try out.print(self.allocator, "    {s}thunk32_{s},\n", .{ cast, f.name });
        }
        try out.appendSlice(self.allocator,
            \\};
            \\C_ASSERT(ARRAYSIZE(shochu_unix_call_funcs) == unix_count);
            \\
        );
        return out.toOwnedSlice(self.allocator);
    }

    fn generateLoaderThunksH(self: *Registry) ![]u8 {
        var out: std.ArrayList(u8) = .empty;
        try self.appendCopyright(&out);
        try out.appendSlice(self.allocator,
            \\#ifndef __SHOCHU_OPENXR_LOADER_THUNKS_H
            \\#define __SHOCHU_OPENXR_LOADER_THUNKS_H
            \\
            \\enum unix_call
            \\{
            \\    unix_init,
            \\    unix_is_available_instance_function,
            \\
        );
        const funcs = try self.collectTypes(.functions_only, false, true);
        for (funcs) |f| {
            if (!f.needsThunk()) continue;
            try out.print(self.allocator, "    unix_{s},\n", .{f.name});
        }
        try out.appendSlice(self.allocator, "    unix_count,\n};\n\n");

        for (funcs) |f| {
            if (!f.needsThunk()) continue;
            const fd = &f.data.function;
            try out.print(self.allocator, "struct {s}_params\n{{\n", .{f.name});
            for (fd.params.items) |*p| {
                try out.appendSlice(self.allocator, "    ");
                try p.appendAsMember(self, self.allocator, &out, false);
                try out.appendSlice(self.allocator, ";\n");
            }
            if (!std.mem.eql(u8, fd.ret_type, "void")) {
                try out.print(self.allocator, "    {s} result;\n", .{fd.ret_type});
            }
            try out.appendSlice(self.allocator, "};\n\n");
        }

        try out.appendSlice(self.allocator, "#endif /* __SHOCHU_OPENXR_LOADER_THUNKS_H */\n");
        return out.toOwnedSlice(self.allocator);
    }

    fn generateLoaderThunksC(self: *Registry) ![]u8 {
        var out: std.ArrayList(u8) = .empty;
        try self.appendCopyright(&out);
        try out.appendSlice(self.allocator,
            \\#include "openxr_loader.h"
            \\
            \\SHOCHU_DEFAULT_DEBUG_CHANNEL(openxr);
            \\
            \\
        );

        const funcs = try self.collectTypes(.functions_only, false, true);
        for (funcs) |f| {
            if (!f.needsLoaderThunk()) continue;
            const fd = &f.data.function;
            try out.print(self.allocator, "{s} WINAPI {s}(", .{ fd.ret_type, f.name });
            try self.appendFuncParams(&out, fd.params.items);
            try out.print(self.allocator, ")\n{{\n    struct {s}_params params;\n", .{f.name});
            for (fd.params.items) |p| {
                try out.print(self.allocator, "    params.{s} = {s};\n", .{ p.name, p.name });
            }
            if (f.isPerfCritical()) {
                try out.print(self.allocator, "    UNIX_CALL({s}, &params);\n", .{f.name});
            } else {
                try out.print(self.allocator, "    UNIX_CALL_CHECKED({s}, &params);\n", .{f.name});
            }
            if (!std.mem.eql(u8, fd.ret_type, "void")) {
                try out.appendSlice(self.allocator, "    return params.result;\n");
            }
            try out.appendSlice(self.allocator, "}\n\n");
        }

        try out.appendSlice(self.allocator, "static const struct openxr_func xr_instance_dispatch_table[] =\n{\n");
        for (funcs) |f| {
            if (!f.isClientInstance()) continue;
            try out.print(self.allocator, "    {{\"{s}\", {s}}},\n", .{ f.name, f.name });
        }
        try out.appendSlice(self.allocator,
            \\};
            \\
            \\void *shochu_xr_get_instance_proc_addr(const char *name)
            \\{
            \\    unsigned int i;
            \\    for (i = 0; i < ARRAY_SIZE(xr_instance_dispatch_table); i++)
            \\    {
            \\        if (strcmp(xr_instance_dispatch_table[i].name, name) == 0)
            \\        {
            \\            TRACE("Found name=%s in instance table\n", debugstr_a(name));
            \\            return xr_instance_dispatch_table[i].func;
            \\        }
            \\    }
            \\    return NULL;
            \\}
            \\
        );
        return out.toOwnedSlice(self.allocator);
    }

    fn generateOpenxrJson(allocator: std.mem.Allocator) ![]u8 {
        return std.fmt.allocPrint(allocator,
            \\{{
            \\    "file_format_version": "1.0.0",
            \\    "ICD": {{
            \\        "library_path": ".\\shochuopenxr.dll",
            \\        "api_version": "{s}"
            \\    }}
            \\}}
            \\
        , .{XR_XML_VERSION});
    }
};

pub fn generateAll(allocator: std.mem.Allocator, xml_path: []const u8, out_dir: []const u8) !void {
    const xml_data = try fs_util.readFileAlloc(allocator, xml_path, 32 * 1024 * 1024);
    const root = try xml.parse(allocator, xml_data);

    var reg = try Registry.init(allocator);
    try reg.parseXml(root);

    fs_util.makedirs(allocator, out_dir);

    const files = [_]struct { name: []const u8, content: []u8 }{
        .{ .name = SHOCHU_OPENXR_H, .content = try reg.generateShochuOpenxrH() },
        .{ .name = SHOCHU_OPENXR_THUNKS_H, .content = try reg.generateThunksH() },
        .{ .name = SHOCHU_OPENXR_THUNKS_C, .content = try reg.generateThunksC() },
        .{ .name = SHOCHU_OPENXR_LOADER_THUNKS_H, .content = try reg.generateLoaderThunksH() },
        .{ .name = SHOCHU_OPENXR_LOADER_THUNKS_C, .content = try reg.generateLoaderThunksC() },
        .{ .name = SHOCHU_OPENXR_JSON, .content = try Registry.generateOpenxrJson(allocator) },
    };

    for (files) |f| {
        const dst = try std.fs.path.join(allocator, &.{ out_dir, f.name });
        try fs_util.writeFileAll(allocator, dst, f.content);
    }
}

extern "c" fn system(command: [*:0]const u8) c_int;

fn downloadXrXml(allocator: std.mem.Allocator, dst_path: []const u8) !void {
    if (fs_util.isRegularFile(allocator, dst_path)) return;
    const url = try std.fmt.allocPrint(
        allocator,
        "https://raw.githubusercontent.com/KhronosGroup/OpenXR-SDK/release-{s}/specification/registry/xr.xml",
        .{XR_XML_VERSION},
    );
    const cmd = try std.fmt.allocPrintSentinel(allocator, "curl -fsSL '{s}' -o '{s}'", .{ url, dst_path }, 0);
    const rc = system(cmd.ptr);
    if (rc != 0) return error.DownloadFailed;
}

pub fn main(init: std.process.Init) !u8 {
    const allocator = init.arena.allocator();
    const args = try init.minimal.args.toSlice(allocator);

    var xml_path: ?[]const u8 = null;
    var out_dir: []const u8 = ".";
    var verbose: usize = 0;

    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const arg = args[i];
        if (std.mem.eql(u8, arg, "-h") or std.mem.eql(u8, arg, "--help")) {
            _ = fs_util.writeAllFd(1,
                \\Usage: make_openxr [-v] [-x <xr.xml>] [-X <video.xml>] [-o <out_dir>]
                \\Generates shochuopenxr.h, shochuopenxr.json, openxr_thunks.{h,c}, loader_thunks.{h,c}.
                \\
            ) catch {};
            return 0;
        } else if (std.mem.eql(u8, arg, "-v") or std.mem.eql(u8, arg, "--verbose")) {
            verbose += 1;
        } else if (std.mem.eql(u8, arg, "-x") or std.mem.eql(u8, arg, "--xml")) {
            i += 1;
            if (i >= args.len) return 2;
            xml_path = args[i];
        } else if (std.mem.eql(u8, arg, "-X") or std.mem.eql(u8, arg, "--video-xml")) {
            i += 1; // accepted for CLI parity
        } else if (std.mem.eql(u8, arg, "-o") or std.mem.eql(u8, arg, "--out-dir")) {
            i += 1;
            if (i >= args.len) return 2;
            out_dir = args[i];
        }
    }

    if (verbose > 0) {
        _ = fs_util.writeAllFd(2, "make_openxr: generating OpenXR headers and thunks\n") catch {};
    }

    const resolved_xml = if (xml_path) |p| p else blk: {
        const default_name = try std.fmt.allocPrint(allocator, "xr-{s}.xml", .{XR_XML_VERSION});
        const p = try std.fs.path.join(allocator, &.{ out_dir, default_name });
        fs_util.makedirs(allocator, out_dir);
        downloadXrXml(allocator, p) catch {
            _ = fs_util.writeAllFd(2, "make_openxr: failed to download xr.xml (pass -x <path> for offline use)\n") catch {};
            return 1;
        };
        break :blk p;
    };

    generateAll(allocator, resolved_xml, out_dir) catch |err| {
        const msg = try std.fmt.allocPrint(allocator, "make_openxr: error: {}\n", .{err});
        _ = fs_util.writeAllFd(2, msg) catch {};
        return 1;
    };
    return 0;
}

test "snakeCaseAlloc matches OpenXR MAX_ENUM naming" {
    const alloc = std.testing.allocator;
    const s1 = try snakeCaseAlloc(alloc, "XrStructureType");
    defer alloc.free(s1);
    try std.testing.expectEqualStrings("Xr_Structure_Type", s1);

    const s2 = try snakeCaseAlloc(alloc, "XrResult");
    defer alloc.free(s2);
    try std.testing.expectEqualStrings("Xr_Result", s2);
}

test "make_openxr generates valid outputs from synthetic xr.xml" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const alloc = arena.allocator();

    const sample_xml =
        \\<?xml version="1.0" encoding="UTF-8"?>
        \\<registry>
        \\  <comment>Copyright (c) Test Khronos</comment>
        \\  <types>
        \\    <type category="basetype">typedef uint64_t <name>XrFlags64</name>;</type>
        \\    <type category="handle"><type>XR_DEFINE_HANDLE</type>(<name>XrInstance</name>)</type>
        \\    <type category="struct" name="XrBaseInStructure">
        \\      <member><type>XrStructureType</type> <name>type</name></member>
        \\      <member>const struct <type>XrBaseInStructure</type>* <name>next</name></member>
        \\    </type>
        \\  </types>
        \\  <enums name="XrStructureType" type="enum">
        \\    <enum value="0" name="XR_TYPE_UNKNOWN"/>
        \\  </enums>
        \\  <enums name="XrObjectType" type="enum">
        \\    <enum value="1" name="XR_OBJECT_TYPE_INSTANCE"/>
        \\  </enums>
        \\  <enums name="XrResult" type="enum">
        \\    <enum value="0" name="XR_SUCCESS"/>
        \\  </enums>
        \\  <commands>
        \\    <command>
        \\      <proto><type>XrResult</type> <name>xrDestroyInstance</name></proto>
        \\      <param><type>XrInstance</type> <name>instance</name></param>
        \\    </command>
        \\  </commands>
        \\  <feature api="openxr" name="XR_VERSION_1_0" number="1.0">
        \\    <require>
        \\      <type name="XrInstance"/>
        \\      <type name="XrBaseInStructure"/>
        \\      <type name="XrStructureType"/>
        \\      <type name="XrObjectType"/>
        \\      <type name="XrResult"/>
        \\      <command name="xrDestroyInstance"/>
        \\    </require>
        \\  </feature>
        \\  <extensions/>
        \\</registry>
    ;

    const root = try xml.parse(alloc, sample_xml);
    var reg = try Registry.init(alloc);
    try reg.parseXml(root);

    const hdr = try reg.generateShochuOpenxrH();
    try std.testing.expect(std.mem.indexOf(u8, hdr, "XR_DEFINE_HANDLE(XrInstance)") != null);
    try std.testing.expect(std.mem.indexOf(u8, hdr, "XR_STRUCTURE_TYPE_MAX_ENUM = 0x7fffffff") != null);
    try std.testing.expect(std.mem.indexOf(u8, hdr, "XrResult XRAPI_CALL xrDestroyInstance(XrInstance instance);") != null);

    const tc = try reg.generateThunksC();
    try std.testing.expect(std.mem.indexOf(u8, tc, "shochu_instance_from_handle(params->instance)->host_instance") != null);
    try std.testing.expect(std.mem.indexOf(u8, tc, "type == XR_OBJECT_TYPE_INSTANCE") != null);
}
