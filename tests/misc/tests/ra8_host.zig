// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_host`.

const std = @import("std");
const err = @import("fw_core").err;
const fw_mem = @import("fw_mem");
const ra8_posix = @import("ra8_posix");

fn arenaRemaining(arena: *const fw_mem.arena.Arena, out_rem: *u32) err.Err {
    out_rem.* = fw_mem.arena.remaining(arena);
    return err.ok;
}

const t_scratch_bytes: u32 = 1024;

var scratch: [t_scratch_bytes]u8 align(16) = @splat(0);

test "host empty request binds nothing" {
    var host: ra8_posix.Host = .{};
    const cfg: ra8_posix.HostCfg = .{};
    try std.testing.expectEqual(err.ok, ra8_posix.abi.ra8_host_open(&host, &cfg));
    try std.testing.expect(host.fs == null);
    try std.testing.expect(host.output == null);
    try std.testing.expect(host.diagnostic == null);
    try std.testing.expectEqual(@as(u32, 0), host.arena.size);
    try std.testing.expectEqual(err.ok, ra8_posix.abi.ra8_host_close(&host));
}

test "host binds the standard stream pair" {
    var host: ra8_posix.Host = .{};
    const cfg: ra8_posix.HostCfg = .{
        .bind_streams = true,
    };
    try std.testing.expectEqual(err.ok, ra8_posix.abi.ra8_host_open(&host, &cfg));
    try std.testing.expect(host.output != null);
    try std.testing.expect(host.diagnostic != null);
    try std.testing.expect(host.fs == null);
    try std.testing.expectEqual(err.ok, ra8_posix.abi.ra8_host_close(&host));
    try std.testing.expect(host.output == null);
    try std.testing.expect(host.diagnostic == null);
    try std.testing.expectEqual(@as(usize, 0), std.os.linux.write(std.posix.STDERR_FILENO, "", 0));
}

test "host binds the caller scratch block" {
    var host: ra8_posix.Host = .{};
    const cfg: ra8_posix.HostCfg = .{
        .arena_base = &scratch,
        .arena_bytes = t_scratch_bytes,
    };
    try std.testing.expectEqual(err.ok, ra8_posix.abi.ra8_host_open(&host, &cfg));
    var remaining: u32 = 0;
    try std.testing.expectEqual(err.ok, arenaRemaining(&host.arena, &remaining));
    try std.testing.expectEqual(t_scratch_bytes, remaining);
    var block: ?*anyopaque = null;
    try std.testing.expectEqual(err.ok, fw_mem.arena.carve(&host.arena, 64, 8, &block).code());
    try std.testing.expect(block != null);
    try std.testing.expectEqual(err.ok, ra8_posix.abi.ra8_host_close(&host));
    try std.testing.expectEqual(@as(u32, 0), host.arena.size);
}

test "host binds the root-confined filesystem" {
    var host: ra8_posix.Host = .{};
    const cfg: ra8_posix.HostCfg = .{
        .root_path = "/",
        .bind_filesystem = true,
    };
    try std.testing.expectEqual(err.ok, ra8_posix.abi.ra8_host_open(&host, &cfg));
    try std.testing.expect(host.fs != null);
    try std.testing.expectEqual(err.ok, ra8_posix.abi.ra8_host_close(&host));
    try std.testing.expect(host.fs == null);
}

test "host composes filesystem, streams and scratch" {
    var host: ra8_posix.Host = .{};
    const cfg: ra8_posix.HostCfg = .{
        .root_path = "/",
        .arena_base = &scratch,
        .arena_bytes = t_scratch_bytes,
        .bind_filesystem = true,
        .bind_streams = true,
    };
    try std.testing.expectEqual(err.ok, ra8_posix.abi.ra8_host_open(&host, &cfg));
    try std.testing.expect(host.fs != null);
    try std.testing.expect(host.output != null);
    try std.testing.expect(host.diagnostic != null);
    try std.testing.expectEqual(t_scratch_bytes, host.arena.size);
    try std.testing.expectEqual(err.ok, ra8_posix.abi.ra8_host_close(&host));
}

test "host refuses malformed requests" {
    var host: ra8_posix.Host = .{};
    const cfg: ra8_posix.HostCfg = .{};
    try std.testing.expectEqual(err.null_ptr, ra8_posix.abi.ra8_host_open(null, &cfg));
    try std.testing.expectEqual(err.null_ptr, ra8_posix.abi.ra8_host_open(&host, null));
    try std.testing.expectEqual(err.null_ptr, ra8_posix.abi.ra8_host_close(null));

    const no_root: ra8_posix.HostCfg = .{
        .bind_filesystem = true,
    };
    try std.testing.expectEqual(err.invalid_arg, ra8_posix.abi.ra8_host_open(&host, &no_root));
    try std.testing.expect(host.fs == null);

    const no_base: ra8_posix.HostCfg = .{
        .arena_bytes = t_scratch_bytes,
    };
    try std.testing.expectEqual(err.invalid_arg, ra8_posix.abi.ra8_host_open(&host, &no_base));
    try std.testing.expectEqual(@as(u32, 0), host.arena.size);
}

test "host unwinds an earlier binding on a later failure" {
    var host: ra8_posix.Host = .{};
    const cfg: ra8_posix.HostCfg = .{
        .root_path = "/",
        .arena_bytes = t_scratch_bytes,
        .bind_filesystem = true,
    };
    try std.testing.expectEqual(err.invalid_arg, ra8_posix.abi.ra8_host_open(&host, &cfg));
    try std.testing.expect(host.fs == null);

    const good: ra8_posix.HostCfg = .{
        .root_path = "/",
        .bind_filesystem = true,
    };
    try std.testing.expectEqual(err.ok, ra8_posix.abi.ra8_host_open(&host, &good));
    try std.testing.expect(host.fs != null);
    try std.testing.expectEqual(err.ok, ra8_posix.abi.ra8_host_close(&host));
}

test "host guards duplicate open and repeated close" {
    var host: ra8_posix.Host = .{};
    const cfg: ra8_posix.HostCfg = .{
        .bind_streams = true,
    };
    try std.testing.expectEqual(err.ok, ra8_posix.abi.ra8_host_open(&host, &cfg));
    try std.testing.expectEqual(err.exists, ra8_posix.abi.ra8_host_open(&host, &cfg));
    try std.testing.expect(host.output != null);
    try std.testing.expectEqual(err.ok, ra8_posix.abi.ra8_host_close(&host));
    try std.testing.expectEqual(err.ok, ra8_posix.abi.ra8_host_close(&host));
    try std.testing.expectEqual(err.ok, ra8_posix.abi.ra8_host_open(&host, &cfg));
    try std.testing.expect(host.output != null);
    try std.testing.expectEqual(err.ok, ra8_posix.abi.ra8_host_close(&host));
}
