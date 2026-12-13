//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const checks = @import("root.zig");

pub fn main(init: std.process.Init) !u8 {
    const io = init.io;
    const alloc = init.arena.allocator();
    const argv = try init.minimal.args.toSlice(alloc);

    var stdout_buf: [2048]u8 = undefined;
    var stderr_buf: [2048]u8 = undefined;
    var stdout = std.Io.File.stdout().writer(io, &stdout_buf);
    var stderr = std.Io.File.stderr().writer(io, &stderr_buf);

    var cwd = try std.Io.Dir.cwd().openDir(io, ".", .{ .iterate = true });
    defer cwd.close(io);
    const cmd = if (argv.len >= 2) argv[1] else "all";
    var rc: u8 = 0;

    if (std.mem.eql(u8, cmd, "all")) {
        rc = @max(rc, try checks.file_size.runRepo(alloc, io, cwd, &stdout.interface, &stderr.interface));
        rc = @max(rc, try checks.freestanding.runRepo(alloc, io, cwd, &stdout.interface, &stderr.interface));
        rc = @max(rc, try checks.cmake_paths.runRepo(alloc, io, cwd, &stdout.interface, &stderr.interface));
        rc = @max(rc, try checks.tool_versions.runRepo(alloc, io, cwd, &stdout.interface, &stderr.interface));
    } else if (std.mem.eql(u8, cmd, "file-size")) {
        rc = try checks.file_size.runRepo(alloc, io, cwd, &stdout.interface, &stderr.interface);
    } else if (std.mem.eql(u8, cmd, "freestanding")) {
        rc = try checks.freestanding.runRepo(alloc, io, cwd, &stdout.interface, &stderr.interface);
    } else if (std.mem.eql(u8, cmd, "cmake-paths")) {
        rc = try checks.cmake_paths.runRepo(alloc, io, cwd, &stdout.interface, &stderr.interface);
    } else if (std.mem.eql(u8, cmd, "tool-versions")) {
        rc = try checks.tool_versions.runRepo(alloc, io, cwd, &stdout.interface, &stderr.interface);
    } else if (std.mem.eql(u8, cmd, "sg-offsets")) {
        if (argv.len < 3) {
            try stderr.interface.print("usage: ra8_build_checks sg-offsets <elf>\n", .{});
            rc = 2;
        } else {
            const elf_bytes = try cwd.readFileAlloc(io, argv[2], alloc, .limited(32 * 1024 * 1024));
            var syms = try checks.elf_sg.readElf32DefinedSymbols(alloc, elf_bytes);
            defer syms.deinit();
            rc = try checks.elf_sg.checkSymbols(alloc, &syms, &stderr.interface);
            if (rc == 0) try stdout.interface.print("sg-offsets: {s} OK\n", .{argv[2]});
        }
    } else {
        try stderr.interface.print("unknown subcommand: {s}\n", .{cmd});
        rc = 2;
    }

    try stdout.interface.flush();
    try stderr.interface.flush();
    return rc;
}
