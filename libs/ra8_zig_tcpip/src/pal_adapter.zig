//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Adapter bridging `ra8_zig_tcpip.LinkDevice` to the `libs/ra8_net_pal` C ABI
//! (`ra8_net_pal_send_frame`, `ra8_net_pal_recv_frame`, `ra8_net_pal_link_status`,
//! `ra8_net_pal_get_mac_addr`) without introducing hard link-time externs.

const std = @import("std");
const types = @import("types.zig");

/// Mirrors `ra8_net_pal_link_state_t` in `libs/ra8_net_pal/inc/ra8_net_pal.h`.
pub const PalLinkState = enum(u8) {
    down = 0,
    up = 1,
};

/// Subset of `ra8_err_t` codes returned by `ra8_net_pal`.
pub const pal_err_ok: u16 = 0;
pub const pal_err_no_mem: u16 = 0x102;
pub const pal_err_invalid_arg: u16 = 0x103;
pub const pal_err_invalid_state: u16 = 0x104;
pub const pal_err_no_data: u16 = 0x10A;

/// Function-pointer table matching `libs/ra8_net_pal/inc/ra8_net_pal.h`.
pub const PalOps = struct {
    send_frame: *const fn (frame: [*]const u8, len: u16) callconv(.c) u16,
    recv_frame: *const fn (out_buf: [*]u8, inout_len: *u16) callconv(.c) u16,
    link_status: *const fn (out_state: *PalLinkState) callconv(.c) u16,
    get_mac_addr: *const fn (out_mac: *types.MacAddr) callconv(.c) u16,
};

/// `LinkDevice` implementation backed by `ra8_net_pal` C ABI operations.
pub const PalAdapter = struct {
    ops: PalOps,

    pub fn init(ops: PalOps) PalAdapter {
        return .{ .ops = ops };
    }

    pub fn linkDevice(self: *PalAdapter) types.LinkDevice {
        return .{
            .ctx = self,
            .vtable = &vtable,
        };
    }

    const vtable: types.LinkDevice.VTable = .{
        .sendFrame = sendFrameImpl,
        .recvFrame = recvFrameImpl,
        .linkUp = linkUpImpl,
        .macAddr = macAddrImpl,
    };

    fn sendFrameImpl(ctx: *anyopaque, frame: []const u8) types.Error!void {
        const self: *PalAdapter = @ptrCast(@alignCast(ctx));
        if (frame.len == 0 or frame.len > types.ethernet_frame_max) {
            return error.MessageTooLarge;
        }
        const err = self.ops.send_frame(frame.ptr, @intCast(frame.len));
        return switch (err) {
            pal_err_ok => {},
            pal_err_no_mem => error.WouldBlock,
            pal_err_invalid_state => error.LinkDown,
            pal_err_invalid_arg => error.MessageTooLarge,
            else => error.LinkError,
        };
    }

    fn recvFrameImpl(ctx: *anyopaque, out_buf: []u8) types.Error!?usize {
        const self: *PalAdapter = @ptrCast(@alignCast(ctx));
        if (out_buf.len < types.ethernet_frame_max) return error.BufferTooSmall;
        var inout_len: u16 = @intCast(@min(out_buf.len, types.ethernet_frame_max));
        const err = self.ops.recv_frame(out_buf.ptr, &inout_len);
        return switch (err) {
            pal_err_ok => @as(usize, inout_len),
            pal_err_no_data => null,
            pal_err_invalid_state => error.LinkDown,
            pal_err_invalid_arg => error.BufferTooSmall,
            else => error.LinkError,
        };
    }

    fn linkUpImpl(ctx: *anyopaque) bool {
        const self: *PalAdapter = @ptrCast(@alignCast(ctx));
        var st: PalLinkState = .down;
        if (self.ops.link_status(&st) != pal_err_ok) return false;
        return st == .up;
    }

    fn macAddrImpl(ctx: *anyopaque) types.MacAddr {
        const self: *PalAdapter = @ptrCast(@alignCast(ctx));
        var mac: types.MacAddr = types.MacAddr.zero;
        _ = self.ops.get_mac_addr(&mac);
        return mac;
    }
};
