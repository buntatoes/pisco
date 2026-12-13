// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes

//! Pure-Zig OpenVR C++/ABI wrapper generator for Pisco (`vrclient_x64`).
//!
//! Full 1:1 replacement for `vrclient_x64/gen_wrapper.py`, dynamically loading
//! `libclang` via `clang_ffi.zig` to parse OpenVR SDK headers across all
//! four ABIs (`u32`, `u64`, `w32`, `w64`) and emit:
//!   - `cpp<Class>_<Version>.cpp`
//!   - `win<Class>.c` (vtable + `FnTable` flat C API constructors/destructors)
//!   - `flatapi.c` (x86/x86_64 flat C API assembly call thunks)
//!   - `vrclient_generated.h`
//!   - `vrclient_generated.c`
//!   - `vrclient_structs_generated.h`
//!   - `unix_private_generated.h`
//!   - `unixlib_generated.h`
//!   - `unixlib_generated.cpp`

const std = @import("std");
const common = @import("common");
const fs_util = common.fs_util;
const cf = @import("clang_ffi.zig");

const ABIS = [_][]const u8{ "u32", "u64", "w32", "w64" };

const SDK_VERSIONS = [_][]const u8{
    "v2.15.6",  "v2.12.14", "v2.7.1",   "v2.5.1",   "v2.2.3",   "v2.0.10",
    "v1.26.7",  "v1.23.7",  "v1.16.8",  "v1.14.15", "v1.13.10", "v1.12.5",
    "v1.11.11", "v1.10.30", "v1.9.16",  "v1.8.19",  "v1.7.15",  "v1.6.10",
    "v1.5.17",  "v1.4.18",  "v1.3.22",  "v1.2.10",  "v1.1.3b",  "v1.0.17",
    "v1.0.16",  "v1.0.15",  "v1.0.14",  "v1.0.13",  "v1.0.12",  "v1.0.11",
    "v1.0.10",  "v1.0.9",   "v1.0.8",   "v1.0.7",   "v1.0.6",   "v1.0.5",
    "v1.0.4",   "v1.0.3a",  "v1.0.3",   "v1.0.2",   "v1.0.1",   "v1.0.0",
    "v0.9.20",  "v0.9.19",  "v0.9.18",  "v0.9.17",  "v0.9.16",  "v0.9.15",
    "v0.9.14",  "v0.9.13",  "v0.9.12",  "v0.9.11",  "v0.9.10",  "v0.9.9",
    "v0.9.8",   "v0.9.7",   "v0.9.6",   "v0.9.4",   "v0.9.3",   "v0.9.2",
    "v0.9.1",   "v0.9.0",
};

const SDK_CLASSES = [_][]const u8{
    "IVRApplications",
    "IVRChaperone",
    "IVRChaperoneSetup",
    "IVRCompositor",
    "IVRControlPanel",
    "IVRDriverManager",
    "IVRExtendedDisplay",
    "IVRNotifications",
    "IVRInput",
    "IVRIOBuffer",
    "IVRMailbox",
    "IVROverlay",
    "IVRRenderModels",
    "IVRResources",
    "IVRScreenshots",
    "IVRSettings",
    "IVRSystem",
    "IVRTrackedCamera",
    "IVRHeadsetView",
    "IVROverlayView",
    "IVRClientCore",
};

const EXEMPT_STRUCTS = [_][]const u8{
    "HmdColor_t",
    "HmdMatrix33_t",
    "HmdMatrix34_t",
    "HmdMatrix44_t",
    "HmdQuad_t",
    "HmdQuaternion_t",
    "HmdQuaternionf_t",
    "HmdVector2_t",
    "HmdVector3_t",
    "HmdVector3d_t",
    "HmdVector4_t",
    "IntersectionMaskCircle_t",
    "IntersectionMaskRectangle_t",
    "CVRSettingHelper",
};

const SIZED_STRUCTS = [_][]const u8{
    "CameraVideoStreamFrameHeader_t",
    "Compositor_BenchmarkResults",
    "Compositor_CumulativeStats",
    "Compositor_StageRenderSettings",
    "InputAnalogActionData_t",
    "InputBindingInfo_t",
    "InputDigitalActionData_t",
    "InputOriginInfo_t",
    "InputPoseActionData_t",
    "InputSkeletalActionData_t",
    "InputSkeletonActionData_t",
    "Texture_t",
    "TrackedDevicePose_t",
    "VRActiveActionSet_t",
    "VRBoneTransform_t",
    "VRControllerState001_t",
    "VREvent_t",
    "VREyeTrackingData_t",
    "VROverlayIntersectionMaskPrimitive_t",
    "VROverlayView_t",
};

const StructNextSize = struct {
    name: []const u8,
    err_ret: ?[]const u8,
};

const STRUCTS_NEXT_IS_SIZE = [_]StructNextSize{
    .{ .name = "VREvent_t", .err_ret = null },
    .{ .name = "VRControllerState001_t", .err_ret = null },
    .{ .name = "InputAnalogActionData_t", .err_ret = null },
    .{ .name = "InputDigitalActionData_t", .err_ret = null },
    .{ .name = "InputPoseActionData_t", .err_ret = null },
    .{ .name = "InputSkeletalActionData_t", .err_ret = "/* VRInputError_WrongType */ 2" },
    .{ .name = "CameraVideoStreamFrameHeader_t", .err_ret = null },
    .{ .name = "Compositor_CumulativeStats", .err_ret = null },
    .{ .name = "VRActiveActionSet_t", .err_ret = null },
    .{ .name = "InputOriginInfo_t", .err_ret = null },
    .{ .name = "InputBindingInfo_t", .err_ret = null },
};

const MANUAL_STRUCTS = [_][]const u8{
    "COpenVRContext",
};

const MANUAL_WOW64_STRUCTS = [_][]const u8{
    "HiddenAreaMesh_t",
    "RenderModel_t",
    "RenderModel_TextureMap_t",
};

const UNIX_FUNCS = [_][]const u8{
    "vrclient_init",
    "vrclient_init_registry",
    "vrclient_get_unix_buffer",
    "vrclient_HmdSystemFactory",
    "vrclient_VRClientCoreFactory",
    "vrclient_unload",
};

const PathConvWtouMethod = struct {
    key: []const u8,
    params: []const []const u8,
};

const PATH_CONV_METHODS_WTOU = [_]PathConvWtouMethod{
    .{ .key = "IVRInput_SetActionManifestPath", .params = &.{"pchActionManifestPath"} },
    .{ .key = "IVRCompositor_SetOverlayFromFile", .params = &.{"pchFilePath"} },
    .{ .key = "IVROverlay_SetOverlayFromFile", .params = &.{"pchFilePath"} },
    .{ .key = "IVRApplications_AddApplicationManifest", .params = &.{"pchApplicationManifestFullPath"} },
    .{ .key = "IVRApplications_RemoveApplicationManifest", .params = &.{"pchApplicationManifestFullPath"} },
    .{ .key = "IVRScreenshots_RequestScreenshot", .params = &.{ "pchPreviewFilename", "pchVRFilename" } },
    .{ .key = "IVRScreenshots_TakeStereoScreenshot", .params = &.{ "pchPreviewFilename", "pchVRFilename" } },
    .{ .key = "IVRScreenshots_SubmitScreenshot", .params = &.{ "pchSourcePreviewFilename", "pchSourceVRFilename" } },
    .{ .key = "IVRControlPanel_undoc23", .params = &.{"a"} },
    .{ .key = "IVRControlPanel_undoc27", .params = &.{"a"} },
    .{ .key = "IVRCompositor_SetStageOverride_Async", .params = &.{"pchRenderModelPath"} },
};

fn sliceContains(list: []const []const u8, needle: []const u8) bool {
    for (list) |item| {
        if (std.mem.eql(u8, item, needle)) return true;
    }
    return false;
}

fn findNextIsSize(name: []const u8) ?StructNextSize {
    for (STRUCTS_NEXT_IS_SIZE) |s| {
        if (std.mem.eql(u8, s.name, name)) return s;
    }
    return null;
}

fn getPathConvWtou(key: []const u8) ?[]const []const u8 {
    for (PATH_CONV_METHODS_WTOU) |m| {
        if (std.mem.eql(u8, m.key, key)) return m.params;
    }
    return null;
}

fn trailingDigits(s: []const u8) ?i32 {
    if (s.len == 0) return null;
    var i = s.len;
    while (i > 0 and std.ascii.isDigit(s[i - 1])) : (i -= 1) {}
    if (i == s.len) return null;
    return std.fmt.parseInt(i32, s[i..], 10) catch null;
}

fn isManualMethod(class_name: []const u8, class_version: []const u8, method_name: []const u8, abi: u8) bool {
    const ver_opt = trailingDigits(class_version);
    var key_buf: [256]u8 = undefined;
    const key = std.fmt.bufPrint(&key_buf, "{s}_{s}", .{ class_name, method_name }) catch return false;

    const always_manual = [_][]const u8{
        "IVRApplications_LaunchInternalProcess",
        "IVRClientCore_Init",
        "IVRRenderModels_LoadTexture",
        "IVRRenderModels_LoadTexture_Async",
        "IVRRenderModels_FreeTexture",
        "IVRRenderModels_LoadRenderModel_Async",
        "IVROverlay_SetOverlayTexture",
        "IVRTrackedCamera_GetVideoStreamFrame",
    };
    if (sliceContains(&always_manual, key)) return true;

    const ver = ver_opt orelse return false;

    if (std.mem.eql(u8, key, "IVRApplications_RegisterSubprocess") or
        std.mem.eql(u8, key, "IVRCompositor_GetVulkanDeviceExtensionsRequired") or
        std.mem.eql(u8, key, "IVRCompositor_GetSubmitTexture") or
        std.mem.eql(u8, key, "IVRMailbox_undoc3"))
    {
        return abi == 'u';
    }
    if (std.mem.eql(u8, key, "IVRClientCore_BIsHmdPresent") or
        std.mem.eql(u8, key, "IVRClientCore_GetGenericInterface") or
        std.mem.eql(u8, key, "IVRClientCore_Cleanup") or
        std.mem.eql(u8, key, "IVRSystem_GetDXGIOutputInfo") or
        std.mem.eql(u8, key, "IVRCompositor_SetExplicitTimingMode") or
        std.mem.eql(u8, key, "IVRCompositor_SubmitExplicitTimingData") or
        std.mem.eql(u8, key, "IVRCompositor_PostPresentHandoff") or
        std.mem.eql(u8, key, "IVRCompositor_WaitGetPoses") or
        std.mem.eql(u8, key, "IVRRenderModels_LoadTextureD3D11_Async") or
        std.mem.eql(u8, key, "IVRRenderModels_FreeTextureD3D11") or
        std.mem.eql(u8, key, "IVRRenderModels_LoadIntoTextureD3D11_Async"))
    {
        return abi == 'w';
    }
    if (std.mem.eql(u8, key, "IVRSystem_GetOutputDevice")) return ver > 16;
    if (std.mem.eql(u8, key, "IVRCompositor_Submit") or std.mem.eql(u8, key, "IVRCompositor_SetSkyboxOverride")) return ver > 7;
    if (std.mem.eql(u8, key, "IVRCompositor_SubmitWithArrayIndex")) return ver > 8;
    if (std.mem.eql(u8, key, "IVRRenderModels_LoadRenderModel") or std.mem.eql(u8, key, "IVRRenderModels_FreeRenderModel")) return ver > 1;

    return false;
}

fn displaySdkVerAlloc(allocator: std.mem.Allocator, raw: []const u8) ![]u8 {
    const s = if (std.mem.startsWith(u8, raw, "v")) raw[1..] else raw;
    var out: std.ArrayList(u8) = .empty;
    for (s) |c| {
        if (c != '.') try out.append(allocator, c);
    }
    return out.toOwnedSlice(allocator);
}

fn stripNs(name: []const u8) []const u8 {
    if (std.mem.startsWith(u8, name, "vr::")) return name["vr::".len..];
    return name;
}

const RecordKind = enum {
    struct_rec,
    union_rec,
    class_rec,
};

const PaddedField = union(enum) {
    padding: struct { offset: i64, size: i64 },
    field: struct {
        cursor: cf.CXCursor,
        name: []const u8,
        cx_type: cf.CXType,
        size: i64,
        offset: i64,
    },
};

const MethodInfo = struct {
    sdkver: []const u8,
    abi: []const u8,
    cursor: cf.CXCursor,
    klass: *RecordInfo,
    index: usize,
    override_idx: usize,
    is_destructor: bool,
    result_type: cf.CXType,
    spelling: []const u8,
    name: []const u8,
    args: []cf.CXCursor,

    fn fullNameAlloc(self: *const MethodInfo, allocator: std.mem.Allocator) ![]u8 {
        const kfn = try self.klass.fullNameAlloc(allocator);
        return std.fmt.allocPrint(allocator, "{s}_{s}", .{ kfn, self.name });
    }
};

const RecordInfo = struct {
    kind: RecordKind,
    sdkver: []const u8,
    abi: []const u8,
    cursor: cf.CXCursor,
    name: []const u8,
    version: []const u8 = "",
    cx_type: cf.CXType,
    size: i64 = 0,
    align_bytes: i64 = 0,
    id: []const u8,
    decl_order: i32 = 0,
    padded_fields: ?[]PaddedField = null,
    methods: ?[]MethodInfo = null,
    conv_cache: std.StringHashMap(bool),

    fn fullNameAlloc(self: *const RecordInfo, allocator: std.mem.Allocator) ![]u8 {
        if (self.version.len == 0) return allocator.dupe(u8, self.name);
        return std.fmt.allocPrint(allocator, "{s}_{s}", .{ self.name, self.version });
    }
};

const AbiSet = struct {
    u32_rec: *RecordInfo,
    u64_rec: *RecordInfo,
    w32_rec: *RecordInfo,
    w64_rec: *RecordInfo,

    fn get(self: *const AbiSet, abi: []const u8) *RecordInfo {
        if (std.mem.eql(u8, abi, "u32")) return self.u32_rec;
        if (std.mem.eql(u8, abi, "u64")) return self.u64_rec;
        if (std.mem.eql(u8, abi, "w32")) return self.w32_rec;
        return self.w64_rec;
    }

    fn all(self: *const AbiSet) [4]*RecordInfo {
        return .{ self.u32_rec, self.u64_rec, self.w32_rec, self.w64_rec };
    }
};

const Generator = struct {
    allocator: std.mem.Allocator,
    clang: *const cf.LibClang,
    index: cf.CXIndex,
    clang_inc: ?[]const u8,
    sdk_dir: []const u8,
    out_dir: []const u8,
    sdk_versions: []const []const u8,

    tus: std.ArrayList(cf.CXTranslationUnit) = .empty,
    all_versions: std.StringHashMap(std.StringHashMap([]const u8)),
    all_structs: std.StringHashMap(std.StringHashMap([4]?*RecordInfo)),
    struct_names_order: std.ArrayList([]const u8) = .empty,
    unique_structs: std.StringHashMap(void),
    all_classes: std.StringHashMap(*RecordInfo),

    current_sdkver: []const u8 = "",
    max_c_api_param_count: usize = 0,

    fn init(
        allocator: std.mem.Allocator,
        clang: *const cf.LibClang,
        clang_inc: ?[]const u8,
        sdk_dir: []const u8,
        out_dir: []const u8,
        sdk_versions: []const []const u8,
    ) !Generator {
        const idx = clang.createIndex(0, 0) orelse return error.ClangIndexFailed;
        return .{
            .allocator = allocator,
            .clang = clang,
            .index = idx,
            .clang_inc = clang_inc,
            .sdk_dir = sdk_dir,
            .out_dir = out_dir,
            .sdk_versions = sdk_versions,
            .all_versions = std.StringHashMap(std.StringHashMap([]const u8)).init(allocator),
            .all_structs = std.StringHashMap(std.StringHashMap([4]?*RecordInfo)).init(allocator),
            .unique_structs = std.StringHashMap(void).init(allocator),
            .all_classes = std.StringHashMap(*RecordInfo).init(allocator),
        };
    }

    fn deinit(self: *Generator) void {
        for (self.tus.items) |tu| self.clang.disposeTranslationUnit(tu);
        self.clang.disposeIndex(self.index);
    }

    fn abiIdx(abi: []const u8) usize {
        if (std.mem.eql(u8, abi, "u32")) return 0;
        if (std.mem.eql(u8, abi, "u64")) return 1;
        if (std.mem.eql(u8, abi, "w32")) return 2;
        return 3;
    }

    fn canonicalTypename(self: *Generator, t: cf.CXType) ![]const u8 {
        var sp: []const u8 = try self.clang.typeSpelling(self.allocator, self.clang.getCanonicalType(t));
        if (std.mem.startsWith(u8, sp, "const ")) sp = sp["const ".len..];
        return stripNs(sp);
    }

    fn underlyingType(self: *Generator, t: cf.CXType) cf.CXType {
        const c = self.clang.getCanonicalType(t);
        if (c.kind == cf.TypeKind.LVALUEREFERENCE or c.kind == cf.TypeKind.POINTER) {
            return self.underlyingType(self.clang.getPointeeType(c));
        }
        if (c.kind == cf.TypeKind.CONSTANTARRAY) {
            return self.underlyingType(self.clang.getElementType(c));
        }
        return c;
    }

    fn isPointerPointer(self: *Generator, t: cf.CXType) bool {
        const c = self.clang.getCanonicalType(t);
        if (c.kind != cf.TypeKind.POINTER) return false;
        const p = self.clang.getCanonicalType(self.clang.getPointeeType(c));
        return p.kind == cf.TypeKind.POINTER;
    }

    fn findStructAbis(self: *Generator, raw_name: []const u8, sdkver: []const u8) ?AbiSet {
        const name = stripNs(raw_name);
        const by_sdk = self.all_structs.get(name) orelse return null;
        const slots = by_sdk.get(sdkver) orelse return null;
        if (slots[0] == null or slots[1] == null or slots[2] == null or slots[3] == null) return null;
        return .{
            .u32_rec = slots[0].?,
            .u64_rec = slots[1].?,
            .w32_rec = slots[2].?,
            .w64_rec = slots[3].?,
        };
    }

    fn getPaddedFields(self: *Generator, rec: *RecordInfo) std.mem.Allocator.Error![]PaddedField {
        if (rec.padded_fields) |pf| return pf;
        var fields: std.ArrayList(PaddedField) = .empty;
        if (sliceContains(&EXEMPT_STRUCTS, rec.name)) {
            try fields.append(self.allocator, .{ .padding = .{ .offset = 0, .size = rec.size } });
            rec.padded_fields = try fields.toOwnedSlice(self.allocator);
            return rec.padded_fields.?;
        }

        var size: i64 = 0;
        const children = try self.clang.getChildren(self.allocator, rec.cursor);
        if (children.len > 0) {
            const first = children[0];
            if (self.clang.getCursorKind(first) == cf.CursorKind.CXX_BASE_SPECIFIER) {
                const bt = self.clang.getCursorType(first);
                const bfields = try self.clang.getFields(self.allocator, bt);
                if (bfields.len > 0) {
                    const bname = try self.canonicalTypename(bt);
                    if (self.findStructAbis(bname, rec.sdkver)) |babis| {
                        try fields.appendSlice(self.allocator, try self.getPaddedFields(babis.get(rec.abi)));
                        size = @intCast(self.clang.getSizeOf(bt));
                    }
                }
            }
        }

        const cfields = try self.clang.getFields(self.allocator, rec.cx_type);
        for (cfields) |fc| {
            const fname = try self.clang.cursorSpelling(self.allocator, fc);
            const bit_off = try self.clang.getFieldOffset(self.allocator, rec.cx_type, fname);
            const byte_off = @divTrunc(bit_off, 8);
            if (size < byte_off) {
                try fields.append(self.allocator, .{ .padding = .{ .offset = size, .size = byte_off - size } });
            }
            const ftype = self.clang.getCursorType(fc);
            const fsize: i64 = @intCast(self.clang.getSizeOf(ftype));
            try fields.append(self.allocator, .{ .field = .{
                .cursor = fc,
                .name = fname,
                .cx_type = ftype,
                .size = fsize,
                .offset = byte_off,
            } });
            size = @max(size, byte_off + fsize);
        }

        if (size < rec.size) {
            try fields.append(self.allocator, .{ .padding = .{ .offset = size, .size = rec.size - size } });
        }
        rec.padded_fields = try fields.toOwnedSlice(self.allocator);
        return rec.padded_fields.?;
    }

    fn getMethods(self: *Generator, rec: *RecordInfo) ![]MethodInfo {
        if (rec.methods) |m| return m;
        const Ov = struct { idx: usize, count: usize };
        var list: std.ArrayList(MethodInfo) = .empty;
        var overrides = std.StringHashMap(Ov).init(self.allocator);

        const children = try self.clang.getChildren(self.allocator, rec.cursor);
        var vtable_idx: usize = 0;
        for (children) |c| {
            const k = self.clang.getCursorKind(c);
            const is_m = (k == cf.CursorKind.CXX_METHOD and self.clang.isVirtualMethod(c) != 0);
            const is_d = (k == cf.CursorKind.DESTRUCTOR);
            if (!is_m and !is_d) continue;

            const sp = try self.clang.cursorSpelling(self.allocator, c);
            const ov: Ov = if (overrides.get(sp)) |prev|
                .{ .idx = prev.idx, .count = prev.count }
            else
                .{ .idx = vtable_idx, .count = 1 };
            try overrides.put(sp, .{ .idx = ov.idx, .count = ov.count + 1 });

            const name = if (is_d)
                (if (ov.count > 1) try std.fmt.allocPrint(self.allocator, "destructor_{d}", .{ov.count}) else "destructor")
            else
                (if (ov.count > 1) try std.fmt.allocPrint(self.allocator, "{s}_{d}", .{ sp, ov.count }) else sp);

            const nargs = self.clang.getNumArguments(c);
            var args_list: std.ArrayList(cf.CXCursor) = .empty;
            if (nargs > 0) {
                var ai: c_uint = 0;
                while (ai < @as(c_uint, @intCast(nargs))) : (ai += 1) {
                    try args_list.append(self.allocator, self.clang.getArgument(c, ai));
                }
            }

            try list.append(self.allocator, .{
                .sdkver = rec.sdkver,
                .abi = rec.abi,
                .cursor = c,
                .klass = rec,
                .index = ov.idx,
                .override_idx = ov.count,
                .is_destructor = is_d,
                .result_type = self.clang.getCursorResultType(c),
                .spelling = sp,
                .name = name,
                .args = try args_list.toOwnedSlice(self.allocator),
            });
            vtable_idx += 1;
        }
        rec.methods = try list.toOwnedSlice(self.allocator);
        return rec.methods.?;
    }

    fn setRecordUsed(self: *Generator, rec: *RecordInfo, order: i32) std.mem.Allocator.Error!void {
        if (rec.decl_order <= order) return;
        rec.decl_order = order;
        if (rec.kind == .class_rec) return;
        const pfields = try self.getPaddedFields(rec);
        for (pfields) |pf| {
            if (pf == .field) {
                const fname = try self.canonicalTypename(pf.field.cx_type);
                if (self.findStructAbis(fname, rec.sdkver)) |abis| {
                    try self.setRecordUsed(abis.get(rec.abi), order - 1);
                }
            }
        }
    }

    fn recordNeedsConversion(self: *Generator, a: *RecordInfo, b: *RecordInfo) std.mem.Allocator.Error!bool {
        if (a.kind == .class_rec or b.kind == .class_rec) {
            return a.abi[0] != b.abi[0];
        }
        if (a.conv_cache.get(b.id)) |cached| return cached;
        try a.conv_cache.put(b.id, true);
        try b.conv_cache.put(a.id, true);

        if (sliceContains(&SIZED_STRUCTS, a.name) and a.size != b.size) return true;

        const af_all = try self.getPaddedFields(a);
        const bf_all = try self.getPaddedFields(b);
        var af: std.ArrayList(PaddedField) = .empty;
        var bf: std.ArrayList(PaddedField) = .empty;
        for (af_all) |f| if (f == .field) try af.append(self.allocator, f);
        for (bf_all) |f| if (f == .field) try bf.append(self.allocator, f);
        if (af.items.len != bf.items.len) return true;

        for (af.items, bf.items) |fa, fb| {
            if (fa.field.offset != fb.field.offset) return true;
            if (try self.fieldTypeNeedsConversion(fa.field.cx_type, a.sdkver, a.abi, fb.field.cx_type, b.sdkver, b.abi)) {
                return true;
            }
        }
        try a.conv_cache.put(b.id, false);
        try b.conv_cache.put(a.id, false);
        return false;
    }

    fn fieldTypeNeedsConversion(
        self: *Generator,
        ta: cf.CXType,
        sdkver_a: []const u8,
        abi_a: []const u8,
        tb: cf.CXType,
        sdkver_b: []const u8,
        abi_b: []const u8,
    ) !bool {
        const na = try self.canonicalTypename(ta);
        const nb = try self.canonicalTypename(tb);
        const ra = if (self.findStructAbis(na, sdkver_a)) |ab| ab.get(abi_a) else null;
        const rb = if (self.findStructAbis(nb, sdkver_b)) |ab| ab.get(abi_b) else null;
        if (ra != null and rb != null) return self.recordNeedsConversion(ra.?, rb.?);
        const ca = self.clang.getCanonicalType(ta);
        if (ca.kind == cf.TypeKind.POINTER and self.clang.getPointeeType(ca).kind == cf.TypeKind.FUNCTIONPROTO) {
            return !std.mem.eql(u8, abi_a, abi_b);
        }
        return false;
    }

    fn structNeedsConversion(self: *Generator, t: cf.CXType, wow64: bool) !bool {
        const name = try self.canonicalTypename(t);
        if (sliceContains(&EXEMPT_STRUCTS, name)) return false;
        if (self.unique_structs.contains(name)) return false;
        if (sliceContains(&MANUAL_STRUCTS, name)) return true;

        const abis = self.findStructAbis(name, self.current_sdkver) orelse return false;
        if (try self.recordNeedsConversion(abis.w32_rec, abis.u32_rec)) return true;
        if (try self.recordNeedsConversion(abis.w64_rec, abis.u64_rec)) return true;
        if (try self.recordNeedsConversion(abis.w32_rec, abis.u64_rec)) return true;
        return wow64;
    }

    fn paramNeedsConversion(self: *Generator, param: cf.CXCursor, wow64: bool) !bool {
        const pt = self.clang.getCursorType(param);
        if (self.isPointerPointer(pt) and wow64) return true;
        const u = self.underlyingType(pt);
        return u.kind == cf.TypeKind.RECORD and (try self.structNeedsConversion(u, wow64));
    }

    fn callconvAlloc(self: *Generator, cursor_opt: ?cf.CXCursor, prefix: []const u8) ![]const u8 {
        const cur0 = cursor_opt orelse return "";
        const ctype = self.clang.getCursorType(cur0);
        const canon = self.clang.getCanonicalType(ctype);
        if (canon.kind != cf.TypeKind.POINTER) return "";
        const pointee = self.clang.getPointeeType(canon);
        if (pointee.kind != cf.TypeKind.FUNCTIONPROTO) return "";
        var cur = cur0;
        if (ctype.kind == cf.TypeKind.TYPEDEF) cur = self.clang.getTypeDeclaration(ctype);

        const tokens = try self.clang.getTokens(self.allocator, cur);
        var idx: usize = 0;
        while (idx < tokens.len and !std.mem.eql(u8, tokens[idx], "(")) : (idx += 1) {}
        if (idx + 1 >= tokens.len) return "";
        const tok_raw = std.mem.trim(u8, tokens[idx + 1], "_");
        const tok = if (std.mem.eql(u8, tok_raw, "*") or std.mem.eql(u8, tok_raw, "S_CALLTYPE")) "cdecl" else tok_raw;
        const upper = try asciiUpperAlloc(self.allocator, tok);
        const p0 = if (prefix.len > 0) std.ascii.toUpper(prefix[0]) else 'W';
        return std.fmt.allocPrint(self.allocator, "{c}_{s} ", .{ p0, upper });
    }

    fn declspecFuncAlloc(self: *Generator, ftype: cf.CXType, name: []const u8, prefix: []const u8) std.mem.Allocator.Error![]u8 {
        const ret = try self.declspecType(self.clang.getResultType(ftype), "", prefix, false);
        const nargs = self.clang.getNumArgTypes(ftype);
        var pbuf: std.ArrayList(u8) = .empty;
        if (nargs <= 0) {
            try pbuf.appendSlice(self.allocator, "void");
        } else {
            var i: c_uint = 0;
            while (i < @as(c_uint, @intCast(nargs))) : (i += 1) {
                if (i > 0) try pbuf.appendSlice(self.allocator, ", ");
                try pbuf.appendSlice(self.allocator, try self.declspecType(self.clang.getArgType(ftype, i), "", prefix, false));
            }
        }
        return std.fmt.allocPrint(self.allocator, "{s} ({s})({s})", .{ ret, name, pbuf.items });
    }

    fn declspecCursor(self: *Generator, cur: cf.CXCursor, name: []const u8, prefix: []const u8, wrapped: bool) ![]u8 {
        const call = try self.callconvAlloc(cur, prefix);
        return self.declspecInner(self.clang.getCursorType(cur), call, name, prefix, wrapped);
    }

    fn declspecType(self: *Generator, t: cf.CXType, name: []const u8, prefix: []const u8, wrapped: bool) std.mem.Allocator.Error![]u8 {
        return self.declspecInner(t, "", name, prefix, wrapped);
    }

    fn declspecInner(self: *Generator, raw_t: cf.CXType, call: []const u8, name: []const u8, prefix: []const u8, wrapped: bool) std.mem.Allocator.Error![]u8 {
        const decl = self.clang.getCanonicalType(raw_t);
        const const_s: []const u8 = if (self.clang.isConstQualifiedType(decl) != 0) "const " else "";

        if (decl.kind == cf.TypeKind.FUNCTIONPROTO) return self.declspecFuncAlloc(decl, name, prefix);
        if (decl.kind == cf.TypeKind.POINTER or decl.kind == cf.TypeKind.LVALUEREFERENCE) {
            const pointee = self.clang.getPointeeType(decl);
            const inner_name = try std.fmt.allocPrint(self.allocator, "*{s}{s}{s}", .{ call, const_s, name });
            const spec = try self.declspecType(pointee, inner_name, prefix, false);
            if (wrapped) {
                const typ_name = try std.fmt.allocPrint(self.allocator, "*{s}{s}", .{ call, const_s });
                const typ = try self.declspecType(pointee, typ_name, prefix, false);
                const p_upper = try asciiUpperAlloc(self.allocator, prefix);
                return std.fmt.allocPrint(self.allocator, "{s}PTR({s}, {s}, {s})", .{ p_upper, spec, name, typ });
            }
            return spec;
        }
        if (decl.kind == cf.TypeKind.CONSTANTARRAY) {
            const et = self.clang.getElementType(decl);
            const count: i64 = @intCast(self.clang.getNumElements(decl));
            if (wrapped) {
                const spec = try self.declspecType(et, const_s, prefix, false);
                const p_upper = try asciiUpperAlloc(self.allocator, prefix);
                return std.fmt.allocPrint(self.allocator, "{s}ARRAY({s}, {d}, {s})", .{ p_upper, spec, count, name });
            }
            const arr_name = try std.fmt.allocPrint(self.allocator, "({s}{s})[{d}]", .{ const_s, name, count });
            return self.declspecType(et, arr_name, prefix, false);
        }

        const sp_name = if (name.len > 0) try std.fmt.allocPrint(self.allocator, " {s}", .{name}) else "";

        if (decl.kind == cf.TypeKind.UNEXPOSED or decl.kind == cf.TypeKind.FUNCTIONPROTO) {
            return std.fmt.allocPrint(self.allocator, "void{s}", .{sp_name});
        }
        if (decl.kind == cf.TypeKind.ENUM) {
            return std.fmt.allocPrint(self.allocator, "uint{d}_t{s}", .{ self.clang.getSizeOf(decl) * 8, sp_name });
        }

        var type_name: []const u8 = try self.clang.typeSpelling(self.allocator, decl);
        if (std.mem.startsWith(u8, type_name, "const ")) type_name = type_name["const ".len..];
        type_name = stripNs(type_name);

        if (std.mem.startsWith(u8, type_name, "IVR") or std.mem.startsWith(u8, type_name, "ID3D")) {
            return std.fmt.allocPrint(self.allocator, "{s}void /*{s}*/{s}", .{ const_s, type_name, sp_name });
        }
        if (decl.kind == cf.TypeKind.RECORD and !sliceContains(&EXEMPT_STRUCTS, type_name)) {
            if (self.all_versions.get(self.current_sdkver)) |vm| {
                if (vm.get(type_name)) |ver| {
                    if (self.unique_structs.contains(type_name)) {
                        return std.fmt.allocPrint(self.allocator, "{s}{s}{s}", .{ const_s, ver, sp_name });
                    }
                    return std.fmt.allocPrint(self.allocator, "{s}{s}{s}{s}", .{ const_s, prefix, ver, sp_name });
                }
            }
        }
        if (sliceContains(&.{ "void", "char", "float", "double" }, type_name)) {
            return std.fmt.allocPrint(self.allocator, "{s}{s}{s}", .{ const_s, type_name, sp_name });
        }
        if (std.mem.startsWith(u8, type_name, "bool") or
            std.mem.startsWith(u8, type_name, "int") or
            std.mem.startsWith(u8, type_name, "long") or
            std.mem.startsWith(u8, type_name, "short") or
            std.mem.startsWith(u8, type_name, "signed"))
        {
            return std.fmt.allocPrint(self.allocator, "{s}int{d}_t{s}", .{ const_s, self.clang.getSizeOf(decl) * 8, sp_name });
        }
        if (std.mem.startsWith(u8, type_name, "uint") or std.mem.startsWith(u8, type_name, "unsigned")) {
            return std.fmt.allocPrint(self.allocator, "{s}uint{d}_t{s}", .{ const_s, self.clang.getSizeOf(decl) * 8, sp_name });
        }
        return std.fmt.allocPrint(self.allocator, "{s}{s}{s}", .{ const_s, type_name, sp_name });
    }

    // ---- SDK Loading & Parsing ----

    fn loadSdk(self: *Generator, sdkver: []const u8) !struct { versions: std.StringHashMap([]const u8), unsaved: []cf.CXUnsavedFile } {
        var versions = std.StringHashMap([]const u8).init(self.allocator);
        const sdkdir = try std.fmt.allocPrint(self.allocator, "{s}/openvr_{s}", .{ self.sdk_dir, sdkver });
        const entries = try fs_util.listDirAlloc(self.allocator, sdkdir);

        var has_vrclientcore = false;
        for (entries) |file| {
            if (std.mem.eql(u8, file, "ivrclientcore.h")) has_vrclientcore = true;
            const fpath = try std.fs.path.join(self.allocator, &.{ sdkdir, file });
            if (!fs_util.isRegularFile(self.allocator, fpath)) continue;
            const data = fs_util.readFileAlloc(self.allocator, fpath, 8 * 1024 * 1024) catch continue;
            var lit = std.mem.splitScalar(u8, data, '\n');
            while (lit.next()) |line_raw| {
                const line = std.mem.trimEnd(u8, line_raw, "\r");
                if (std.mem.indexOf(u8, line, "_Version") == null) continue;
                if (parseVrVersionLine(self.allocator, line)) |kv| {
                    try versions.put(kv.iface, kv.version);
                }
            }
        }

        const inc_file: []const u8 = if (has_vrclientcore) "ivrclientcore.h" else "openvr.h";
        const src = try std.fmt.allocPrintSentinel(self.allocator, "#include \"{s}/{s}\"\n", .{ sdkdir, inc_file }, 0);
        var unsaved = try self.allocator.alloc(cf.CXUnsavedFile, 1);
        unsaved[0] = .{ .Filename = "source.cpp", .Contents = src.ptr, .Length = src.len };
        return .{ .versions = versions, .unsaved = unsaved };
    }

    fn enumerateVrDecls(self: *Generator, root: cf.CXCursor) ![]cf.CXCursor {
        var list: std.ArrayList(cf.CXCursor) = .empty;
        const children = try self.clang.getChildren(self.allocator, root);
        for (children) |c| {
            if (self.clang.getCursorKind(c) == cf.CursorKind.NAMESPACE) {
                const dn = try self.clang.cursorDisplayName(self.allocator, c);
                if (std.mem.eql(u8, dn, "vr")) {
                    const vr_children = try self.clang.getChildren(self.allocator, c);
                    try list.appendSlice(self.allocator, vr_children);
                }
            }
        }
        return list.toOwnedSlice(self.allocator);
    }

    fn parseSdkAbi(self: *Generator, unsaved: []cf.CXUnsavedFile, sdkver: []const u8, abi: []const u8) !void {
        var args: std.ArrayList([*:0]const u8) = .empty;
        const mflag = try std.fmt.allocPrintSentinel(self.allocator, "-m{s}", .{abi[1..]}, 0);
        try args.append(self.allocator, mflag.ptr);
        if (self.clang_inc) |inc| {
            const iflag = try std.fmt.allocPrintSentinel(self.allocator, "-I{s}", .{inc}, 0);
            try args.append(self.allocator, iflag.ptr);
        }
        if (abi[0] == 'w') {
            try args.appendSlice(self.allocator, &.{
                "-D_WIN32",
                "-U__linux__",
                "-fms-extensions",
                "-mms-bitfields",
                "-Wno-ignored-attributes",
                "-Wno-incompatible-ms-struct",
            });
        } else {
            try args.append(self.allocator, "-DGNUC");
        }

        var tu: ?cf.CXTranslationUnit = null;
        const rc = self.clang.parseTranslationUnit2(
            self.index,
            "source.cpp",
            args.items.ptr,
            @intCast(args.items.len),
            unsaved.ptr,
            @intCast(unsaved.len),
            0,
            &tu,
        );
        if (rc != 0 or tu == null) return error.ClangParseFailed;
        try self.tus.append(self.allocator, tu.?);

        const ndiag = self.clang.getNumDiagnostics(tu.?);
        if (ndiag > 0) {
            var di: c_uint = 0;
            while (di < ndiag) : (di += 1) {
                if (self.clang.getDiagnostic(tu.?, di)) |d| {
                    defer self.clang.disposeDiagnostic(d);
                    const s = try self.clang.cxStringToSlice(self.allocator, self.clang.formatDiagnostic(d, self.clang.defaultDiagnosticDisplayOptions()));
                    _ = fs_util.writeAllFd(2, s) catch {};
                    _ = fs_util.writeAllFd(2, "\n") catch {};
                }
            }
            return error.ClangDiagnosticsPresent;
        }

        const versions = self.all_versions.get(sdkver).?;
        const decls = try self.enumerateVrDecls(self.clang.getTranslationUnitCursor(tu.?));
        const aidx = abiIdx(abi);

        for (decls) |c| {
            if (self.clang.isCursorDefinition(c) == 0) continue;
            const ck = self.clang.getCursorKind(c);
            const sp = try self.clang.cursorSpelling(self.allocator, c);
            const ct = self.clang.getCanonicalType(self.clang.getCursorType(c));

            if (ct.kind == cf.TypeKind.RECORD and ck != cf.CursorKind.TYPEDEF_DECL and !sliceContains(&SDK_CLASSES, sp)) {
                const rec = try self.makeRecord(sdkver, abi, c);
                const gop_name = try self.all_structs.getOrPut(rec.name);
                if (!gop_name.found_existing) {
                    gop_name.value_ptr.* = std.StringHashMap([4]?*RecordInfo).init(self.allocator);
                    try self.struct_names_order.append(self.allocator, rec.name);
                }
                const gop_ver = try gop_name.value_ptr.getOrPut(sdkver);
                if (!gop_ver.found_existing) gop_ver.value_ptr.* = .{ null, null, null, null };
                gop_ver.value_ptr[aidx] = rec;
            }

            if (ck == cf.CursorKind.CLASS_DECL and sliceContains(&SDK_CLASSES, sp)) {
                if (versions.get(sp)) |cver| {
                    if (std.mem.eql(u8, abi, "u32")) {
                        const klass = try self.makeClass(sdkver, abi, c, cver);
                        try self.all_classes.put(cver, klass);
                    }
                }
            }
        }
    }

    fn makeRecord(self: *Generator, sdkver: []const u8, abi: []const u8, c: cf.CXCursor) !*RecordInfo {
        const ct = self.clang.getCanonicalType(self.clang.getCursorType(c));
        const decl_kind = self.clang.getCursorKind(self.clang.getTypeDeclaration(self.clang.getCursorType(c)));
        var kind: RecordKind = .struct_rec;
        if (decl_kind == cf.CursorKind.UNION_DECL) {
            kind = .union_rec;
        } else {
            const kids = try self.clang.getChildren(self.allocator, c);
            for (kids) |k| {
                const kk = self.clang.getCursorKind(k);
                if ((kk == cf.CursorKind.CXX_METHOD or kk == cf.CursorKind.DESTRUCTOR) and self.clang.isVirtualMethod(k) != 0) {
                    kind = .class_rec;
                    break;
                }
            }
        }
        const name = try self.canonicalTypename(ct);
        const rec = try self.allocator.create(RecordInfo);
        rec.* = .{
            .kind = kind,
            .sdkver = sdkver,
            .abi = abi,
            .cursor = c,
            .name = name,
            .cx_type = ct,
            .size = @intCast(self.clang.getSizeOf(ct)),
            .align_bytes = @intCast(self.clang.getAlignOf(ct)),
            .id = try std.fmt.allocPrint(self.allocator, "{s}_{s}_{s}", .{ abi, name, sdkver }),
            .conv_cache = std.StringHashMap(bool).init(self.allocator),
        };
        return rec;
    }

    fn makeClass(self: *Generator, sdkver: []const u8, abi: []const u8, c: cf.CXCursor, version: []const u8) !*RecordInfo {
        const sp = try self.clang.cursorSpelling(self.allocator, c);
        const ct = self.clang.getCanonicalType(self.clang.getCursorType(c));
        const rec = try self.allocator.create(RecordInfo);
        rec.* = .{
            .kind = .class_rec,
            .sdkver = sdkver,
            .abi = abi,
            .cursor = c,
            .name = sp,
            .version = version,
            .cx_type = ct,
            .id = try std.fmt.allocPrint(self.allocator, "{s}_{s}_{s}", .{ abi, sp, sdkver }),
            .conv_cache = std.StringHashMap(bool).init(self.allocator),
        };
        return rec;
    }

    fn classifyStruct(self: *Generator, name: []const u8) !void {
        if (sliceContains(&EXEMPT_STRUCTS, name)) return;
        const by_sdk = self.all_structs.get(name) orelse return;

        const PrevEntry = struct { sdkver: []const u8, abis: AbiSet };
        var prev: std.ArrayList(PrevEntry) = .empty;
        var ver_map = std.StringHashMap([]const u8).init(self.allocator);
        var unique = true;

        var vi: usize = self.sdk_versions.len;
        while (vi > 0) {
            vi -= 1;
            const sdkver = self.sdk_versions[vi];
            if (!by_sdk.contains(sdkver)) continue;
            const abis = self.findStructAbis(name, sdkver) orelse continue;
            const arr = abis.all();

            for (arr[1..]) |other| {
                if (try self.recordNeedsConversion(arr[0], other)) {
                    unique = false;
                    break;
                }
            }

            var compat_ver: ?[]const u8 = null;
            for (prev.items) |p| {
                const parr = p.abis.all();
                var ok = true;
                for (arr, parr) |a, b| {
                    if (try self.recordNeedsConversion(a, b)) {
                        ok = false;
                        break;
                    }
                }
                if (ok) {
                    compat_ver = p.sdkver;
                    break;
                }
            }

            if (compat_ver) |cv| {
                try ver_map.put(sdkver, ver_map.get(cv).?);
            } else {
                for (arr) |r| try self.setRecordUsed(r, -1);
                const dver = try displaySdkVerAlloc(self.allocator, sdkver);
                const vname = try std.fmt.allocPrint(self.allocator, "{s}_{s}", .{ name, dver });
                try ver_map.put(sdkver, vname);
                try prev.append(self.allocator, .{ .sdkver = sdkver, .abis = abis });
            }
        }

        if (unique) try self.unique_structs.put(name, {});

        var distinct = std.StringHashMap(void).init(self.allocator);
        var vit = ver_map.valueIterator();
        while (vit.next()) |v| try distinct.put(v.*, {});

        if (distinct.count() == 1) {
            var kit = ver_map.keyIterator();
            while (kit.next()) |k| try ver_map.put(k.*, name);
        }

        for (self.sdk_versions) |sdkver| {
            if (ver_map.get(sdkver)) |v| {
                if (self.all_versions.getPtr(sdkver)) |vm| try vm.put(name, v);
            }
        }
    }

    // ---- Code Emission ----

    fn writeStructDefinition(self: *Generator, out: *std.ArrayList(u8), rec: *RecordInfo, prefix: []const u8, converters: []const []const u8) !void {
        const version = self.all_versions.get(self.current_sdkver).?.get(rec.name).?;
        const kind: []const u8 = if (rec.kind == .union_rec) "union" else "struct";
        const wrapped = prefix.len > 0;

        try out.print(self.allocator, "#pragma pack( push, {d} )\n{s} {s}{s}\n{{\n", .{ rec.align_bytes, kind, prefix, version });
        for (try self.getPaddedFields(rec)) |pf| {
            switch (pf) {
                .field => |f| try out.print(self.allocator, "    {s};\n", .{try self.declspecCursor(f.cursor, f.name, prefix, wrapped)}),
                .padding => |p| try out.print(self.allocator, "    uint8_t __pad_{d}[{d}];\n", .{ p.offset, p.size }),
            }
        }
        for (converters) |conv| {
            try out.print(self.allocator, "#ifdef __cplusplus\n    operator {s}{s}() const;\n#endif /* __cplusplus */\n", .{ conv, version });
        }
        try out.appendSlice(self.allocator, "};\n#pragma pack( pop )\n\n");
    }

    fn writeClassDefinition(self: *Generator, out: *std.ArrayList(u8), klass: *RecordInfo, prefix: []const u8) !void {
        const kfn = try klass.fullNameAlloc(self.allocator);
        try out.print(self.allocator, "struct {s}{s}\n{{\n#ifdef __cplusplus\n", .{ prefix, kfn });
        for (try self.getMethods(klass)) |m| {
            var tbuf: std.ArrayList(u8) = .empty;
            for (m.args, 0..) |a, i| {
                if (i > 0) try tbuf.appendSlice(self.allocator, ", ");
                try tbuf.appendSlice(self.allocator, try self.declspecCursor(a, "", prefix, false));
            }
            if (m.is_destructor) {
                try out.print(self.allocator, "    virtual ~{s}{s}( {s} ) = 0;\n", .{ prefix, kfn, tbuf.items });
            } else {
                const rds = try self.declspecType(m.result_type, "", prefix, false);
                try out.print(self.allocator, "    virtual {s} {s}( {s} ) = 0;\n", .{ rds, m.spelling, tbuf.items });
            }
        }
        try out.appendSlice(self.allocator, "#endif /* __cplusplus */\n};\n\n");
    }

    fn writeChecks(self: *Generator, out: *std.ArrayList(u8), rec: *RecordInfo, prefix: []const u8) !void {
        const version = self.all_versions.get(self.current_sdkver).?.get(rec.name).?;
        try out.print(self.allocator, "C_ASSERT( sizeof({s}{s}) >= {d} );\n", .{ prefix, version, rec.size });
        for (try self.getPaddedFields(rec)) |pf| {
            if (pf == .field) {
                const f = pf.field;
                try out.print(self.allocator, "C_ASSERT( offsetof({s}{s}, {s}) == {d} );\n", .{ prefix, version, f.name, f.offset });
                try out.print(self.allocator, "C_ASSERT( sizeof({s}{s}().{s}) >= {d} );\n", .{ prefix, version, f.name, f.size });
            }
        }
        try out.append(self.allocator, '\n');
    }

    fn writeConverter(self: *Generator, out: *std.ArrayList(u8), rec: *RecordInfo, dst_abi: []const u8) !void {
        const version = self.all_versions.get(self.current_sdkver).?.get(rec.name).?;
        const u_bits = if (dst_abi[0] == 'u') dst_abi[1..3] else rec.abi[1..3];
        if (std.mem.eql(u8, u_bits, "64")) {
            try out.appendSlice(self.allocator, "#if defined(__x86_64__) || defined(__aarch64__)\n");
        } else {
            try out.appendSlice(self.allocator, "#ifdef __i386__\n");
        }
        try out.print(self.allocator, "{s}_{s}::operator {s}_{s}() const\n{{\n    {s}_{s} ret;\n", .{
            rec.abi, version, dst_abi, version, dst_abi, version,
        });
        for (try self.getPaddedFields(rec)) |pf| {
            if (pf == .field) {
                try out.print(self.allocator, "    ret.{s} = this->{s};\n", .{ pf.field.name, pf.field.name });
            }
        }
        try out.appendSlice(self.allocator, "    return ret;\n}\n#endif\n\n");
    }

    fn methodReturnsUnixIface(m: *const MethodInfo) bool {
        return std.mem.startsWith(u8, m.name, "GetGenericInterface");
    }

    fn methodReturnsString(self: *Generator, m: *const MethodInfo) !bool {
        const sp = try self.clang.typeSpelling(self.allocator, m.result_type);
        return std.mem.eql(u8, sp, "const char *");
    }

    fn writeMethodParams(self: *Generator, out: *std.ArrayList(u8), m: *const MethodInfo, wow64: bool) !void {
        if (m.is_destructor) return;
        const returns_record = self.clang.getCanonicalType(m.result_type).kind == cf.TypeKind.RECORD;
        const prefix: []const u8 = if (wow64) "wow64_" else "";
        const w_pfx: []const u8 = if (wow64) "w32_" else "w_";

        const ret_decl = if (methodReturnsUnixIface(m))
            try self.allocator.dupe(u8, "struct u_iface _ret")
        else if (try self.methodReturnsString(m))
            try self.allocator.dupe(u8, "struct u_buffer _ret")
        else if (returns_record and wow64) blk: {
            const r = try self.declspecType(m.result_type, "*_ret", w_pfx, true);
            const t = try self.declspecType(m.result_type, "*", w_pfx, true);
            break :blk try std.fmt.allocPrint(self.allocator, "W32_PTR({s}, _ret, {s})", .{ r, t });
        } else blk: {
            const rn: []const u8 = if (returns_record) "*_ret" else "_ret";
            break :blk try self.declspecType(m.result_type, rn, w_pfx, wow64);
        };

        var params: std.ArrayList([]const u8) = .empty;
        try params.append(self.allocator, "struct u_iface u_iface");
        if (m.result_type.kind != cf.TypeKind.VOID) try params.append(self.allocator, ret_decl);
        for (m.args, 0..) |a, i| {
            const sp = try self.clang.cursorSpelling(self.allocator, a);
            const an = if (sp.len > 0) sp else try std.fmt.allocPrint(self.allocator, "_{c}", .{@as(u8, @intCast(0x61 + i))});
            try params.append(self.allocator, try self.declspecCursor(a, an, w_pfx, wow64));
        }

        const mfn = try m.fullNameAlloc(self.allocator);
        try out.print(self.allocator, "struct {s}{s}_params\n{{\n", .{ prefix, mfn });
        for (params.items) |p| try out.print(self.allocator, "    {s};\n", .{p});
        try out.appendSlice(self.allocator, "};\n\n");
    }

    fn writeMethodCpp(self: *Generator, out: *std.ArrayList(u8), m: *const MethodInfo, wow64: bool) !void {
        const returns_void = m.result_type.kind == cf.TypeKind.VOID;
        const returns_record = self.clang.getCanonicalType(m.result_type).kind == cf.TypeKind.RECORD;
        const prefix: []const u8 = if (wow64) "wow64_" else "";
        const mfn = try m.fullNameAlloc(self.allocator);
        const kfn = try m.klass.fullNameAlloc(self.allocator);

        var arg_names: std.ArrayList([]const u8) = .empty;
        for (m.args, 0..) |a, i| {
            const sp = try self.clang.cursorSpelling(self.allocator, a);
            const an = if (sp.len > 0) sp else try std.fmt.allocPrint(self.allocator, "_{c}", .{@as(u8, @intCast(0x61 + i))});
            try arg_names.append(self.allocator, an);
        }

        var need_convert = std.StringHashMap(cf.CXCursor).init(self.allocator);
        for (arg_names.items, m.args) |an, ac| {
            if (try self.paramNeedsConversion(ac, wow64)) try need_convert.put(an, ac);
        }

        try out.print(self.allocator,
            \\NTSTATUS {s}{s}( void *args )
            \\{{
            \\    struct {s}{s}_params *params = (struct {s}{s}_params *)args;
            \\    struct u_{s} *iface = (struct u_{s} *)params->u_iface;
            \\
        , .{ prefix, mfn, prefix, mfn, prefix, mfn, kfn, kfn });

        const mkey = try std.fmt.allocPrint(self.allocator, "{s}_{s}", .{ m.klass.name, m.spelling });
        const path_wtou = getPathConvWtou(mkey);
        if (path_wtou) |pw| {
            for (pw) |pname| {
                if (sliceContains(arg_names.items, pname)) {
                    try out.print(self.allocator, "    char *u_{s} = vrclient_dos_to_unix_path( params->{s} );\n", .{ pname, pname });
                }
            }
        }

        var need_output = std.StringHashMap(void).init(self.allocator);
        const nc_keys = try sortedMapKeys(self.allocator, &need_convert);
        for (nc_keys) |an| {
            const ac = need_convert.get(an).?;
            const at = self.clang.getCursorType(ac);
            const uan = try std.fmt.allocPrint(self.allocator, "u_{s}", .{an});
            if (at.kind != cf.TypeKind.POINTER) {
                try out.print(self.allocator, "    {s} = params->{s};\n", .{ try self.declspecCursor(ac, uan, "u_", false), an });
                continue;
            }
            const pointee = self.clang.getPointeeType(at);
            if (pointee.kind == cf.TypeKind.POINTER) {
                try need_output.put(an, {});
                try out.print(self.allocator, "    {s};\n", .{try self.declspecType(pointee, uan, "u_", false)});
                continue;
            }
            if (self.clang.isConstQualifiedType(pointee) == 0) try need_output.put(an, {});
            var ds: []const u8 = try self.declspecType(pointee, uan, "u_", false);
            if (std.mem.startsWith(u8, ds, "const ")) ds = ds["const ".len..];
            try out.print(self.allocator, "    {s};\n    if (params->{s}) u_{s} = *params->{s};\n", .{ ds, an, an, an });
        }

        var size_fixup = std.StringHashMap(void).init(self.allocator);
        for (arg_names.items, m.args, 0..) |an, ac, idx| {
            const real_t = self.underlyingType(self.clang.getCursorType(ac));
            const rt_sp = stripNs(try self.clang.typeSpelling(self.allocator, real_t));
            if (findNextIsSize(rt_sp) == null) continue;
            if (idx + 1 < m.args.len) {
                const next_name = arg_names.items[idx + 1];
                const next_sp = try self.clang.typeSpelling(self.allocator, self.clang.getCursorType(m.args[idx + 1]));
                if (std.mem.eql(u8, next_sp, "uint32_t") and need_convert.contains(an)) {
                    try out.print(self.allocator, "    uint32_t u_{s} = params->{s} ? sizeof(u_{s}) : 0;\n", .{ next_name, next_name, an });
                    try size_fixup.put(next_name, {});
                }
            }
        }

        if (returns_void) {
            try out.appendSlice(self.allocator, "    ");
        } else if (returns_record) {
            try out.appendSlice(self.allocator, "    *params->_ret = ");
        } else {
            try out.appendSlice(self.allocator, "    params->_ret = ");
        }

        try out.print(self.allocator, "iface->{s}( ", .{m.spelling});
        for (arg_names.items, m.args, 0..) |an, ac, i| {
            if (i > 0) try out.appendSlice(self.allocator, ", ");
            const in_wtou = path_wtou != null and sliceContains(path_wtou.?, an);
            if (size_fixup.contains(an) or in_wtou) {
                try out.print(self.allocator, "u_{s}", .{an});
            } else if (need_convert.contains(an)) {
                if (self.clang.getCursorType(ac).kind == cf.TypeKind.POINTER) {
                    try out.print(self.allocator, "params->{s} ? &u_{s} : nullptr", .{ an, an });
                } else {
                    try out.print(self.allocator, "u_{s}", .{an});
                }
            } else {
                try out.print(self.allocator, "params->{s}", .{an});
            }
        }
        try out.appendSlice(self.allocator, " );\n");

        const no_keys = try sortedVoidMapKeys(self.allocator, &need_output);
        for (no_keys) |an| {
            try out.print(self.allocator, "    if (params->{s}) *params->{s} = u_{s};\n", .{ an, an, an });
        }

        if (std.mem.eql(u8, mkey, "IVRScreenshots_GetScreenshotPropertyFilename") and sliceContains(arg_names.items, "pchFilename")) {
            try out.appendSlice(self.allocator, "    params->_ret = vrclient_unix_path_to_dos_path( params->_ret, params->pchFilename, params->pchFilename, params->cchFilename );\n");
        }

        if (path_wtou) |pw| {
            for (pw) |pname| {
                if (sliceContains(arg_names.items, pname)) {
                    try out.print(self.allocator, "    vrclient_free_path( u_{s} );\n", .{pname});
                }
            }
        }

        try out.appendSlice(self.allocator, "    return 0;\n}\n");
    }

    fn writeThiscallWrapper(self: *Generator, out: *std.ArrayList(u8), klass: *RecordInfo, m: *const MethodInfo) !void {
        const returns_record = self.clang.getCanonicalType(m.result_type).kind == cf.TypeKind.RECORD;
        var size: i64 = 4;
        for (m.args) |a| {
            const at = self.clang.getCursorType(a);
            if (at.kind == cf.TypeKind.LVALUEREFERENCE) {
                size += 4;
            } else {
                const sz: i64 = @intCast(self.clang.getSizeOf(at));
                size += @divTrunc(sz + 3, 4) * 4;
            }
        }
        if (returns_record) size += 4;
        const kfn = try klass.fullNameAlloc(self.allocator);
        try out.print(self.allocator, "DEFINE_THISCALL_WRAPPER(win{s}_{s}, {d})\n", .{ kfn, m.name, size });
    }

    fn writeMethodC(self: *Generator, out: *std.ArrayList(u8), m: *const MethodInfo, winclassname: []const u8) !void {
        const returns_void = m.result_type.kind == cf.TypeKind.VOID;
        const returns_record = self.clang.getCanonicalType(m.result_type).kind == cf.TypeKind.RECORD;

        const ret_s = try self.declspecType(m.result_type, if (returns_record) "*" else "", "w_", false);
        var arg_names: std.ArrayList([]const u8) = .empty;
        var all_params: std.ArrayList([]const u8) = .empty;
        try all_params.append(self.allocator, "struct w_iface *_this");
        if (returns_record) {
            try all_params.append(self.allocator, try self.declspecType(m.result_type, "*_ret", "w_", false));
        }

        var need_convert = std.StringHashMap(void).init(self.allocator);
        for (m.args, 0..) |a, i| {
            const sp = try self.clang.cursorSpelling(self.allocator, a);
            const an = if (sp.len > 0) sp else try std.fmt.allocPrint(self.allocator, "_{c}", .{@as(u8, @intCast(0x61 + i))});
            try arg_names.append(self.allocator, an);
            try all_params.append(self.allocator, try self.declspecCursor(a, an, "w_", false));
            if (try self.paramNeedsConversion(a, false)) try need_convert.put(an, {});
        }

        if (isManualMethod(m.klass.name, m.klass.version, m.name, 'w')) {
            try out.print(self.allocator, "extern {s} __thiscall {s}_{s}(", .{ ret_s, winclassname, m.name });
            for (all_params.items, 0..) |p, i| {
                if (i > 0) try out.appendSlice(self.allocator, ", ");
                try out.appendSlice(self.allocator, p);
            }
            try out.appendSlice(self.allocator, ");\n\n");
            return;
        }

        try out.print(self.allocator, "{s} __thiscall {s}_{s}(", .{ ret_s, winclassname, m.name });
        for (all_params.items, 0..) |p, i| {
            if (i > 0) try out.appendSlice(self.allocator, ", ");
            try out.appendSlice(self.allocator, p);
        }
        try out.appendSlice(self.allocator, ")\n{\n");

        const ParamSizeEntry = struct { name: []const u8, size_name: []const u8, err_ret: ?[]const u8 };
        var param_sizes: std.ArrayList(ParamSizeEntry) = .empty;
        for (arg_names.items, m.args, 0..) |an, ac, idx| {
            if (!need_convert.contains(an)) continue;
            const rt = self.underlyingType(self.clang.getCursorType(ac));
            const rt_sp = stripNs(try self.clang.typeSpelling(self.allocator, rt));
            const entry = findNextIsSize(rt_sp) orelse continue;
            if (idx + 1 < m.args.len) {
                const next_name = arg_names.items[idx + 1];
                const next_sp = try self.clang.typeSpelling(self.allocator, self.clang.getCursorType(m.args[idx + 1]));
                if (std.mem.eql(u8, next_sp, "uint32_t")) {
                    const wan = try std.fmt.allocPrint(self.allocator, "w_{s}", .{an});
                    const pt = self.clang.getPointeeType(self.clang.getCursorType(ac));
                    try out.print(self.allocator, "    {s};\n", .{try self.declspecType(pt, wan, "w_", false)});
                    try param_sizes.append(self.allocator, .{ .name = an, .size_name = next_name, .err_ret = entry.err_ret });
                }
            }
        }

        const mfn = try m.fullNameAlloc(self.allocator);
        try out.print(self.allocator, "    struct {s}_params params =\n    {{\n        .u_iface = _this->u_iface,\n", .{mfn});
        if (returns_record) try out.appendSlice(self.allocator, "        ._ret = _ret,\n");
        for (arg_names.items) |an| {
            var has_ps = false;
            for (param_sizes.items) |ps| if (std.mem.eql(u8, ps.name, an)) {
                has_ps = true;
            };
            if (has_ps) {
                try out.print(self.allocator, "        .{s} = {s} ? &w_{s} : NULL,\n", .{ an, an, an });
            } else {
                try out.print(self.allocator, "        .{s} = {s},\n", .{ an, an });
            }
        }
        try out.appendSlice(self.allocator, "    };\n    TRACE(\"%p\\n\", _this);\n");

        if (sliceContains(arg_names.items, "eTextureType")) {
            try out.appendSlice(self.allocator, "    if (eTextureType == TextureType_DirectX) FIXME( \"Not implemented Direct3D API!\\n\" );\n");
        }

        for (param_sizes.items) |ps| {
            if (ps.err_ret) |er| {
                try out.print(self.allocator,
                    \\    if ({s} != sizeof(w_{s}))
                    \\    {{
                    \\        WARN("Unexpected size %u.\n", {s});
                    \\        return {s};
                    \\    }}
                    \\
                , .{ ps.size_name, ps.name, ps.size_name, er });
            } else {
                try out.print(self.allocator, "    {s} = min( {s}, sizeof(w_{s}) );\n", .{ ps.size_name, ps.size_name, ps.name });
            }
            try out.print(self.allocator, "    if ({s}) memcpy( &w_{s}, {s}, {s} );\n", .{ ps.name, ps.name, ps.name, ps.size_name });
        }

        try out.print(self.allocator, "    VRCLIENT_CALL( {s}, &params );\n", .{mfn});
        for (param_sizes.items) |ps| {
            try out.print(self.allocator, "    if ({s}) memcpy( {s}, &w_{s}, {s} );\n", .{ ps.name, ps.name, ps.name, ps.size_name });
        }

        if (try self.methodReturnsString(m)) {
            try out.appendSlice(self.allocator, "    return get_unix_buffer( params._ret );\n");
        } else if (!returns_void) {
            try out.appendSlice(self.allocator, "    return params._ret;\n");
        }
        try out.appendSlice(self.allocator, "}\n\n");
    }

    fn getCapiThunkParamsAlloc(self: *Generator, m: *const MethodInfo) ![]u8 {
        const returns_record = self.clang.getCanonicalType(m.result_type).kind == cf.TypeKind.RECORD;
        var ptypes: std.ArrayList(cf.CXType) = .empty;
        if (returns_record) try ptypes.append(self.allocator, m.result_type);
        for (m.args) |a| try ptypes.append(self.allocator, self.clang.getCursorType(a));

        var has_float = false;
        var is_4th_float = false;
        for (ptypes.items, 0..) |pt, idx| {
            const sp = try self.clang.typeSpelling(self.allocator, pt);
            if (std.mem.eql(u8, sp, "float")) {
                has_float = true;
                if (idx == 3) is_4th_float = true;
            }
        }
        return std.fmt.allocPrint(self.allocator, "{d}, {s}, {s}", .{
            ptypes.items.len,
            if (has_float) "TRUE" else "FALSE",
            if (is_4th_float) "TRUE" else "FALSE",
        });
    }

    fn appendX64CallFlatMethod(self: *Generator, out: *std.ArrayList(u8), param_count: usize, has_floats: bool, is_4th_float: bool) !void {
        var stack_space: usize = 0x20 + 0x8 * (param_count - 3);
        stack_space |= 0x8;
        var src_offset: usize = 0x20 + 0x8 + stack_space;
        var dst_offset: usize = 0x20;

        const f1: []const u8 = if (has_floats) "_f" else "";
        const f2: []const u8 = if (is_4th_float) "_f" else "";
        const name = try std.fmt.allocPrint(self.allocator, "call_flat_method{d}{s}{s}", .{ param_count, f1, f2 });

        try out.print(self.allocator,
            \\__ASM_GLOBAL_FUNC({s},
            \\    "subq $0x{x}, %rsp\n\t"
            \\    __ASM_CFI(".cfi_adjust_cfa_offset {d}\n\t")
            \\
        , .{ name, stack_space, stack_space });

        if (is_4th_float) {
            try out.print(self.allocator, "    \"movq %xmm3, 0x{x}(%rsp)\\n\\t\"\n", .{dst_offset});
        } else {
            try out.print(self.allocator, "    \"movq %r9, 0x{x}(%rsp)\\n\\t\"\n", .{dst_offset});
        }
        dst_offset += 8;

        var pi: usize = 5;
        while (pi <= param_count) : (pi += 1) {
            try out.print(self.allocator, "    \"movq 0x{x}(%rsp), %rax\\n\\t\" // copy parameter\n", .{src_offset});
            try out.print(self.allocator, "    \"movq %rax, 0x{x}(%rsp)\\n\\t\"\n", .{dst_offset});
            src_offset += 8;
            dst_offset += 8;
        }

        try out.appendSlice(self.allocator,
            \\    "movq %r8, %r9\n\t" // shift over arguments
            \\    "movq %rdx, %r8\n\t"
            \\    "movq %rcx, %rdx\n\t"
            \\    "movq %r10, %rcx\n\t" // add This pointer
            \\
        );
        if (has_floats) {
            try out.appendSlice(self.allocator,
                \\    "movaps %xmm2, %xmm3\n\t"
                \\    "movaps %xmm1, %xmm2\n\t"
                \\    "movaps %xmm0, %xmm1\n\t"
                \\
            );
        }
        try out.print(self.allocator,
            \\    "call *%r11\n\t"
            \\    "addq $0x{x}, %rsp\n\t"
            \\    __ASM_CFI(".cfi_adjust_cfa_offset -{d}\n\t")
            \\    "ret");
            \\extern void {s}(void);
            \\
        , .{ stack_space, stack_space, name });
    }

    fn generateFlatApiC(self: *Generator) ![]u8 {
        var out: std.ArrayList(u8) = .empty;
        try out.appendSlice(self.allocator,
            \\/* This file is auto-generated, do not edit. */
            \\
            \\#if 0
            \\#pragma makedep arm64ec_x64
            \\#endif
            \\
            \\#include <stdarg.h>
            \\
            \\#include "windef.h"
            \\#include "winbase.h"
            \\#include "shochu/debug.h"
            \\
            \\#include "flatapi.h"
            \\
            \\#if defined(__i386__)
            \\__ASM_GLOBAL_FUNC(call_flat_method,
            \\    "popl %eax\n\t"
            \\    "pushl %ecx\n\t"
            \\    "pushl %eax\n\t"
            \\    "jmp *%edx");
            \\#elif defined(__x86_64__)
            \\// handles "this" and up to 3 parameters
            \\__ASM_GLOBAL_FUNC(call_flat_method,
            \\    "movq %r8, %r9\n\t" // shift over arguments
            \\    "movq %rdx, %r8\n\t"
            \\    "movq %rcx, %rdx\n\t"
            \\    "movq %r10, %rcx\n\t" // add This pointer
            \\    "jmp *%r11");
            \\extern void call_flat_method(void);
            \\
            \\__ASM_GLOBAL_FUNC(call_flat_method_f,
            \\    "movq %r8, %r9\n\t" // shift over arguments
            \\    "movq %rdx, %r8\n\t"
            \\    "movq %rcx, %rdx\n\t"
            \\    "movq %r10, %rcx\n\t" // add This pointer
            \\    "movaps %xmm2, %xmm3\n\t"
            \\    "movaps %xmm1, %xmm2\n\t"
            \\    "movaps %xmm0, %xmm1\n\t"
            \\    "jmp *%r11");
            \\extern void call_flat_method_f(void);
            \\
        );

        const max_p = @max(self.max_c_api_param_count, 4);
        var i: usize = 4;
        while (i <= max_p) : (i += 1) {
            try out.append(self.allocator, '\n');
            try self.appendX64CallFlatMethod(&out, i, false, false);
        }
        i = 4;
        while (i <= max_p) : (i += 1) {
            try out.append(self.allocator, '\n');
            try self.appendX64CallFlatMethod(&out, i, true, false);
            try out.append(self.allocator, '\n');
            try self.appendX64CallFlatMethod(&out, i, true, true);
        }

        try out.appendSlice(self.allocator,
            \\
            \\pfn_call_flat_method
            \\get_call_flat_method_pfn( int param_count, BOOL has_floats, BOOL is_4th_float )
            \\{
            \\    if (!has_floats)
            \\    {
            \\    if (param_count <= 3) return call_flat_method;
            \\
        );
        i = 4;
        while (i < max_p) : (i += 1) {
            try out.print(self.allocator, "    if (param_count == {d}) return call_flat_method{d};\n", .{ i, i });
        }
        try out.print(self.allocator,
            \\    return call_flat_method{d};
            \\    }}
            \\    if (is_4th_float)
            \\    {{
            \\    if (param_count <= 3) return call_flat_method_f;
            \\
        , .{max_p});
        i = 4;
        while (i < max_p) : (i += 1) {
            try out.print(self.allocator, "    if (param_count == {d}) return call_flat_method{d}_f_f;\n", .{ i, i });
        }
        try out.print(self.allocator,
            \\    return call_flat_method{d}_f_f;
            \\    }}
            \\    if (param_count <= 3) return call_flat_method_f;
            \\
        , .{max_p});
        i = 4;
        while (i < max_p) : (i += 1) {
            try out.print(self.allocator, "    if (param_count == {d}) return call_flat_method{d}_f;\n", .{ i, i });
        }
        try out.print(self.allocator,
            \\    return call_flat_method{d}_f;
            \\}}
            \\#else
            \\
            \\SHOCHU_DEFAULT_DEBUG_CHANNEL(vrclient);
            \\
            \\pfn_call_flat_method
            \\get_call_flat_method_pfn( int param_count, BOOL has_floats, BOOL is_4th_float )
            \\{{
            \\    ERR("Not implemented!\n");
            \\    return NULL;
            \\}}
            \\
            \\#endif
            \\
        , .{max_p});

        return out.toOwnedSlice(self.allocator);
    }

    pub fn run(self: *Generator) !void {
        var all_unsaved = std.StringHashMap([]cf.CXUnsavedFile).init(self.allocator);
        for (self.sdk_versions) |sdkver| {
            const loaded = try self.loadSdk(sdkver);
            try self.all_versions.put(sdkver, loaded.versions);
            try all_unsaved.put(sdkver, loaded.unsaved);
        }

        var tmp_classes = std.StringHashMap(std.StringHashMap(*RecordInfo)).init(self.allocator);
        for (self.sdk_versions) |sdkver| {
            const unsaved = all_unsaved.get(sdkver).?;
            self.all_classes.clearRetainingCapacity();
            for (ABIS) |abi| {
                try self.parseSdkAbi(unsaved, sdkver, abi);
            }
            var snap = std.StringHashMap(*RecordInfo).init(self.allocator);
            var it = self.all_classes.iterator();
            while (it.next()) |e| try snap.put(e.key_ptr.*, e.value_ptr.*);
            try tmp_classes.put(sdkver, snap);
        }

        self.all_classes.clearRetainingCapacity();
        var rvi: usize = self.sdk_versions.len;
        while (rvi > 0) {
            rvi -= 1;
            const sdkver = self.sdk_versions[rvi];
            if (tmp_classes.get(sdkver)) |snap| {
                var it = snap.iterator();
                while (it.next()) |e| try self.all_classes.put(e.key_ptr.*, e.value_ptr.*);
            }
        }

        for (self.struct_names_order.items) |name| {
            try self.classifyStruct(name);
        }

        const sorted_structs = try self.sortStructNames(self.struct_names_order.items);
        var unique_list: std.ArrayList([]const u8) = .empty;
        var uit = self.unique_structs.keyIterator();
        while (uit.next()) |k| try unique_list.append(self.allocator, k.*);
        const sorted_unique = try self.sortStructNames(unique_list.items);
        const sorted_class_keys = try sortedRecordMapKeys(self.allocator, &self.all_classes);

        fs_util.makedirs(self.allocator, self.out_dir);

        var win_files = std.StringHashMap(std.ArrayList(u8)).init(self.allocator);
        var distinct_class_names = std.StringHashMap(void).init(self.allocator);
        for (sorted_class_keys) |ck| {
            const klass = self.all_classes.get(ck).?;
            try distinct_class_names.put(klass.name, {});
            if (!win_files.contains(klass.name)) {
                var buf: std.ArrayList(u8) = .empty;
                try buf.appendSlice(self.allocator,
                    \\/* This file is auto-generated, do not edit. */
                    \\#include <stdarg.h>
                    \\#include <stdint.h>
                    \\
                    \\#include "vrclient_private.h"
                    \\
                    \\#include "flatapi.h"
                    \\
                    \\SHOCHU_DEFAULT_DEBUG_CHANNEL(vrclient);
                    \\
                    \\
                );
                try win_files.put(klass.name, buf);
            }
        }

        for (sorted_class_keys) |ck| {
            const klass = self.all_classes.get(ck).?;
            self.current_sdkver = klass.sdkver;
            const kfn = try klass.fullNameAlloc(self.allocator);
            const methods = try self.getMethods(klass);

            var cpp: std.ArrayList(u8) = .empty;
            try cpp.appendSlice(self.allocator,
                \\/* This file is auto-generated, do not edit. */
                \\#include "unix_private.h"
                \\
                \\#if 0
                \\#pragma makedep unix
                \\#endif
                \\
                \\
            );
            for (methods) |*m| {
                if (m.is_destructor) continue;
                if (isManualMethod(klass.name, klass.version, m.name, 'u')) continue;
                try self.writeMethodCpp(&cpp, m, false);
                try cpp.appendSlice(self.allocator, "\n#if defined(__x86_64__) || defined(__aarch64__)\n");
                try self.writeMethodCpp(&cpp, m, true);
                try cpp.appendSlice(self.allocator, "#endif\n\n");
            }
            const cpp_path = try std.fmt.allocPrint(self.allocator, "{s}/cpp{s}.cpp", .{ self.out_dir, kfn });
            try fs_util.writeFileAll(self.allocator, cpp_path, cpp.items);

            const wbuf = win_files.getPtr(klass.name).?;
            const winclassname = try std.fmt.allocPrint(self.allocator, "win{s}", .{kfn});
            for (methods) |*m| try self.writeThiscallWrapper(wbuf, klass, m);
            try wbuf.append(self.allocator, '\n');

            for (methods) |*m| {
                if (m.is_destructor) continue;
                try self.writeMethodC(wbuf, m, winclassname);
            }

            try wbuf.print(self.allocator,
                \\extern vtable_ptr {s}_vtable;
                \\
                \\DEFINE_RTTI_DATA0({s}, 0, ".?AV{s}@@")
                \\
                \\__ASM_BLOCK_BEGIN({s}_vtables)
                \\    __ASM_VTABLE({s},
                \\
            , .{ winclassname, winclassname, klass.name, winclassname, winclassname });

            const sorted_vt = try self.allocator.dupe(MethodInfo, methods);
            const VtSort = struct {
                fn lessThan(_: void, a: MethodInfo, b: MethodInfo) bool {
                    if (a.index != b.index) return a.index < b.index;
                    return a.override_idx > b.override_idx;
                }
            };
            std.mem.sort(MethodInfo, sorted_vt, {}, VtSort.lessThan);
            for (sorted_vt) |m| {
                try wbuf.print(self.allocator, "        VTABLE_ADD_FUNC({s}_{s})\n", .{ winclassname, m.name });
            }
            try wbuf.print(self.allocator,
                \\    );
                \\__ASM_BLOCK_END
                \\
                \\struct w_iface *create_{s}( struct u_iface u_iface )
                \\{{
                \\    struct w_iface *r = HeapAlloc(GetProcessHeap(), HEAP_ZERO_MEMORY, sizeof(*r));
                \\    TRACE("-> %p\n", r);
                \\    r->vtable = &{s}_vtable;
                \\    r->u_iface = u_iface;
                \\    return r;
                \\}}
                \\
                \\void destroy_{s}(struct w_iface *object)
                \\{{
                \\    TRACE("%p\n", object);
                \\    HeapFree(GetProcessHeap(), 0, object);
                \\}}
                \\
                \\struct w_iface *create_{s}_FnTable( struct u_iface u_iface )
                \\{{
                \\    struct w_iface *r = HeapAlloc(GetProcessHeap(), HEAP_ZERO_MEMORY, sizeof(*r));
                \\    struct thunk *thunks = alloc_thunks({d});
                \\    struct thunk **vtable = HeapAlloc(GetProcessHeap(), 0, {d} * sizeof(*vtable));
                \\    int i;
                \\
                \\    TRACE("-> %p, vtable %p, thunks %p\n", r, vtable, thunks);
                \\
            , .{ winclassname, winclassname, winclassname, winclassname, methods.len, methods.len });

            for (methods, 0..) |*m, mi| {
                if (m.args.len > self.max_c_api_param_count) self.max_c_api_param_count = m.args.len;
                const tparams = try self.getCapiThunkParamsAlloc(m);
                try wbuf.print(self.allocator, "    init_thunk(&thunks[{d}], r, {s}_{s}, {s});\n", .{ mi, winclassname, m.name, tparams });
            }
            try wbuf.print(self.allocator,
                \\    for (i = 0; i < {d}; i++)
                \\        vtable[i] = &thunks[i];
                \\    r->u_iface = u_iface;
                \\    r->vtable = (void *)vtable;
                \\    return r;
                \\}}
                \\
                \\void destroy_{s}_FnTable(struct w_iface *object)
                \\{{
                \\    TRACE("%p\n", object);
                \\    VirtualFree(object->vtable[0], 0, MEM_RELEASE);
                \\    HeapFree(GetProcessHeap(), 0, object->vtable);
                \\    HeapFree(GetProcessHeap(), 0, object);
                \\}}
                \\
                \\
            , .{ methods.len, winclassname });
        }

        // flatapi.c
        const flatapi = try self.generateFlatApiC();
        try fs_util.writeFileAll(self.allocator, try std.fs.path.join(self.allocator, &.{ self.out_dir, "flatapi.c" }), flatapi);

        const sorted_cnames = try sortedVoidMapKeys(self.allocator, &distinct_class_names);
        for (sorted_cnames) |cname| {
            const wbuf = win_files.getPtr(cname).?;
            try wbuf.print(self.allocator, "void init_win{s}_rtti( char *base )\n{{\n#if defined(__x86_64__) || defined(__aarch64__)\n", .{cname});
            for (sorted_class_keys) |ck| {
                const klass = self.all_classes.get(ck).?;
                if (!std.mem.eql(u8, klass.name, cname)) continue;
                try wbuf.print(self.allocator, "    init_win{s}_rtti( base );\n", .{try klass.fullNameAlloc(self.allocator)});
            }
            try wbuf.appendSlice(self.allocator, "#endif /* defined(__x86_64__) || defined(__aarch64__) */\n}\n");
            const wpath = try std.fmt.allocPrint(self.allocator, "{s}/win{s}.c", .{ self.out_dir, cname });
            try fs_util.writeFileAll(self.allocator, wpath, wbuf.items);
        }

        // vrclient_generated.h
        var gen_h: std.ArrayList(u8) = .empty;
        try gen_h.appendSlice(self.allocator, "/* This file is auto-generated, do not edit. */\n\n");
        for (sorted_class_keys) |ck| {
            const klass = self.all_classes.get(ck).?;
            const kfn = try klass.fullNameAlloc(self.allocator);
            try gen_h.print(self.allocator,
                \\extern struct w_iface *create_win{s}( struct u_iface );
                \\extern struct w_iface *create_win{s}_FnTable( struct u_iface );
                \\extern void destroy_win{s}(struct w_iface *);
                \\extern void destroy_win{s}_FnTable(struct w_iface *);
                \\
            , .{ kfn, kfn, kfn, kfn });
        }
        try fs_util.writeFileAll(self.allocator, try std.fs.path.join(self.allocator, &.{ self.out_dir, "vrclient_generated.h" }), gen_h.items);

        // vrclient_generated.c
        var gen_c: std.ArrayList(u8) = .empty;
        try gen_c.appendSlice(self.allocator,
            \\/* This file is auto-generated, do not edit. */
            \\
            \\#include "vrclient_private.h"
            \\
            \\static const struct { const char *iface_version; iface_constructor ctor; } constructors[] =
            \\{
            \\
        );
        for (sorted_class_keys) |ck| {
            const klass = self.all_classes.get(ck).?;
            const kfn = try klass.fullNameAlloc(self.allocator);
            try gen_c.print(self.allocator, "    {{\"{s}\", create_win{s}}},\n    {{\"FnTable:{s}\", create_win{s}_FnTable}},\n", .{ klass.version, kfn, klass.version, kfn });
        }
        try gen_c.appendSlice(self.allocator,
            \\};
            \\
            \\iface_constructor find_iface_constructor( const char *iface_version )
            \\{
            \\    int i;
            \\    for (i = 0; i < ARRAYSIZE(constructors); ++i)
            \\        if (!strcmp( iface_version, constructors[i].iface_version ))
            \\            return constructors[i].ctor;
            \\    return NULL;
            \\}
            \\
            \\static const struct { const char *iface_version; iface_destructor dtor; } destructors[] =
            \\{
            \\
        );
        for (sorted_class_keys) |ck| {
            const klass = self.all_classes.get(ck).?;
            const kfn = try klass.fullNameAlloc(self.allocator);
            try gen_c.print(self.allocator, "    {{\"{s}\", destroy_win{s}}},\n    {{\"FnTable:{s}\", destroy_win{s}_FnTable}},\n", .{ klass.version, kfn, klass.version, kfn });
        }
        try gen_c.appendSlice(self.allocator,
            \\};
            \\
            \\iface_destructor find_iface_destructor( const char *iface_version )
            \\{
            \\    int i;
            \\    for (i = 0; i < ARRAYSIZE(destructors); ++i)
            \\        if (!strcmp( iface_version, destructors[i].iface_version ))
            \\            return destructors[i].dtor;
            \\    return NULL;
            \\}
            \\
            \\
        );
        for (sorted_cnames) |cname| try gen_c.print(self.allocator, "extern void init_win{s}_rtti( char * );\n", .{cname});
        try gen_c.appendSlice(self.allocator, "\nvoid init_rtti( char *base )\n{\n");
        for (sorted_cnames) |cname| try gen_c.print(self.allocator, "    init_win{s}_rtti( base );\n", .{cname});
        try gen_c.appendSlice(self.allocator, "}\n");
        try fs_util.writeFileAll(self.allocator, try std.fs.path.join(self.allocator, &.{ self.out_dir, "vrclient_generated.c" }), gen_c.items);

        // vrclient_structs_generated.h
        var declared = std.StringHashMap(void).init(self.allocator);
        var structs_h: std.ArrayList(u8) = .empty;
        for (sorted_unique) |name| {
            if (sliceContains(&EXEMPT_STRUCTS, name)) continue;
            for (self.sdk_versions) |sdkver| {
                const abis = self.findStructAbis(name, sdkver) orelse continue;
                const ver = self.all_versions.get(sdkver).?.get(name) orelse continue;
                const dkey = try std.fmt.allocPrint(self.allocator, "struct {s}", .{ver});
                if (declared.contains(dkey)) continue;
                try declared.put(dkey, {});
                self.current_sdkver = sdkver;
                const kind: []const u8 = if (abis.w64_rec.kind == .union_rec) "union" else "struct";
                try structs_h.print(self.allocator, "typedef {s} {s} {s};\n", .{ kind, ver, ver });
                try self.writeStructDefinition(&structs_h, abis.w64_rec, "", &.{});
            }
        }
        for (sorted_structs) |name| {
            if (sliceContains(&EXEMPT_STRUCTS, name) or self.unique_structs.contains(name)) continue;
            for (self.sdk_versions) |sdkver| {
                const abis = self.findStructAbis(name, sdkver) orelse continue;
                const ver = self.all_versions.get(sdkver).?.get(name) orelse continue;
                const dkey = try std.fmt.allocPrint(self.allocator, "typedef {s}", .{ver});
                if (declared.contains(dkey)) continue;
                try declared.put(dkey, {});
                const kind: []const u8 = if (abis.w64_rec.kind == .union_rec) "union" else "struct";
                if (abis.w64_rec.kind == .class_rec) {
                    try structs_h.print(self.allocator,
                        \\typedef {s} u_{s} u_{s};
                        \\typedef {s} u_{s} u64_{s};
                        \\typedef {s} u_{s} u32_{s};
                        \\typedef {s} w_{s} w_{s};
                        \\typedef {s} w_{s} w64_{s};
                        \\typedef {s} w_{s} w32_{s};
                        \\
                    , .{ kind, ver, ver, kind, ver, ver, kind, ver, ver, kind, ver, ver, kind, ver, ver, kind, ver, ver });
                    continue;
                }
                if (try self.recordNeedsConversion(abis.w64_rec, abis.u64_rec)) {
                    try structs_h.print(self.allocator, "typedef {s} u64_{s} u64_{s};\n", .{ kind, ver, ver });
                } else {
                    try structs_h.print(self.allocator, "typedef {s} w64_{s} u64_{s};\n", .{ kind, ver, ver });
                }
                try structs_h.print(self.allocator, "typedef {s} w64_{s} w64_{s};\n", .{ kind, ver, ver });
                if (try self.recordNeedsConversion(abis.w32_rec, abis.u32_rec)) {
                    try structs_h.print(self.allocator, "typedef {s} u32_{s} u32_{s};\n", .{ kind, ver, ver });
                } else {
                    try structs_h.print(self.allocator, "typedef {s} w32_{s} u32_{s};\n", .{ kind, ver, ver });
                }
                try structs_h.print(self.allocator, "typedef {s} w32_{s} w32_{s};\n", .{ kind, ver, ver });
            }
        }
        for (sorted_structs) |name| {
            if (sliceContains(&EXEMPT_STRUCTS, name) or self.unique_structs.contains(name)) continue;
            for (self.sdk_versions) |sdkver| {
                const abis = self.findStructAbis(name, sdkver) orelse continue;
                const ver = self.all_versions.get(sdkver).?.get(name) orelse continue;
                const dkey = try std.fmt.allocPrint(self.allocator, "struct {s}", .{ver});
                if (declared.contains(dkey)) continue;
                try declared.put(dkey, {});
                self.current_sdkver = sdkver;
                if (abis.w64_rec.kind == .class_rec) {
                    try self.writeClassDefinition(&structs_h, abis.w64_rec, "w_");
                    try self.writeClassDefinition(&structs_h, abis.u64_rec, "u_");
                    continue;
                }
                if (!(try self.recordNeedsConversion(abis.w64_rec, abis.u64_rec))) {
                    try self.writeStructDefinition(&structs_h, abis.w64_rec, "w64_", &.{"w32_"});
                } else {
                    try self.writeStructDefinition(&structs_h, abis.w64_rec, "w64_", &.{"u64_"});
                    try self.writeStructDefinition(&structs_h, abis.u64_rec, "u64_", &.{ "w64_", "w32_" });
                }
                if (!(try self.recordNeedsConversion(abis.w32_rec, abis.u32_rec))) {
                    try self.writeStructDefinition(&structs_h, abis.w32_rec, "w32_", &.{"u64_"});
                } else {
                    try self.writeStructDefinition(&structs_h, abis.w32_rec, "w32_", &.{ "u32_", "u64_" });
                    try self.writeStructDefinition(&structs_h, abis.u32_rec, "u32_", &.{"w32_"});
                }
                try structs_h.print(self.allocator,
                    \\#ifdef __i386__
                    \\typedef w32_{s} w_{s};
                    \\typedef u32_{s} u_{s};
                    \\#endif
                    \\#if defined(__x86_64__) || defined(__aarch64__)
                    \\typedef w64_{s} w_{s};
                    \\typedef u64_{s} u_{s};
                    \\#endif
                    \\
                    \\
                , .{ ver, ver, ver, ver, ver, ver, ver, ver });
            }
        }
        try fs_util.writeFileAll(self.allocator, try std.fs.path.join(self.allocator, &.{ self.out_dir, "vrclient_structs_generated.h" }), structs_h.items);

        // unix_private_generated.h
        var up_h: std.ArrayList(u8) = .empty;
        try up_h.appendSlice(self.allocator,
            \\/* This file is auto-generated, do not edit. */
            \\
            \\#ifdef __cplusplus
            \\extern "C" {
            \\#endif /* __cplusplus */
            \\
            \\
        );
        for (sorted_class_keys) |ck| {
            const klass = self.all_classes.get(ck).?;
            self.current_sdkver = klass.sdkver;
            try self.writeClassDefinition(&up_h, klass, "u_");
        }
        try up_h.append(self.allocator, '\n');
        for (sorted_class_keys) |ck| {
            const klass = self.all_classes.get(ck).?;
            for (try self.getMethods(klass)) |*m| {
                if (m.is_destructor) continue;
                const mfn = try m.fullNameAlloc(self.allocator);
                try up_h.print(self.allocator, "NTSTATUS {s}( void * );\nNTSTATUS wow64_{s}( void * );\n", .{ mfn, mfn });
            }
        }
        try up_h.appendSlice(self.allocator, "\n#ifdef __cplusplus\n} /* extern \"C\" */\n#endif /* __cplusplus */\n");
        try fs_util.writeFileAll(self.allocator, try std.fs.path.join(self.allocator, &.{ self.out_dir, "unix_private_generated.h" }), up_h.items);

        // unixlib_generated.h
        var ul_h: std.ArrayList(u8) = .empty;
        try ul_h.appendSlice(self.allocator,
            \\/* This file is auto-generated, do not edit. */
            \\#include <stdarg.h>
            \\#include <stddef.h>
            \\#include <stdint.h>
            \\
            \\#ifdef __cplusplus
            \\extern "C" {
            \\#endif /* __cplusplus */
            \\
            \\#include <pshpack1.h>
            \\
            \\
        );
        for (sorted_class_keys) |ck| {
            const klass = self.all_classes.get(ck).?;
            self.current_sdkver = klass.sdkver;
            for (try self.getMethods(klass)) |*m| {
                try self.writeMethodParams(&ul_h, m, false);
                try self.writeMethodParams(&ul_h, m, true);
            }
        }
        try ul_h.appendSlice(self.allocator, "#include <poppack.h>\n\nenum unix_funcs\n{\n");
        for (UNIX_FUNCS) |uf| try ul_h.print(self.allocator, "    unix_{s},\n", .{uf});
        for (sorted_class_keys) |ck| {
            const klass = self.all_classes.get(ck).?;
            for (try self.getMethods(klass)) |*m| {
                if (m.is_destructor) continue;
                try ul_h.print(self.allocator, "    unix_{s},\n", .{try m.fullNameAlloc(self.allocator)});
            }
        }
        try ul_h.appendSlice(self.allocator, "};\n\n#ifdef __cplusplus\n} /* extern \"C\" */\n#endif /* __cplusplus */\n");
        try fs_util.writeFileAll(self.allocator, try std.fs.path.join(self.allocator, &.{ self.out_dir, "unixlib_generated.h" }), ul_h.items);

        // unixlib_generated.cpp
        var ul_cpp: std.ArrayList(u8) = .empty;
        try ul_cpp.appendSlice(self.allocator,
            \\/* This file is auto-generated, do not edit. */
            \\#include "unix_private.h"
            \\
            \\#if 0
            \\#pragma makedep unix
            \\#endif
            \\
            \\extern "C" const unixlib_entry_t shochu_unix_call_funcs[] =
            \\{
            \\
        );
        for (UNIX_FUNCS) |uf| try ul_cpp.print(self.allocator, "    {s},\n", .{uf});
        for (sorted_class_keys) |ck| {
            const klass = self.all_classes.get(ck).?;
            for (try self.getMethods(klass)) |*m| {
                if (m.is_destructor) continue;
                try ul_cpp.print(self.allocator, "    {s},\n", .{try m.fullNameAlloc(self.allocator)});
            }
        }
        try ul_cpp.appendSlice(self.allocator,
            \\};
            \\
            \\#if defined(__x86_64__) || defined(__aarch64__)
            \\extern "C" const unixlib_entry_t shochu_unix_call_wow64_funcs[] =
            \\{
            \\
        );
        for (UNIX_FUNCS) |uf| try ul_cpp.print(self.allocator, "    wow64_{s},\n", .{uf});
        for (sorted_class_keys) |ck| {
            const klass = self.all_classes.get(ck).?;
            for (try self.getMethods(klass)) |*m| {
                if (m.is_destructor) continue;
                try ul_cpp.print(self.allocator, "    wow64_{s},\n", .{try m.fullNameAlloc(self.allocator)});
            }
        }
        try ul_cpp.appendSlice(self.allocator, "};\n#endif\n");

        for (sorted_unique) |name| {
            for (self.sdk_versions) |sdkver| {
                const abis = self.findStructAbis(name, sdkver) orelse continue;
                const ver = self.all_versions.get(sdkver).?.get(name) orelse continue;
                const dkey = try std.fmt.allocPrint(self.allocator, "checks {s}", .{ver});
                if (declared.contains(dkey)) continue;
                try declared.put(dkey, {});
                self.current_sdkver = sdkver;
                try self.writeChecks(&ul_cpp, abis.w64_rec, "");
            }
        }

        for (sorted_structs) |name| {
            if (sliceContains(&EXEMPT_STRUCTS, name) or self.unique_structs.contains(name)) continue;
            for (self.sdk_versions) |sdkver| {
                const abis = self.findStructAbis(name, sdkver) orelse continue;
                const ver = self.all_versions.get(sdkver).?.get(name) orelse continue;
                const dkey = try std.fmt.allocPrint(self.allocator, "checks {s}", .{ver});
                if (declared.contains(dkey)) continue;
                try declared.put(dkey, {});
                if (abis.w64_rec.kind == .class_rec) continue;
                self.current_sdkver = sdkver;
                try self.writeChecks(&ul_cpp, abis.w64_rec, "w64_");
                try self.writeChecks(&ul_cpp, abis.u64_rec, "u64_");
                try self.writeChecks(&ul_cpp, abis.w32_rec, "w32_");
                try self.writeChecks(&ul_cpp, abis.u32_rec, "u32_");
            }
            if (sliceContains(&MANUAL_STRUCTS, name)) continue;
            for (self.sdk_versions) |sdkver| {
                const abis = self.findStructAbis(name, sdkver) orelse continue;
                const ver = self.all_versions.get(sdkver).?.get(name) orelse continue;
                const dkey = try std.fmt.allocPrint(self.allocator, "struct {s} convert", .{ver});
                if (declared.contains(dkey)) continue;
                try declared.put(dkey, {});
                if (abis.w64_rec.kind == .class_rec or abis.w64_rec.kind == .union_rec) continue;
                self.current_sdkver = sdkver;
                if (try self.recordNeedsConversion(abis.w64_rec, abis.u64_rec)) {
                    try self.writeConverter(&ul_cpp, abis.w64_rec, "u64");
                    try self.writeConverter(&ul_cpp, abis.u64_rec, "w64");
                }
                if (try self.recordNeedsConversion(abis.w32_rec, abis.u32_rec)) {
                    try self.writeConverter(&ul_cpp, abis.w32_rec, "u32");
                    try self.writeConverter(&ul_cpp, abis.u32_rec, "w32");
                }
                if (!sliceContains(&MANUAL_WOW64_STRUCTS, name)) {
                    try self.writeConverter(&ul_cpp, abis.w32_rec, "u64");
                    try self.writeConverter(&ul_cpp, abis.u64_rec, "w32");
                }
            }
        }
        try fs_util.writeFileAll(self.allocator, try std.fs.path.join(self.allocator, &.{ self.out_dir, "unixlib_generated.cpp" }), ul_cpp.items);
    }

    fn minStructOrder(self: *const Generator, name: []const u8) i32 {
        const by_sdk = self.all_structs.get(name) orelse return 0;
        var min_val: i32 = std.math.maxInt(i32);
        var it = by_sdk.valueIterator();
        while (it.next()) |slots| {
            for (slots.*) |opt_r| {
                if (opt_r) |r| {
                    if (r.decl_order < min_val) min_val = r.decl_order;
                }
            }
        }
        return if (min_val == std.math.maxInt(i32)) 0 else min_val;
    }

    fn sortStructNames(self: *const Generator, names: []const []const u8) ![][]const u8 {
        const out = try self.allocator.dupe([]const u8, names);
        const Ctx = struct {
            gen: *const Generator,
            fn lessThan(ctx: @This(), a: []const u8, b: []const u8) bool {
                const oa = ctx.gen.minStructOrder(a);
                const ob = ctx.gen.minStructOrder(b);
                if (oa != ob) return oa < ob;
                return std.mem.order(u8, a, b) == .lt;
            }
        };
        std.mem.sort([]const u8, out, Ctx{ .gen = self }, Ctx.lessThan);
        return out;
    }
};

fn parseVrVersionLine(allocator: std.mem.Allocator, line: []const u8) ?struct { iface: []const u8, version: []const u8 } {
    const const_pos = std.mem.indexOf(u8, line, "const") orelse return null;
    const char_pos = std.mem.indexOfPos(u8, line, const_pos + 5, "char") orelse return null;
    const ver_pos = std.mem.indexOfPos(u8, line, char_pos + 4, "_Version") orelse return null;

    var istart = ver_pos;
    while (istart > char_pos and (std.ascii.isAlphanumeric(line[istart - 1]) or line[istart - 1] == '_')) : (istart -= 1) {}
    if (istart == ver_pos) return null;
    const iface = line[istart..ver_pos];

    const q1 = std.mem.indexOfScalarPos(u8, line, ver_pos + "_Version".len, '"') orelse return null;
    const q2 = std.mem.indexOfScalarPos(u8, line, q1 + 1, '"') orelse return null;
    const version = line[q1 + 1 .. q2];

    return .{
        .iface = allocator.dupe(u8, iface) catch return null,
        .version = allocator.dupe(u8, version) catch return null,
    };
}

fn asciiUpperAlloc(allocator: std.mem.Allocator, s: []const u8) ![]u8 {
    const out = try allocator.alloc(u8, s.len);
    for (s, 0..) |c, i| out[i] = std.ascii.toUpper(c);
    return out;
}

fn sortedMapKeys(allocator: std.mem.Allocator, map: *const std.StringHashMap(cf.CXCursor)) ![][]const u8 {
    var list: std.ArrayList([]const u8) = .empty;
    var it = map.keyIterator();
    while (it.next()) |k| try list.append(allocator, k.*);
    const Cmp = struct {
        fn lt(_: void, a: []const u8, b: []const u8) bool {
            return std.mem.order(u8, a, b) == .lt;
        }
    };
    std.mem.sort([]const u8, list.items, {}, Cmp.lt);
    return list.toOwnedSlice(allocator);
}

fn sortedRecordMapKeys(allocator: std.mem.Allocator, map: *const std.StringHashMap(*RecordInfo)) ![][]const u8 {
    var list: std.ArrayList([]const u8) = .empty;
    var it = map.keyIterator();
    while (it.next()) |k| try list.append(allocator, k.*);
    const Cmp = struct {
        fn lt(_: void, a: []const u8, b: []const u8) bool {
            return std.mem.order(u8, a, b) == .lt;
        }
    };
    std.mem.sort([]const u8, list.items, {}, Cmp.lt);
    return list.toOwnedSlice(allocator);
}

fn sortedVoidMapKeys(allocator: std.mem.Allocator, map: *const std.StringHashMap(void)) ![][]const u8 {
    var list: std.ArrayList([]const u8) = .empty;
    var it = map.keyIterator();
    while (it.next()) |k| try list.append(allocator, k.*);
    const Cmp = struct {
        fn lt(_: void, a: []const u8, b: []const u8) bool {
            return std.mem.order(u8, a, b) == .lt;
        }
    };
    std.mem.sort([]const u8, list.items, {}, Cmp.lt);
    return list.toOwnedSlice(allocator);
}

pub fn main(init: std.process.Init) !u8 {
    const allocator = init.arena.allocator();
    const args = try init.minimal.args.toSlice(allocator);

    var sdk_dir: []const u8 = ".";
    var out_dir: []const u8 = ".";
    var clang_path: ?[]const u8 = null;
    var custom_versions: std.ArrayList([]const u8) = .empty;

    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const arg = args[i];
        if (std.mem.eql(u8, arg, "-h") or std.mem.eql(u8, arg, "--help")) {
            _ = fs_util.writeAllFd(1,
                \\Usage: gen_vrclient [--sdk-dir <dir>] [--out-dir <dir>] [--clang-path <dir>] [--versions v1,v2]
                \\Generates vrclient_x64 C/C++ ABI wrappers and flatapi.c from OpenVR SDK headers using libclang.
                \\
            ) catch {};
            return 0;
        } else if (std.mem.eql(u8, arg, "--sdk-dir")) {
            i += 1;
            if (i >= args.len) return 2;
            sdk_dir = args[i];
        } else if (std.mem.eql(u8, arg, "--out-dir") or std.mem.eql(u8, arg, "-o")) {
            i += 1;
            if (i >= args.len) return 2;
            out_dir = args[i];
        } else if (std.mem.eql(u8, arg, "--clang-path")) {
            i += 1;
            if (i >= args.len) return 2;
            clang_path = try std.fs.path.join(allocator, &.{ args[i], "include" });
        } else if (std.mem.eql(u8, arg, "--versions")) {
            i += 1;
            if (i >= args.len) return 2;
            var vit = std.mem.splitScalar(u8, args[i], ',');
            while (vit.next()) |v| {
                if (v.len > 0) try custom_versions.append(allocator, v);
            }
        }
    }

    const clang = cf.LibClang.load(allocator) catch {
        _ = fs_util.writeAllFd(2, "gen_vrclient: failed to load libclang.so (set LIBCLANG_PATH if installed in a custom path)\n") catch {};
        return 1;
    };
    defer clang.close();

    const inc = clang_path orelse cf.LibClang.detectClangIncludeDir(allocator);
    const versions: []const []const u8 = if (custom_versions.items.len > 0) custom_versions.items else &SDK_VERSIONS;

    var gen = try Generator.init(allocator, &clang, inc, sdk_dir, out_dir, versions);
    defer gen.deinit();

    gen.run() catch |err| {
        const msg = try std.fmt.allocPrint(allocator, "gen_vrclient: error: {}\n", .{err});
        _ = fs_util.writeAllFd(2, msg) catch {};
        return 1;
    };
    return 0;
}

test "gen_vrclient end-to-end OpenVR wrapper and flatapi.c generation via libclang" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const alloc = arena.allocator();

    const clang = cf.LibClang.load(alloc) catch |err| {
        if (err == error.LibClangNotFound) return;
        return err;
    };
    defer clang.close();

    const tmp_root = "/tmp/pxr_test_gen_vrclient";
    fs_util.removeTree(alloc, tmp_root);
    defer fs_util.removeTree(alloc, tmp_root);

    const sdk_dir = tmp_root ++ "/openvr_v2.15.6";
    const out_dir = tmp_root ++ "/out";
    fs_util.makedirs(alloc, sdk_dir);

    const sample_hdr =
        \\typedef unsigned int uint32_t;
        \\typedef unsigned long long uint64_t;
        \\namespace vr {
        \\static const char * const IVRSystem_Version = "IVRSystem_022";
        \\struct VREvent_t {
        \\    uint32_t eventType;
        \\    uint64_t trackedDeviceIndex;
        \\};
        \\class IVRSystem {
        \\public:
        \\    virtual bool PollNextEvent(VREvent_t *pEvent, uint32_t uncbVREvent) = 0;
        \\    virtual float ComputeDistortion(uint32_t a, float b, float c, float d, uint32_t e) = 0;
        \\};
        \\}
    ;
    try fs_util.writeFileAll(alloc, sdk_dir ++ "/openvr.h", sample_hdr);

    const versions = [_][]const u8{"v2.15.6"};
    var gen = try Generator.init(alloc, &clang, cf.LibClang.detectClangIncludeDir(alloc), tmp_root, out_dir, &versions);
    defer gen.deinit();
    try gen.run();

    const gen_c = try fs_util.readFileAlloc(alloc, out_dir ++ "/vrclient_generated.c", 1024 * 1024);
    try std.testing.expect(std.mem.indexOf(u8, gen_c, "{\"FnTable:IVRSystem_022\", create_winIVRSystem_IVRSystem_022_FnTable}") != null);

    const flatapi_c = try fs_util.readFileAlloc(alloc, out_dir ++ "/flatapi.c", 1024 * 1024);
    try std.testing.expect(std.mem.indexOf(u8, flatapi_c, "__ASM_GLOBAL_FUNC(call_flat_method5_f_f,") != null);
    try std.testing.expect(std.mem.indexOf(u8, flatapi_c, "movq %xmm3, 0x20(%rsp)") != null);

    const win_c = try fs_util.readFileAlloc(alloc, out_dir ++ "/winIVRSystem.c", 1024 * 1024);
    try std.testing.expect(std.mem.indexOf(u8, win_c, "uncbVREvent = min( uncbVREvent, sizeof(w_pEvent) );") != null);
    try std.testing.expect(std.mem.indexOf(u8, win_c, "init_thunk(&thunks[1], r, winIVRSystem_IVRSystem_022_ComputeDistortion, 5, TRUE, TRUE);") != null);
}
