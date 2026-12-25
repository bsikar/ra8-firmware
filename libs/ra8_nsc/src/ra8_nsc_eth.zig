//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NSC veneer: ethernet frame TX / RX + `ra8_nsc_eth_bind` seam.

const abi = @import("internal/types.zig");
const cmse = @import("internal/cmse.zig");

const s_tag: [*:0]const u8 = "NSCETH";

inline fn nullErr(msg: [*:0]const u8) abi.Err {
    abi.ra8_log_emit_error(s_tag, msg);
    return abi.k_ra8_err_null_ptr;
}
const k_ra8_nsc_eth_frame_max: u16 = 1518;

const NetifSendFn = fn (netif: ?*const anyopaque, frame: ?[*]const u8, len: u16) callconv(.c) abi.Err;
const NetifPollFn = fn (netif: ?*const anyopaque, out_buf: ?[*]u8, inout_len: ?*u16) callconv(.c) abi.Err;

const ra8_io_netif_send = @extern(?*const NetifSendFn, .{
    .name = "ra8_io_netif_send",
    .linkage = .weak,
});
const ra8_io_netif_poll = @extern(?*const NetifPollFn, .{
    .name = "ra8_io_netif_poll",
    .linkage = .weak,
});

const net_abi = @import("ra8_net_pal").abi;
const ra8_net_pal_send_frame = net_abi.ra8_net_pal_send_frame;
const ra8_net_pal_recv_frame = net_abi.ra8_net_pal_recv_frame;

var s_netif: ?*const anyopaque = null;

fn ethBind(netif: ?*const anyopaque) callconv(.c) abi.Err {
    if (netif == null) {
        s_netif = null;
        return abi.k_ra8_ok;
    }
    if (ra8_io_netif_send == null or ra8_io_netif_poll == null) {
        return abi.k_ra8_err_not_initialized;
    }
    s_netif = netif;
    return abi.k_ra8_ok;
}

fn ethSend(ns_frame: ?[*]const u8, len: u16) callconv(.c) abi.Err {
    const frame_ptr = ns_frame orelse return nullErr("eth_send: ns_frame");
    if (len == 0 or len > k_ra8_nsc_eth_frame_max) return abi.k_ra8_err_invalid_arg;
    if (!cmse.nsRangeR(frame_ptr, len)) return abi.k_ra8_err_invalid_arg;
    if (s_netif) |netif| {
        if (ra8_io_netif_send) |send_fn| {
            return send_fn(netif, frame_ptr, len);
        }
    }
    return ra8_net_pal_send_frame(frame_ptr, len);
}

fn ethRecv(ns_buf: ?[*]u8, inout_len: ?*u16) callconv(.c) abi.Err {
    const buf_ptr = ns_buf orelse return nullErr("eth_recv: ns_buf");
    const len_ptr = inout_len orelse return nullErr("eth_recv: inout_len");
    if (!cmse.nsRangeRW(len_ptr, @sizeOf(u16))) return abi.k_ra8_err_invalid_arg;
    const cap = len_ptr.*;
    if (cap < k_ra8_nsc_eth_frame_max) return abi.k_ra8_err_invalid_arg;
    if (!cmse.nsRangeRW(buf_ptr, cap)) return abi.k_ra8_err_invalid_arg;
    var local_len: u16 = cap;
    const rc = if (s_netif) |netif| blk: {
        if (ra8_io_netif_poll) |poll_fn| {
            break :blk poll_fn(netif, buf_ptr, &local_len);
        }
        break :blk ra8_net_pal_recv_frame(buf_ptr, &local_len);
    } else ra8_net_pal_recv_frame(buf_ptr, &local_len);
    if (rc != abi.k_ra8_ok) {
        len_ptr.* = 0;
        return rc;
    }
    if (local_len > cap) {
        len_ptr.* = 0;
        return abi.k_ra8_err_invalid_arg;
    }
    len_ptr.* = local_len;
    return rc;
}

comptime {
    @export(&ethBind, .{ .name = "ra8_nsc_eth_bind" });
    cmse.exportVeneer("ra8_nsc_eth_send", &ethSend, .u16_err);
    cmse.exportVeneer("ra8_nsc_eth_recv", &ethRecv, .u16_err);
}
