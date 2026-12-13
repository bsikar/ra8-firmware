//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Process entry for the cbz2jof Zig page worker (`jof-worker`).

const std = @import("std");
const jof_worker = @import("jof_worker.zig");

pub fn main(init: std.process.Init) !u8 {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len != 3) return @intFromEnum(jof_worker.Result.usage);
    const rc = jof_worker.convert(init.gpa, init.io, args[1], args[2]);
    return @intFromEnum(rc);
}
