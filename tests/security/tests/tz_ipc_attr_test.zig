// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/security/src/test_tz_ipc_attr.c`.
//! Verifies declarative IPC attribution encoding, CPU1 ping-pong map parity, and error guards.

const std = @import("std");
const c = @import("security_test_compat");

const k_t_pingpong_ipcsar: u32 = 0x00050000;
const k_t_pingpong_ipcpar: u32 = 0x00000000;
const k_t_sentinel: u32 = 0xA5A5A5A5;
const k_t_all_ns: u32 = 0x000F0303;

fn fillAll(cfg: *c.ra8_tz_ipc_attribution_t, world: c.ra8_tz_ipc_world_t, access: c.ra8_tz_ipc_access_t) void {
    for (0..c.k_ra8_tz_ipc_target_count) |i| {
        cfg.target[i].world = world;
        cfg.target[i].access = access;
    }
}

test "tz_ipc_attr: empty map is the cold-reset pair" {
    var cfg: c.ra8_tz_ipc_attribution_t = .{};
    var ipcsar: u32 = k_t_sentinel;
    var ipcpar: u32 = k_t_sentinel;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_tz_ipc_attribution_encode(&cfg, &ipcsar, &ipcpar));
    try std.testing.expectEqual(@as(u32, 0), ipcsar);
    try std.testing.expectEqual(@as(u32, 0), ipcpar);
}

test "tz_ipc_attr: one target, one bit, one word" {
    const expect = [c.k_ra8_tz_ipc_target_count]u32{
        0x00000001, 0x00000002, 0x00000100, 0x00000200,
        0x00010000, 0x00020000, 0x00040000, 0x00080000,
    };

    for (0..c.k_ra8_tz_ipc_target_count) |i| {
        var cfg: c.ra8_tz_ipc_attribution_t = .{};
        var ipcsar: u32 = k_t_sentinel;
        var ipcpar: u32 = k_t_sentinel;

        cfg.target[i].world = c.k_ra8_tz_ipc_world_non_secure;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_tz_ipc_attribution_encode(&cfg, &ipcsar, &ipcpar));
        try std.testing.expectEqual(expect[i], ipcsar);
        try std.testing.expectEqual(@as(u32, 0), ipcpar);

        var priv_cfg: c.ra8_tz_ipc_attribution_t = .{};
        priv_cfg.target[i].access = c.k_ra8_tz_ipc_access_unprivileged;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_tz_ipc_attribution_encode(&priv_cfg, &ipcsar, &ipcpar));
        try std.testing.expectEqual(@as(u32, 0), ipcsar);
        try std.testing.expectEqual(expect[i], ipcpar);
    }
}

test "tz_ipc_attr: the two words are asked separately" {
    var cfg: c.ra8_tz_ipc_attribution_t = .{};
    var ipcsar: u32 = k_t_sentinel;
    var ipcpar: u32 = k_t_sentinel;

    fillAll(&cfg, c.k_ra8_tz_ipc_world_non_secure, c.k_ra8_tz_ipc_access_privileged);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_tz_ipc_attribution_encode(&cfg, &ipcsar, &ipcpar));
    try std.testing.expectEqual(k_t_all_ns, ipcsar);
    try std.testing.expectEqual(@as(u32, 0), ipcpar);

    fillAll(&cfg, c.k_ra8_tz_ipc_world_secure, c.k_ra8_tz_ipc_access_unprivileged);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_tz_ipc_attribution_encode(&cfg, &ipcsar, &ipcpar));
    try std.testing.expectEqual(@as(u32, 0), ipcsar);
    try std.testing.expectEqual(k_t_all_ns, ipcpar);
}

test "tz_ipc_attr: cpu1 ping-pong map equals the literal pair" {
    var cfg: c.ra8_tz_ipc_attribution_t = .{};
    var ipcsar: u32 = k_t_sentinel;
    var ipcpar: u32 = k_t_sentinel;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_tz_ipc_attribution_cpu1_pingpong(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_tz_ipc_attribution_encode(&cfg, &ipcsar, &ipcpar));
    try std.testing.expectEqual(k_t_pingpong_ipcsar, ipcsar);
    try std.testing.expectEqual(k_t_pingpong_ipcpar, ipcpar);

    try std.testing.expectEqual(c.k_ra8_tz_ipc_world_non_secure, cfg.target[c.k_ra8_tz_ipc_target_channel0].world);
    try std.testing.expectEqual(c.k_ra8_tz_ipc_world_non_secure, cfg.target[c.k_ra8_tz_ipc_target_channel2].world);
    try std.testing.expectEqual(c.k_ra8_tz_ipc_world_secure, cfg.target[c.k_ra8_tz_ipc_target_channel1].world);
    try std.testing.expectEqual(c.k_ra8_tz_ipc_world_secure, cfg.target[c.k_ra8_tz_ipc_target_channel3].world);
}

test "tz_ipc_attr: NULL arguments refused" {
    var cfg: c.ra8_tz_ipc_attribution_t = .{};
    var ipcsar: u32 = k_t_sentinel;
    var ipcpar: u32 = k_t_sentinel;

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_tz_ipc_attribution_encode(null, &ipcsar, &ipcpar));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_tz_ipc_attribution_encode(&cfg, null, &ipcpar));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_tz_ipc_attribution_encode(&cfg, &ipcsar, null));
    try std.testing.expectEqual(k_t_sentinel, ipcsar);
    try std.testing.expectEqual(k_t_sentinel, ipcpar);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_tz_ipc_attribution_cpu1_pingpong(null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_tz_secure_boot_security_init_map(null));
}

test "tz_ipc_attr: out-of-range attribute refused" {
    var cfg: c.ra8_tz_ipc_attribution_t = .{};
    var ipcsar: u32 = k_t_sentinel;
    var ipcpar: u32 = k_t_sentinel;

    cfg.target[c.k_ra8_tz_ipc_target_channel1].world = 3;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_tz_ipc_attribution_encode(&cfg, &ipcsar, &ipcpar));
    try std.testing.expectEqual(k_t_sentinel, ipcsar);
    try std.testing.expectEqual(k_t_sentinel, ipcpar);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_tz_secure_boot_security_init_map(&cfg));

    var bad_access: c.ra8_tz_ipc_attribution_t = .{};
    bad_access.target[c.k_ra8_tz_ipc_target_sem_low].access = 7;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_tz_ipc_attribution_encode(&bad_access, &ipcsar, &ipcpar));
    try std.testing.expectEqual(k_t_sentinel, ipcsar);
    try std.testing.expectEqual(k_t_sentinel, ipcpar);
}

test "tz_ipc_attr: typed security_init accepts a valid map" {
    var cfg: c.ra8_tz_ipc_attribution_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_tz_ipc_attribution_cpu1_pingpong(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_tz_secure_boot_security_init_map(&cfg));
    try std.testing.expectEqual(c.k_ra8_tz_secure_boot_step_prcr_relocked, c.ra8_tz_secure_boot_get_step());
}
