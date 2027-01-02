//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const graph = @import("build_graph");

const host = graph.tcpip_host;

test "the tcpip_host first-party source sets use posix_runtime and ra8_tcpip" {
    try std.testing.expectEqual(@as(usize, 3), host.first_party_sources.len);
    try std.testing.expect(std.mem.endsWith(u8, host.first_party_sources[0], "ra8_ipif.zig"));
    try std.testing.expect(std.mem.endsWith(u8, host.first_party_sources[1], "tcpip_ipif_harness.zig"));
    try std.testing.expect(std.mem.endsWith(u8, host.first_party_sources[2], "posix_runtime.zig"));
}
