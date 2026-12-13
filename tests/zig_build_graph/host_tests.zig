//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Root graph bridge to `tests/build.zig` (`zig build host-tests`), forwarding
//! optional `-Dshard=<k>/<n>` and `-Dchanged=<paths>` selection (RA8FW-1487).

const std = @import("std");
pub const shard = @import("../zig_host/shard.zig");
pub const affected = @import("../zig_host/affected.zig");

pub const step_description = "Run the full host C/C++/fuzz test suite via tests/build.zig";

pub const ShardSelector = struct {
    active: bool = false,
    index_zero: usize = 0,
    total: usize = 1,

    pub fn init(raw: ?[]const u8) ShardSelector {
        const spec_str = raw orelse return .{};
        const spec = shard.parseShardSpec(spec_str) catch std.debug.panic("ra8: invalid -Dshard={s}", .{spec_str});
        return .{ .active = true, .index_zero = spec.index - 1, .total = spec.total };
    }

    pub fn includes(self: ShardSelector, pos: usize) bool {
        return !self.active or (pos % self.total) == self.index_zero;
    }
};

pub fn add(
    b: *std.Build,
    host_tests_step: *std.Build.Step,
    shard_filter: ?[]const u8,
    changed_filter: ?[]const u8,
) void {
    var argv: std.ArrayList([]const u8) = .empty;
    argv.appendSlice(b.allocator, &.{ b.graph.zig_exe, "build", "test" }) catch @panic("OOM");
    if (shard_filter) |s| {
        argv.append(b.allocator, b.fmt("-Dshard={s}", .{s})) catch @panic("OOM");
    }
    if (changed_filter) |c| {
        argv.append(b.allocator, b.fmt("-Dchanged={s}", .{c})) catch @panic("OOM");
    }
    const cmd = b.addSystemCommand(argv.items);
    cmd.setName("host-tests");
    cmd.setCwd(b.path("tests"));
    host_tests_step.dependOn(&cmd.step);
}
