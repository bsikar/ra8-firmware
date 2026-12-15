//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const graph = @import("build_graph");

const host = graph.netxduo_host;

test "the netxduo_host first-party source sets use tx_compat_posix and ra8_zig_tcpip" {
    try std.testing.expectEqual(@as(usize, 0), host.vendored_dirs.len);
    try std.testing.expectEqual(@as(usize, 3), host.first_party_sources.len);
    try std.testing.expect(std.mem.endsWith(u8, host.first_party_sources[0], "ra8_ipif.zig"));
    try std.testing.expect(std.mem.endsWith(u8, host.first_party_sources[1], "netx_ipif_harness.zig"));
    try std.testing.expect(std.mem.endsWith(u8, host.first_party_sources[2], "tx_compat_posix.zig"));
    try std.testing.expectEqualStrings("libs/ra8_zig_rtos/inc", host.include_paths[0]);
    try std.testing.expectEqual(@as(usize, 3), host.include_paths.len);
}
