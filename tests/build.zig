//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `tests/` entry point for the host unit tests, fuzz smoke runs, and benchmarks.
//!
//! The graph itself lives in `zig_host/graph.zig` and is wired into the root
//! build, which resolves every in-tree package through its Workspace registry.
//! This file only forwards each step (and the `-D` options it understands) to
//! the matching `host-*` step of the root build, so `cd tests && zig build test`
//! keeps working. Run `zig build host-tests` from the repository root to skip
//! the extra process; `--fuzz` and `-j` apply to that root invocation only.
//!
//! Usage from `tests/`:
//!   zig build test -Dsuite=core
//!   zig build test -Dsuite=security -Dfilter=psa
//!   zig build test -Dsuite=all -Dshard=1/4
//!   zig build test -Dchanged=libs/core/fw_box/src/box.zig
//!   zig build fuzz | bench | unit-tests | list | build-only | check-core-hal
//!   zig build select-affected -Dchanged=libs/core/fw_box/src/box.zig

const std = @import("std");

const Forward = struct {
    step: []const u8,
    root_step: []const u8,
    description: []const u8,
};

const forwards = [_]Forward{
    .{ .step = "test", .root_step = "host-tests", .description = "Build and run selected host unit tests" },
    .{ .step = "build-only", .root_step = "host-build-only", .description = "Compile selected host unit tests without running them" },
    .{ .step = "fuzz", .root_step = "host-fuzz", .description = "Build and smoke-run the fuzz harnesses against corpus fixtures" },
    .{ .step = "bench", .root_step = "host-bench", .description = "Build and run host microbenchmarks" },
    .{ .step = "unit-tests", .root_step = "host-unit-tests", .description = "Run Zig unit tests for sharding and affected-target selection" },
    .{ .step = "select-affected", .root_step = "host-select-affected", .description = "Print JSON affected-test selection plan for -Dchanged=..." },
    .{ .step = "list", .root_step = "host-list", .description = "Print selected host unit test names" },
    .{ .step = "mocks-support", .root_step = "host-mocks-support", .description = "Build and install Zig mock/support archives and fake_mmap objects" },
    .{ .step = "check-core-hal", .root_step = "host-check-core-hal", .description = "Build ra8_fake_mmap.o and all migrated Zig archives" },
    .{ .step = "epub-probe", .root_step = "epub-probe", .description = "Build the host EPUB probe diagnostic tool" },
};

pub fn build(b: *std.Build) void {
    const suite = b.option([]const u8, "suite", "Host test suite selector (see `zig build --help` at the repository root)");
    const filter = b.option([]const u8, "filter", "Only build and run host tests whose name contains this substring");
    const shard = b.option([]const u8, "shard", "Deterministic 1-based shard selector <k>/<n> (e.g. 1/4)");
    const changed = b.option([]const u8, "changed", "Comma-separated repo-relative changed file paths for affected-test selection");
    const zig_optimize = b.option(std.lang.Optimize, "zig-optimize", "Optimization mode for in-tree Zig packages linked into host tests");
    const host_optimize = b.option(std.lang.Optimize, "host-optimize", "Optimization mode for host test executables");

    for (forwards) |forward| {
        const run = b.addSystemCommand(&.{ b.graph.zig_exe, "build", forward.root_step });
        run.setCwd(b.path(".."));
        inline for (.{
            .{ "suite", suite },
            .{ "filter", filter },
            .{ "shard", shard },
            .{ "changed", changed },
        }) |option| {
            if (option[1]) |value| run.addArg(b.fmt("-D{s}={s}", .{ option[0], value }));
        }
        if (zig_optimize) |mode| run.addArg(b.fmt("-Dzig-optimize={s}", .{@tagName(mode)}));
        if (host_optimize) |mode| run.addArg(b.fmt("-Dhost-optimize={s}", .{@tagName(mode)}));
        b.step(forward.step, forward.description).dependOn(&run.step);
    }
}
