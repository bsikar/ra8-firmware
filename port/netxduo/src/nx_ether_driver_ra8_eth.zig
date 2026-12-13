//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NetX Duo network driver bridging onto the RA8 `ra8_eth` frame API.

const std = @import("std");
const c = @import("c");
const common = @import("internal/nx_ether_common.zig");
const C = common.Common(c);

const k_mtu: c.ULONG = 128;
const k_worker_stack_bytes: usize = 4096;
const k_worker_priority: c.UINT = 4;
const k_worker_period_ticks: c.ULONG = 1;
const k_link_poll_period_ticks: u32 = 25;

pub const nx_ether_diag_t = extern struct {
    dispatch_total: u32,
    init_total: u32,
    enable_total: u32,
    send_total: u32,
    rx_total: u32,
    status_total: u32,
    last_cmd: u32,
    init_last_status: u32,
    send_last_status: u32,
    enable_last_link_up: u32,
    init_ra8_eth_open_err: u32,
    init_iface_null_hits: u32,
};

pub export var g_nx_ether_diag: nx_ether_diag_t = std.mem.zeroes(nx_ether_diag_t);

var s_tx_staging: [common.max_frame]u8 = @splat(0);
var s_rx_staging: [common.max_frame]u8 = @splat(0);
var s_ra8_eth_open: u8 = 0;
var s_link_up: u8 = 0;
var s_local_mac: [common.mac_len]u8 = @splat(0);
var s_local_mac_user_set: u8 = 0;

var s_rx_thread: c.TX_THREAD = std.mem.zeroes(c.TX_THREAD);
var s_rx_thread_stack: [k_worker_stack_bytes]u8 align(8) = @splat(0);
var s_rx_ip: ?*c.NX_IP = null;
var s_rx_iface: ?*c.NX_INTERFACE = null;
var s_rx_thread_made: u8 = 0;
var s_rx_link_synced: u8 = 0;
var s_rx_link_poll_cnt: u32 = 0;
var s_thread_name = [_]u8{ 'r', 'a', '8', '_', 'e', 't', 'h', '_', 'r', 'x', 0 };

pub export fn nx_ether_driver_ra8_eth_set_mac(mac: ?[*]const u8) callconv(.c) void {
    const src = mac orelse return;
    @memcpy(&s_local_mac, src[0..common.mac_len]);
    s_local_mac_user_set = 1;
}

fn drainRxRing(ip: *c.NX_IP, iface: ?*c.NX_INTERFACE, align_prepend: bool, count_rx: bool) void {
    const pool = ip.*.nx_ip_default_packet_pool orelse return;
    while (true) {
        var got: u32 = 0;
        if (c.ra8_eth_read(&s_rx_staging[0], s_rx_staging.len, &got) != c.k_ra8_ok or got == 0) {
            break;
        }
        var pkt_opt: ?*c.NX_PACKET = null;
        if (c.nx_packet_allocate(pool, &pkt_opt, c.NX_RECEIVE_PACKET, c.NX_NO_WAIT) != c.NX_SUCCESS) {
            continue;
        }
        const pkt = pkt_opt orelse continue;
        if (align_prepend) {
            const p: [*]u8 = @ptrCast(pkt.*.nx_packet_prepend_ptr);
            pkt.*.nx_packet_prepend_ptr = @ptrCast(p + common.rx_align);
            pkt.*.nx_packet_append_ptr = pkt.*.nx_packet_prepend_ptr;
        }
        if (c.nx_packet_data_append(pkt, &s_rx_staging[0], got, pool, c.NX_NO_WAIT) != c.NX_SUCCESS) {
            C.packetRelease(pkt);
            continue;
        }
        C.setPacketInterface(@ptrCast(pkt), iface);
        _ = C.dispatchToNetx(ip, @ptrCast(pkt));
        if (count_rx) {
            g_nx_ether_diag.rx_total += 1;
        }
    }
}

fn pollLinkSync() void {
    if ((s_rx_link_poll_cnt % k_link_poll_period_ticks) == 0) {
        var link = std.mem.zeroes(c.ra8_eth_link_t);
        if (c.ra8_eth_link_status(&link) == c.k_ra8_ok and link.link_up != 0) {
            s_rx_link_synced = 1;
        }
    }
    s_rx_link_poll_cnt += 1;
}

fn rxWorkerEntry(_: c.ULONG) callconv(.c) void {
    while (true) {
        if (s_rx_ip) |ip| {
            if (s_ra8_eth_open != 0) {
                if (s_rx_link_synced == 0) {
                    pollLinkSync();
                }
                drainRxRing(ip, s_rx_iface, true, true);
            }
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

fn handleInit(req: *c.NX_IP_DRIVER) void {
    const iface = req.nx_ip_driver_interface orelse {
        g_nx_ether_diag.init_iface_null_hits += 1;
        req.nx_ip_driver_status = c.NX_NOT_SUCCESSFUL;
        return;
    };
    if (s_local_mac_user_set == 0) {
        C.unpackMac(@ptrCast(iface), &s_local_mac);
    }
    C.stampMac(@ptrCast(iface), &s_local_mac);

    var cfg = std.mem.zeroes(c.ra8_eth_cfg_t);
    cfg.channel = 1;
    @memcpy(&cfg.mac_address, &s_local_mac);

    const err = c.ra8_eth_open(&cfg);
    g_nx_ether_diag.init_ra8_eth_open_err = @intCast(err);
    if (err != c.k_ra8_ok) {
        req.nx_ip_driver_status = c.NX_NOT_SUCCESSFUL;
        return;
    }
    s_ra8_eth_open = 1;
    s_rx_link_synced = 0;
    s_rx_link_poll_cnt = 0;
    iface.*.nx_interface_ip_mtu_size = k_mtu;
    iface.*.nx_interface_address_mapping_needed = c.NX_TRUE;
    spawnRxWorker(req.nx_ip_driver_ptr, iface);
    req.nx_ip_driver_status = c.NX_SUCCESS;
}

fn handleUninit(req: *c.NX_IP_DRIVER) void {
    if (s_ra8_eth_open != 0) {
        _ = c.ra8_eth_close();
        s_ra8_eth_open = 0;
    }
    s_link_up = 0;
    s_rx_link_synced = 0;
    s_rx_link_poll_cnt = 0;
    req.nx_ip_driver_status = c.NX_SUCCESS;
}

fn handleSend(req: *c.NX_IP_DRIVER) void {
    const pkt = req.nx_ip_driver_packet;
    if (pkt == null or s_ra8_eth_open == 0 or s_link_up == 0) {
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
    const err = c.ra8_eth_write(&s_tx_staging[0], len);
    C.packetTransmitRelease(pkt.?);
    req.nx_ip_driver_status = if (err == c.k_ra8_ok) c.NX_SUCCESS else c.NX_NOT_SUCCESSFUL;
}

fn handleDeferredRx(req: *c.NX_IP_DRIVER) void {
    const ip = req.nx_ip_driver_ptr orelse {
        req.nx_ip_driver_status = c.NX_NOT_SUCCESSFUL;
        return;
    };
    if (s_ra8_eth_open == 0 or ip.*.nx_ip_default_packet_pool == null) {
        req.nx_ip_driver_status = c.NX_NOT_SUCCESSFUL;
        return;
    }
    drainRxRing(ip, req.nx_ip_driver_interface, false, false);
    req.nx_ip_driver_status = c.NX_SUCCESS;
}

fn handleGetStatus(req: *c.NX_IP_DRIVER) void {
    const ret = req.nx_ip_driver_return_ptr orelse {
        req.nx_ip_driver_status = c.NX_NOT_SUCCESSFUL;
        return;
    };
    if (s_ra8_eth_open == 0) {
        ret.* = c.NX_FALSE;
        req.nx_ip_driver_status = c.NX_SUCCESS;
        return;
    }
    var link = std.mem.zeroes(c.ra8_eth_link_t);
    if (c.ra8_eth_link_status(&link) != c.k_ra8_ok) {
        ret.* = c.NX_FALSE;
        req.nx_ip_driver_status = c.NX_NOT_SUCCESSFUL;
        return;
    }
    ret.* = if (link.link_up != 0) c.NX_TRUE else c.NX_FALSE;
    req.nx_ip_driver_status = c.NX_SUCCESS;
}

pub export fn nx_ether_driver_ra8_eth(driver_req: ?*c.NX_IP_DRIVER) callconv(.c) void {
    const req = driver_req orelse return;
    g_nx_ether_diag.dispatch_total += 1;
    g_nx_ether_diag.last_cmd = @intCast(req.nx_ip_driver_command);

    switch (req.nx_ip_driver_command) {
        c.NX_LINK_INITIALIZE => {
            g_nx_ether_diag.init_total += 1;
            handleInit(req);
            g_nx_ether_diag.init_last_status = @intCast(req.nx_ip_driver_status);
        },
        c.NX_LINK_ENABLE => {
            g_nx_ether_diag.enable_total += 1;
            g_nx_ether_diag.enable_last_link_up = 1;
            C.setLinkState(req, &s_link_up, 1);
        },
        c.NX_LINK_DISABLE => {
            g_nx_ether_diag.enable_last_link_up = 0;
            C.setLinkState(req, &s_link_up, 0);
        },
        c.NX_LINK_PACKET_SEND,
        c.NX_LINK_PACKET_BROADCAST,
        c.NX_LINK_ARP_SEND,
        c.NX_LINK_ARP_RESPONSE_SEND,
        c.NX_LINK_RARP_SEND,
        => {
            g_nx_ether_diag.send_total += 1;
            handleSend(req);
            g_nx_ether_diag.send_last_status = @intCast(req.nx_ip_driver_status);
        },
        c.NX_LINK_DEFERRED_PROCESSING => {
            g_nx_ether_diag.rx_total += 1;
            handleDeferredRx(req);
        },
        c.NX_LINK_GET_STATUS => {
            g_nx_ether_diag.status_total += 1;
            handleGetStatus(req);
        },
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
