// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes

const std = @import("std");

const O_RDWR: c_int = 2;
const O_CREAT: c_int = 0o100;
const O_TRUNC: c_int = 0o1000;
const LOCK_EX: c_int = 2;
const LOCK_NB: c_int = 4;
const LOCK_UN: c_int = 8;

extern "c" fn open(pathname: [*:0]const u8, flags: c_int, ...) c_int;
extern "c" fn flock(fd: c_int, operation: c_int) c_int;
extern "c" fn close(fd: c_int) c_int;
extern "c" fn usleep(usec: u32) c_int;

/// POSIX advisory file lock matching Proton's filelock.FileLock behavior.
/// Does not unlink the lock file on release to avoid flock race conditions.
pub const FileLock = struct {
    path_z: [:0]u8,
    allocator: std.mem.Allocator,
    fd: ?c_int = null,
    lock_count: usize = 0,

    pub fn init(allocator: std.mem.Allocator, path: []const u8) !FileLock {
        return .{
            .path_z = try allocator.dupeSentinel(u8, path, 0),
            .allocator = allocator,
        };
    }

    pub fn deinit(self: *FileLock) void {
        self.releaseForce();
        self.allocator.free(self.path_z);
    }

    pub fn acquire(self: *FileLock) !void {
        if (self.fd != null) {
            self.lock_count += 1;
            return;
        }
        while (true) {
            const fd = open(self.path_z.ptr, O_RDWR | O_CREAT | O_TRUNC, @as(c_uint, 0o644));
            if (fd < 0) return error.LockOpenFailed;
            if (flock(fd, LOCK_EX | LOCK_NB) == 0) {
                self.fd = fd;
                self.lock_count = 1;
                return;
            }
            _ = close(fd);
            _ = usleep(50_000); // 50ms poll interval
        }
    }

    pub fn release(self: *FileLock) void {
        if (self.fd == null) return;
        if (self.lock_count > 1) {
            self.lock_count -= 1;
            return;
        }
        self.releaseForce();
    }

    pub fn releaseForce(self: *FileLock) void {
        if (self.fd) |fd| {
            _ = flock(fd, LOCK_UN);
            _ = close(fd);
            self.fd = null;
            self.lock_count = 0;
        }
    }
};

test "FileLock acquire, re-enter, and release" {
    const allocator = std.testing.allocator;
    const lock_path = "/tmp/pisco-test-filelock.lock";
    var lock = try FileLock.init(allocator, lock_path);
    defer lock.deinit();

    try lock.acquire();
    try std.testing.expect(lock.fd != null);
    try std.testing.expectEqual(@as(usize, 1), lock.lock_count);

    // Re-entrant acquire
    try lock.acquire();
    try std.testing.expectEqual(@as(usize, 2), lock.lock_count);

    lock.release();
    try std.testing.expect(lock.fd != null);
    try std.testing.expectEqual(@as(usize, 1), lock.lock_count);

    lock.release();
    try std.testing.expect(lock.fd == null);
    try std.testing.expectEqual(@as(usize, 0), lock.lock_count);
}
