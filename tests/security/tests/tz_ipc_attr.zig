// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host unit tests.
//! Verifies declarative IPC attribution encoding, CPU1 ping-pong map parity, and error guards.

const std = @import("std");
const fw_core = @import("fw_core");
const ra8_tz = @import("ra8_tz_secure_boot");
const fw_err = fw_core.err;
const tz = ra8_tz.tz;
const ipc = tz.ipc;

const t_pingpong_ipcsar: u32 = 0x00050000;
const t_pingpong_ipcpar: u32 = 0x00000000;
const t_sentinel: u32 = 0xA5A5A5A5;
const t_all_ns: u32 = 0x000F0303;

fn fillAll(cfg: *ipc.Attribution, world: ipc.World, access: ipc.Access) void {
    for (0..ipc.Target.count) |i| {
        cfg.target[i].world = world;
        cfg.target[i].access = access;
    }
}

test "tz_ipc_attr: empty map is the cold-reset pair" {
    var cfg: ipc.Attribution = .{};
    var ipcsar: u32 = t_sentinel;
    var ipcpar: u32 = t_sentinel;

    try std.testing.expectEqual(fw_err.ok, tz.ra8_tz_ipc_attribution_encode(&cfg, &ipcsar, &ipcpar));
    try std.testing.expectEqual(@as(u32, 0), ipcsar);
    try std.testing.expectEqual(@as(u32, 0), ipcpar);
}

test "tz_ipc_attr: one target, one bit, one word" {
    const expect = [ipc.Target.count]u32{
        0x00000001, 0x00000002, 0x00000100, 0x00000200,
        0x00010000, 0x00020000, 0x00040000, 0x00080000,
    };

    for (0..ipc.Target.count) |i| {
        var cfg: ipc.Attribution = .{};
        var ipcsar: u32 = t_sentinel;
        var ipcpar: u32 = t_sentinel;

        cfg.target[i].world = ipc.World.non_secure;
        try std.testing.expectEqual(fw_err.ok, tz.ra8_tz_ipc_attribution_encode(&cfg, &ipcsar, &ipcpar));
        try std.testing.expectEqual(expect[i], ipcsar);
        try std.testing.expectEqual(@as(u32, 0), ipcpar);

        var privileged_cfg: ipc.Attribution = .{};
        privileged_cfg.target[i].access = ipc.Access.unprivileged;
        try std.testing.expectEqual(fw_err.ok, tz.ra8_tz_ipc_attribution_encode(&privileged_cfg, &ipcsar, &ipcpar));
        try std.testing.expectEqual(@as(u32, 0), ipcsar);
        try std.testing.expectEqual(expect[i], ipcpar);
    }
}

test "tz_ipc_attr: the two words are asked separately" {
    var cfg: ipc.Attribution = .{};
    var ipcsar: u32 = t_sentinel;
    var ipcpar: u32 = t_sentinel;

    fillAll(&cfg, ipc.World.non_secure, ipc.Access.privileged);
    try std.testing.expectEqual(fw_err.ok, tz.ra8_tz_ipc_attribution_encode(&cfg, &ipcsar, &ipcpar));
    try std.testing.expectEqual(t_all_ns, ipcsar);
    try std.testing.expectEqual(@as(u32, 0), ipcpar);

    fillAll(&cfg, ipc.World.secure, ipc.Access.unprivileged);
    try std.testing.expectEqual(fw_err.ok, tz.ra8_tz_ipc_attribution_encode(&cfg, &ipcsar, &ipcpar));
    try std.testing.expectEqual(@as(u32, 0), ipcsar);
    try std.testing.expectEqual(t_all_ns, ipcpar);
}

test "tz_ipc_attr: cpu1 ping-pong map equals the literal pair" {
    var cfg: ipc.Attribution = .{};
    var ipcsar: u32 = t_sentinel;
    var ipcpar: u32 = t_sentinel;

    try std.testing.expectEqual(fw_err.ok, tz.ra8_tz_ipc_attribution_cpu1_pingpong(&cfg));
    try std.testing.expectEqual(fw_err.ok, tz.ra8_tz_ipc_attribution_encode(&cfg, &ipcsar, &ipcpar));
    try std.testing.expectEqual(t_pingpong_ipcsar, ipcsar);
    try std.testing.expectEqual(t_pingpong_ipcpar, ipcpar);

    try std.testing.expectEqual(ipc.World.non_secure, cfg.target[@backingInt(ipc.Target.channel0)].world);
    try std.testing.expectEqual(ipc.World.non_secure, cfg.target[@backingInt(ipc.Target.channel2)].world);
    try std.testing.expectEqual(ipc.World.secure, cfg.target[@backingInt(ipc.Target.channel1)].world);
    try std.testing.expectEqual(ipc.World.secure, cfg.target[@backingInt(ipc.Target.channel3)].world);
}

test "tz_ipc_attr: NULL arguments refused" {
    var cfg: ipc.Attribution = .{};
    var ipcsar: u32 = t_sentinel;
    var ipcpar: u32 = t_sentinel;

    try std.testing.expectEqual(fw_err.null_ptr, tz.ra8_tz_ipc_attribution_encode(null, &ipcsar, &ipcpar));
    try std.testing.expectEqual(fw_err.null_ptr, tz.ra8_tz_ipc_attribution_encode(&cfg, null, &ipcpar));
    try std.testing.expectEqual(fw_err.null_ptr, tz.ra8_tz_ipc_attribution_encode(&cfg, &ipcsar, null));
    try std.testing.expectEqual(t_sentinel, ipcsar);
    try std.testing.expectEqual(t_sentinel, ipcpar);

    try std.testing.expectEqual(fw_err.null_ptr, tz.ra8_tz_ipc_attribution_cpu1_pingpong(null));
    try std.testing.expectEqual(fw_err.null_ptr, tz.ra8_tz_secure_boot_security_init_map(null));
}

test "tz_ipc_attr: out-of-range attribute refused" {
    var cfg: ipc.Attribution = .{};
    var ipcsar: u32 = t_sentinel;
    var ipcpar: u32 = t_sentinel;

    cfg.target[@backingInt(ipc.Target.channel1)].world = @fromBackingInt(3);
    try std.testing.expectEqual(fw_err.invalid_arg, tz.ra8_tz_ipc_attribution_encode(&cfg, &ipcsar, &ipcpar));
    try std.testing.expectEqual(t_sentinel, ipcsar);
    try std.testing.expectEqual(t_sentinel, ipcpar);
    try std.testing.expectEqual(fw_err.invalid_arg, tz.ra8_tz_secure_boot_security_init_map(&cfg));

    var bad_access: ipc.Attribution = .{};
    bad_access.target[@backingInt(ipc.Target.sem_low)].access = @fromBackingInt(7);
    try std.testing.expectEqual(fw_err.invalid_arg, tz.ra8_tz_ipc_attribution_encode(&bad_access, &ipcsar, &ipcpar));
    try std.testing.expectEqual(t_sentinel, ipcsar);
    try std.testing.expectEqual(t_sentinel, ipcpar);
}

test "tz_ipc_attr: typed security_init accepts a valid map" {
    var cfg: ipc.Attribution = .{};
    try std.testing.expectEqual(fw_err.ok, tz.ra8_tz_ipc_attribution_cpu1_pingpong(&cfg));
    try std.testing.expectEqual(fw_err.ok, tz.ra8_tz_secure_boot_security_init_map(&cfg));
    try std.testing.expectEqual(@backingInt(tz.boot.Step.prcr_relocked), tz.ra8_tz_secure_boot_get_step());
}
