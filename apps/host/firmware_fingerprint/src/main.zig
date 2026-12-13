//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure Zig CLI entry point for firmware_fingerprint.

const std = @import("std");
const lib = @import("firmware_fingerprint");

const HostFileReader = struct {
    allocator: std.mem.Allocator,
    io: std.Io,

    pub fn readFile(self: HostFileReader, path: []const u8) anyerror![]const u8 {
        const file = try std.Io.Dir.cwd().openFile(self.io, path, .{});
        defer file.close(self.io);
        var buf: [4096]u8 = undefined;
        var reader = file.reader(self.io, &buf);
        return reader.interface.allocRemaining(self.allocator, .unlimited) catch |err| switch (err) {
            error.ReadFailed => reader.err orelse error.ReadFailed,
            else => |other| other,
        };
    }
};

pub fn main(init: std.process.Init) u8 {
    const arena = init.arena.allocator();
    const sentinel_args = init.minimal.args.toSlice(arena) catch {
        std.debug.print("firmware_fingerprint: cannot read arguments\n", .{});
        return 2;
    };
    const arg_count = if (sentinel_args.len > 1) sentinel_args.len - 1 else 0;
    const args = arena.alloc([]const u8, arg_count) catch {
        std.debug.print("firmware_fingerprint: out of memory\n", .{});
        return 2;
    };
    for (args, sentinel_args[1..]) |*dst, src| dst.* = src;

    var stdout_buf: [256]u8 = undefined;
    var stderr_buf: [256]u8 = undefined;
    var stdout = std.Io.File.stdout().writer(init.io, &stdout_buf);
    var stderr = std.Io.File.stderr().writer(init.io, &stderr_buf);

    const status = lib.run(
        args,
        HostFileReader{ .allocator = arena, .io = init.io },
        &stdout.interface,
        &stderr.interface,
    );
    stderr.interface.flush() catch {};
    return status;
}
