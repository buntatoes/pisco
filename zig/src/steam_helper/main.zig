// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Native Zig Win32 stub steam.exe for Pisco (replaces steam_helper/steam.c).
// Cross-compiled directly to x86_64-windows, i386-windows, and aarch64-windows PEs.

const std = @import("std");
const builtin = @import("builtin");

const HANDLE = ?*anyopaque;
const HWND = ?*anyopaque;
const HMODULE = ?*anyopaque;
const HINSTANCE = ?*anyopaque;
const HICON = ?*anyopaque;
const HCURSOR = ?*anyopaque;
const HBRUSH = ?*anyopaque;
const HMENU = ?*anyopaque;
const HKEY = ?*anyopaque;
const HDESK = ?*anyopaque;
const SC_HANDLE = ?*anyopaque;
const LPVOID = ?*anyopaque;
const LPCVOID = ?*const anyopaque;
const BOOL = i32;
const DWORD = u32;
const WORD = u16;
const UINT = u32;
const LONG = i32;
const ULONG = u32;
const NTSTATUS = i32;
const WCHAR = u16;
const WPARAM = usize;
const LPARAM = isize;
const LRESULT = isize;
const DWORD_PTR = usize;
const INT_PTR = isize;

const INVALID_HANDLE_VALUE: HANDLE = @ptrFromInt(std.math.maxInt(usize));
const HKEY_CURRENT_USER: HKEY = @ptrFromInt(0x80000001);
const HKEY_LOCAL_MACHINE: HKEY = @ptrFromInt(0x80000002);

const REG_DWORD: DWORD = 4;
const KEY_ALL_ACCESS: DWORD = 0xF003F;
const KEY_WOW64_32KEY: DWORD = 0x0200;

const WS_POPUP: DWORD = 0x80000000;
const GENERIC_READ: DWORD = 0x80000000;
const GENERIC_WRITE: DWORD = 0x40000000;
const FILE_SHARE_READ: DWORD = 0x00000001;
const FILE_SHARE_WRITE: DWORD = 0x00000002;
const CREATE_ALWAYS: DWORD = 2;
const OPEN_EXISTING: DWORD = 3;
const FILE_ATTRIBUTE_NORMAL: DWORD = 0x00000080;
const FILE_ATTRIBUTE_DIRECTORY: DWORD = 0x00000010;
const FILE_FLAG_BACKUP_SEMANTICS: DWORD = 0x02000000;
const SYMBOLIC_LINK_FLAG_DIRECTORY: DWORD = 0x1;
const SYMBOLIC_LINK_FLAG_ALLOW_UNPRIVILEGED_CREATE: DWORD = 0x2;

const ERROR_FILE_NOT_FOUND: DWORD = 2;
const ERROR_ALREADY_EXISTS: DWORD = 183;

const CP_UTF8: UINT = 65001;
const CP_UNIXCP: UINT = 65010;

const CREATE_NEW_CONSOLE: DWORD = 0x00000010;
const CREATE_UNICODE_ENVIRONMENT: DWORD = 0x00000400;
const STARTF_USESHOWWINDOW: DWORD = 0x00000001;
const SW_HIDE: i32 = 0;
const SW_SHOWNORMAL: i32 = 1;
const SHGFI_EXETYPE: UINT = 0x00002000;
const SE_ERR_FNF: INT_PTR = 2;
const SE_ERR_NOASSOC: INT_PTR = 31;
const INSTALLSTATE_DEFAULT: i32 = 5;

const SERVICE_QUERY_STATUS: DWORD = 0x0004;
const SERVICE_STOPPED: DWORD = 0x00000001;
const SERVICE_STOP_PENDING: DWORD = 0x00000003;

const SYNCHRONIZE: DWORD = 0x00100000;
const EVENT_MODIFY_STATE: DWORD = 0x0002;
const DIRECTORY_QUERY: DWORD = 0x0001;
const INFINITE: DWORD = 0xFFFFFFFF;
const WAIT_OBJECT_0: DWORD = 0;
const WAIT_TIMEOUT: DWORD = 258;
const STATUS_SUCCESS: NTSTATUS = 0;
const STATUS_NO_MORE_ENTRIES: NTSTATUS = @bitCast(@as(u32, 0x8000001A));
const STATUS_UNSUCCESSFUL: NTSTATUS = @bitCast(@as(u32, 0xC0000001));

const WNDPROC = *const fn (HWND, UINT, WPARAM, LPARAM) callconv(.winapi) LRESULT;
const LPTHREAD_START_ROUTINE = *const fn (LPVOID) callconv(.winapi) DWORD;
const PHANDLER_ROUTINE = *const fn (DWORD) callconv(.winapi) BOOL;

const WNDCLASSEXW = extern struct {
    cbSize: UINT = @sizeOf(WNDCLASSEXW),
    style: UINT = 0,
    lpfnWndProc: ?WNDPROC = null,
    cbClsExtra: i32 = 0,
    cbWndExtra: i32 = 0,
    hInstance: HINSTANCE = null,
    hIcon: HICON = null,
    hCursor: HCURSOR = null,
    hbrBackground: HBRUSH = null,
    lpszMenuName: ?[*:0]const WCHAR = null,
    lpszClassName: ?[*:0]const WCHAR = null,
    hIconSm: HICON = null,
};

const POINT = extern struct { x: LONG = 0, y: LONG = 0 };
const MSG = extern struct {
    hwnd: HWND = null,
    message: UINT = 0,
    wParam: WPARAM = 0,
    lParam: LPARAM = 0,
    time: DWORD = 0,
    pt: POINT = .{},
};

const FILETIME = extern struct { dwLowDateTime: DWORD = 0, dwHighDateTime: DWORD = 0 };
const WIN32_FIND_DATAA = extern struct {
    dwFileAttributes: DWORD = 0,
    ftCreationTime: FILETIME = .{},
    ftLastAccessTime: FILETIME = .{},
    ftLastWriteTime: FILETIME = .{},
    nFileSizeHigh: DWORD = 0,
    nFileSizeLow: DWORD = 0,
    dwReserved0: DWORD = 0,
    dwReserved1: DWORD = 0,
    cFileName: [260]u8 = @splat(0),
    cAlternateFileName: [14]u8 = @splat(0),
};

const STARTUPINFOW = extern struct {
    cb: DWORD = @sizeOf(STARTUPINFOW),
    lpReserved: ?[*:0]WCHAR = null,
    lpDesktop: ?[*:0]WCHAR = null,
    lpTitle: ?[*:0]WCHAR = null,
    dwX: DWORD = 0,
    dwY: DWORD = 0,
    dwXSize: DWORD = 0,
    dwYSize: DWORD = 0,
    dwXCountChars: DWORD = 0,
    dwYCountChars: DWORD = 0,
    dwFillAttribute: DWORD = 0,
    dwFlags: DWORD = 0,
    wShowWindow: WORD = 0,
    cbReserved2: WORD = 0,
    lpReserved2: ?[*]u8 = null,
    hStdInput: HANDLE = null,
    hStdOutput: HANDLE = null,
    hStdError: HANDLE = null,
};

const PROCESS_INFORMATION = extern struct {
    hProcess: HANDLE = null,
    hThread: HANDLE = null,
    dwProcessId: DWORD = 0,
    dwThreadId: DWORD = 0,
};

const SHFILEINFOW = extern struct {
    hIcon: HICON = null,
    iIcon: i32 = 0,
    dwAttributes: DWORD = 0,
    szDisplayName: [260]WCHAR = @splat(0),
    szTypeName: [80]WCHAR = @splat(0),
};

const SERVICE_STATUS = extern struct {
    dwServiceType: DWORD = 0,
    dwCurrentState: DWORD = 0,
    dwControlsAccepted: DWORD = 0,
    dwWin32ExitCode: DWORD = 0,
    dwServiceSpecificExitCode: DWORD = 0,
    dwCheckPoint: DWORD = 0,
    dwWaitHint: DWORD = 0,
};

const UNICODE_STRING = extern struct {
    Length: u16,
    MaximumLength: u16,
    Buffer: ?[*]WCHAR,
};

const OBJECT_ATTRIBUTES = extern struct {
    Length: ULONG = @sizeOf(OBJECT_ATTRIBUTES),
    RootDirectory: HANDLE = null,
    ObjectName: ?*UNICODE_STRING = null,
    Attributes: ULONG = 0,
    SecurityDescriptor: LPVOID = null,
    SecurityQualityOfService: LPVOID = null,
};

const DIRECTORY_BASIC_INFORMATION = extern struct {
    ObjectName: UNICODE_STRING,
    ObjectTypeName: UNICODE_STRING,
};

// kernel32
extern "kernel32" fn GetCurrentProcessId() callconv(.winapi) DWORD;
extern "kernel32" fn GetCurrentThreadId() callconv(.winapi) DWORD;
extern "kernel32" fn GetCurrentProcess() callconv(.winapi) HANDLE;
extern "kernel32" fn GetProcessHeap() callconv(.winapi) HANDLE;
extern "kernel32" fn HeapFree(hHeap: HANDLE, dwFlags: DWORD, lpMem: LPVOID) callconv(.winapi) BOOL;
extern "kernel32" fn CreateFileW(lpFileName: [*:0]const WCHAR, dwDesiredAccess: DWORD, dwShareMode: DWORD, lpSecurityAttributes: LPVOID, dwCreationDisposition: DWORD, dwFlagsAndAttributes: DWORD, hTemplateFile: HANDLE) callconv(.winapi) HANDLE;
extern "kernel32" fn CreateFileA(lpFileName: [*:0]const u8, dwDesiredAccess: DWORD, dwShareMode: DWORD, lpSecurityAttributes: LPVOID, dwCreationDisposition: DWORD, dwFlagsAndAttributes: DWORD, hTemplateFile: HANDLE) callconv(.winapi) HANDLE;
extern "kernel32" fn WriteFile(hFile: HANDLE, lpBuffer: LPCVOID, nNumberOfBytesToWrite: DWORD, lpNumberOfBytesWritten: ?*DWORD, lpOverlapped: LPVOID) callconv(.winapi) BOOL;
extern "kernel32" fn CloseHandle(hObject: HANDLE) callconv(.winapi) BOOL;
extern "kernel32" fn DeleteFileW(lpFileName: [*:0]const WCHAR) callconv(.winapi) BOOL;
extern "kernel32" fn CreateDirectoryW(lpPathName: [*:0]const WCHAR, lpSecurityAttributes: LPVOID) callconv(.winapi) BOOL;
extern "kernel32" fn CreateSymbolicLinkA(lpSymlinkFileName: [*:0]const u8, lpTargetFileName: [*:0]const u8, dwFlags: DWORD) callconv(.winapi) u8;
extern "kernel32" fn FindFirstFileA(lpFileName: [*:0]const u8, lpFindFileData: *WIN32_FIND_DATAA) callconv(.winapi) HANDLE;
extern "kernel32" fn FindNextFileA(hFindFile: HANDLE, lpFindFileData: *WIN32_FIND_DATAA) callconv(.winapi) BOOL;
extern "kernel32" fn FindClose(hFindFile: HANDLE) callconv(.winapi) BOOL;
extern "kernel32" fn WideCharToMultiByte(CodePage: UINT, dwFlags: DWORD, lpWideCharStr: [*]const WCHAR, cchWideChar: i32, lpMultiByteStr: ?[*]u8, cbMultiByte: i32, lpDefaultChar: ?[*:0]const u8, lpUsedDefaultChar: ?*BOOL) callconv(.winapi) i32;
extern "kernel32" fn LoadLibraryW(lpLibFileName: [*:0]const WCHAR) callconv(.winapi) HMODULE;
extern "kernel32" fn GetModuleHandleW(lpModuleName: ?[*:0]const WCHAR) callconv(.winapi) HMODULE;
extern "kernel32" fn GetProcAddress(hModule: HMODULE, lpProcName: [*:0]const u8) callconv(.winapi) ?*anyopaque;
extern "kernel32" fn FreeLibrary(hLibModule: HMODULE) callconv(.winapi) BOOL;
extern "kernel32" fn GetCommandLineW() callconv(.winapi) [*:0]WCHAR;
extern "kernel32" fn GetModuleFileNameW(hModule: HMODULE, lpFilename: [*]WCHAR, nSize: DWORD) callconv(.winapi) DWORD;
extern "kernel32" fn SetConsoleCtrlHandler(HandlerRoutine: ?PHANDLER_ROUTINE, Add: BOOL) callconv(.winapi) BOOL;
extern "kernel32" fn CreateProcessW(lpApplicationName: ?[*:0]const WCHAR, lpCommandLine: ?[*:0]WCHAR, lpProcessAttributes: LPVOID, lpThreadAttributes: LPVOID, bInheritHandles: BOOL, dwCreationFlags: DWORD, lpEnvironment: LPVOID, lpCurrentDirectory: ?[*:0]const WCHAR, lpStartupInfo: *STARTUPINFOW, lpProcessInformation: *PROCESS_INFORMATION) callconv(.winapi) BOOL;
extern "kernel32" fn CreateEventW(lpEventAttributes: LPVOID, bManualReset: BOOL, bInitialState: BOOL, lpName: ?[*:0]const WCHAR) callconv(.winapi) HANDLE;
extern "kernel32" fn OpenEventW(dwDesiredAccess: DWORD, bInheritHandle: BOOL, lpName: [*:0]const WCHAR) callconv(.winapi) HANDLE;
extern "kernel32" fn SetEvent(hEvent: HANDLE) callconv(.winapi) BOOL;
extern "kernel32" fn CreateSemaphoreW(lpSemaphoreAttributes: LPVOID, lInitialCount: LONG, lMaximumCount: LONG, lpName: ?[*:0]const WCHAR) callconv(.winapi) HANDLE;
extern "kernel32" fn ReleaseSemaphore(hSemaphore: HANDLE, lReleaseCount: LONG, lpPreviousCount: ?*LONG) callconv(.winapi) BOOL;
extern "kernel32" fn CreateThread(lpThreadAttributes: LPVOID, dwStackSize: usize, lpStartAddress: LPTHREAD_START_ROUTINE, lpParameter: LPVOID, dwCreationFlags: DWORD, lpThreadId: ?*DWORD) callconv(.winapi) HANDLE;
extern "kernel32" fn WaitForSingleObject(hHandle: HANDLE, dwMilliseconds: DWORD) callconv(.winapi) DWORD;
extern "kernel32" fn WaitForMultipleObjects(nCount: DWORD, lpHandles: [*]const HANDLE, bWaitAll: BOOL, dwMilliseconds: DWORD) callconv(.winapi) DWORD;
extern "kernel32" fn GetProcessId(Process: HANDLE) callconv(.winapi) DWORD;
extern "kernel32" fn GetExitCodeProcess(hProcess: HANDLE, lpExitCode: *DWORD) callconv(.winapi) BOOL;
extern "kernel32" fn GetLastError() callconv(.winapi) DWORD;
extern "kernel32" fn SetEnvironmentVariableW(lpName: [*:0]const WCHAR, lpValue: ?[*:0]const WCHAR) callconv(.winapi) BOOL;
extern "kernel32" fn IsDebuggerPresent() callconv(.winapi) BOOL;
extern "kernel32" fn Sleep(dwMilliseconds: DWORD) callconv(.winapi) void;
extern "kernel32" fn FreeConsole() callconv(.winapi) BOOL;
extern "kernel32" fn OutputDebugStringA(lpOutputString: [*:0]const u8) callconv(.winapi) void;

// user32
extern "user32" fn DefWindowProcW(hWnd: HWND, Msg: UINT, wParam: WPARAM, lParam: LPARAM) callconv(.winapi) LRESULT;
extern "user32" fn RegisterClassExW(lpwcx: *const WNDCLASSEXW) callconv(.winapi) WORD;
extern "user32" fn CreateWindowExW(dwExStyle: DWORD, lpClassName: [*:0]const WCHAR, lpWindowName: ?[*:0]const WCHAR, dwStyle: DWORD, X: i32, Y: i32, nWidth: i32, nHeight: i32, hWndParent: HWND, hMenu: HMENU, hInstance: HINSTANCE, lpParam: LPVOID) callconv(.winapi) HWND;
extern "user32" fn CreateWindowExA(dwExStyle: DWORD, lpClassName: [*:0]const u8, lpWindowName: ?[*:0]const u8, dwStyle: DWORD, X: i32, Y: i32, nWidth: i32, nHeight: i32, hWndParent: HWND, hMenu: HMENU, hInstance: HINSTANCE, lpParam: LPVOID) callconv(.winapi) HWND;
extern "user32" fn GetMessageW(lpMsg: *MSG, hWnd: HWND, wMsgFilterMin: UINT, wMsgFilterMax: UINT) callconv(.winapi) BOOL;
extern "user32" fn TranslateMessage(lpMsg: *const MSG) callconv(.winapi) BOOL;
extern "user32" fn DispatchMessageW(lpMsg: *const MSG) callconv(.winapi) LRESULT;
extern "user32" fn GetDesktopWindow() callconv(.winapi) HWND;
extern "user32" fn GetThreadDesktop(dwThreadId: DWORD) callconv(.winapi) HDESK;
extern "user32" fn SetUserObjectInformationA(hObj: HDESK, nIndex: i32, pvInfo: LPVOID, nLength: DWORD) callconv(.winapi) BOOL;

// advapi32
extern "advapi32" fn RegSetKeyValueW(hKey: HKEY, lpSubKey: ?[*:0]const WCHAR, lpValueName: ?[*:0]const WCHAR, dwType: DWORD, lpData: LPCVOID, cbData: DWORD) callconv(.winapi) LONG;
extern "advapi32" fn RegOpenKeyExW(hKey: HKEY, lpSubKey: ?[*:0]const WCHAR, ulOptions: DWORD, samDesired: DWORD, phkResult: *HKEY) callconv(.winapi) LONG;
extern "advapi32" fn RegOpenKeyExA(hKey: HKEY, lpSubKey: ?[*:0]const u8, ulOptions: DWORD, samDesired: DWORD, phkResult: *HKEY) callconv(.winapi) LONG;
extern "advapi32" fn RegQueryValueExW(hKey: HKEY, lpValueName: ?[*:0]const WCHAR, lpReserved: ?*DWORD, lpType: ?*DWORD, lpData: ?[*]u8, lpcbData: ?*DWORD) callconv(.winapi) LONG;
extern "advapi32" fn RegSetValueExW(hKey: HKEY, lpValueName: ?[*:0]const WCHAR, Reserved: DWORD, dwType: DWORD, lpData: [*]const u8, cbData: DWORD) callconv(.winapi) LONG;
extern "advapi32" fn RegDeleteTreeW(hKey: HKEY, lpSubKey: ?[*:0]const WCHAR) callconv(.winapi) LONG;
extern "advapi32" fn RegCloseKey(hKey: HKEY) callconv(.winapi) LONG;
extern "advapi32" fn OpenSCManagerW(lpMachineName: ?[*:0]const WCHAR, lpDatabaseName: ?[*:0]const WCHAR, dwDesiredAccess: DWORD) callconv(.winapi) SC_HANDLE;
extern "advapi32" fn OpenServiceW(hSCManager: SC_HANDLE, lpServiceName: [*:0]const WCHAR, dwDesiredAccess: DWORD) callconv(.winapi) SC_HANDLE;
extern "advapi32" fn QueryServiceStatus(hService: SC_HANDLE, lpServiceStatus: *SERVICE_STATUS) callconv(.winapi) BOOL;
extern "advapi32" fn CloseServiceHandle(hSCObject: SC_HANDLE) callconv(.winapi) BOOL;

// shell32 / ole32 / msi
extern "shell32" fn SHGetFileInfoW(pszPath: [*:0]const WCHAR, dwFileAttributes: DWORD, psfi: *SHFILEINFOW, cbFileInfo: UINT, uFlags: UINT) callconv(.winapi) DWORD_PTR;
extern "shell32" fn ShellExecuteW(hwnd: HWND, lpOperation: ?[*:0]const WCHAR, lpFile: [*:0]const WCHAR, lpParameters: ?[*:0]const WCHAR, lpDirectory: ?[*:0]const WCHAR, nShowCmd: i32) callconv(.winapi) HINSTANCE;
extern "ole32" fn CoInitialize(pvReserved: LPVOID) callconv(.winapi) LONG;
extern "msi" fn MsiConfigureProductExW(szProduct: [*:0]const WCHAR, iInstallLevel: i32, eInstallState: i32, szCommandLine: ?[*:0]const WCHAR) callconv(.winapi) UINT;

// C stdlib
extern "c" fn getenv(name: [*:0]const u8) ?[*:0]const u8;

const L = std.unicode.utf8ToUtf16LeStringLiteral;

fn dbgOut(comptime fmt: []const u8, args: anytype) void {
    var buf: [512]u8 = undefined;
    const s = std.fmt.bufPrintSentinel(&buf, "steam: " ++ fmt, args, 0) catch return;
    OutputDebugStringA(s.ptr);
}

fn envNonzero(name: [*:0]const u8) bool {
    const v = getenv(name) orelse return false;
    const slice = std.mem.span(v);
    return slice.len > 0 and slice[0] != '0';
}

fn shochuGetDosFileName(unix_path: [*:0]const u8) ?[*:0]WCHAR {
    const FnType = *const fn ([*:0]const u8) callconv(.c) ?[*:0]WCHAR;
    const k32 = GetModuleHandleW(L("kernel32")) orelse return null;
    const ptr = GetProcAddress(k32, "shochu_get_dos_file_name") orelse return null;
    const f: FnType = @ptrCast(@alignCast(ptr));
    return f(unix_path);
}

fn setActiveProcessPid() void {
    var pid: DWORD = GetCurrentProcessId();
    _ = RegSetKeyValueW(
        HKEY_CURRENT_USER,
        L("Software\\Valve\\Steam\\ActiveProcess"),
        L("pid"),
        REG_DWORD,
        &pid,
        @sizeOf(DWORD),
    );
}

fn setGamingRepairSucceeded(sgi: [*:0]const u8) void {
    var succeeded: DWORD = 1;
    var appkey: HKEY = null;
    var idkey: HKEY = null;

    if (RegOpenKeyExW(HKEY_LOCAL_MACHINE, L("SOFTWARE\\Valve\\Steam\\Apps"), 0, KEY_ALL_ACCESS | KEY_WOW64_32KEY, &appkey) != 0) {
        return;
    }
    defer _ = RegCloseKey(appkey);

    if (RegOpenKeyExA(appkey, sgi, 0, KEY_ALL_ACCESS, &idkey) == 0) {
        _ = RegSetValueExW(idkey, L("GamingRepair"), 0, REG_DWORD, @ptrCast(&succeeded), @sizeOf(DWORD));
        _ = RegCloseKey(idkey);
    }
}

fn createSteamWindows(_: LPVOID) callconv(.winapi) DWORD {
    const wndclass = WNDCLASSEXW{
        .lpfnWndProc = DefWindowProcW,
        .lpszClassName = L("vguiPopupWindow"),
    };
    _ = RegisterClassExW(&wndclass);
    _ = CreateWindowExW(0, L("vguiPopupWindow"), L("Steam"), WS_POPUP, 40, 40, 400, 300, null, null, null, null);
    _ = CreateWindowExA(0, "static", "SteamVR Status", WS_POPUP, 0, 0, 0, 0, null, null, null, null);

    var msg: MSG = .{};
    while (GetMessageW(&msg, null, 0, 0) != 0) {
        _ = TranslateMessage(&msg);
        _ = DispatchMessageW(&msg);
    }
    return 0;
}

fn writeFileW(filename: [*:0]const WCHAR, data: []const u8) void {
    const file = CreateFileW(filename, GENERIC_WRITE, 0, null, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, null);
    if (file == INVALID_HANDLE_VALUE) {
        dbgOut("Could not open file for writing\n", .{});
        return;
    }
    defer _ = CloseHandle(file);
    var written: DWORD = 0;
    _ = WriteFile(file, data.ptr, @intCast(data.len), &written, null);
}

fn escapePathUnixToDos(allocator: std.mem.Allocator, path: [*:0]const u8) ?[]u8 {
    const dos = shochuGetDosFileName(path) orelse return null;
    defer _ = HeapFree(GetProcessHeap(), 0, @ptrCast(dos));

    const dos_slice = std.mem.span(dos);
    if (dos_slice.len == 0) return null;

    var escaped_w: std.ArrayList(WCHAR) = .empty;
    defer escaped_w.deinit(allocator);
    for (dos_slice) |ch| {
        escaped_w.append(allocator, ch) catch return null;
        if (ch == '\\') escaped_w.append(allocator, '\\') catch return null;
    }

    const utf8_len = WideCharToMultiByte(CP_UTF8, 0, escaped_w.items.ptr, @intCast(escaped_w.items.len), null, 0, null, null);
    if (utf8_len <= 0) return null;
    const out = allocator.alloc(u8, @intCast(utf8_len)) catch return null;
    _ = WideCharToMultiByte(CP_UTF8, 0, escaped_w.items.ptr, @intCast(escaped_w.items.len), out.ptr, utf8_len, null, null);
    return out;
}

fn setupVrRegistry() void {
    const InitFn = *const fn () callconv(.c) BOOL;
    const mod_name = if (@sizeOf(usize) == 8) L("vrclient_x64") else L("vrclient");
    const vrclient = LoadLibraryW(mod_name) orelse return;
    defer _ = FreeLibrary(vrclient);
    if (GetProcAddress(vrclient, "vrclient_init_registry")) |ptr| {
        const init_fn: InitFn = @ptrCast(@alignCast(ptr));
        _ = init_fn();
    }
}

fn consoleCtrlHandler(_: DWORD) callconv(.winapi) BOOL {
    return 1;
}

fn findQuoteW(slice: []const WCHAR, start: usize) ?usize {
    var pos = start;
    while (pos < slice.len) : (pos += 1) {
        if (slice[pos] == '"') {
            var odd = false;
            var back = pos;
            while (back > start and slice[back - 1] == '\\') {
                odd = !odd;
                back -= 1;
            }
            if (!odd) return pos;
        }
    }
    return null;
}

fn getEndOfExecutableNameW(slice: []const WCHAR) usize {
    var quoted = false;
    var i: usize = 0;
    while (i < slice.len and (slice[i] != ' ' or quoted)) : (i += 1) {
        if (slice[i] == '"') quoted = !quoted;
    }
    return i;
}

fn endsWithIgnoreCaseAsciiW(slice: []const WCHAR, suffix: []const u8) bool {
    if (slice.len < suffix.len) return false;
    const tail = slice[slice.len - suffix.len ..];
    for (tail, suffix) |wc, sc| {
        if (wc > 127) return false;
        if (std.ascii.toLower(@as(u8, @intCast(wc))) != std.ascii.toLower(sc)) return false;
    }
    return true;
}

fn shouldUseShellExecute(cmdline: []const WCHAR) bool {
    var end = getEndOfExecutableNameW(cmdline);
    if (end > 0 and cmdline[end - 1] == '"') end -= 1;
    return !endsWithIgnoreCaseAsciiW(cmdline[0..end], ".exe");
}

fn startsWithW(haystack: []const WCHAR, prefix: []const WCHAR) bool {
    return haystack.len >= prefix.len and std.mem.eql(WCHAR, haystack[0..prefix.len], prefix);
}

fn tryRecoverEaDesktopSymlink() bool {
    const h = CreateFileA("C:\\Program Files\\Electronic Arts\\EA Desktop\\EA Desktop", GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, null, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, null);
    if (h != INVALID_HANDLE_VALUE or GetLastError() != ERROR_FILE_NOT_FOUND) {
        if (h != INVALID_HANDLE_VALUE) _ = CloseHandle(h);
        return false;
    }

    var ff: WIN32_FIND_DATAA = .{};
    const fh = FindFirstFileA("C:\\Program Files\\Electronic Arts\\EA Desktop\\*.*", &ff);
    if (fh == INVALID_HANDLE_VALUE) return false;
    defer _ = FindClose(fh);

    while (true) {
        const name = std.mem.sliceTo(&ff.cFileName, 0);
        if ((ff.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) != 0 and
            !std.mem.eql(u8, name, ".") and !std.mem.eql(u8, name, ".."))
        {
            var path_buf: [512]u8 = undefined;
            if (std.fmt.bufPrintSentinel(&path_buf, "C:\\Program Files\\Electronic Arts\\EA Desktop\\{s}\\EA Desktop\\Link2EA.exe", .{name}, 0)) |link_exe| {
                const f = CreateFileA(link_exe.ptr, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, null, OPEN_EXISTING, 0, null);
                if (f != INVALID_HANDLE_VALUE) {
                    _ = CloseHandle(f);
                    var rel_buf: [300]u8 = undefined;
                    if (std.fmt.bufPrintSentinel(&rel_buf, "{s}\\EA Desktop", .{name}, 0)) |rel| {
                        if (CreateSymbolicLinkA(
                            "C:\\Program Files\\Electronic Arts\\EA Desktop\\EA Desktop",
                            rel.ptr,
                            SYMBOLIC_LINK_FLAG_DIRECTORY | SYMBOLIC_LINK_FLAG_ALLOW_UNPRIVILEGED_CREATE,
                        ) != 0) {
                            return true;
                        }
                    } else |_| {}
                }
            } else |_| {}
        }
        if (FindNextFileA(fh, &ff) == 0) break;
    }
    return false;
}

fn fixupCmdlinePaths(allocator: std.mem.Allocator, cmdline: [:0]WCHAR) ![:0]WCHAR {
    const marker = L("\\Source SDK Base");
    if (std.mem.indexOf(WCHAR, cmdline, marker) == null) return cmdline;
    if (cmdline.len == 0 or cmdline[0] != '"') return cmdline;

    var p: usize = 1;
    while (p < cmdline.len and cmdline[p] != '"') : (p += 1) {}
    if (p >= cmdline.len) return cmdline;
    p += 1;

    const argname = L("-game");
    while (p < cmdline.len) {
        while (p < cmdline.len and (cmdline[p] == ' ' or cmdline[p] == '\t')) : (p += 1) {}
        if (p + argname.len < cmdline.len and std.mem.eql(WCHAR, cmdline[p .. p + argname.len], argname) and
            (cmdline[p + argname.len] == ' ' or cmdline[p + argname.len] == '\t'))
        {
            p += argname.len;
            while (p < cmdline.len and (cmdline[p] == ' ' or cmdline[p] == '\t')) : (p += 1) {}
            if (p >= cmdline.len or cmdline[p] != '/') continue;

            var next = p + 1;
            while (next < cmdline.len and cmdline[next] != ' ' and cmdline[next] != '\t') : (next += 1) {}

            var unix_path = try allocator.allocSentinel(u8, next - p, 0);
            defer allocator.free(unix_path);
            for (0..(next - p)) |i| unix_path[i] = @truncate(cmdline[p + i]);

            if (shochuGetDosFileName(unix_path.ptr)) |dos_ptr| {
                defer _ = HeapFree(GetProcessHeap(), 0, @ptrCast(dos_ptr));
                const dos = std.mem.span(dos_ptr);
                var out: std.ArrayList(WCHAR) = .empty;
                try out.appendSlice(allocator, cmdline[0..p]);
                try out.appendSlice(allocator, dos);
                try out.appendSlice(allocator, cmdline[next..]);
                return try out.toOwnedSliceSentinel(allocator, 0);
            }
            p = next;
            continue;
        }
        while (p < cmdline.len and cmdline[p] != ' ' and cmdline[p] != '\t') : (p += 1) {}
    }
    return cmdline;
}

fn runProcess(allocator: std.mem.Allocator, should_await: *bool, game_process: bool) HANDLE {
    const raw_cmd = std.mem.span(GetCommandLineW());
    var pos: usize = 0;

    // Skip argv[0]
    if (raw_cmd.len > 0 and raw_cmd[0] == '"') {
        pos = (findQuoteW(raw_cmd, 1) orelse return INVALID_HANDLE_VALUE) + 1;
    } else {
        pos = std.mem.indexOfScalar(WCHAR, raw_cmd, ' ') orelse return INVALID_HANDLE_VALUE;
    }
    while (pos < raw_cmd.len and raw_cmd[pos] == ' ') : (pos += 1) {}
    if (pos >= raw_cmd.len) return INVALID_HANDLE_VALUE;

    var cmd_owned = allocator.dupeSentinel(WCHAR, raw_cmd[pos..], 0) catch return INVALID_HANDLE_VALUE;
    var flags: DWORD = CREATE_UNICODE_ENVIRONMENT;

    // Convert leading absolute Unix path to DOS path
    if (cmd_owned[0] == '/' or (cmd_owned.len > 1 and cmd_owned[0] == '"' and cmd_owned[1] == '/')) {
        var start: usize = 0;
        var end: usize = 0;
        var rem_start: usize = 0;
        var ok = true;

        if (cmd_owned[0] == '"') {
            start = 1;
            if (findQuoteW(cmd_owned, 1)) |q| {
                end = q;
                rem_start = q + 1;
            } else {
                ok = false;
            }
        } else {
            start = 0;
            end = std.mem.indexOfScalar(WCHAR, cmd_owned, ' ') orelse cmd_owned.len;
            rem_start = end;
        }

        if (ok) {
            const argv0_w = allocator.dupeSentinel(WCHAR, cmd_owned[start..end], 0) catch return INVALID_HANDLE_VALUE;
            const mb_len = WideCharToMultiByte(CP_UNIXCP, 0, argv0_w.ptr, -1, null, 0, null, null);
            if (mb_len > 0) {
                const scratch_a = allocator.alloc(u8, @intCast(mb_len)) catch return INVALID_HANDLE_VALUE;
                if (WideCharToMultiByte(CP_UNIXCP, 0, argv0_w.ptr, -1, scratch_a.ptr, mb_len, null, null) > 0) {
                    if (shochuGetDosFileName(@ptrCast(scratch_a.ptr))) |dos_ptr| {
                        _ = CoInitialize(null);
                        var sfi: SHFILEINFOW = .{};
                        const console = SHGetFileInfoW(dos_ptr, 0, &sfi, @sizeOf(SHFILEINFOW), SHGFI_EXETYPE);
                        if (console != 0 and ((console >> 16) & 0xFFFF) == 0) {
                            flags |= CREATE_NEW_CONSOLE;
                        }
                        const dos = std.mem.span(dos_ptr);
                        var rebuilt: std.ArrayList(WCHAR) = .empty;
                        rebuilt.append(allocator, '"') catch {};
                        rebuilt.appendSlice(allocator, dos) catch {};
                        rebuilt.append(allocator, '"') catch {};
                        rebuilt.appendSlice(allocator, cmd_owned[rem_start..]) catch {};
                        cmd_owned = rebuilt.toOwnedSliceSentinel(allocator, 0) catch cmd_owned;
                    }
                }
            }
        }
    }

    _ = SetConsoleCtrlHandler(consoleCtrlHandler, 1);

    const use_shell_execute = shouldUseShellExecute(cmd_owned);
    var link2ea = false;
    if (use_shell_execute and (startsWithW(cmd_owned, L("link2ea://")) or startsWithW(cmd_owned, L("steam2ea://")))) {
        link2ea = true;
        const desktop = GetThreadDesktop(GetCurrentThreadId());
        var timeout: DWORD = 3000;
        _ = SetUserObjectInformationA(desktop, 1000, &timeout, @sizeOf(DWORD));

        var eakey: HKEY = null;
        if (RegOpenKeyExW(HKEY_LOCAL_MACHINE, L("Software\\Electronic Arts\\EA Desktop"), 0, KEY_ALL_ACCESS, &eakey) == 0) {
            var is_unavail: DWORD = 0;
            var rtype: DWORD = 0;
            var rsize: DWORD = @sizeOf(DWORD);
            if (RegQueryValueExW(eakey, L("IsUnavailable"), null, &rtype, @ptrCast(&is_unavail), &rsize) == 0 and
                rtype == REG_DWORD and is_unavail != 0)
            {
                is_unavail = 0;
                _ = RegSetValueExW(eakey, L("IsUnavailable"), 0, REG_DWORD, @ptrCast(&is_unavail), @sizeOf(DWORD));
            }
            _ = RegCloseKey(eakey);
        }

        if (OpenSCManagerW(null, L("ServicesActive"), SERVICE_QUERY_STATUS)) |mgr| {
            defer _ = CloseServiceHandle(mgr);
            if (OpenServiceW(mgr, L("EABackgroundService"), SERVICE_QUERY_STATUS)) |svc| {
                defer _ = CloseServiceHandle(svc);
                var st: SERVICE_STATUS = .{};
                if (QueryServiceStatus(svc, &st) != 0 and
                    (st.dwCurrentState == SERVICE_STOP_PENDING or st.dwCurrentState == SERVICE_STOPPED))
                {
                    _ = DeleteFileW(L("C:\\ProgramData\\EA Desktop\\backgroundservice.ini"));
                }
            }
        }
    }

    const hide_window = envNonzero("PROTON_HIDE_PROCESS_WINDOW");
    should_await.* = !use_shell_execute;

    if (use_shell_execute) {
        const end_idx = getEndOfExecutableNameW(cmd_owned);
        var param: ?[*:0]const WCHAR = null;
        if (end_idx < cmd_owned.len) {
            cmd_owned[end_idx] = 0;
            param = @ptrCast(cmd_owned.ptr + end_idx + 1);
        }
        var retry_count: u32 = 0;
        while (true) {
            const ret: INT_PTR = @bitCast(@intFromPtr(ShellExecuteW(
                null,
                L("open"),
                cmd_owned.ptr,
                param,
                null,
                if (hide_window) SW_HIDE else SW_SHOWNORMAL,
            )));
            if (ret >= 32) break;
            if (game_process and ret == SE_ERR_FNF and link2ea) {
                if (!tryRecoverEaDesktopSymlink()) break;
                if (retry_count > 0) break;
                retry_count += 1;
                continue;
            }
            if (game_process and ret == SE_ERR_NOASSOC and link2ea) {
                _ = MsiConfigureProductExW(L("{C2622085-ABD2-49E5-8AB9-D3D6A642C091}"), 0, INSTALLSTATE_DEFAULT, L("REMOVE=ALL"));
                _ = RegDeleteTreeW(HKEY_LOCAL_MACHINE, L("Software\\Classes\\link2ea"));
                _ = RegDeleteTreeW(HKEY_LOCAL_MACHINE, L("Software\\Electronic Arts\\EA Desktop"));
                _ = RegDeleteTreeW(HKEY_LOCAL_MACHINE, L("Software\\Electronic Arts\\EA Core"));
            }
            break;
        }
        return INVALID_HANDLE_VALUE;
    } else {
        const final_cmd = fixupCmdlinePaths(allocator, cmd_owned) catch cmd_owned;
        var si: STARTUPINFOW = .{};
        if (hide_window) {
            si.dwFlags |= STARTF_USESHOWWINDOW;
            si.wShowWindow = SW_HIDE;
        }
        var pi: PROCESS_INFORMATION = .{};
        if (CreateProcessW(null, final_cmd.ptr, null, null, 0, flags, null, null, &si, &pi) == 0) {
            dbgOut("Failed to create process: err {d}\n", .{GetLastError()});
            return INVALID_HANDLE_VALUE;
        }
        _ = CloseHandle(pi.hThread);
        return pi.hProcess;
    }
}

fn steamCommandHandler(allocator: std.mem.Allocator, args: []const [:0]const u8) bool {
    const UnixSpawnFn = *const fn ([*:null]?[*:0]const u8, i32) callconv(.winapi) NTSTATUS;

    if (args.len > 1) {
        const a1 = args[1];
        const is_steam_url = a1.len >= 8 and std.ascii.eqlIgnoreCase(a1[0..8], "steam://");
        const is_flag = a1.len > 0 and a1[0] == '-';
        if (!is_steam_url and !is_flag) return false;
    }

    if (args.len > 2 and std.mem.eql(u8, args[1], "--")) {
        if (getenv("SteamGameId")) |sgi_ptr| {
            const sgi = std.mem.span(sgi_ptr);
            var b1: [64]u8 = undefined;
            var b2: [64]u8 = undefined;
            const s1 = std.fmt.bufPrint(&b1, "steam://launch/{s}", .{sgi}) catch "";
            const s2 = std.fmt.bufPrint(&b2, "steam://rungameid/{s}", .{sgi}) catch "";
            if (std.mem.eql(u8, args[2], s1) or std.mem.eql(u8, args[2], s2)) {
                if (OpenEventW(SYNCHRONIZE, 0, L("PROTON_STEAM_EXE_RESTART_APP"))) |ev| {
                    _ = SetEvent(ev);
                    _ = CloseHandle(ev);
                }
                return true;
            }
        }
    }

    const ntdll = GetModuleHandleW(L("ntdll")) orelse return false;
    const spawn_ptr = GetProcAddress(ntdll, "shochu_unix_spawnvp") orelse return false;
    const unix_spawnvp: UnixSpawnFn = @ptrCast(@alignCast(spawn_ptr));

    var unix_argv = allocator.allocSentinel(?[*:0]const u8, args.len, null) catch return false;
    for (1..args.len) |i| unix_argv[i] = args[i].ptr;

    const candidates = [_][*:0]const u8{ "steam-runtime-steam-remote", "steam" };
    for (candidates) |cand| {
        unix_argv[0] = cand;
        if (unix_spawnvp(unix_argv.ptr, 1) == STATUS_SUCCESS) break;
    }
    return true;
}

fn setupSteamFiles(allocator: std.mem.Allocator) void {
    if (CreateDirectoryW(L("C:\\Program Files (x86)\\Steam\\config"), null) == 0 and GetLastError() != ERROR_ALREADY_EXISTS) return;
    if (CreateDirectoryW(L("C:\\Program Files (x86)\\Steam\\steamapps"), null) == 0 and GetLastError() != ERROR_ALREADY_EXISTS) return;

    var buf: std.ArrayList(u8) = .empty;
    buf.appendSlice(allocator, "\"LibraryFolders\"\n{\n") catch return;
    var index: u32 = 0;

    if (getenv("STEAM_COMPAT_CLIENT_INSTALL_PATH")) |install_ptr| {
        if (escapePathUnixToDos(allocator, install_ptr)) |dos| {
            const entry = std.fmt.allocPrint(allocator, "\t\"{d}\"\n\t{{\n\t\t\"path\"\t\t\"{s}\"\n\t}}\n", .{ index, dos }) catch "";
            buf.appendSlice(allocator, entry) catch {};
            index += 1;
        }
    }

    if (getenv("STEAM_COMPAT_LIBRARY_PATHS")) |libs_ptr| {
        const libs = std.mem.span(libs_ptr);
        var it = std.mem.splitScalar(u8, libs, ':');
        while (it.next()) |raw_p| {
            if (raw_p.len == 0) continue;
            var end = raw_p.len;
            if (end > 0 and raw_p[end - 1] == '/') end -= 1;
            while (end > 0 and raw_p[end - 1] != '/') : (end -= 1) {}
            const sub_len = if (end > 0) end - 1 else 0;
            const path_z = allocator.dupeSentinel(u8, raw_p[0..sub_len], 0) catch continue;
            if (escapePathUnixToDos(allocator, path_z.ptr)) |dos| {
                const entry = std.fmt.allocPrint(allocator, "\t\"{d}\"\n\t{{\n\t\t\"path\"\t\t\"{s}\"\n\t}}\n", .{ index, dos }) catch "";
                buf.appendSlice(allocator, entry) catch {};
                index += 1;
            }
        }
    }

    buf.appendSlice(allocator, "}\n") catch return;
    writeFileW(L("C:\\Program Files (x86)\\Steam\\steamapps\\libraryfolders.vdf"), buf.items);
}

fn findAckEvent() HANDLE {
    const NtOpenDirFn = *const fn (*HANDLE, DWORD, *OBJECT_ATTRIBUTES) callconv(.winapi) NTSTATUS;
    const NtQueryDirFn = *const fn (HANDLE, LPVOID, ULONG, u8, u8, *ULONG, ?*ULONG) callconv(.winapi) NTSTATUS;

    const ntdll = GetModuleHandleW(L("ntdll")) orelse return null;
    const open_dir: NtOpenDirFn = @ptrCast(@alignCast(GetProcAddress(ntdll, "NtOpenDirectoryObject") orelse return null));
    const query_dir: NtQueryDirFn = @ptrCast(@alignCast(GetProcAddress(ntdll, "NtQueryDirectoryObject") orelse return null));

    const name_lit = L("\\BaseNamedObjects\\Session\\1");
    var name_buf: [64]WCHAR = undefined;
    @memcpy(name_buf[0..name_lit.len], name_lit);
    var ustr = UNICODE_STRING{
        .Length = @intCast(name_lit.len * @sizeOf(WCHAR)),
        .MaximumLength = @intCast((name_lit.len + 1) * @sizeOf(WCHAR)),
        .Buffer = &name_buf,
    };
    var attr = OBJECT_ATTRIBUTES{ .ObjectName = &ustr };
    var dir: HANDLE = null;
    if (open_dir(&dir, DIRECTORY_QUERY, &attr) != STATUS_SUCCESS) return null;
    defer _ = CloseHandle(dir);

    var buffer: [1024]u8 align(8) = undefined;
    const di: *DIRECTORY_BASIC_INFORMATION = @ptrCast(&buffer);
    var context: ULONG = 0;
    var size: ULONG = 0;
    const ack_prefix = L("STEAM_START_ACK_EVENT");

    var first: u8 = 1;
    while (query_dir(dir, &buffer, buffer.len, 1, first, &context, &size) == STATUS_SUCCESS) {
        first = 0;
        if (di.ObjectName.Buffer) |b| {
            const len_chars = di.ObjectName.Length / @sizeOf(WCHAR);
            if (len_chars >= ack_prefix.len and std.mem.eql(WCHAR, b[0..ack_prefix.len], ack_prefix)) {
                var ev_name: [256]WCHAR = @splat(0);
                const copy_len = @min(len_chars, ev_name.len - 1);
                @memcpy(ev_name[0..copy_len], b[0..copy_len]);
                return OpenEventW(SYNCHRONIZE | EVENT_MODIFY_STATE, 0, @ptrCast(&ev_name));
            }
        }
    }
    return null;
}

fn steamDrmThread(arg: LPVOID) callconv(.winapi) DWORD {
    const consume = CreateSemaphoreW(null, 0, 512, L("STEAM_DIPC_CONSUME")) orelse return std.math.maxInt(DWORD);
    // Preserve historical Steam DRM typo "SREAM_DIPC_PRODUCE"
    const produce = CreateSemaphoreW(null, 1, 512, L("SREAM_DIPC_PRODUCE")) orelse {
        _ = CloseHandle(consume);
        return std.math.maxInt(DWORD);
    };
    _ = GetProcessId(arg);

    var start_ack: HANDLE = null;
    var prev: LONG = 0;
    while (WaitForSingleObject(consume, INFINITE) == WAIT_OBJECT_0) {
        if (start_ack == null) start_ack = findAckEvent();
        if (start_ack) |ack| _ = SetEvent(ack);
        _ = ReleaseSemaphore(produce, 1, &prev);
    }
    return 0;
}

fn isPtraced() bool {
    const NtQueryInfoFn = *const fn (HANDLE, ULONG, LPVOID, ULONG, ?*ULONG) callconv(.winapi) NTSTATUS;
    const ntdll = GetModuleHandleW(L("ntdll")) orelse return false;
    const query_info: NtQueryInfoFn = @ptrCast(@alignCast(GetProcAddress(ntdll, "NtQueryInformationProcess") orelse return false));
    var pid: i32 = 0;
    var len: ULONG = 0;
    if (query_info(GetCurrentProcess(), 1100, &pid, @sizeOf(i32), &len) != STATUS_SUCCESS) return false;
    return pid != 0;
}

fn setShochuSystemProcess(wait_handle: *HANDLE) void {
    const NtSetInfoFn = *const fn (HANDLE, ULONG, LPVOID, ULONG) callconv(.winapi) NTSTATUS;
    const ntdll = GetModuleHandleW(L("ntdll")) orelse return;
    const set_info: NtSetInfoFn = @ptrCast(@alignCast(GetProcAddress(ntdll, "NtSetInformationProcess") orelse return));
    _ = set_info(GetCurrentProcess(), 1000, @ptrCast(wait_handle), @sizeOf(HANDLE));
}

pub fn main(init: std.process.Init) !u8 {
    const allocator = init.arena.allocator();
    const args = try init.minimal.args.toSlice(allocator);

    if (steamCommandHandler(allocator, args)) return 0;

    var wait_handle: HANDLE = INVALID_HANDLE_VALUE;
    var event: HANDLE = INVALID_HANDLE_VALUE;
    var event2: HANDLE = INVALID_HANDLE_VALUE;
    var child: HANDLE = INVALID_HANDLE_VALUE;
    var game_process = false;

    if (getenv("SteamGameId")) |sgi| {
        event = CreateEventW(null, 0, 0, L("Steam3Master_SharedMemLock"));
        event2 = CreateEventW(null, 0, 0, L("Global\\Valve_SteamIPC_Class"));
        _ = GetDesktopWindow();
        _ = CreateThread(null, 0, createSteamWindows, null, 0, null);

        setActiveProcessPid();
        setGamingRepairSucceeded(sgi);

        _ = SetEnvironmentVariableW(L("SteamPath"), L("C:\\Program Files (x86)\\Steam"));
        var mod_path: [260]WCHAR = @splat(0);
        const mod_len = GetModuleFileNameW(null, &mod_path, mod_path.len);
        for (0..mod_len) |i| {
            if (mod_path[i] == '\\') mod_path[i] = '/';
        }
        _ = SetEnvironmentVariableW(L("ValvePlatformMutex"), @ptrCast(&mod_path));

        setupSteamFiles(allocator);

        if (envNonzero("PROTON_WAIT_ATTACH")) {
            while (IsDebuggerPresent() == 0 and !isPtraced()) {
                Sleep(100);
            }
        }
        game_process = true;
    }

    if (args.len > 1) {
        var should_await = false;
        if (game_process) setupVrRegistry();
        child = runProcess(allocator, &should_await, game_process);
        if (should_await) {
            if (child == INVALID_HANDLE_VALUE) return 1;
            wait_handle = child;
        }
        if (game_process) {
            _ = CreateThread(null, 0, steamDrmThread, child, 0, null);
        }
    }

    if (game_process) {
        setShochuSystemProcess(&wait_handle);
    }

    if (wait_handle != INVALID_HANDLE_VALUE) {
        var waits = [2]HANDLE{ wait_handle, null };
        var wait_count: DWORD = 1;
        if (game_process) {
            waits[1] = CreateEventW(null, 0, 0, L("PROTON_STEAM_EXE_RESTART_APP"));
            if (waits[1] != null) wait_count = 2;
        }
        _ = FreeConsole();
        while (true) {
            const ret = WaitForMultipleObjects(wait_count, &waits, 0, INFINITE);
            if (ret == WAIT_OBJECT_0) break;
            if (ret != WAIT_OBJECT_0 + 1) break;

            if (child != INVALID_HANDLE_VALUE) {
                if (WaitForSingleObject(child, 0) == WAIT_TIMEOUT) continue;
                _ = CloseHandle(child);
            }
            var should_await = false;
            child = runProcess(allocator, &should_await, game_process);
        }
        if (waits[1] != null) _ = CloseHandle(waits[1]);
    }

    if (event != INVALID_HANDLE_VALUE) _ = CloseHandle(event);
    if (event2 != INVALID_HANDLE_VALUE) _ = CloseHandle(event2);

    var rc: DWORD = 0;
    if (child != INVALID_HANDLE_VALUE) {
        _ = GetExitCodeProcess(child, &rc);
        _ = CloseHandle(child);
    }
    return @truncate(rc);
}

test "steam_helper command-line helpers" {
    try std.testing.expect(!shouldUseShellExecute(L("\"C:\\game\\foo.exe\" -arg")));
    try std.testing.expect(!shouldUseShellExecute(L("C:\\game\\FOO.EXE")));
    try std.testing.expect(shouldUseShellExecute(L("link2ea://launchgame/123")));
    try std.testing.expect(shouldUseShellExecute(L("https://example.com")));
}
