// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes

const std = @import("std");
const common = @import("common");
const steampipe = common.steampipe;

extern "c" fn fprintf(stream: *anyopaque, fmt: [*:0]const u8, ...) c_int;
extern "c" var stderr: *anyopaque;

fn printUsage(prog: []const u8) void {
    var buf: [512]u8 = undefined;
    const msg = std.fmt.bufPrintSentinel(&buf,
        \\Usage:
        \\    {s} process <path to directory to process> [manifest output file]
        \\        Process the given path and output the manifest file to the given path, or <path/{s}> if unspecified.
        \\
        \\    {s} restore <path to directory to process> [manifest file]
        \\        Restore the given path using the manifest file, or <path/{s}> if unspecified.
        \\
    , .{ prog, steampipe.DEFAULT_MANIFEST_NAME, prog, steampipe.DEFAULT_MANIFEST_NAME }, 0) catch return;
    _ = fprintf(stderr, "%s", msg.ptr);
}

pub fn main(init: std.process.Init) !u8 {
    const allocator = init.arena.allocator();
    const args = try init.minimal.args.toSlice(allocator);

    if (args.len < 3 or args.len > 4) {
        printUsage(if (args.len > 0) args[0] else "steampipe_fixups");
        return 1;
    }

    const verb = args[1];
    const path = args[2];
    const manifest = if (args.len >= 4)
        args[3]
    else
        try std.fs.path.join(allocator, &.{ path, steampipe.DEFAULT_MANIFEST_NAME });

    if (std.mem.eql(u8, verb, "process")) {
        return try steampipe.doProcess(allocator, path, manifest);
    }
    if (std.mem.eql(u8, verb, "restore")) {
        return try steampipe.doRestore(allocator, path, manifest);
    }

    printUsage(args[0]);
    return 1;
}
