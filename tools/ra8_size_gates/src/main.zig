//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const gates = @import("root.zig");

pub fn main(init: std.process.Init) !u8 {
    const io = init.io;
    const alloc = init.arena.allocator();
    const argv = try init.minimal.args.toSlice(alloc);

    var stdout_buf: [4096]u8 = undefined;
    var stderr_buf: [2048]u8 = undefined;
    var stdout = std.Io.File.stdout().writer(io, &stdout_buf);
    var stderr = std.Io.File.stderr().writer(io, &stderr_buf);

    var root = try std.Io.Dir.cwd().openDir(io, ".", .{ .iterate = true });
    defer root.close(io);

    const cmd = if (argv.len >= 2) argv[1] else "stack-usage";
    var allow_empty = false;
    var strict = true;
    var min_funcs = gates.stack_usage.default_min_functions;
    for (argv[1..]) |arg| {
        if (std.mem.eql(u8, arg, "--allow-empty")) allow_empty = true;
        if (std.mem.eql(u8, arg, "--warn-only")) strict = false;
        if (std.mem.eql(u8, arg, "--floor-1")) min_funcs = 1;
    }

    var rc: u8 = 0;
    if (std.mem.eql(u8, cmd, "stack-usage")) {
        rc = try gates.stack_usage.runRepo(alloc, io, root, strict, allow_empty, min_funcs, &stdout.interface, &stderr.interface);
    } else if (std.mem.eql(u8, cmd, "app-sizes")) {
        rc = try gates.app_sizes.runRepo(alloc, io, root, allow_empty, &stdout.interface, &stderr.interface);
    } else {
        try stderr.interface.print("usage: ra8_size_gates <stack-usage|app-sizes> [--allow-empty] [--warn-only]\n", .{});
        rc = 2;
    }

    try stdout.interface.flush();
    try stderr.interface.flush();
    return rc;
}
