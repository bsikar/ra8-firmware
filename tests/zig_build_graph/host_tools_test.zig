//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Structural invariants for the host app and developer tool registry (RA8FW-1489).

const std = @import("std");
const graph = @import("build_graph");
const host_tools = graph.host_tools;

test "host_tools registry covers apps/host and tools without duplicate names or dirs" {
    try std.testing.expect(host_tools.targets.len >= 26);

    var seen_apps_host: usize = 0;
    var seen_tools: usize = 0;
    for (host_tools.targets, 0..) |entry, i| {
        try std.testing.expect(entry.name.len > 0);
        if (std.mem.startsWith(u8, entry.dir, "apps/host/")) {
            seen_apps_host += 1;
        } else if (std.mem.startsWith(u8, entry.dir, "tools/")) {
            seen_tools += 1;
        } else {
            return error.UnexpectedToolRoot;
        }
        for (host_tools.targets[i + 1 ..]) |other| {
            try std.testing.expect(!std.mem.eql(u8, entry.name, other.name));
            try std.testing.expect(!std.mem.eql(u8, entry.dir, other.dir));
        }
    }
    try std.testing.expect(seen_apps_host >= 8);
    try std.testing.expect(seen_tools >= 18);
}
