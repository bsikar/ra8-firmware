//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build-graph regression tests guaranteeing that every library package
//! registered under `libs/` in `build/workspace/` is covered by both
//! `build/zig_lib_tests.zig` (`zig build test`) and
//! `build/freestanding_lib_checks.zig` (`zig build freestanding-libs`).

const std = @import("std");
const graph = @import("build_graph");
const ws = graph.workspace;
const zig_lib_tests = graph.zig_lib_tests;
const freestanding_lib_checks = graph.freestanding_lib_checks;

fn isWorkspaceLib(root: []const u8) bool {
    return std.mem.startsWith(u8, root, "libs/");
}

test "every libs/* workspace package is covered by zig_lib_tests" {
    var lib_count: usize = 0;
    for (ws.package_meta) |spec| {
        if (!isWorkspaceLib(spec.root)) continue;
        lib_count += 1;
        if (!zig_lib_tests.isCovered(spec.name)) {
            std.debug.print("workspace lib '{s}' ({s}) missing from build/zig_lib_tests.zig\n", .{ spec.name, spec.root });
            return error.UncoveredWorkspaceLibrary;
        }
    }
    try std.testing.expect(lib_count >= 80);
}

test "every libs/* workspace package is covered by freestanding_lib_checks" {
    var lib_count: usize = 0;
    for (ws.package_meta) |spec| {
        if (!isWorkspaceLib(spec.root)) continue;
        lib_count += 1;
        if (!freestanding_lib_checks.isCovered(spec.name)) {
            std.debug.print("workspace lib '{s}' ({s}) missing from build/freestanding_lib_checks.zig\n", .{ spec.name, spec.root });
            return error.UncoveredFreestandingLibrary;
        }
    }
    try std.testing.expect(lib_count >= 80);
}

test "freestanding_lib_checks has no duplicate packages and every entry is registered" {
    var seen = std.StringHashMap(void).init(std.testing.allocator);
    defer seen.deinit();
    for (freestanding_lib_checks.checks) |spec| {
        const gop = try seen.getOrPut(spec.pkg);
        try std.testing.expect(!gop.found_existing);
        var found = false;
        for (ws.package_meta) |ws_spec| {
            if (std.mem.eql(u8, ws_spec.name, spec.pkg)) {
                found = true;
                break;
            }
        }
        try std.testing.expect(found);
    }
}
