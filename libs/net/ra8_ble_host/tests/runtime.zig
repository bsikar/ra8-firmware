//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const ble = @import("ra8_ble_host");
const compat = ble.runtime;
const npl = ble.npl;

var s_tx_cmds: u32 = 0;

fn mockLlInit() callconv(.c) void {}
fn mockToLlCmd(buf: ?*anyopaque) callconv(.c) i32 {
    if (buf) |b| compat.ble_transport_free(b);
    s_tx_cmds += 1;
    return 0;
}
fn mockToLlAcl(om: ?*compat.abi.OsMbuf) callconv(.c) i32 {
    _ = compat.os_mbuf_free_chain(om);
    return 0;
}
fn mockEvqInit(_: ?*anyopaque) callconv(.c) void {}
fn mockEvqPut(_: ?*anyopaque, _: ?*anyopaque) callconv(.c) void {}
fn mockEvqGet(_: ?*anyopaque, _: u32) callconv(.c) ?*anyopaque {
    return null;
}
fn mockEvInit(_: ?*anyopaque, _: ?*const anyopaque, _: ?*anyopaque) callconv(.c) void {}
fn mockEvRun(_: ?*anyopaque) callconv(.c) void {}
fn mockTimeGet() callconv(.c) u32 {
    return 1;
}
fn mockEnterCrit() callconv(.c) u32 {
    return 0;
}
fn mockExitCrit(_: u32) callconv(.c) void {}

test "runtime mbuf lifecycle and adv field encoding" {
    npl.setOps(.{
        .eventq_init = mockEvqInit,
        .eventq_put = mockEvqPut,
        .eventq_get = mockEvqGet,
        .event_init = mockEvInit,
        .event_run = mockEvRun,
        .time_get = mockTimeGet,
        .hw_enter_critical = mockEnterCrit,
        .hw_exit_critical = mockExitCrit,
    });
    defer npl.resetOps();
    compat.setLlOps(.{
        .ll_init = mockLlInit,
        .to_ll_cmd = mockToLlCmd,
        .to_ll_acl = mockToLlAcl,
    });
    defer compat.resetLlOps();

    const om = compat.ble_transport_alloc_acl_from_ll() orelse return error.OutOfMemory;
    const payload = [_]u8{ 1, 2, 3, 4 };
    try std.testing.expectEqual(@as(i32, 0), compat.os_mbuf_append(om, &payload, payload.len));
    try std.testing.expectEqual(@as(u16, 4), compat.os_mbuf_len(om));
    var out: [4]u8 = @splat(0);
    try std.testing.expectEqual(@as(i32, 0), compat.os_mbuf_copydata(om, 0, 4, &out));
    try std.testing.expectEqualSlices(u8, &payload, &out);
    try std.testing.expectEqual(@as(i32, 0), compat.os_mbuf_free_chain(om));
}
