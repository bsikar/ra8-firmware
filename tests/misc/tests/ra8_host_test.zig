// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_host.c`.

const std = @import("std");
const c = @import("misc_part2_flash_img_compat");

const k_t_scratch_bytes: u32 = 1024;

var s_scratch: [k_t_scratch_bytes]u8 align(16) = @splat(0);

test "host empty request binds nothing" {
    var host = std.mem.zeroes(c.ra8_host_t);
    const cfg = std.mem.zeroes(c.ra8_host_cfg_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_host_open(&host, &cfg));
    try std.testing.expect(host.fs == null);
    try std.testing.expect(host.output == null);
    try std.testing.expect(host.diagnostic == null);
    try std.testing.expectEqual(@as(u32, 0), host.arena.size);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_host_close(&host));
}

test "host binds the standard stream pair" {
    var host = std.mem.zeroes(c.ra8_host_t);
    const cfg: c.ra8_host_cfg_t = .{
        .bind_streams = true,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_host_open(&host, &cfg));
    try std.testing.expect(host.output != null);
    try std.testing.expect(host.diagnostic != null);
    try std.testing.expect(host.fs == null);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_host_close(&host));
    try std.testing.expect(host.output == null);
    try std.testing.expect(host.diagnostic == null);
    try std.testing.expectEqual(@as(isize, 0), std.c.write(std.posix.STDERR_FILENO, "", 0));
}

test "host binds the caller scratch block" {
    var host = std.mem.zeroes(c.ra8_host_t);
    const cfg: c.ra8_host_cfg_t = .{
        .arena_base = &s_scratch,
        .arena_bytes = k_t_scratch_bytes,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_host_open(&host, &cfg));
    var remaining: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_arena_remaining(&host.arena, &remaining));
    try std.testing.expectEqual(k_t_scratch_bytes, remaining);
    var block: ?*anyopaque = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_arena_carve(&host.arena, 64, 8, &block));
    try std.testing.expect(block != null);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_host_close(&host));
    try std.testing.expectEqual(@as(u32, 0), host.arena.size);
}

test "host binds the root-confined filesystem" {
    var host = std.mem.zeroes(c.ra8_host_t);
    const cfg: c.ra8_host_cfg_t = .{
        .root_path = "/",
        .bind_filesystem = true,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_host_open(&host, &cfg));
    try std.testing.expect(host.fs != null);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_host_close(&host));
    try std.testing.expect(host.fs == null);
}

test "host composes filesystem, streams and scratch" {
    var host = std.mem.zeroes(c.ra8_host_t);
    const cfg: c.ra8_host_cfg_t = .{
        .root_path = "/",
        .arena_base = &s_scratch,
        .arena_bytes = k_t_scratch_bytes,
        .bind_filesystem = true,
        .bind_streams = true,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_host_open(&host, &cfg));
    try std.testing.expect(host.fs != null);
    try std.testing.expect(host.output != null);
    try std.testing.expect(host.diagnostic != null);
    try std.testing.expectEqual(k_t_scratch_bytes, host.arena.size);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_host_close(&host));
}

test "host refuses malformed requests" {
    var host = std.mem.zeroes(c.ra8_host_t);
    const cfg = std.mem.zeroes(c.ra8_host_cfg_t);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_host_open(null, &cfg));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_host_open(&host, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_host_close(null));

    const no_root: c.ra8_host_cfg_t = .{
        .bind_filesystem = true,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_host_open(&host, &no_root));
    try std.testing.expect(host.fs == null);

    const no_base: c.ra8_host_cfg_t = .{
        .arena_bytes = k_t_scratch_bytes,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_host_open(&host, &no_base));
    try std.testing.expectEqual(@as(u32, 0), host.arena.size);
}

test "host unwinds an earlier binding on a later failure" {
    var host = std.mem.zeroes(c.ra8_host_t);
    const cfg: c.ra8_host_cfg_t = .{
        .root_path = "/",
        .arena_bytes = k_t_scratch_bytes,
        .bind_filesystem = true,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_host_open(&host, &cfg));
    try std.testing.expect(host.fs == null);

    const good: c.ra8_host_cfg_t = .{
        .root_path = "/",
        .bind_filesystem = true,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_host_open(&host, &good));
    try std.testing.expect(host.fs != null);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_host_close(&host));
}

test "host guards duplicate open and repeated close" {
    var host = std.mem.zeroes(c.ra8_host_t);
    const cfg: c.ra8_host_cfg_t = .{
        .bind_streams = true,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_host_open(&host, &cfg));
    try std.testing.expectEqual(c.k_ra8_err_exists, c.ra8_host_open(&host, &cfg));
    try std.testing.expect(host.output != null);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_host_close(&host));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_host_close(&host));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_host_open(&host, &cfg));
    try std.testing.expect(host.output != null);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_host_close(&host));
}
