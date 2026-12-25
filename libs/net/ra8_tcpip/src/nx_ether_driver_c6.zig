//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NetX Duo network driver bound to the ESP32-C6 link (`fw_c6link`).

const fw_core = @import("fw_core");
const fw_c6link = @import("fw_c6link");
const nt = @import("net_types");
const common = @import("nx_ether_common");

extern fn ra8_esp_hosted_port_rx_pending() callconv(.c) bool;

const k_mtu: nt.ULONG = 1500;
const k_worker_stack_bytes: usize = 4096;
const k_worker_priority: nt.UINT = 4;
const k_worker_period_ticks: nt.ULONG = 1;
const k_poll_transactions: u16 = 1;

const nx_c6_diag_t = struct {
    tx_total: u32 = 0,
    tx_err: u32 = 0,
    rx_total: u32 = 0,
    rx_drop: u32 = 0,
    poll_total: u32 = 0,
};

var s_nx_c6_diag: nx_c6_diag_t = .{};
var s_c6_link: ?*fw_c6link.Link = null;
var s_c6_mtx: nt.TxMutex = .{};
var s_c6_mtx_made: u8 = 0;
var s_open: u8 = 0;
var s_link_up: u8 = 0;
var s_local_mac: [common.mac_len]u8 = @splat(0);
var s_mac_user_set: u8 = 0;
var s_tx_staging: [common.max_frame]u8 = @splat(0);
var s_rx_staging: [common.max_frame]u8 = @splat(0);

var s_rx_ip: ?*nt.NxIp = null;
var s_rx_iface: ?*nt.NxInterface = null;
var s_rx_thread: nt.TxThread = .{};
var s_rx_thread_stack: [k_worker_stack_bytes]u8 align(8) = @splat(0);
var s_rx_thread_made: u8 = 0;
var s_mutex_name = [_]u8{ 'c', '6', '_', 'w', 'i', 'r', 'e', 0 };
var s_rx_name = [_]u8{ 'c', '6', '_', 'n', 'x', '_', 'r', 'x', 0 };

pub export fn nx_ether_driver_c6_set_mac(mac: ?[*]const u8) callconv(.c) void {
    const src = mac orelse return;
    @memcpy(&s_local_mac, src[0..common.mac_len]);
    s_mac_user_set = 1;
}

pub export fn nx_ether_driver_c6_bind(link: ?*fw_c6link.Link) callconv(.c) void {
    const l = link orelse return;
    s_c6_link = l;
    if (s_c6_mtx_made == 0) {
        if (nt._txe_mutex_create(&s_c6_mtx, @ptrCast(&s_mutex_name), nt.TX_INHERIT, @intCast(@sizeOf(nt.TxMutex))) == nt.TX_SUCCESS) {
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
    const ip = s_rx_ip orelse {
        s_nx_c6_diag.rx_drop += 1;
        return;
    };
    const frame_ptr = frame orelse {
        s_nx_c6_diag.rx_drop += 1;
        return;
    };
    const pool = ip.nx_ip_default_packet_pool orelse {
        s_nx_c6_diag.rx_drop += 1;
        return;
    };
    var pkt_opt: ?*nt.NxPacket = null;
    if (nt.nx_packet_allocate(pool, &pkt_opt, nt.NX_RECEIVE_PACKET, nt.NX_NO_WAIT) != nt.NX_SUCCESS) {
        s_nx_c6_diag.rx_drop += 1;
        return;
    }
    const pkt = pkt_opt orelse {
        s_nx_c6_diag.rx_drop += 1;
        return;
    };
    const p = pkt.nx_packet_prepend_ptr orelse {
        common.packetRelease(pkt);
        _ = @atomicRmw(@TypeOf(s_nx_c6_diag.rx_drop), &s_nx_c6_diag.rx_drop, .Add, 1, .monotonic);
        return;
    };
    if (pkt.nx_packet_data_end) |de| {
        if (@intFromPtr(p) > @intFromPtr(de) or common.rx_align > @intFromPtr(de) - @intFromPtr(p)) {
            common.packetRelease(pkt);
            _ = @atomicRmw(@TypeOf(s_nx_c6_diag.rx_drop), &s_nx_c6_diag.rx_drop, .Add, 1, .monotonic);
            return;
        }
    }
    pkt.nx_packet_prepend_ptr = p + common.rx_align;
    pkt.nx_packet_append_ptr = pkt.nx_packet_prepend_ptr;
    if (nt.nx_packet_data_append(pkt, @constCast(frame_ptr), len, pool, nt.NX_NO_WAIT) != nt.NX_SUCCESS) {
        common.packetRelease(pkt);
        _ = @atomicRmw(@TypeOf(s_nx_c6_diag.rx_drop), &s_nx_c6_diag.rx_drop, .Add, 1, .monotonic);
        return;
    }
    common.setPacketInterface(pkt, s_rx_iface);
    if (common.dispatchToNetx(ip, pkt)) {
        s_nx_c6_diag.rx_total += 1;
    } else {
        s_nx_c6_diag.rx_drop += 1;
    }
}

fn rxWorkerEntry(_: nt.ULONG) callconv(.c) void {
    while (true) {
        var pumpable = true;
        if (s_open == 0) pumpable = false;
        if (s_c6_link == null) pumpable = false;
        if (s_c6_mtx_made == 0) pumpable = false;
        if (pumpable) pumpable = ra8_esp_hosted_port_rx_pending();
        if (pumpable) {
            _ = nt._tx_mutex_get(&s_c6_mtx, nt.TX_WAIT_FOREVER);
            _ = fw_c6link.abi.fw_c6link_poll(s_c6_link, k_poll_transactions, null);
            _ = nt._tx_mutex_put(&s_c6_mtx);
            s_nx_c6_diag.poll_total += 1;
        }
        _ = nt._tx_thread_sleep(k_worker_period_ticks);
    }
}

fn spawnRxWorker(ip: ?*nt.NxIp, iface: ?*nt.NxInterface) void {
    if (s_rx_thread_made != 0) return;
    s_rx_ip = ip;
    s_rx_iface = iface;
    const t = common.txThreadCreate(
        &s_rx_thread,
        @ptrCast(&s_rx_name),
        rxWorkerEntry,
        0,
        &s_rx_thread_stack[0],
        s_rx_thread_stack.len,
        k_worker_priority,
        k_worker_priority,
        nt.TX_NO_TIME_SLICE,
        nt.TX_AUTO_START,
    );
    if (t == nt.TX_SUCCESS) {
        s_rx_thread_made = 1;
    }
}

fn handleInit(req: *nt.NxIpDriver) void {
    const iface = req.nx_ip_driver_interface orelse {
        req.nx_ip_driver_status = nt.NX_NOT_SUCCESSFUL;
        return;
    };
    if (s_c6_link == null) {
        req.nx_ip_driver_status = nt.NX_NOT_SUCCESSFUL;
        return;
    }
    if (s_mac_user_set == 0) {
        common.unpackMac(iface, &s_local_mac);
    }
    common.stampMac(iface, &s_local_mac);
    iface.nx_interface_ip_mtu_size = k_mtu;
    iface.nx_interface_address_mapping_needed = nt.NX_TRUE;
    s_open = 1;
    spawnRxWorker(req.nx_ip_driver_ptr, iface);
    req.nx_ip_driver_status = nt.NX_SUCCESS;
}

fn sendBlocked(pkt: ?*nt.NxPacket) bool {
    var blocked = false;
    if (pkt == null) blocked = true;
    if (s_open == 0) blocked = true;
    if (s_link_up == 0) blocked = true;
    if (s_c6_mtx_made == 0) blocked = true;
    return blocked;
}

fn handleSend(req: *nt.NxIpDriver) void {
    const pkt_opt = req.nx_ip_driver_packet;
    if (sendBlocked(pkt_opt)) {
        if (pkt_opt) |p| common.packetTransmitRelease(p);
        s_nx_c6_diag.tx_err += 1;
        req.nx_ip_driver_status = nt.NX_NOT_SUCCESSFUL;
        return;
    }
    const pkt = pkt_opt orelse {
        s_nx_c6_diag.tx_err += 1;
        req.nx_ip_driver_status = nt.NX_NOT_SUCCESSFUL;
        return;
    };
    _ = nt._tx_mutex_get(&s_c6_mtx, nt.TX_WAIT_FOREVER);
    common.writeEthHeader(&s_tx_staging, req, &s_local_mac);
    const body_len = common.packetToBuffer(pkt, s_tx_staging[common.hdr_bytes..]) orelse {
        _ = nt._tx_mutex_put(&s_c6_mtx);
        common.packetTransmitRelease(pkt);
        _ = @atomicRmw(@TypeOf(s_nx_c6_diag.tx_err), &s_nx_c6_diag.tx_err, .Add, 1, .monotonic);
        req.nx_ip_driver_status = nt.NX_NOT_SUCCESSFUL;
        return;
    };
    const len = common.padRunt(&s_tx_staging, body_len + common.hdr_bytes);
    const err = fw_c6link.abi.fw_c6link_eth_send(s_c6_link, &s_tx_staging, @truncate(len));
    _ = nt._tx_mutex_put(&s_c6_mtx);
    common.packetTransmitRelease(pkt);
    if (err == fw_core.err.k_ra8_ok) {
        _ = @atomicRmw(@TypeOf(s_nx_c6_diag.tx_total), &s_nx_c6_diag.tx_total, .Add, 1, .monotonic);
        req.nx_ip_driver_status = nt.NX_SUCCESS;
    } else {
        _ = @atomicRmw(@TypeOf(s_nx_c6_diag.tx_err), &s_nx_c6_diag.tx_err, .Add, 1, .monotonic);
        req.nx_ip_driver_status = nt.NX_NOT_SUCCESSFUL;
    }
}

fn handleGetStatus(req: *nt.NxIpDriver) void {
    const ret = req.nx_ip_driver_return_ptr orelse {
        req.nx_ip_driver_status = nt.NX_NOT_SUCCESSFUL;
        return;
    };
    ret.* = if (s_link_up != 0) nt.NX_TRUE else nt.NX_FALSE;
    req.nx_ip_driver_status = nt.NX_SUCCESS;
}

pub export fn nx_ether_driver_c6(driver_req: ?*nt.NxIpDriver) callconv(.c) void {
    const req = driver_req orelse return;
    switch (req.nx_ip_driver_command) {
        nt.NX_LINK_INITIALIZE => handleInit(req),
        nt.NX_LINK_ENABLE => common.setLinkState(req, &s_link_up, 1),
        nt.NX_LINK_DISABLE => common.setLinkState(req, &s_link_up, 0),
        nt.NX_LINK_PACKET_SEND,
        nt.NX_LINK_PACKET_BROADCAST,
        nt.NX_LINK_ARP_SEND,
        nt.NX_LINK_ARP_RESPONSE_SEND,
        nt.NX_LINK_RARP_SEND,
        => handleSend(req),
        nt.NX_LINK_GET_STATUS => handleGetStatus(req),
        nt.NX_LINK_UNINITIALIZE => {
            s_open = 0;
            req.nx_ip_driver_status = nt.NX_SUCCESS;
        },
        nt.NX_LINK_MULTICAST_JOIN,
        nt.NX_LINK_MULTICAST_LEAVE,
        nt.NX_LINK_INTERFACE_ATTACH,
        nt.NX_LINK_INTERFACE_DETACH,
        nt.NX_LINK_SET_PHYSICAL_ADDRESS,
        => req.nx_ip_driver_status = nt.NX_SUCCESS,
        else => req.nx_ip_driver_status = nt.NX_NOT_SUCCESSFUL,
    }
}
