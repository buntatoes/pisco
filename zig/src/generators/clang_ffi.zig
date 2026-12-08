// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes

//! Dynamic `dlopen` bindings to LLVM's `libclang` C API (`clang-c/Index.h`).
//!
//! Used by `gen_vrclient` to parse OpenVR C++ SDK headers across all 4 ABIs
//! (`u32`, `u64`, `w32`, `w64`) with zero compile-time LLVM version coupling.

const std = @import("std");
const common = @import("common");
const fs_util = common.fs_util;

pub const CXIndex = *anyopaque;
pub const CXTranslationUnit = *anyopaque;
pub const CXDiagnostic = *anyopaque;

pub const CXString = extern struct {
    data: ?*const anyopaque,
    private_flags: c_uint,
};

pub const CXUnsavedFile = extern struct {
    Filename: [*:0]const u8,
    Contents: [*:0]const u8,
    Length: c_ulong,
};

pub const CXSourceLocation = extern struct {
    ptr_data: [2]?*const anyopaque,
    int_data: c_uint,
};

pub const CXSourceRange = extern struct {
    ptr_data: [2]?*const anyopaque,
    begin_int_data: c_uint,
    end_int_data: c_uint,
};

pub const CXCursor = extern struct {
    kind: c_int,
    xdata: c_int,
    data: [3]?*const anyopaque,
};

pub const CXType = extern struct {
    kind: c_int,
    data: [2]?*anyopaque,
};

pub const CXToken = extern struct {
    int_data: [4]c_uint,
    ptr_data: ?*anyopaque,
};

pub const CursorKind = struct {
    pub const STRUCT_DECL: c_int = 2;
    pub const UNION_DECL: c_int = 3;
    pub const CLASS_DECL: c_int = 4;
    pub const ENUM_DECL: c_int = 5;
    pub const FIELD_DECL: c_int = 6;
    pub const ENUM_CONSTANT_DECL: c_int = 7;
    pub const FUNCTION_DECL: c_int = 8;
    pub const VAR_DECL: c_int = 9;
    pub const PARM_DECL: c_int = 10;
    pub const TYPEDEF_DECL: c_int = 20;
    pub const CXX_METHOD: c_int = 21;
    pub const NAMESPACE: c_int = 22;
    pub const CONSTRUCTOR: c_int = 24;
    pub const DESTRUCTOR: c_int = 25;
    pub const CXX_BASE_SPECIFIER: c_int = 44;
};

pub const TypeKind = struct {
    pub const INVALID: c_int = 0;
    pub const UNEXPOSED: c_int = 1;
    pub const VOID: c_int = 2;
    pub const BOOL: c_int = 3;
    pub const POINTER: c_int = 101;
    pub const LVALUEREFERENCE: c_int = 103;
    pub const RECORD: c_int = 105;
    pub const ENUM: c_int = 106;
    pub const TYPEDEF: c_int = 107;
    pub const FUNCTIONNOPROTO: c_int = 110;
    pub const FUNCTIONPROTO: c_int = 111;
    pub const CONSTANTARRAY: c_int = 112;
};

pub const ChildVisitResult = struct {
    pub const BREAK: c_int = 0;
    pub const CONTINUE: c_int = 1;
    pub const RECURSE: c_int = 2;
};

pub const VisitorResult = struct {
    pub const BREAK: c_int = 0;
    pub const CONTINUE: c_int = 1;
};

pub const ChildVisitorFn = *const fn (CXCursor, CXCursor, ?*anyopaque) callconv(.c) c_int;
pub const FieldVisitorFn = *const fn (CXCursor, ?*anyopaque) callconv(.c) c_int;

extern "c" fn dlopen(filename: ?[*:0]const u8, flags: c_int) ?*anyopaque;
extern "c" fn dlsym(handle: *anyopaque, symbol: [*:0]const u8) ?*anyopaque;
extern "c" fn dlclose(handle: *anyopaque) c_int;
extern "c" fn getenv(name: [*:0]const u8) ?[*:0]const u8;

const RTLD_LAZY: c_int = 1;
const RTLD_LOCAL: c_int = 0;

pub const LibClang = struct {
    handle: *anyopaque,

    createIndex: *const fn (c_int, c_int) callconv(.c) ?CXIndex,
    disposeIndex: *const fn (CXIndex) callconv(.c) void,
    parseTranslationUnit2: *const fn (
        CXIndex,
        ?[*:0]const u8,
        ?[*]const [*:0]const u8,
        c_int,
        ?[*]CXUnsavedFile,
        c_uint,
        c_uint,
        *?CXTranslationUnit,
    ) callconv(.c) c_int,
    disposeTranslationUnit: *const fn (CXTranslationUnit) callconv(.c) void,
    getNumDiagnostics: *const fn (CXTranslationUnit) callconv(.c) c_uint,
    getDiagnostic: *const fn (CXTranslationUnit, c_uint) callconv(.c) ?CXDiagnostic,
    disposeDiagnostic: *const fn (CXDiagnostic) callconv(.c) void,
    formatDiagnostic: *const fn (CXDiagnostic, c_uint) callconv(.c) CXString,
    defaultDiagnosticDisplayOptions: *const fn () callconv(.c) c_uint,
    getCString: *const fn (CXString) callconv(.c) ?[*:0]const u8,
    disposeString: *const fn (CXString) callconv(.c) void,
    getTranslationUnitCursor: *const fn (CXTranslationUnit) callconv(.c) CXCursor,
    visitChildren: *const fn (CXCursor, ChildVisitorFn, ?*anyopaque) callconv(.c) c_uint,
    getCursorKind: *const fn (CXCursor) callconv(.c) c_int,
    getCursorSpelling: *const fn (CXCursor) callconv(.c) CXString,
    getCursorDisplayName: *const fn (CXCursor) callconv(.c) CXString,
    getCursorType: *const fn (CXCursor) callconv(.c) CXType,
    getCursorResultType: *const fn (CXCursor) callconv(.c) CXType,
    isCursorDefinition: *const fn (CXCursor) callconv(.c) c_uint,
    isBitField: *const fn (CXCursor) callconv(.c) c_uint,
    getNumArguments: *const fn (CXCursor) callconv(.c) c_int,
    getArgument: *const fn (CXCursor, c_uint) callconv(.c) CXCursor,
    isVirtualMethod: *const fn (CXCursor) callconv(.c) c_uint,
    getEnumConstantDeclValue: *const fn (CXCursor) callconv(.c) c_longlong,
    getCursorTranslationUnit: *const fn (CXCursor) callconv(.c) ?CXTranslationUnit,
    getCursorExtent: *const fn (CXCursor) callconv(.c) CXSourceRange,
    getCanonicalType: *const fn (CXType) callconv(.c) CXType,
    getTypeSpelling: *const fn (CXType) callconv(.c) CXString,
    isConstQualifiedType: *const fn (CXType) callconv(.c) c_uint,
    getPointeeType: *const fn (CXType) callconv(.c) CXType,
    getTypeDeclaration: *const fn (CXType) callconv(.c) CXCursor,
    getElementType: *const fn (CXType) callconv(.c) CXType,
    getNumElements: *const fn (CXType) callconv(.c) c_longlong,
    getResultType: *const fn (CXType) callconv(.c) CXType,
    getNumArgTypes: *const fn (CXType) callconv(.c) c_int,
    getArgType: *const fn (CXType, c_uint) callconv(.c) CXType,
    getSizeOf: *const fn (CXType) callconv(.c) c_longlong,
    getAlignOf: *const fn (CXType) callconv(.c) c_longlong,
    getOffsetOf: *const fn (CXType, [*:0]const u8) callconv(.c) c_longlong,
    visitFields: *const fn (CXType, FieldVisitorFn, ?*anyopaque) callconv(.c) c_uint,
    tokenize: *const fn (CXTranslationUnit, CXSourceRange, *?[*]CXToken, *c_uint) callconv(.c) void,
    getTokenSpelling: *const fn (CXTranslationUnit, CXToken) callconv(.c) CXString,
    disposeTokens: *const fn (CXTranslationUnit, ?[*]CXToken, c_uint) callconv(.c) void,

    pub fn load(allocator: std.mem.Allocator) !LibClang {
        var handle: ?*anyopaque = null;

        if (getenv("LIBCLANG_PATH")) |env_path| {
            handle = dlopen(env_path, RTLD_LAZY | RTLD_LOCAL);
        }

        const static_candidates = [_][*:0]const u8{
            "libclang.so",
            "libclang.so.22.1",
            "libclang.so.22",
            "libclang.so.21",
            "libclang.so.20",
            "libclang.so.19",
            "libclang.so.18",
            "libclang.so.17",
            "libclang.so.16",
            "libclang.so.15",
            "libclang-22.so.1",
            "libclang-21.so.1",
            "libclang-20.so.1",
            "libclang-19.so.1",
            "libclang-18.so.1",
            "libclang-17.so.1",
            "libclang-16.so.1",
            "libclang-15.so.1",
            "/usr/lib64/libclang.so",
            "/usr/lib/libclang.so",
            "/usr/lib/x86_64-linux-gnu/libclang.so",
        };

        if (handle == null) {
            for (static_candidates) |cand| {
                if (dlopen(cand, RTLD_LAZY | RTLD_LOCAL)) |h| {
                    handle = h;
                    break;
                }
            }
        }

        // Fallback directory scan for versioned libclang.so.*
        if (handle == null) {
            const dirs = [_][]const u8{ "/usr/lib64", "/usr/lib", "/usr/lib/x86_64-linux-gnu" };
            outer: for (dirs) |dir| {
                const entries = fs_util.listDirAlloc(allocator, dir) catch continue;
                defer fs_util.freeStringSlice(allocator, entries);
                for (entries) |name| {
                    if (std.mem.startsWith(u8, name, "libclang.so.") or
                        (std.mem.startsWith(u8, name, "libclang-") and std.mem.indexOf(u8, name, ".so") != null))
                    {
                        const full = std.fs.path.join(allocator, &.{ dir, name }) catch continue;
                        defer allocator.free(full);
                        const full_z = allocator.dupeSentinel(u8, full, 0) catch continue;
                        defer allocator.free(full_z);
                        if (dlopen(full_z.ptr, RTLD_LAZY | RTLD_LOCAL)) |h| {
                            handle = h;
                            break :outer;
                        }
                    }
                }
            }
        }

        const h = handle orelse return error.LibClangNotFound;
        return .{
            .handle = h,
            .createIndex = try resolve(h, *const fn (c_int, c_int) callconv(.c) ?CXIndex, "clang_createIndex"),
            .disposeIndex = try resolve(h, *const fn (CXIndex) callconv(.c) void, "clang_disposeIndex"),
            .parseTranslationUnit2 = try resolve(h, *const fn (CXIndex, ?[*:0]const u8, ?[*]const [*:0]const u8, c_int, ?[*]CXUnsavedFile, c_uint, c_uint, *?CXTranslationUnit) callconv(.c) c_int, "clang_parseTranslationUnit2"),
            .disposeTranslationUnit = try resolve(h, *const fn (CXTranslationUnit) callconv(.c) void, "clang_disposeTranslationUnit"),
            .getNumDiagnostics = try resolve(h, *const fn (CXTranslationUnit) callconv(.c) c_uint, "clang_getNumDiagnostics"),
            .getDiagnostic = try resolve(h, *const fn (CXTranslationUnit, c_uint) callconv(.c) ?CXDiagnostic, "clang_getDiagnostic"),
            .disposeDiagnostic = try resolve(h, *const fn (CXDiagnostic) callconv(.c) void, "clang_disposeDiagnostic"),
            .formatDiagnostic = try resolve(h, *const fn (CXDiagnostic, c_uint) callconv(.c) CXString, "clang_formatDiagnostic"),
            .defaultDiagnosticDisplayOptions = try resolve(h, *const fn () callconv(.c) c_uint, "clang_defaultDiagnosticDisplayOptions"),
            .getCString = try resolve(h, *const fn (CXString) callconv(.c) ?[*:0]const u8, "clang_getCString"),
            .disposeString = try resolve(h, *const fn (CXString) callconv(.c) void, "clang_disposeString"),
            .getTranslationUnitCursor = try resolve(h, *const fn (CXTranslationUnit) callconv(.c) CXCursor, "clang_getTranslationUnitCursor"),
            .visitChildren = try resolve(h, *const fn (CXCursor, ChildVisitorFn, ?*anyopaque) callconv(.c) c_uint, "clang_visitChildren"),
            .getCursorKind = try resolve(h, *const fn (CXCursor) callconv(.c) c_int, "clang_getCursorKind"),
            .getCursorSpelling = try resolve(h, *const fn (CXCursor) callconv(.c) CXString, "clang_getCursorSpelling"),
            .getCursorDisplayName = try resolve(h, *const fn (CXCursor) callconv(.c) CXString, "clang_getCursorDisplayName"),
            .getCursorType = try resolve(h, *const fn (CXCursor) callconv(.c) CXType, "clang_getCursorType"),
            .getCursorResultType = try resolve(h, *const fn (CXCursor) callconv(.c) CXType, "clang_getCursorResultType"),
            .isCursorDefinition = try resolve(h, *const fn (CXCursor) callconv(.c) c_uint, "clang_isCursorDefinition"),
            .isBitField = try resolve(h, *const fn (CXCursor) callconv(.c) c_uint, "clang_Cursor_isBitField"),
            .getNumArguments = try resolve(h, *const fn (CXCursor) callconv(.c) c_int, "clang_Cursor_getNumArguments"),
            .getArgument = try resolve(h, *const fn (CXCursor, c_uint) callconv(.c) CXCursor, "clang_Cursor_getArgument"),
            .isVirtualMethod = try resolve(h, *const fn (CXCursor) callconv(.c) c_uint, "clang_CXXMethod_isVirtual"),
            .getEnumConstantDeclValue = try resolve(h, *const fn (CXCursor) callconv(.c) c_longlong, "clang_getEnumConstantDeclValue"),
            .getCursorTranslationUnit = try resolve(h, *const fn (CXCursor) callconv(.c) ?CXTranslationUnit, "clang_Cursor_getTranslationUnit"),
            .getCursorExtent = try resolve(h, *const fn (CXCursor) callconv(.c) CXSourceRange, "clang_getCursorExtent"),
            .getCanonicalType = try resolve(h, *const fn (CXType) callconv(.c) CXType, "clang_getCanonicalType"),
            .getTypeSpelling = try resolve(h, *const fn (CXType) callconv(.c) CXString, "clang_getTypeSpelling"),
            .isConstQualifiedType = try resolve(h, *const fn (CXType) callconv(.c) c_uint, "clang_isConstQualifiedType"),
            .getPointeeType = try resolve(h, *const fn (CXType) callconv(.c) CXType, "clang_getPointeeType"),
            .getTypeDeclaration = try resolve(h, *const fn (CXType) callconv(.c) CXCursor, "clang_getTypeDeclaration"),
            .getElementType = try resolve(h, *const fn (CXType) callconv(.c) CXType, "clang_getElementType"),
            .getNumElements = try resolve(h, *const fn (CXType) callconv(.c) c_longlong, "clang_getNumElements"),
            .getResultType = try resolve(h, *const fn (CXType) callconv(.c) CXType, "clang_getResultType"),
            .getNumArgTypes = try resolve(h, *const fn (CXType) callconv(.c) c_int, "clang_getNumArgTypes"),
            .getArgType = try resolve(h, *const fn (CXType, c_uint) callconv(.c) CXType, "clang_getArgType"),
            .getSizeOf = try resolve(h, *const fn (CXType) callconv(.c) c_longlong, "clang_Type_getSizeOf"),
            .getAlignOf = try resolve(h, *const fn (CXType) callconv(.c) c_longlong, "clang_Type_getAlignOf"),
            .getOffsetOf = try resolve(h, *const fn (CXType, [*:0]const u8) callconv(.c) c_longlong, "clang_Type_getOffsetOf"),
            .visitFields = try resolve(h, *const fn (CXType, FieldVisitorFn, ?*anyopaque) callconv(.c) c_uint, "clang_Type_visitFields"),
            .tokenize = try resolve(h, *const fn (CXTranslationUnit, CXSourceRange, *?[*]CXToken, *c_uint) callconv(.c) void, "clang_tokenize"),
            .getTokenSpelling = try resolve(h, *const fn (CXTranslationUnit, CXToken) callconv(.c) CXString, "clang_getTokenSpelling"),
            .disposeTokens = try resolve(h, *const fn (CXTranslationUnit, ?[*]CXToken, c_uint) callconv(.c) void, "clang_disposeTokens"),
        };
    }

    pub fn close(self: *const LibClang) void {
        _ = dlclose(self.handle);
    }

    fn resolve(handle: *anyopaque, comptime T: type, sym: [*:0]const u8) !T {
        const ptr = dlsym(handle, sym) orelse return error.MissingClangSymbol;
        return @ptrCast(@alignCast(ptr));
    }

    pub fn cxStringToSlice(self: *const LibClang, allocator: std.mem.Allocator, s: CXString) ![]u8 {
        defer self.disposeString(s);
        const cstr = self.getCString(s) orelse return allocator.dupe(u8, "");
        return allocator.dupe(u8, std.mem.span(cstr));
    }

    pub fn cursorSpelling(self: *const LibClang, allocator: std.mem.Allocator, c: CXCursor) ![]u8 {
        return self.cxStringToSlice(allocator, self.getCursorSpelling(c));
    }

    pub fn cursorDisplayName(self: *const LibClang, allocator: std.mem.Allocator, c: CXCursor) ![]u8 {
        return self.cxStringToSlice(allocator, self.getCursorDisplayName(c));
    }

    pub fn typeSpelling(self: *const LibClang, allocator: std.mem.Allocator, t: CXType) ![]u8 {
        return self.cxStringToSlice(allocator, self.getTypeSpelling(t));
    }

    pub fn getChildren(self: *const LibClang, allocator: std.mem.Allocator, parent: CXCursor) ![]CXCursor {
        const Ctx = struct {
            alloc: std.mem.Allocator,
            list: std.ArrayList(CXCursor) = .empty,
            oom: bool = false,
            fn visit(cursor: CXCursor, _: CXCursor, raw: ?*anyopaque) callconv(.c) c_int {
                const ctx: *@This() = @ptrCast(@alignCast(raw.?));
                ctx.list.append(ctx.alloc, cursor) catch {
                    ctx.oom = true;
                    return ChildVisitResult.BREAK;
                };
                return ChildVisitResult.CONTINUE;
            }
        };
        var ctx = Ctx{ .alloc = allocator };
        _ = self.visitChildren(parent, Ctx.visit, &ctx);
        if (ctx.oom) return error.OutOfMemory;
        return ctx.list.toOwnedSlice(allocator);
    }

    pub fn getFields(self: *const LibClang, allocator: std.mem.Allocator, t: CXType) ![]CXCursor {
        const Ctx = struct {
            alloc: std.mem.Allocator,
            list: std.ArrayList(CXCursor) = .empty,
            oom: bool = false,
            fn visit(cursor: CXCursor, raw: ?*anyopaque) callconv(.c) c_int {
                const ctx: *@This() = @ptrCast(@alignCast(raw.?));
                ctx.list.append(ctx.alloc, cursor) catch {
                    ctx.oom = true;
                    return VisitorResult.BREAK;
                };
                return VisitorResult.CONTINUE;
            }
        };
        var ctx = Ctx{ .alloc = allocator };
        _ = self.visitFields(t, Ctx.visit, &ctx);
        if (ctx.oom) return error.OutOfMemory;
        return ctx.list.toOwnedSlice(allocator);
    }

    pub fn getTokens(self: *const LibClang, allocator: std.mem.Allocator, c: CXCursor) ![][]u8 {
        const tu = self.getCursorTranslationUnit(c) orelse return &.{};
        const range = self.getCursorExtent(c);
        var tokens_ptr: ?[*]CXToken = null;
        var num_tokens: c_uint = 0;
        self.tokenize(tu, range, &tokens_ptr, &num_tokens);
        defer if (tokens_ptr != null) self.disposeTokens(tu, tokens_ptr, num_tokens);

        var out: std.ArrayList([]u8) = .empty;
        if (tokens_ptr) |ptr| {
            var i: usize = 0;
            while (i < num_tokens) : (i += 1) {
                const sp = try self.cxStringToSlice(allocator, self.getTokenSpelling(tu, ptr[i]));
                try out.append(allocator, sp);
            }
        }
        return out.toOwnedSlice(allocator);
    }

    pub fn getFieldOffset(self: *const LibClang, allocator: std.mem.Allocator, t: CXType, field_name: []const u8) !i64 {
        const name_z = try allocator.dupeSentinel(u8, field_name, 0);
        defer allocator.free(name_z);
        return @intCast(self.getOffsetOf(t, name_z.ptr));
    }

    pub fn detectClangIncludeDir(allocator: std.mem.Allocator) ?[]u8 {
        if (getenv("CLANG_PATH")) |env| {
            const p = std.fs.path.join(allocator, &.{ std.mem.span(env), "include" }) catch return null;
            if (fs_util.isDir(allocator, p)) return p;
            allocator.free(p);
        }

        const roots = [_][]const u8{
            "/usr/lib/clang",
            "/usr/lib64/clang",
            "/usr/lib64/llvm22/lib/clang",
            "/usr/lib64/llvm21/lib/clang",
            "/usr/lib64/llvm20/lib/clang",
            "/usr/lib64/llvm19/lib/clang",
            "/usr/lib64/llvm18/lib/clang",
            "/usr/lib64/llvm17/lib/clang",
            "/usr/lib64/llvm16/lib/clang",
            "/usr/lib64/llvm15/lib/clang",
        };
        for (roots) |root| {
            if (!fs_util.isDir(allocator, root)) continue;
            const entries = fs_util.listDirAlloc(allocator, root) catch continue;
            defer fs_util.freeStringSlice(allocator, entries);
            for (entries) |ver| {
                const inc = std.fs.path.join(allocator, &.{ root, ver, "include" }) catch continue;
                if (fs_util.isDir(allocator, inc)) return inc;
                allocator.free(inc);
            }
        }
        return null;
    }
};

test "libclang dynamic FFI parses C++ class and struct layouts across 32/64-bit ABIs" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const alloc = arena.allocator();

    const clang = LibClang.load(alloc) catch |err| {
        if (err == error.LibClangNotFound) return; // skip gracefully on systems without libclang
        return err;
    };
    defer clang.close();

    const idx = clang.createIndex(0, 0).?;
    defer clang.disposeIndex(idx);

    const code: [:0]const u8 =
        \\struct TestPacked {
        \\    unsigned int a;
        \\    unsigned long long b;
        \\};
        \\class ITestIface {
        \\public:
        \\    virtual int Ping(const TestPacked *p) = 0;
        \\    virtual ~ITestIface() = 0;
        \\};
    ;
    var unsaved = [_]CXUnsavedFile{.{
        .Filename = "test.cpp",
        .Contents = code.ptr,
        .Length = code.len,
    }};

    // Parse under w32 (MSVC 32-bit layout: 8-byte aligned uint64_t -> offset 8, size 16)
    // vs u32 (SysV i386 layout: 4-byte aligned uint64_t -> offset 4, size 12)
    const args_u32 = [_][*:0]const u8{ "-m32", "-DGNUC" };
    var tu_u32: ?CXTranslationUnit = null;
    const rc_u32 = clang.parseTranslationUnit2(idx, "test.cpp", &args_u32, args_u32.len, &unsaved, 1, 0, &tu_u32);
    try std.testing.expectEqual(@as(c_int, 0), rc_u32);
    defer clang.disposeTranslationUnit(tu_u32.?);

    const args_w32 = [_][*:0]const u8{ "-m32", "-D_WIN32", "-U__linux__", "-fms-extensions", "-mms-bitfields" };
    var tu_w32: ?CXTranslationUnit = null;
    const rc_w32 = clang.parseTranslationUnit2(idx, "test.cpp", &args_w32, args_w32.len, &unsaved, 1, 0, &tu_w32);
    try std.testing.expectEqual(@as(c_int, 0), rc_w32);
    defer clang.disposeTranslationUnit(tu_w32.?);

    const children_u32 = try clang.getChildren(alloc, clang.getTranslationUnitCursor(tu_u32.?));
    const children_w32 = try clang.getChildren(alloc, clang.getTranslationUnitCursor(tu_w32.?));

    var u32_size: i64 = 0;
    var w32_size: i64 = 0;
    var found_method = false;
    for (children_u32) |c| {
        const sp = try clang.cursorSpelling(alloc, c);
        if (std.mem.eql(u8, sp, "TestPacked")) {
            u32_size = clang.getSizeOf(clang.getCanonicalType(clang.getCursorType(c)));
        } else if (std.mem.eql(u8, sp, "ITestIface")) {
            const members = try clang.getChildren(alloc, c);
            for (members) |m| {
                if (clang.getCursorKind(m) == CursorKind.CXX_METHOD and clang.isVirtualMethod(m) != 0) {
                    const mname = try clang.cursorSpelling(alloc, m);
                    if (std.mem.eql(u8, mname, "Ping")) found_method = true;
                }
            }
        }
    }
    for (children_w32) |c| {
        const sp = try clang.cursorSpelling(alloc, c);
        if (std.mem.eql(u8, sp, "TestPacked")) {
            w32_size = clang.getSizeOf(clang.getCanonicalType(clang.getCursorType(c)));
        }
    }

    try std.testing.expectEqual(@as(i64, 12), u32_size);
    try std.testing.expectEqual(@as(i64, 16), w32_size);
    try std.testing.expect(found_method);
}
