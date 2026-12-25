//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Root graph bridge to the host test graph (`zig build host-tests`): wires
//! `tests/zig_host/graph.zig` into the root build in-process, forwarding the
//! optional `-Dshard=<k>/<n>` and `-Dchanged=<paths>` selection (RA8FW-1487).

const std = @import("std");
const graph = @import("../tests/zig_host/graph.zig");
pub const shard = @import("../tests/zig_host/shard.zig");
pub const affected = @import("../tests/zig_host/affected.zig");

pub const step_description = graph.step_description;

pub fn add(
    b: *std.Build,
    host_tests_step: *std.Build.Step,
    shard_filter: ?[]const u8,
    changed_filter: ?[]const u8,
) void {
    graph.add(b, host_tests_step, shard_filter, changed_filter);
}
