//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const compat = @import("nimble_compat");

var s_tx_cmds: u32 = 0;

export fn ble_transport_ll_init() callconv(.c) void {}
export fn ble_transport_to_ll_cmd_impl(buf: ?*anyopaque) callconv(.c) c_int {
    if (buf) |b| compat.ble_transport_free(b);
    s_tx_cmds += 1;
    return 0;
}
export fn ble_transport_to_ll_acl_impl(om: ?*compat.abi.OsMbuf) callconv(.c) c_int {
    _ = compat.os_mbuf_free_chain(om);
    return 0;
}
export fn ble_npl_eventq_init(_: ?*anyopaque) callconv(.c) void {}
export fn ble_npl_eventq_put(_: ?*anyopaque, _: ?*anyopaque) callconv(.c) void {}
export fn ble_npl_eventq_get(_: ?*anyopaque, _: u32) callconv(.c) ?*anyopaque {
    return null;
}
export fn ble_npl_event_init(_: ?*anyopaque, _: ?*const anyopaque, _: ?*anyopaque) callconv(.c) void {}
export fn ble_npl_event_run(_: ?*anyopaque) callconv(.c) void {}
export fn ble_npl_time_get() callconv(.c) u32 {
    return 1;
}
export fn ble_npl_hw_enter_critical() callconv(.c) u32 {
    return 0;
}
export fn ble_npl_hw_exit_critical(_: u32) callconv(.c) void {}

test "nimble_compat mbuf lifecycle and adv field encoding" {
    const om = compat.ble_transport_alloc_acl_from_ll() orelse return error.OutOfMemory;
    const payload = [_]u8{ 1, 2, 3, 4 };
    try std.testing.expectEqual(@as(c_int, 0), compat.os_mbuf_append(om, &payload, payload.len));
    try std.testing.expectEqual(@as(u16, 4), compat.os_mbuf_len(om));
    var out: [4]u8 = @splat(0);
    try std.testing.expectEqual(@as(c_int, 0), compat.os_mbuf_copydata(om, 0, 4, &out));
    try std.testing.expectEqualSlices(u8, &payload, &out);
    try std.testing.expectEqual(@as(c_int, 0), compat.os_mbuf_free_chain(om));
}
