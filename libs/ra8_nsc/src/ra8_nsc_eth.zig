//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NSC veneer: ethernet frame TX / RX + `ra8_nsc_eth_bind` seam.

const abi = @import("internal/abi.zig");
const cmse = @import("internal/cmse.zig");

const s_tag: [*:0]const u8 = "NSCETH";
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

extern fn ra8_net_pal_send_frame(frame: [*]const u8, len: u16) callconv(.c) abi.Err;
extern fn ra8_net_pal_recv_frame(out_buf: [*]u8, inout_len: *u16) callconv(.c) abi.Err;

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
    if (abi.checkNullPtr(ns_frame, s_tag, "eth_send: ns_frame")) |err| return err;
    if (len == 0 or len > k_ra8_nsc_eth_frame_max) return abi.k_ra8_err_invalid_arg;
    if (!cmse.nsRangeR(ns_frame, len)) return abi.k_ra8_err_invalid_arg;
    if (s_netif) |netif| {
        if (ra8_io_netif_send) |send_fn| {
            return send_fn(netif, ns_frame, len);
        }
    }
    return ra8_net_pal_send_frame(ns_frame.?, len);
}

fn ethRecv(ns_buf: ?[*]u8, inout_len: ?*u16) callconv(.c) abi.Err {
    if (abi.checkNullPtr(ns_buf, s_tag, "eth_recv: ns_buf")) |err| return err;
    if (abi.checkNullPtr(inout_len, s_tag, "eth_recv: inout_len")) |err| return err;
    if (!cmse.nsRangeRW(inout_len, @sizeOf(u16))) return abi.k_ra8_err_invalid_arg;
    const cap = inout_len.?.*;
    if (cap < k_ra8_nsc_eth_frame_max) return abi.k_ra8_err_invalid_arg;
    if (!cmse.nsRangeRW(ns_buf, cap)) return abi.k_ra8_err_invalid_arg;
    if (s_netif) |netif| {
        if (ra8_io_netif_poll) |poll_fn| {
            return poll_fn(netif, ns_buf, inout_len);
        }
    }
    return ra8_net_pal_recv_frame(ns_buf.?, inout_len.?);
}

comptime {
    @export(&ethBind, .{ .name = "ra8_nsc_eth_bind" });
    cmse.exportVeneer("ra8_nsc_eth_send", &ethSend, .u16_err);
    cmse.exportVeneer("ra8_nsc_eth_recv", &ethRecv, .u16_err);
}
