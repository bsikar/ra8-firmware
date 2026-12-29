//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig module facade for `ra8_net_pal` (zero internal C-ABI externs/exports).

const net_pal = @import("net_pal.zig");

pub const Err = u16;
pub const mac_addr_len: usize = 6;
pub const link_down: u8 = 0;
pub const link_up: u8 = 1;
pub const Mac = net_pal.Mac;
pub const LinkState = net_pal.LinkState;
pub const NetPalError = net_pal.NetPalError;
pub const EventFn = net_pal.EventFn;
pub const EthLink = net_pal.EthLink;
pub const EthHandler = net_pal.EthHandler;
pub const Hooks = net_pal.Hooks;
pub const setHooks = net_pal.setHooks;
pub const resetHooks = net_pal.resetHooks;
pub const implementation = net_pal.implementation;

pub const init = net_pal.init;
pub const deinit = net_pal.deinit;
pub const linkStatus = net_pal.linkStatus;
pub const sendFrame = net_pal.sendFrame;
pub const recvFrame = net_pal.recvFrame;
pub const setMacAddr = net_pal.setMacAddr;
pub const getMacAddr = net_pal.getMacAddr;
pub const setEventHandler = net_pal.setEventHandler;

/// Compatibility wrapper namespace for untouched callers (e.g. `ra8_nsc_eth`).
pub const abi = struct {
    pub fn ra8_net_pal_init(mac: ?*const Mac) Err {
        return net_pal.init(mac);
    }
    pub fn ra8_net_pal_deinit() Err {
        return net_pal.deinit();
    }
    pub fn ra8_net_pal_link_status(out_state: ?*u8) Err {
        const out = out_state orelse return 0x504;
        var st: LinkState = .down;
        const rc = net_pal.linkStatus(&st);
        if (rc == 0) out.* = @backingInt(st);
        return rc;
    }
    pub fn ra8_net_pal_send_frame(frame: ?[*]const u8, len: u16) Err {
        return net_pal.sendFrame(frame, len);
    }
    pub fn ra8_net_pal_recv_frame(out_buf: ?[*]u8, inout_len: ?*u16) Err {
        return net_pal.recvFrame(out_buf, inout_len);
    }
    pub fn ra8_net_pal_set_mac_addr(mac: ?*const Mac) Err {
        return net_pal.setMacAddr(mac);
    }
    pub fn ra8_net_pal_get_mac_addr(out_mac: ?*Mac) Err {
        return net_pal.getMacAddr(out_mac);
    }
    pub fn ra8_net_pal_set_event_handler(handler: ?*const anyopaque, ctx: ?*anyopaque) Err {
        const cb: ?EventFn = if (handler) |h| @ptrCast(@alignCast(h)) else null;
        return net_pal.setEventHandler(cb, ctx);
    }
};

test "ra8_net_pal facade exposes Mac, LinkState, and pure-Zig functions" {
    const std = @import("std");
    try std.testing.expectEqual(@as(usize, 6), @sizeOf(Mac));
    try std.testing.expect(@hasDecl(@This(), "init"));
    try std.testing.expect(@hasDecl(abi, "ra8_net_pal_send_frame"));
}
