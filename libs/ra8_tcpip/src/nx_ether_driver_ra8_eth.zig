//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NetX Duo network driver bridging onto the RA8 `ra8_eth` frame API.

const std = @import("std");
const fw_core = @import("fw_core");
const ra8_hal = @import("ra8_hal");
const nt = @import("net_types");
const common = @import("nx_ether_common");

/// IP payload MTU matching Ethernet capacity (`max_frame - hdr_bytes` = 1500) and TCP MSS 1460.
const k_mtu: nt.ULONG = common.max_frame - common.hdr_bytes;
const k_worker_stack_bytes: usize = 4096;
const k_worker_priority: nt.UINT = 4;
const k_worker_period_ticks: nt.ULONG = 1;
const k_link_poll_period_ticks: u32 = 25;
const k_max_rx_drain_burst: usize = 64;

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

var s_rx_thread: nt.TxThread = .{};
var s_rx_thread_stack: [k_worker_stack_bytes]u8 align(8) = @splat(0);
var s_rx_ip: ?*nt.NxIp = null;
var s_rx_iface: ?*nt.NxInterface = null;
var s_rx_thread_made: u8 = 0;
var s_rx_link_synced: u8 = 0;
var s_rx_link_poll_cnt: u32 = 0;
var s_thread_name = [_]u8{ 'r', 'a', '8', '_', 'e', 't', 'h', '_', 'r', 'x', 0 };

var s_tx_mtx: nt.TxMutex = .{};
var s_tx_mtx_made: u8 = 0;
var s_tx_mtx_name = [_]u8{ 'r', 'a', '8', '_', 'e', 't', 'h', '_', 't', 'x', 0 };

var s_rx_mtx: nt.TxMutex = .{};
var s_rx_mtx_made: u8 = 0;
var s_rx_mtx_name = [_]u8{ 'r', 'a', '8', '_', 'e', 't', 'h', '_', 'r', 'x', '_', 'm', 0 };

fn ensureMutex(mtx: *nt.TxMutex, name: [*]u8, made: *u8) bool {
    if (@atomicLoad(u8, made, .acquire) != 0) return true;
    if (nt._txe_mutex_create(mtx, @ptrCast(name), nt.TX_INHERIT, @intCast(@sizeOf(nt.TxMutex))) == nt.TX_SUCCESS) {
        @atomicStore(u8, made, 1, .release);
        return true;
    }
    return false;
}

fn ensureDriverMutexes() bool {
    return ensureMutex(&s_tx_mtx, &s_tx_mtx_name, &s_tx_mtx_made) and
        ensureMutex(&s_rx_mtx, &s_rx_mtx_name, &s_rx_mtx_made);
}

fn sendGuardBlocked(has_pkt: bool, is_open: bool, link_up: bool, mtx_made: bool) bool {
    return !has_pkt or !is_open or !link_up or !mtx_made;
}

pub export fn nx_ether_driver_ra8_eth_set_mac(mac: ?[*]const u8) callconv(.c) void {
    const src = mac orelse return;
    @memcpy(&s_local_mac, src[0..common.mac_len]);
    s_local_mac_user_set = 1;
}

const PopRxResult = union(enum) { empty, drop, packet: *nt.NxPacket };

fn popRxPacket(pool: *nt.NxPacketPool, align_prepend: bool) PopRxResult {
    if (@atomicLoad(u8, &s_rx_mtx_made, .acquire) == 0) return .empty;
    _ = nt._tx_mutex_get(&s_rx_mtx, nt.TX_WAIT_FOREVER);
    defer _ = nt._tx_mutex_put(&s_rx_mtx);
    if (@atomicLoad(u8, &s_ra8_eth_open, .acquire) == 0) return .empty;
    var got: u32 = 0;
    if (ra8_hal.abi.ra8_eth_read(&s_rx_staging, s_rx_staging.len, &got) != fw_core.err.k_ra8_ok or got == 0 or got > s_rx_staging.len) {
        return .empty;
    }
    var pkt_opt: ?*nt.NxPacket = null;
    if (nt.nx_packet_allocate(pool, &pkt_opt, nt.NX_RECEIVE_PACKET, nt.NX_NO_WAIT) != nt.NX_SUCCESS) {
        return .drop;
    }
    const pkt = pkt_opt orelse return .drop;
    if (align_prepend) {
        const p = pkt.nx_packet_prepend_ptr orelse {
            common.packetRelease(pkt);
            return .drop;
        };
        pkt.nx_packet_prepend_ptr = p + common.rx_align;
        pkt.nx_packet_append_ptr = pkt.nx_packet_prepend_ptr;
    }
    if (nt.nx_packet_data_append(pkt, &s_rx_staging[0], got, pool, nt.NX_NO_WAIT) != nt.NX_SUCCESS) {
        common.packetRelease(pkt);
        return .drop;
    }
    return .{ .packet = pkt };
}

fn drainRxRing(ip: *nt.NxIp, iface: ?*nt.NxInterface, align_prepend: bool, count_rx: bool) void {
    const pool = ip.nx_ip_default_packet_pool orelse return;
    var budget: usize = k_max_rx_drain_burst;
    while (budget > 0) : (budget -= 1) {
        const pkt = switch (popRxPacket(pool, align_prepend)) {
            .empty => break,
            .drop => continue,
            .packet => |p| p,
        };
        common.setPacketInterface(pkt, iface);
        _ = common.dispatchToNetx(ip, pkt);
        if (count_rx) _ = @atomicRmw(u32, &g_nx_ether_diag.rx_total, .Add, 1, .monotonic);
    }
}

fn pollLinkSync() void {
    if ((s_rx_link_poll_cnt % k_link_poll_period_ticks) == 0) {
        var link: ra8_hal.eth.Link = .{};
        if (ra8_hal.abi.ra8_eth_link_status(&link) == fw_core.err.k_ra8_ok and link.link_up != 0) {
            s_rx_link_synced = 1;
        }
    }
    s_rx_link_poll_cnt +%= 1;
}

fn rxWorkerEntry(_: nt.ULONG) callconv(.c) void {
    while (true) {
        if (s_rx_ip) |ip| {
            if (@atomicLoad(u8, &s_ra8_eth_open, .acquire) != 0) {
                if (s_rx_link_synced == 0) {
                    pollLinkSync();
                }
                drainRxRing(ip, s_rx_iface, true, true);
            }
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
        @ptrCast(&s_thread_name),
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
        g_nx_ether_diag.init_iface_null_hits +|= 1;
        req.nx_ip_driver_status = nt.NX_NOT_SUCCESSFUL;
        return;
    };
    if (s_local_mac_user_set == 0) {
        common.unpackMac(iface, &s_local_mac);
    }
    common.stampMac(iface, &s_local_mac);

    var cfg: ra8_hal.eth.Cfg = .{};
    cfg.channel = 1;
    @memcpy(&cfg.mac_address, &s_local_mac);

    if (!ensureDriverMutexes()) {
        req.nx_ip_driver_status = nt.NX_NOT_SUCCESSFUL;
        return;
    }
    const err = ra8_hal.abi.ra8_eth_open(&cfg);
    g_nx_ether_diag.init_ra8_eth_open_err = @intCast(err);
    if (err != fw_core.err.k_ra8_ok) {
        req.nx_ip_driver_status = nt.NX_NOT_SUCCESSFUL;
        return;
    }
    @atomicStore(u8, &s_ra8_eth_open, 1, .release);
    s_rx_link_synced = 0;
    s_rx_link_poll_cnt = 0;
    iface.nx_interface_ip_mtu_size = k_mtu;
    iface.nx_interface_address_mapping_needed = nt.NX_TRUE;
    spawnRxWorker(req.nx_ip_driver_ptr, iface);
    req.nx_ip_driver_status = nt.NX_SUCCESS;
}

fn handleUninit(req: *nt.NxIpDriver) void {
    @atomicStore(u8, &s_link_up, 0, .release);
    if (@atomicRmw(u8, &s_ra8_eth_open, .Xchg, 0, .acq_rel) != 0) {
        if (@atomicLoad(u8, &s_rx_mtx_made, .acquire) != 0) {
            _ = nt._tx_mutex_get(&s_rx_mtx, nt.TX_WAIT_FOREVER);
            _ = nt._tx_mutex_put(&s_rx_mtx);
        }
        if (@atomicLoad(u8, &s_tx_mtx_made, .acquire) != 0) {
            _ = nt._tx_mutex_get(&s_tx_mtx, nt.TX_WAIT_FOREVER);
            _ = nt._tx_mutex_put(&s_tx_mtx);
        }
        _ = ra8_hal.abi.ra8_eth_close();
    }
    s_rx_link_synced = 0;
    s_rx_link_poll_cnt = 0;
    req.nx_ip_driver_status = nt.NX_SUCCESS;
}

fn handleSend(req: *nt.NxIpDriver) void {
    const pkt = req.nx_ip_driver_packet orelse {
        req.nx_ip_driver_status = nt.NX_NOT_SUCCESSFUL;
        return;
    };
    const is_open = @atomicLoad(u8, &s_ra8_eth_open, .acquire) != 0;
    const link_up = @atomicLoad(u8, &s_link_up, .acquire) != 0;
    const mtx_made = @atomicLoad(u8, &s_tx_mtx_made, .acquire) != 0;
    if (sendGuardBlocked(true, is_open, link_up, mtx_made)) {
        common.packetTransmitRelease(pkt);
        req.nx_ip_driver_status = nt.NX_NOT_SUCCESSFUL;
        return;
    }
    var err: u16 = fw_core.err.k_ra8_err_invalid_arg;
    var ok = false;
    {
        _ = nt._tx_mutex_get(&s_tx_mtx, nt.TX_WAIT_FOREVER);
        defer _ = nt._tx_mutex_put(&s_tx_mtx);
        common.writeEthHeader(&s_tx_staging, req, &s_local_mac);
        if (common.packetToBuffer(pkt, s_tx_staging[common.hdr_bytes..])) |body_len| {
            const len = common.padRunt(&s_tx_staging, body_len + common.hdr_bytes);
            err = ra8_hal.abi.ra8_eth_write(&s_tx_staging, len);
            ok = true;
        }
    }
    common.packetTransmitRelease(pkt);
    req.nx_ip_driver_status = if (ok and err == fw_core.err.k_ra8_ok) nt.NX_SUCCESS else nt.NX_NOT_SUCCESSFUL;
}

fn handleDeferredRx(req: *nt.NxIpDriver) void {
    const ip = req.nx_ip_driver_ptr orelse {
        req.nx_ip_driver_status = nt.NX_NOT_SUCCESSFUL;
        return;
    };
    if (@atomicLoad(u8, &s_ra8_eth_open, .acquire) == 0 or ip.nx_ip_default_packet_pool == null) {
        req.nx_ip_driver_status = nt.NX_NOT_SUCCESSFUL;
        return;
    }
    drainRxRing(ip, req.nx_ip_driver_interface, false, false);
    req.nx_ip_driver_status = nt.NX_SUCCESS;
}

fn handleGetStatus(req: *nt.NxIpDriver) void {
    const ret = req.nx_ip_driver_return_ptr orelse {
        req.nx_ip_driver_status = nt.NX_NOT_SUCCESSFUL;
        return;
    };
    if (@atomicLoad(u8, &s_ra8_eth_open, .acquire) == 0) {
        ret.* = nt.NX_FALSE;
        req.nx_ip_driver_status = nt.NX_SUCCESS;
        return;
    }
    var link: ra8_hal.eth.Link = .{};
    if (ra8_hal.abi.ra8_eth_link_status(&link) != fw_core.err.k_ra8_ok) {
        ret.* = nt.NX_FALSE;
        req.nx_ip_driver_status = nt.NX_NOT_SUCCESSFUL;
        return;
    }
    ret.* = if (link.link_up != 0) nt.NX_TRUE else nt.NX_FALSE;
    req.nx_ip_driver_status = nt.NX_SUCCESS;
}

pub export fn nx_ether_driver_ra8_eth(driver_req: ?*nt.NxIpDriver) callconv(.c) void {
    const req = driver_req orelse return;
    _ = @atomicRmw(u32, &g_nx_ether_diag.dispatch_total, .Add, 1, .monotonic);
    g_nx_ether_diag.last_cmd = @intCast(req.nx_ip_driver_command);

    switch (req.nx_ip_driver_command) {
        nt.NX_LINK_INITIALIZE => {
            g_nx_ether_diag.init_total +|= 1;
            handleInit(req);
            g_nx_ether_diag.init_last_status = @intCast(req.nx_ip_driver_status);
        },
        nt.NX_LINK_ENABLE => {
            g_nx_ether_diag.enable_total +|= 1;
            g_nx_ether_diag.enable_last_link_up = 1;
            req.nx_ip_driver_status = nt.NX_SUCCESS;
            if (req.nx_ip_driver_interface) |iface| iface.nx_interface_link_up = nt.NX_TRUE;
            @atomicStore(u8, &s_link_up, 1, .release);
        },
        nt.NX_LINK_DISABLE => {
            g_nx_ether_diag.enable_last_link_up = 0;
            @atomicStore(u8, &s_link_up, 0, .release);
            common.setLinkState(req, &s_link_up, 0);
        },
        nt.NX_LINK_PACKET_SEND,
        nt.NX_LINK_PACKET_BROADCAST,
        nt.NX_LINK_ARP_SEND,
        nt.NX_LINK_ARP_RESPONSE_SEND,
        nt.NX_LINK_RARP_SEND,
        => {
            _ = @atomicRmw(u32, &g_nx_ether_diag.send_total, .Add, 1, .monotonic);
            handleSend(req);
            g_nx_ether_diag.send_last_status = @intCast(req.nx_ip_driver_status);
        },
        nt.NX_LINK_DEFERRED_PROCESSING => {
            _ = @atomicRmw(u32, &g_nx_ether_diag.rx_total, .Add, 1, .monotonic);
            handleDeferredRx(req);
        },
        nt.NX_LINK_GET_STATUS => {
            g_nx_ether_diag.status_total +|= 1;
            handleGetStatus(req);
        },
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

test "ra8_eth driver MTU matches Ethernet frame capacity and send guard checks mutex" {
    try std.testing.expectEqual(@as(nt.ULONG, 1500), k_mtu);
    try std.testing.expectEqual(@as(usize, common.max_frame), @as(usize, k_mtu) + common.hdr_bytes);
    try std.testing.expect(!sendGuardBlocked(true, true, true, true));
    try std.testing.expect(sendGuardBlocked(false, true, true, true));
    try std.testing.expect(sendGuardBlocked(true, false, true, true));
    try std.testing.expect(sendGuardBlocked(true, true, false, true));
    try std.testing.expect(sendGuardBlocked(true, true, true, false));
}
