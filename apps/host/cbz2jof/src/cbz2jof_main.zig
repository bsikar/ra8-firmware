//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Process entry for the pure-Zig `cbz2jof` CLI.

const std = @import("std");
const cbz2jof = @import("cbz2jof.zig");

pub fn main(init: std.process.Init) !u8 {
    const arena = init.arena.allocator();
    const sentinel_args = try init.minimal.args.toSlice(arena);
    const args = try arena.alloc([]const u8, if (sentinel_args.len > 0) sentinel_args.len - 1 else 0);
    for (args, 0..) |*dst, idx| {
        dst.* = sentinel_args[idx + 1];
    }

    const self_exe = std.process.executablePathAlloc(init.io, arena) catch
        if (sentinel_args.len > 0) sentinel_args[0] else "cbz2jof";

    const env_worker = init.environ_map.get(cbz2jof.worker_env);
    const tmp_dir = init.environ_map.get("TMPDIR") orelse
        init.environ_map.get("TEMP") orelse
        init.environ_map.get("TMP") orelse
        "/tmp";

    var stderr_buf: [1024]u8 = undefined;
    var stderr = std.Io.File.stderr().writer(init.io, &stderr_buf);
    const rc = cbz2jof.run(
        init.gpa,
        init.io,
        args,
        env_worker,
        self_exe,
        cbz2jof.productionCommandRunner(),
        tmp_dir,
        &stderr.interface,
    );
    stderr.interface.flush() catch {};
    return rc;
}
