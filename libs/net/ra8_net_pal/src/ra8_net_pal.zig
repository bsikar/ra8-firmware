//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `ra8_net_pal` (zero `export fn` emissions).

pub const Err = u16;
pub const mac_addr_len: usize = 6;
pub const mtu: u16 = 1500;
pub const frame_max: u16 = 1518;

pub const link_down: u8 = 0;
pub const link_up: u8 = 1;

pub const Mac = extern struct {
    bytes: [mac_addr_len]u8 = @splat(0),
};

pub const abi = struct {
    pub extern fn ra8_net_pal_init(mac: ?*const Mac) callconv(.c) Err;
    pub extern fn ra8_net_pal_deinit() callconv(.c) Err;
    pub extern fn ra8_net_pal_link_status(out_state: *u8) callconv(.c) Err;
    pub extern fn ra8_net_pal_send_frame(frame: [*]const u8, len: u16) callconv(.c) Err;
    pub extern fn ra8_net_pal_recv_frame(out_buf: [*]u8, inout_len: *u16) callconv(.c) Err;
    pub extern fn ra8_net_pal_set_mac_addr(mac: ?*const Mac) callconv(.c) Err;
    pub extern fn ra8_net_pal_get_mac_addr(out_mac: ?*Mac) callconv(.c) Err;
    pub extern fn ra8_net_pal_set_event_handler(handler: ?*const anyopaque, ctx: ?*anyopaque) callconv(.c) Err;
};

test "ra8_net_pal facade constants and Mac struct match Ethernet ABI" {
    const testing = @import("std").testing;
    try testing.expectEqual(@as(usize, 6), mac_addr_len);
    try testing.expectEqual(@as(u16, 1500), mtu);
    try testing.expectEqual(@as(u16, 1518), frame_max);
    try testing.expectEqual(@as(usize, 6), @sizeOf(Mac));
    const m: Mac = .{};
    try testing.expectEqualSlices(u8, &[_]u8{ 0, 0, 0, 0, 0, 0 }, &m.bytes);
}
