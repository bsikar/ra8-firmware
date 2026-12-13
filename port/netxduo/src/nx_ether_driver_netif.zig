//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unified NetX Duo link driver over the RA8 `ra8_io_netif` seam.

const std = @import("std");
const c = @import("c");
const common = @import("internal/nx_ether_common.zig");
const C = common.Common(c);

const k_worker_stack_bytes: usize = 4096;
const k_worker_priority: c.UINT = 4;
const k_worker_period_ticks: c.ULONG = 1;

var s_netif: ?*const c.ra8_io_netif_t = null;
var s_ops: ?*const c.nx_netif_backend_ops_t = null;
var s_open: u8 = 0;
var s_link_up: u8 = 0;
var s_local_mac: [common.mac_len]u8 = @splat(0);
var s_local_mac_user_set: u8 = 0;

var s_rx_thread: c.TX_THREAD = std.mem.zeroes(c.TX_THREAD);
var s_rx_thread_stack: [k_worker_stack_bytes]u8 align(8) = @splat(0);
var s_netif_ip: ?*c.NX_IP = null;
var s_netif_iface: ?*c.NX_INTERFACE = null;
var s_rx_thread_made: u8 = 0;
var s_thread_name = [_]u8{ 'r', 'a', '8', '_', 'n', 'e', 't', 'i', 'f', '_', 'r', 'x', 0 };
var s_rx_frame: [common.max_frame]u8 = @splat(0);
var s_tx_staging: [common.max_frame]u8 = @splat(0);

fn rxPacket(pool: *c.NX_PACKET_POOL, frame: []const u8) ?*c.NX_PACKET {
    var pkt_opt: ?*c.NX_PACKET = null;
    if (c.nx_packet_allocate(pool, &pkt_opt, c.NX_RECEIVE_PACKET, c.NX_NO_WAIT) != c.NX_SUCCESS) {
        return null;
    }
    const pkt = pkt_opt orelse return null;
    const p: [*]u8 = @ptrCast(pkt.*.nx_packet_prepend_ptr);
    pkt.*.nx_packet_prepend_ptr = @ptrCast(p + common.rx_align);
    pkt.*.nx_packet_append_ptr = pkt.*.nx_packet_prepend_ptr;
    if (c.nx_packet_data_append(pkt, @ptrCast(@constCast(frame.ptr)), @intCast(frame.len), pool, c.NX_NO_WAIT) != c.NX_SUCCESS) {
        C.packetRelease(pkt);
        return null;
    }
    C.setPacketInterface(@ptrCast(pkt), s_netif_iface);
    return pkt;
}

fn rxDrain() void {
    const ip = s_netif_ip orelse return;
    const pool = ip.*.nx_ip_default_packet_pool orelse return;
    while (true) {
        var len: u16 = common.max_frame;
        if (c.ra8_io_netif_poll(s_netif, &s_rx_frame[0], &len) != c.k_ra8_ok or len == 0) {
            break;
        }
        const pkt = rxPacket(pool, s_rx_frame[0..len]) orelse continue;
        _ = C.dispatchToNetx(ip, @ptrCast(pkt));
    }
}

fn rxWorkerEntry(_: c.ULONG) callconv(.c) void {
    while (true) {
        if (s_netif_ip != null and s_open != 0) {
            rxDrain();
        }
        _ = c.tx_thread_sleep(k_worker_period_ticks);
    }
}

fn spawnRxWorker(ip: ?*c.NX_IP, iface: ?*c.NX_INTERFACE) void {
    if (s_rx_thread_made != 0) return;
    s_netif_ip = ip;
    s_netif_iface = iface;
    const t = C.txThreadCreate(
        &s_rx_thread,
        @ptrCast(&s_thread_name),
        rxWorkerEntry,
        0,
        &s_rx_thread_stack[0],
        s_rx_thread_stack.len,
        k_worker_priority,
        k_worker_priority,
        c.TX_NO_TIME_SLICE,
        c.TX_AUTO_START,
    );
    if (t == c.TX_SUCCESS) {
        s_rx_thread_made = 1;
    }
}

pub export fn nx_ether_driver_netif_set_mac(mac: ?[*]const u8) callconv(.c) void {
    const src = mac orelse return;
    @memcpy(&s_local_mac, src[0..common.mac_len]);
    s_local_mac_user_set = 1;
}

fn handleInit(req: *c.NX_IP_DRIVER) void {
    const iface = req.nx_ip_driver_interface orelse {
        req.nx_ip_driver_status = c.NX_NOT_SUCCESSFUL;
        return;
    };
    const ops = s_ops orelse {
        req.nx_ip_driver_status = c.NX_NOT_SUCCESSFUL;
        return;
    };
    if (s_netif == null) {
        req.nx_ip_driver_status = c.NX_NOT_SUCCESSFUL;
        return;
    }
    if (s_local_mac_user_set == 0) {
        C.unpackMac(@ptrCast(iface), &s_local_mac);
    }
    C.stampMac(@ptrCast(iface), &s_local_mac);
    if (ops.open.?(&s_local_mac[0]) != c.k_ra8_ok) {
        req.nx_ip_driver_status = c.NX_NOT_SUCCESSFUL;
        return;
    }
    s_open = 1;
    iface.*.nx_interface_ip_mtu_size = ops.mtu;
    iface.*.nx_interface_address_mapping_needed = c.NX_TRUE;
    spawnRxWorker(req.nx_ip_driver_ptr, iface);
    req.nx_ip_driver_status = c.NX_SUCCESS;
}

fn handleUninit(req: *c.NX_IP_DRIVER) void {
    if (s_open != 0) {
        if (s_ops) |ops| {
            if (ops.close) |close_fn| {
                close_fn();
            }
        }
    }
    s_open = 0;
    s_link_up = 0;
    req.nx_ip_driver_status = c.NX_SUCCESS;
}

fn handleSend(req: *c.NX_IP_DRIVER) void {
    const pkt = req.nx_ip_driver_packet;
    if (pkt == null or s_open == 0 or s_link_up == 0) {
        if (pkt) |p| C.packetTransmitRelease(p);
        req.nx_ip_driver_status = c.NX_NOT_SUCCESSFUL;
        return;
    }
    C.writeEthHeader(&s_tx_staging, req, &s_local_mac);
    const body_len = C.packetToBuffer(@ptrCast(pkt.?), s_tx_staging[common.hdr_bytes..]) orelse {
        C.packetTransmitRelease(pkt.?);
        req.nx_ip_driver_status = c.NX_NOT_SUCCESSFUL;
        return;
    };
    const len = C.padRunt(&s_tx_staging, body_len + common.hdr_bytes);
    const err = c.ra8_io_netif_send(s_netif, &s_tx_staging[0], @truncate(len));
    C.packetTransmitRelease(pkt.?);
    req.nx_ip_driver_status = if (err == c.k_ra8_ok) c.NX_SUCCESS else c.NX_NOT_SUCCESSFUL;
}

fn handleDeferredRx(req: *c.NX_IP_DRIVER) void {
    if (req.nx_ip_driver_ptr == null or s_open == 0) {
        req.nx_ip_driver_status = c.NX_NOT_SUCCESSFUL;
        return;
    }
    s_netif_iface = req.nx_ip_driver_interface;
    rxDrain();
    req.nx_ip_driver_status = c.NX_SUCCESS;
}

fn handleGetStatus(req: *c.NX_IP_DRIVER) void {
    const ret = req.nx_ip_driver_return_ptr orelse {
        req.nx_ip_driver_status = c.NX_NOT_SUCCESSFUL;
        return;
    };
    if (s_open == 0) {
        ret.* = c.NX_FALSE;
        req.nx_ip_driver_status = c.NX_SUCCESS;
        return;
    }
    if (s_ops.?.link_up) |link_up_fn| {
        ret.* = if (link_up_fn()) c.NX_TRUE else c.NX_FALSE;
    } else {
        ret.* = if (s_link_up != 0) c.NX_TRUE else c.NX_FALSE;
    }
    req.nx_ip_driver_status = c.NX_SUCCESS;
}

pub export fn nx_ether_driver_netif_bind(
    netif: ?*const c.ra8_io_netif_t,
    ops: ?*const c.nx_netif_backend_ops_t,
) callconv(.c) c.ra8_err_t {
    if (netif == null or ops == null) return c.k_ra8_err_null_ptr;
    if (s_open != 0) return c.k_ra8_err_busy;
    s_netif = netif;
    s_ops = ops;
    return c.k_ra8_ok;
}

pub export fn nx_ether_driver_netif(driver_req: ?*c.NX_IP_DRIVER) callconv(.c) void {
    const req = driver_req orelse return;
    switch (req.nx_ip_driver_command) {
        c.NX_LINK_INITIALIZE => handleInit(req),
        c.NX_LINK_ENABLE => C.setLinkState(req, &s_link_up, 1),
        c.NX_LINK_DISABLE => C.setLinkState(req, &s_link_up, 0),
        c.NX_LINK_PACKET_SEND,
        c.NX_LINK_PACKET_BROADCAST,
        c.NX_LINK_ARP_SEND,
        c.NX_LINK_ARP_RESPONSE_SEND,
        c.NX_LINK_RARP_SEND,
        => handleSend(req),
        c.NX_LINK_DEFERRED_PROCESSING => handleDeferredRx(req),
        c.NX_LINK_GET_STATUS => handleGetStatus(req),
        c.NX_LINK_UNINITIALIZE => handleUninit(req),
        c.NX_LINK_MULTICAST_JOIN,
        c.NX_LINK_MULTICAST_LEAVE,
        c.NX_LINK_INTERFACE_ATTACH,
        c.NX_LINK_INTERFACE_DETACH,
        c.NX_LINK_SET_PHYSICAL_ADDRESS,
        => req.nx_ip_driver_status = c.NX_SUCCESS,
        else => req.nx_ip_driver_status = c.NX_NOT_SUCCESSFUL,
    }
}
