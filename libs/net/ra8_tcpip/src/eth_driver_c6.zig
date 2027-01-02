//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `ra8_tcpip` link driver bound to the ESP32-C6 SPI transport (`fw_c6link`).

const fw_core = @import("fw_core");
const fw_c6link = @import("fw_c6link");
const ra8_c6proto = @import("ra8_c6proto");
const nt = @import("net_types.zig");
const rtos = @import("rtos_sync.zig");
const common = @import("eth_driver_common.zig");

const mtu: usize = 1500;
const worker_stack_bytes: usize = 4096;
const worker_priority: u32 = 4;
const worker_period_ticks: u32 = 1;
const poll_transactions: u16 = 1;

const C6DriverDiag = struct {
    tx_total: u32 = 0,
    tx_err: u32 = 0,
    rx_total: u32 = 0,
    rx_drop: u32 = 0,
    poll_total: u32 = 0,
};

var s_c6_diag: C6DriverDiag = .{};
var s_c6_link: ?*fw_c6link.Link = null;
var s_c6_mtx: rtos.Mutex = .{};
var is_open: bool = false;
var is_link_up: bool = false;
var s_local_mac: [common.mac_len]u8 = @splat(0);
var mac_user_set: bool = false;
var s_tx_staging: [common.max_frame]u8 = @splat(0);
var s_rx_staging: [common.max_frame]u8 = @splat(0);

var s_rx_ip: ?*nt.IpStack = null;
var s_rx_iface: ?*nt.NetInterface = null;
var s_rx_thread: rtos.Thread = .{};
var s_rx_thread_stack: [worker_stack_bytes]u8 align(8) = @splat(0);

pub fn setMac(mac: ?[*]const u8) void {
    const src = mac orelse return;
    @memcpy(&s_local_mac, src[0..common.mac_len]);
    mac_user_set = true;
}

pub fn bind(link: ?*fw_c6link.Link) void {
    const l = link orelse return;
    s_c6_link = l;
    if (!s_c6_mtx.isInit()) {
        _ = s_c6_mtx.init("c6_wire");
    }
}

fn rxAcceptable(frame: []const u8) bool {
    if (s_rx_ip == null) return false;
    if (!is_open) return false;
    if (frame.len < common.hdr_bytes or frame.len > common.max_frame) return false;
    return true;
}

pub fn onRx(_: ?*anyopaque, frame: ?[*]const u8, len: u16) void {
    const frame_ptr = frame orelse {
        s_c6_diag.rx_drop += 1;
        return;
    };
    const frame_slice = frame_ptr[0..len];
    if (!rxAcceptable(frame_slice)) {
        s_c6_diag.rx_drop += 1;
        return;
    }
    const ip = s_rx_ip orelse {
        s_c6_diag.rx_drop += 1;
        return;
    };
    const pool = ip.default_pool orelse {
        s_c6_diag.rx_drop += 1;
        return;
    };
    const pkt = nt.packetAllocate(pool) catch {
        s_c6_diag.rx_drop += 1;
        return;
    };
    const p = pkt.prepend_ptr orelse {
        common.packetRelease(pkt);
        _ = @atomicRmw(@TypeOf(s_c6_diag.rx_drop), &s_c6_diag.rx_drop, .Add, 1, .monotonic);
        return;
    };
    if (pkt.data_end) |de| {
        if (@intFromPtr(p) > @intFromPtr(de) or common.rx_align > @intFromPtr(de) - @intFromPtr(p)) {
            common.packetRelease(pkt);
            _ = @atomicRmw(@TypeOf(s_c6_diag.rx_drop), &s_c6_diag.rx_drop, .Add, 1, .monotonic);
            return;
        }
    }
    pkt.prepend_ptr = p + common.rx_align;
    pkt.append_ptr = pkt.prepend_ptr;
    nt.packetAppend(pkt, frame_slice) catch {
        common.packetRelease(pkt);
        _ = @atomicRmw(@TypeOf(s_c6_diag.rx_drop), &s_c6_diag.rx_drop, .Add, 1, .monotonic);
        return;
    };
    common.setPacketInterface(pkt, s_rx_iface);
    if (common.dispatchFrame(ip, pkt)) {
        s_c6_diag.rx_total += 1;
    } else {
        s_c6_diag.rx_drop += 1;
    }
}

fn rxWorkerEntry(_: usize) void {
    while (true) {
        var pumpable = true;
        if (!is_open) pumpable = false;
        if (s_c6_link == null) pumpable = false;
        if (!s_c6_mtx.isInit()) pumpable = false;
        if (pumpable) pumpable = ra8_c6proto.esp_port.port.ra8_esp_hosted_port_rx_pending();
        if (pumpable) {
            s_c6_mtx.lock();
            _ = fw_c6link.abi.fw_c6link_poll(s_c6_link, poll_transactions, null);
            s_c6_mtx.unlock();
            s_c6_diag.poll_total += 1;
        }
        rtos.sleepTicks(worker_period_ticks);
    }
}

fn spawnRxWorker(ip: ?*nt.IpStack, iface: ?*nt.NetInterface) void {
    if (s_rx_thread.isCreated()) return;
    s_rx_ip = ip;
    s_rx_iface = iface;
    _ = s_rx_thread.spawn(.{
        .name = "c6_rx",
        .entry = rxWorkerEntry,
        .arg = 0,
        .stack = &s_rx_thread_stack,
        .priority = worker_priority,
    });
}

fn handleInit(req: *nt.LinkRequest) void {
    const iface = req.iface orelse {
        req.ok = false;
        return;
    };
    if (s_c6_link == null) {
        req.ok = false;
        return;
    }
    if (!mac_user_set) {
        common.unpackMac(iface, &s_local_mac);
    }
    common.stampMac(iface, &s_local_mac);
    iface.mtu = mtu;
    iface.address_mapping_needed = true;
    is_open = true;
    spawnRxWorker(req.ip, iface);
    req.ok = true;
}

fn sendBlocked(pkt: ?*nt.Packet) bool {
    var blocked = false;
    if (pkt == null) blocked = true;
    if (!is_open) blocked = true;
    if (!is_link_up) blocked = true;
    if (!s_c6_mtx.isInit()) blocked = true;
    return blocked;
}

fn handleSend(req: *nt.LinkRequest) void {
    const pkt_opt = req.packet;
    if (sendBlocked(pkt_opt)) {
        if (pkt_opt) |p| common.packetTransmitRelease(p);
        s_c6_diag.tx_err += 1;
        req.ok = false;
        return;
    }
    const pkt = pkt_opt orelse {
        s_c6_diag.tx_err += 1;
        req.ok = false;
        return;
    };
    s_c6_mtx.lock();
    common.writeEthHeader(&s_tx_staging, req, &s_local_mac);
    const body_len = common.packetToBuffer(pkt, s_tx_staging[common.hdr_bytes..]) orelse {
        s_c6_mtx.unlock();
        common.packetTransmitRelease(pkt);
        _ = @atomicRmw(@TypeOf(s_c6_diag.tx_err), &s_c6_diag.tx_err, .Add, 1, .monotonic);
        req.ok = false;
        return;
    };
    const len = common.padRunt(&s_tx_staging, body_len + common.hdr_bytes);
    const err = fw_c6link.abi.fw_c6link_eth_send(s_c6_link, &s_tx_staging, @truncate(len));
    s_c6_mtx.unlock();
    common.packetTransmitRelease(pkt);
    if (err == fw_core.err.ok) {
        _ = @atomicRmw(@TypeOf(s_c6_diag.tx_total), &s_c6_diag.tx_total, .Add, 1, .monotonic);
        req.ok = true;
    } else {
        _ = @atomicRmw(@TypeOf(s_c6_diag.tx_err), &s_c6_diag.tx_err, .Add, 1, .monotonic);
        req.ok = false;
    }
}

fn handleGetStatus(req: *nt.LinkRequest) void {
    const ret = req.link_up_out orelse {
        req.ok = false;
        return;
    };
    ret.* = is_link_up;
    req.ok = true;
}

pub fn ethDriverC6(req: *nt.LinkRequest) void {
    switch (req.command) {
        .initialize => handleInit(req),
        .enable => common.setLinkState(req, &is_link_up, true),
        .disable => common.setLinkState(req, &is_link_up, false),
        .send_ipv4, .send_broadcast, .send_arp, .send_arp_response, .send_rarp => handleSend(req),
        .get_status => handleGetStatus(req),
        .uninitialize => {
            is_open = false;
            req.ok = true;
        },
        .multicast_join, .multicast_leave, .interface_attach, .interface_detach, .set_physical_address => req.ok = true,
        .deferred_rx => req.ok = false,
    }
}
