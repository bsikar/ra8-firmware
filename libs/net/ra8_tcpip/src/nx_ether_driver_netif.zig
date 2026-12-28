//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unified NetX Duo link driver over the RA8 `ra8_io_netif` seam.

const std = @import("std");
const builtin = @import("builtin");
const fw_core = @import("fw_core");
const ra8_io = @import("ra8_io");
const nt = @import("net_types.zig");
const common = @import("nx_ether_common.zig");

const worker_stack_bytes: usize = 4096;
const worker_priority: nt.UINT = 4;
const worker_period_ticks: nt.ULONG = 1;

/// Pure-Zig DI seam for `ra8_io_netif` calls, enabling isolated host unit tests
/// without link-time `export fn ra8_io_netif_*` symbol overrides.
pub const IoOps = struct {
    send: ?*const fn (?*const ra8_io.Netif, ?[*]const u8, u16) u16 = null,
    poll: ?*const fn (?*const ra8_io.Netif, ?[*]u8, ?*u16) u16 = null,
};

var io_ops: IoOps = .{};

pub fn setIoOps(next: IoOps) void {
    io_ops = next;
}

pub fn resetIoOps() void {
    io_ops = .{};
}

fn callNetifSend(netif: ?*const ra8_io.Netif, frame: ?[*]const u8, len: u16) u16 {
    if (io_ops.send) |f| return f(netif, frame, len);
    if (comptime builtin.is_test) return fw_core.err.ok;
    return callNetifSend(netif, frame, len);
}

fn callNetifPoll(netif: ?*const ra8_io.Netif, out_buf: ?[*]u8, inout_len: ?*u16) u16 {
    if (io_ops.poll) |f| return f(netif, out_buf, inout_len);
    if (comptime builtin.is_test) {
        if (inout_len) |l| l.* = 0;
        return fw_core.err.no_data;
    }
    return callNetifPoll(netif, out_buf, inout_len);
}

var s_netif: ?*const ra8_io.Netif = null;
var s_ops: ?*const nt.NxNetifBackendOps = null;
var is_open: bool = false;
var is_link_up: bool = false;
var s_local_mac: [common.mac_len]u8 = @splat(0);
var local_mac_user_set: bool = false;

var s_rx_thread: nt.TxThread = .{};
var s_rx_thread_stack: [worker_stack_bytes]u8 align(8) = @splat(0);
var s_netif_ip: ?*nt.NxIp = null;
var s_netif_iface: ?*nt.NxInterface = null;
var rx_thread_made: bool = false;
var s_thread_name = [_]u8{ 'r', 'a', '8', '_', 'n', 'e', 't', 'i', 'f', '_', 'r', 'x', 0 };
var s_rx_frame: [common.max_frame]u8 = @splat(0);
var s_tx_staging: [common.max_frame]u8 = @splat(0);

fn rxPacket(pool: *nt.NxPacketPool, frame: []const u8) ?*nt.NxPacket {
    var pkt_opt: ?*nt.NxPacket = null;
    if (nt.nx_packet_allocate(pool, &pkt_opt, nt.NX_RECEIVE_PACKET, nt.NX_NO_WAIT) != nt.NX_SUCCESS) {
        return null;
    }
    const pkt = pkt_opt orelse return null;
    const p = pkt.nx_packet_prepend_ptr orelse {
        common.packetRelease(pkt);
        return null;
    };
    pkt.nx_packet_prepend_ptr = p + common.rx_align;
    pkt.nx_packet_append_ptr = pkt.nx_packet_prepend_ptr;
    if (nt.nx_packet_data_append(pkt, @ptrCast(@constCast(frame.ptr)), @intCast(frame.len), pool, nt.NX_NO_WAIT) != nt.NX_SUCCESS) {
        common.packetRelease(pkt);
        return null;
    }
    common.setPacketInterface(pkt, s_netif_iface);
    return pkt;
}

fn rxDrain() void {
    const ip = s_netif_ip orelse return;
    const pool = ip.nx_ip_default_packet_pool orelse return;
    while (true) {
        var len: u16 = common.max_frame;
        if (callNetifPoll(s_netif, &s_rx_frame, &len) != fw_core.err.ok or len == 0) {
            break;
        }
        const pkt = rxPacket(pool, s_rx_frame[0..len]) orelse continue;
        _ = common.dispatchToNetx(ip, pkt);
    }
}

fn rxWorkerEntry(_: nt.ULONG) callconv(.c) void {
    while (true) {
        if (s_netif_ip != null and is_open) {
            rxDrain();
        }
        _ = nt._tx_thread_sleep(worker_period_ticks);
    }
}

fn spawnRxWorker(ip: ?*nt.NxIp, iface: ?*nt.NxInterface) void {
    if (rx_thread_made) return;
    s_netif_ip = ip;
    s_netif_iface = iface;
    const t = common.txThreadCreate(
        &s_rx_thread,
        @ptrCast(&s_thread_name),
        rxWorkerEntry,
        0,
        &s_rx_thread_stack[0],
        s_rx_thread_stack.len,
        worker_priority,
        worker_priority,
        nt.TX_NO_TIME_SLICE,
        nt.TX_AUTO_START,
    );
    if (t == nt.TX_SUCCESS) {
        rx_thread_made = true;
    }
}

pub fn nx_ether_driver_netif_set_mac(mac: ?[*]const u8) void {
    const src = mac orelse return;
    @memcpy(&s_local_mac, src[0..common.mac_len]);
    local_mac_user_set = true;
}

fn handleInit(req: *nt.NxIpDriver) void {
    const iface = req.nx_ip_driver_interface orelse {
        req.nx_ip_driver_status = nt.NX_NOT_SUCCESSFUL;
        return;
    };
    const ops = s_ops orelse {
        req.nx_ip_driver_status = nt.NX_NOT_SUCCESSFUL;
        return;
    };
    if (s_netif == null) {
        req.nx_ip_driver_status = nt.NX_NOT_SUCCESSFUL;
        return;
    }
    if (!local_mac_user_set) {
        common.unpackMac(iface, &s_local_mac);
    }
    common.stampMac(iface, &s_local_mac);
    const open_fn = ops.open orelse {
        req.nx_ip_driver_status = nt.NX_NOT_SUCCESSFUL;
        return;
    };
    if (open_fn(&s_local_mac) != fw_core.err.ok) {
        req.nx_ip_driver_status = nt.NX_NOT_SUCCESSFUL;
        return;
    }
    is_open = true;
    iface.nx_interface_ip_mtu_size = ops.mtu;
    iface.nx_interface_address_mapping_needed = nt.NX_TRUE;
    spawnRxWorker(req.nx_ip_driver_ptr, iface);
    req.nx_ip_driver_status = nt.NX_SUCCESS;
}

fn handleUninit(req: *nt.NxIpDriver) void {
    if (is_open) {
        if (s_ops) |ops| {
            if (ops.close) |close_fn| {
                close_fn();
            }
        }
    }
    is_open = false;
    is_link_up = false;
    req.nx_ip_driver_status = nt.NX_SUCCESS;
}

fn handleSend(req: *nt.NxIpDriver) void {
    const pkt = req.nx_ip_driver_packet orelse {
        req.nx_ip_driver_status = nt.NX_NOT_SUCCESSFUL;
        return;
    };
    if (!is_open or !is_link_up) {
        common.packetTransmitRelease(pkt);
        req.nx_ip_driver_status = nt.NX_NOT_SUCCESSFUL;
        return;
    }
    common.writeEthHeader(&s_tx_staging, req, &s_local_mac);
    const body_len = common.packetToBuffer(pkt, s_tx_staging[common.hdr_bytes..]) orelse {
        common.packetTransmitRelease(pkt);
        req.nx_ip_driver_status = nt.NX_NOT_SUCCESSFUL;
        return;
    };
    const len = common.padRunt(&s_tx_staging, body_len + common.hdr_bytes);
    const err = callNetifSend(s_netif, &s_tx_staging, @truncate(len));
    common.packetTransmitRelease(pkt);
    req.nx_ip_driver_status = if (err == fw_core.err.ok) nt.NX_SUCCESS else nt.NX_NOT_SUCCESSFUL;
}

fn handleDeferredRx(req: *nt.NxIpDriver) void {
    if (req.nx_ip_driver_ptr == null or !is_open) {
        req.nx_ip_driver_status = nt.NX_NOT_SUCCESSFUL;
        return;
    }
    s_netif_iface = req.nx_ip_driver_interface;
    rxDrain();
    req.nx_ip_driver_status = nt.NX_SUCCESS;
}

fn handleGetStatus(req: *nt.NxIpDriver) void {
    const ret = req.nx_ip_driver_return_ptr orelse {
        req.nx_ip_driver_status = nt.NX_NOT_SUCCESSFUL;
        return;
    };
    if (!is_open) {
        ret.* = nt.NX_FALSE;
        req.nx_ip_driver_status = nt.NX_SUCCESS;
        return;
    }
    if (s_ops) |ops| {
        if (ops.link_up) |link_up_fn| {
            ret.* = if (link_up_fn()) nt.NX_TRUE else nt.NX_FALSE;
        } else {
            ret.* = if (is_link_up) nt.NX_TRUE else nt.NX_FALSE;
        }
    } else {
        ret.* = if (is_link_up) nt.NX_TRUE else nt.NX_FALSE;
    }
    req.nx_ip_driver_status = nt.NX_SUCCESS;
}

pub fn nx_ether_driver_netif_bind(
    netif: ?*const ra8_io.Netif,
    ops: ?*const nt.NxNetifBackendOps,
) u16 {
    if (netif == null or ops == null) return fw_core.err.null_ptr;
    if (is_open) return fw_core.err.busy;
    s_netif = netif;
    s_ops = ops;
    return fw_core.err.ok;
}

pub fn nx_ether_driver_netif(driver_req: ?*nt.NxIpDriver) callconv(.c) void {
    const req = driver_req orelse return;
    switch (req.nx_ip_driver_command) {
        nt.NX_LINK_INITIALIZE => handleInit(req),
        nt.NX_LINK_ENABLE => common.setLinkState(req, &is_link_up, true),
        nt.NX_LINK_DISABLE => common.setLinkState(req, &is_link_up, false),
        nt.NX_LINK_PACKET_SEND,
        nt.NX_LINK_PACKET_BROADCAST,
        nt.NX_LINK_ARP_SEND,
        nt.NX_LINK_ARP_RESPONSE_SEND,
        nt.NX_LINK_RARP_SEND,
        => handleSend(req),
        nt.NX_LINK_DEFERRED_PROCESSING => handleDeferredRx(req),
        nt.NX_LINK_GET_STATUS => handleGetStatus(req),
        nt.NX_LINK_UNINITIALIZE => handleUninit(req),
        nt.NX_LINK_MULTICAST_JOIN,
        nt.NX_LINK_MULTICAST_LEAVE,
        nt.NX_LINK_INTERFACE_ATTACH,
        nt.NX_LINK_INTERFACE_DETACH,
        nt.NX_LINK_SET_PHYSICAL_ADDRESS,
        => req.nx_ip_driver_status = nt.NX_SUCCESS,
        else => req.nx_ip_driver_status = nt.NX_NOT_SUCCESSFUL,
    }
}
