//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host tool behind the `host-select-affected` and `host-list` steps: writes one
//! file to stdout, so the steps need neither `cat` nor any other shell utility
//! (native Windows has none on PATH).

const std = @import("std");

pub fn main(init: std.process.Init) !u8 {
    const io = init.io;
    const alloc = init.arena.allocator();
    const argv = try init.minimal.args.toSlice(alloc);
    if (argv.len != 2) {
        var err_buf: [256]u8 = undefined;
        var err = std.Io.File.stderr().writer(io, &err_buf);
        try err.interface.writeAll("usage: host_print_file <file>\n");
        try err.interface.flush();
        return 2;
    }
    const bytes = try std.Io.Dir.cwd().readFileAlloc(io, argv[1], alloc, .limited(64 * 1024 * 1024));
    var out_buf: [4096]u8 = undefined;
    var out = std.Io.File.stdout().writer(io, &out_buf);
    try out.interface.writeAll(bytes);
    try out.interface.flush();
    return 0;
}
