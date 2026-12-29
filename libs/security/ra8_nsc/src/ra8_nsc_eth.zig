//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NSC veneer: ethernet frame TX / RX + `bindNetif` DI seam.

const abi = @import("internal/types.zig");
const cmse = @import("internal/cmse.zig");
const nsc_options = @import("nsc_options");
const has_ra8_io = @hasDecl(nsc_options, "has_ra8_io") and nsc_options.has_ra8_io;

const s_tag = "NSCETH";

inline fn nullErr(msg: [:0]const u8) abi.Err {
    abi.ra8_log_emit_error(s_tag, msg.ptr);
    return abi.null_ptr;
}
const ra8_nsc_eth_frame_max: u16 = 1518;

pub const NetifOps = struct {
    send: *const fn (netif: *const anyopaque, frame: [*]const u8, len: u16) abi.Err,
    poll: *const fn (netif: *const anyopaque, out_buf: [*]u8, inout_len: *u16) abi.Err,
};

const net_abi = @import("ra8_net_pal").abi;
const ra8_net_pal_send_frame = net_abi.ra8_net_pal_send_frame;
const ra8_net_pal_recv_frame = net_abi.ra8_net_pal_recv_frame;

var s_netif: ?*const anyopaque = null;
var s_ops: ?NetifOps = null;

/// Pure-Zig DI seam for binding a network interface backend without C symbols.
pub fn bindNetif(netif: ?*const anyopaque, ops: ?NetifOps) abi.Err {
    if (netif == null) {
        s_netif = null;
        s_ops = null;
        return abi.ok;
    }
    const wired = ops orelse return abi.not_initialized;
    s_netif = netif;
    s_ops = wired;
    return abi.ok;
}

/// Bind a `ra8_io` netif handle directly (pure Zig, zero C-ABI symbols).
pub fn bindLegacyNetif(netif: ?*const anyopaque) abi.Err {
    if (netif == null) {
        s_netif = null;
        s_ops = null;
        return abi.ok;
    }
    if (comptime !has_ra8_io) return abi.not_initialized;
    s_netif = netif;
    s_ops = null;
    return abi.ok;
}

// Permanent TrustZone CMSE NSC entry veneers (AAPCS across SG gateway).
pub fn ethSend(ns_frame: ?[*]const u8, len: u16) callconv(.c) abi.Err {
    const frame_ptr = ns_frame orelse return nullErr("eth_send: ns_frame");
    if (len == 0 or len > ra8_nsc_eth_frame_max) return abi.invalid_arg;
    if (!cmse.nsRangeR(frame_ptr, len)) return abi.invalid_arg;
    if (s_netif) |netif| {
        if (s_ops) |ops| return ops.send(netif, frame_ptr, len);
        if (comptime has_ra8_io) return @import("ra8_io").abi.ra8_io_netif_send(@ptrCast(@alignCast(netif)), frame_ptr, len);
    }
    return ra8_net_pal_send_frame(frame_ptr, len);
}

pub fn ethRecv(ns_buf: ?[*]u8, inout_len: ?*u16) callconv(.c) abi.Err {
    const buf_ptr = ns_buf orelse return nullErr("eth_recv: ns_buf");
    const len_ptr = inout_len orelse return nullErr("eth_recv: inout_len");
    if (!cmse.nsRangeRW(len_ptr, @sizeOf(u16))) return abi.invalid_arg;
    const cap = len_ptr.*;
    if (cap < ra8_nsc_eth_frame_max) return abi.invalid_arg;
    if (!cmse.nsRangeRW(buf_ptr, cap)) return abi.invalid_arg;
    var local_len: u16 = cap;
    const rc = if (s_netif) |netif| blk: {
        if (s_ops) |ops| break :blk ops.poll(netif, buf_ptr, &local_len);
        if (comptime has_ra8_io) break :blk @import("ra8_io").abi.ra8_io_netif_poll(@ptrCast(@alignCast(netif)), buf_ptr, &local_len);
        break :blk ra8_net_pal_recv_frame(buf_ptr, &local_len);
    } else ra8_net_pal_recv_frame(buf_ptr, &local_len);
    if (rc != abi.ok) {
        len_ptr.* = 0;
        return rc;
    }
    if (local_len > cap) {
        len_ptr.* = 0;
        return abi.invalid_arg;
    }
    len_ptr.* = local_len;
    return rc;
}

comptime {
    cmse.exportVeneer("ra8_nsc_eth_send", &ethSend, .u16_err);
    cmse.exportVeneer("ra8_nsc_eth_recv", &ethRecv, .u16_err);
}
