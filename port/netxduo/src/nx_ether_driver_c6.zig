//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NetX Duo network driver bound to the ESP32-C6 link (`ra8_c6link`).

const std = @import("std");
const c = @import("c");
const common = @import("internal/nx_ether_common.zig");
const C = common.Common(c);

const k_mtu: c.ULONG = 1500;
const k_worker_stack_bytes: usize = 4096;
const k_worker_priority: c.UINT = 4;
const k_worker_period_ticks: c.ULONG = 1;
const k_poll_transactions: u16 = 1;

const nx_c6_diag_t = struct {
    tx_total: u32 = 0,
    tx_err: u32 = 0,
    rx_total: u32 = 0,
    rx_drop: u32 = 0,
    poll_total: u32 = 0,
};

var s_nx_c6_diag: nx_c6_diag_t = .{};
var s_c6_link: ?*c.ra8_c6link_t = null;
var s_c6_mtx: c.TX_MUTEX = std.mem.zeroes(c.TX_MUTEX);
var s_c6_mtx_made: u8 = 0;
var s_open: u8 = 0;
var s_link_up: u8 = 0;
var s_local_mac: [common.mac_len]u8 = @splat(0);
var s_mac_user_set: u8 = 0;
var s_tx_staging: [common.max_frame]u8 = @splat(0);
var s_rx_staging: [common.max_frame]u8 = @splat(0);

var s_rx_ip: ?*c.NX_IP = null;
var s_rx_iface: ?*c.NX_INTERFACE = null;
var s_rx_thread: c.TX_THREAD = std.mem.zeroes(c.TX_THREAD);
var s_rx_thread_stack: [k_worker_stack_bytes]u8 align(8) = @splat(0);
var s_rx_thread_made: u8 = 0;
var s_mutex_name = [_]u8{ 'c', '6', '_', 'w', 'i', 'r', 'e', 0 };
var s_rx_name = [_]u8{ 'c', '6', '_', 'n', 'x', '_', 'r', 'x', 0 };

pub export fn nx_ether_driver_c6_set_mac(mac: ?[*]const u8) callconv(.c) void {
    const src = mac orelse return;
    @memcpy(&s_local_mac, src[0..common.mac_len]);
    s_mac_user_set = 1;
}

pub export fn nx_ether_driver_c6_bind(link: ?*c.ra8_c6link_t) callconv(.c) void {
    const l = link orelse return;
    s_c6_link = l;
    if (s_c6_mtx_made == 0) {
        if ((if (comptime @hasDecl(c, "_txe_mutex_create")) c._txe_mutex_create(&s_c6_mtx, @ptrCast(&s_mutex_name), c.TX_INHERIT, @intCast(@sizeOf(c.TX_MUTEX))) else c.tx_mutex_create(&s_c6_mtx, @ptrCast(&s_mutex_name), c.TX_INHERIT)) == c.TX_SUCCESS) {
            s_c6_mtx_made = 1;
        }
    }
}

fn rxAcceptable(frame: ?[*]const u8, len: u16) bool {
    if (s_rx_ip == null) return false;
    if (s_open == 0) return false;
    if (frame == null) return false;
    if (len < common.hdr_bytes or len > common.max_frame) return false;
    return true;
}

pub export fn nx_ether_driver_c6_rx(_: ?*anyopaque, frame: ?[*]const u8, len: u16) callconv(.c) void {
    if (!rxAcceptable(frame, len)) {
        s_nx_c6_diag.rx_drop += 1;
        return;
    }
    const ip = s_rx_ip.?;
    const pool = ip.*.nx_ip_default_packet_pool orelse {
        s_nx_c6_diag.rx_drop += 1;
        return;
    };
    var pkt_opt: ?*c.NX_PACKET = null;
    if (c.nx_packet_allocate(pool, &pkt_opt, c.NX_RECEIVE_PACKET, c.NX_NO_WAIT) != c.NX_SUCCESS) {
        s_nx_c6_diag.rx_drop += 1;
        return;
    }
    const pkt = pkt_opt orelse {
        s_nx_c6_diag.rx_drop += 1;
        return;
    };
    @memcpy(s_rx_staging[0..len], frame.?[0..len]);
    const p: [*]u8 = @ptrCast(pkt.*.nx_packet_prepend_ptr);
    pkt.*.nx_packet_prepend_ptr = @ptrCast(p + common.rx_align);
    pkt.*.nx_packet_append_ptr = pkt.*.nx_packet_prepend_ptr;
    if (c.nx_packet_data_append(pkt, &s_rx_staging[0], len, pool, c.NX_NO_WAIT) != c.NX_SUCCESS) {
        C.packetRelease(pkt);
        s_nx_c6_diag.rx_drop += 1;
        return;
    }
    C.setPacketInterface(@ptrCast(pkt), s_rx_iface);
    if (C.dispatchToNetx(ip, @ptrCast(pkt))) {
        s_nx_c6_diag.rx_total += 1;
    } else {
        s_nx_c6_diag.rx_drop += 1;
    }
}

fn rxWorkerEntry(_: c.ULONG) callconv(.c) void {
    while (true) {
        var pumpable = true;
        if (s_open == 0) pumpable = false;
        if (s_c6_link == null) pumpable = false;
        if (s_c6_mtx_made == 0) pumpable = false;
        if (pumpable) pumpable = c.ra8_esp_hosted_port_rx_pending();
        if (pumpable) {
            _ = c.tx_mutex_get(&s_c6_mtx, c.TX_WAIT_FOREVER);
            _ = c.ra8_c6link_poll(s_c6_link, k_poll_transactions, null);
            _ = c.tx_mutex_put(&s_c6_mtx);
            s_nx_c6_diag.poll_total += 1;
        }
        _ = c.tx_thread_sleep(k_worker_period_ticks);
    }
}

fn spawnRxWorker(ip: ?*c.NX_IP, iface: ?*c.NX_INTERFACE) void {
    if (s_rx_thread_made != 0) return;
    s_rx_ip = ip;
    s_rx_iface = iface;
    const t = C.txThreadCreate(
        &s_rx_thread,
        @ptrCast(&s_rx_name),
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

fn handleInit(req: *c.NX_IP_DRIVER) void {
    const iface = req.nx_ip_driver_interface orelse {
        req.nx_ip_driver_status = c.NX_NOT_SUCCESSFUL;
        return;
    };
    if (s_c6_link == null) {
        req.nx_ip_driver_status = c.NX_NOT_SUCCESSFUL;
        return;
    }
    if (s_mac_user_set == 0) {
        C.unpackMac(@ptrCast(iface), &s_local_mac);
    }
    C.stampMac(@ptrCast(iface), &s_local_mac);
    iface.*.nx_interface_ip_mtu_size = k_mtu;
    iface.*.nx_interface_address_mapping_needed = c.NX_TRUE;
    s_open = 1;
    spawnRxWorker(req.nx_ip_driver_ptr, iface);
    req.nx_ip_driver_status = c.NX_SUCCESS;
}

fn sendBlocked(pkt: ?*c.NX_PACKET) bool {
    var blocked = false;
    if (pkt == null) blocked = true;
    if (s_open == 0) blocked = true;
    if (s_link_up == 0) blocked = true;
    if (s_c6_mtx_made == 0) blocked = true;
    return blocked;
}

fn handleSend(req: *c.NX_IP_DRIVER) void {
    const pkt = req.nx_ip_driver_packet;
    if (sendBlocked(pkt)) {
        if (pkt) |p| C.packetTransmitRelease(p);
        s_nx_c6_diag.tx_err += 1;
        req.nx_ip_driver_status = c.NX_NOT_SUCCESSFUL;
        return;
    }
    C.writeEthHeader(&s_tx_staging, req, &s_local_mac);
    const body_len = C.packetToBuffer(@ptrCast(pkt.?), s_tx_staging[common.hdr_bytes..]) orelse {
        C.packetTransmitRelease(pkt.?);
        s_nx_c6_diag.tx_err += 1;
        req.nx_ip_driver_status = c.NX_NOT_SUCCESSFUL;
        return;
    };
    const len = C.padRunt(&s_tx_staging, body_len + common.hdr_bytes);
    _ = c.tx_mutex_get(&s_c6_mtx, c.TX_WAIT_FOREVER);
    const err = c.ra8_c6link_eth_send(s_c6_link, &s_tx_staging[0], @truncate(len));
    _ = c.tx_mutex_put(&s_c6_mtx);
    C.packetTransmitRelease(pkt.?);
    if (err == c.k_ra8_ok) {
        s_nx_c6_diag.tx_total += 1;
        req.nx_ip_driver_status = c.NX_SUCCESS;
    } else {
        s_nx_c6_diag.tx_err += 1;
        req.nx_ip_driver_status = c.NX_NOT_SUCCESSFUL;
    }
}

fn handleGetStatus(req: *c.NX_IP_DRIVER) void {
    const ret = req.nx_ip_driver_return_ptr orelse {
        req.nx_ip_driver_status = c.NX_NOT_SUCCESSFUL;
        return;
    };
    ret.* = if (s_link_up != 0) c.NX_TRUE else c.NX_FALSE;
    req.nx_ip_driver_status = c.NX_SUCCESS;
}

pub export fn nx_ether_driver_c6(driver_req: ?*c.NX_IP_DRIVER) callconv(.c) void {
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
        c.NX_LINK_GET_STATUS => handleGetStatus(req),
        c.NX_LINK_UNINITIALIZE => {
            s_open = 0;
            req.nx_ip_driver_status = c.NX_SUCCESS;
        },
        c.NX_LINK_MULTICAST_JOIN,
        c.NX_LINK_MULTICAST_LEAVE,
        c.NX_LINK_INTERFACE_ATTACH,
        c.NX_LINK_INTERFACE_DETACH,
        c.NX_LINK_SET_PHYSICAL_ADDRESS,
        => req.nx_ip_driver_status = c.NX_SUCCESS,
        else => req.nx_ip_driver_status = c.NX_NOT_SUCCESSFUL,
    }
}
