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

fn rxWorkerEntry(_: nt.ULONG) void {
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

pub fn nx_ether_driver_netif(driver_req: ?*nt.NxIpDriver) void {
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

test {
    std.testing.refAllDecls(nx_ether_driver_netif_host_tests);
}

const nx_ether_driver_netif_host_tests = struct {
    const ra8_net_pal = @import("ra8_net_pal");
    const drv = nt.driver_netif;
    const glue_c6 = nt.glue_c6;
    const glue_net_pal = nt.glue_net_pal;

    var s_alloc_calls: u32 = 0;
    var s_append_calls: u32 = 0;
    var s_release_calls: u32 = 0;
    var s_tx_release_calls: u32 = 0;
    var s_ip_defer: u32 = 0;
    var s_arp_defer: u32 = 0;
    var s_rarp_defer: u32 = 0;
    var s_thread_create_calls: u32 = 0;
    var s_last_ip_pkt: ?*nt.NxPacket = null;
    var s_pkt: nt.NxPacket = .{};
    var s_pkt_buf: [1600]u8 = @splat(0);
    var s_alloc_rc: nt.UINT = 0;
    var s_append_rc: nt.UINT = 0;
    var s_send_rc: u16 = 0;

    fn mock_nx_packet_allocate(_: ?*nt.NxPacketPool, pkt: ?*?*nt.NxPacket, _: nt.UINT, _: nt.ULONG) nt.UINT {
        s_alloc_calls += 1;
        if (pkt) |out| out.* = &s_pkt;
        return s_alloc_rc;
    }

    fn mock_nx_packet_data_append(pkt: ?*nt.NxPacket, d: ?*anyopaque, n: nt.ULONG, _: ?*nt.NxPacketPool, _: nt.ULONG) nt.UINT {
        s_append_calls += 1;
        const p = pkt orelse return nt.NX_NOT_SUCCESSFUL;
        const dst = p.nx_packet_prepend_ptr orelse return nt.NX_NOT_SUCCESSFUL;
        const src: [*]const u8 = @ptrCast(d.?);
        @memcpy(dst[0..n], src[0..n]);
        p.nx_packet_length = n;
        p.nx_packet_append_ptr = dst + n;
        return s_append_rc;
    }

    fn mock_nx_packet_release(_: ?*nt.NxPacket) nt.UINT {
        s_release_calls += 1;
        return 0;
    }

    fn mock_nx_packet_transmit_release(_: ?*nt.NxPacket) nt.UINT {
        s_tx_release_calls += 1;
        return 0;
    }

    fn mock__nx_ip_packet_deferred_receive(_: ?*nt.NxIp, pkt: ?*nt.NxPacket) void {
        s_ip_defer += 1;
        s_last_ip_pkt = pkt;
    }

    fn mock__nx_arp_packet_deferred_receive(_: ?*nt.NxIp, _: ?*nt.NxPacket) void {
        s_arp_defer += 1;
    }

    fn mock__nx_rarp_packet_deferred_receive(_: ?*nt.NxIp, _: ?*nt.NxPacket) void {
        s_rarp_defer += 1;
    }

    fn mockTxeThreadCreate(
        _: ?*nt.TxThread,
        _: ?[*:0]nt.CHAR,
        _: ?*const fn (nt.ULONG) void,
        _: nt.ULONG,
        _: ?*anyopaque,
        _: nt.ULONG,
        _: nt.UINT,
        _: nt.UINT,
        _: nt.ULONG,
        _: nt.UINT,
        _: nt.UINT,
    ) nt.UINT {
        s_thread_create_calls += 1;
        return nt.TX_SUCCESS;
    }

    var s_mock_send_frame: [1600]u8 = @splat(0);
    var s_mock_send_len: u16 = 0;
    var s_mock_rx_queue: [4][1600]u8 = @splat(@splat(0));
    var s_mock_rx_len: [4]u16 = @splat(0);
    var s_mock_rx_head: usize = 0;
    var s_mock_rx_tail: usize = 0;
    var s_poll_calls: u32 = 0;
    const s_dummy_iface: ra8_io.NetifIface = .{ .send = null, .poll = null };
    var s_mock_netif: ra8_io.Netif = .{
        .iface = &s_dummy_iface,
        .ctx = @ptrFromInt(1),
    };

    fn mockNetifSend(_: ?*const ra8_io.Netif, frame: ?[*]const u8, len: u16) u16 {
        const src = frame orelse return fw_core.err.null_ptr;
        @memcpy(s_mock_send_frame[0..len], src[0..len]);
        s_mock_send_len = len;
        return s_send_rc;
    }

    fn mockNetifPoll(_: ?*const ra8_io.Netif, out_buf: ?[*]u8, inout_len: ?*u16) u16 {
        s_poll_calls += 1;
        if (s_mock_rx_head == s_mock_rx_tail) {
            return fw_core.err.no_data;
        }
        const len = s_mock_rx_len[s_mock_rx_tail];
        @memcpy(out_buf.?[0..len], s_mock_rx_queue[s_mock_rx_tail][0..len]);
        inout_len.?.* = len;
        s_mock_rx_tail += 1;
        return fw_core.err.ok;
    }

    var s_open_calls: u32 = 0;
    var s_close_calls: u32 = 0;
    var s_open_mac: [6]u8 = @splat(0);

    fn fakeOpenA(mac: ?[*]const u8) u16 {
        s_open_calls += 1;
        @memcpy(&s_open_mac, mac.?[0..6]);
        return fw_core.err.ok;
    }
    fn fakeCloseA() void {
        s_close_calls += 1;
    }
    fn fakeLinkA() bool {
        return true;
    }
    const s_ops_a = nt.NxNetifBackendOps{
        .open = fakeOpenA,
        .close = fakeCloseA,
        .link_up = fakeLinkA,
        .mtu = 128,
    };

    fn fakeOpenB(_: ?[*]const u8) u16 {
        s_open_calls += 1;
        return fw_core.err.ok;
    }
    const s_ops_b = nt.NxNetifBackendOps{
        .open = fakeOpenB,
        .close = null,
        .link_up = null,
        .mtu = 1514,
    };

    var s_ip: nt.NxIp = .{};
    var s_pool: nt.NxPacketPool = .{};
    var s_iface: nt.NxInterface = .{};
    var s_req: nt.NxIpDriver = .{};

    fn resetAll() void {
        s_pkt = .{};
        s_pkt_buf = @splat(0);
        s_pkt.nx_packet_prepend_ptr = s_pkt_buf[8..].ptr;
        s_pkt.nx_packet_append_ptr = s_pkt.nx_packet_prepend_ptr;
        s_iface = .{};
        s_req = .{};
        s_alloc_calls = 0;
        s_append_calls = 0;
        s_release_calls = 0;
        s_tx_release_calls = 0;
        s_ip_defer = 0;
        s_arp_defer = 0;
        s_rarp_defer = 0;
        s_thread_create_calls = 0;
        s_open_calls = 0;
        s_close_calls = 0;
        s_poll_calls = 0;
        s_mock_rx_head = 0;
        s_mock_rx_tail = 0;
        s_send_rc = fw_core.err.ok;
        s_alloc_rc = 0;
        s_append_rc = 0;
        s_mock_send_frame = @splat(0);
        s_mock_send_len = 0;
        s_ip.nx_ip_default_packet_pool = &s_pool;
    }

    fn setIfaceMac() void {
        s_iface.nx_interface_physical_address_msw = (@as(nt.ULONG, 0x00) << 8) | 0x11;
        s_iface.nx_interface_physical_address_lsw = (@as(nt.ULONG, 0x22) << 24) |
            (@as(nt.ULONG, 0x33) << 16) |
            (@as(nt.ULONG, 0x44) << 8) |
            0x55;
    }

    fn testBindAndInitA() !void {
        resetAll();
        s_req.nx_ip_driver_command = nt.NX_LINK_INITIALIZE;
        s_req.nx_ip_driver_interface = &s_iface;
        drv.nx_ether_driver_netif(&s_req);
        try std.testing.expectEqual(@as(nt.UINT, nt.NX_NOT_SUCCESSFUL), s_req.nx_ip_driver_status);
        try std.testing.expectEqual(@as(u32, 0), s_open_calls);
        try std.testing.expectEqual(fw_core.err.null_ptr, drv.nx_ether_driver_netif_bind(null, &s_ops_a));
        try std.testing.expectEqual(fw_core.err.null_ptr, drv.nx_ether_driver_netif_bind(&s_mock_netif, null));
        try std.testing.expectEqual(fw_core.err.ok, drv.nx_ether_driver_netif_bind(&s_mock_netif, &s_ops_a));

        resetAll();
        setIfaceMac();
        s_req.nx_ip_driver_command = nt.NX_LINK_INITIALIZE;
        s_req.nx_ip_driver_interface = &s_iface;
        s_req.nx_ip_driver_ptr = &s_ip;
        drv.nx_ether_driver_netif(&s_req);
        try std.testing.expectEqual(@as(nt.UINT, nt.NX_SUCCESS), s_req.nx_ip_driver_status);
        try std.testing.expectEqual(@as(u32, 1), s_open_calls);
        try std.testing.expectEqualSlices(u8, &.{ 0x00, 0x11, 0x22, 0x33, 0x44, 0x55 }, &s_open_mac);
        try std.testing.expectEqual(@as(nt.ULONG, 128), s_iface.nx_interface_ip_mtu_size);
        try std.testing.expectEqual(@as(nt.UINT, nt.NX_TRUE), s_iface.nx_interface_address_mapping_needed);
        try std.testing.expectEqual(@as(u32, 1), s_thread_create_calls);
        s_req.nx_ip_driver_command = nt.NX_LINK_UNINITIALIZE;
        drv.nx_ether_driver_netif(&s_req);
        try std.testing.expectEqual(@as(u32, 1), s_close_calls);
    }

    fn testSendAndStatusA() !void {
        resetAll();
        setIfaceMac();
        s_req.nx_ip_driver_command = nt.NX_LINK_INITIALIZE;
        s_req.nx_ip_driver_interface = &s_iface;
        s_req.nx_ip_driver_ptr = &s_ip;
        drv.nx_ether_driver_netif(&s_req);
        s_req.nx_ip_driver_command = nt.NX_LINK_ENABLE;
        drv.nx_ether_driver_netif(&s_req);
        const body = [_]u8{ 1, 2, 3, 4 };
        const prepend = s_pkt.nx_packet_prepend_ptr.?;
        @memcpy(prepend[0..4], &body);
        s_pkt.nx_packet_append_ptr = prepend + 4;
        s_pkt.nx_packet_length = 4;
        s_req.nx_ip_driver_command = nt.NX_LINK_ARP_SEND;
        s_req.nx_ip_driver_packet = &s_pkt;
        s_req.nx_ip_driver_physical_address_msw = (@as(nt.ULONG, 0xAA) << 8) | 0xBB;
        s_req.nx_ip_driver_physical_address_lsw = (@as(nt.ULONG, 0xCC) << 24) | (@as(nt.ULONG, 0xDD) << 16) | (@as(nt.ULONG, 0xEE) << 8) | 0xFF;
        drv.nx_ether_driver_netif(&s_req);
        try std.testing.expectEqual(@as(nt.UINT, nt.NX_SUCCESS), s_req.nx_ip_driver_status);
        try std.testing.expectEqual(@as(u32, 1), s_tx_release_calls);
        try std.testing.expectEqual(@as(u16, 60), s_mock_send_len);
        try std.testing.expectEqual(@as(u8, 0xAA), s_mock_send_frame[0]);
        try std.testing.expectEqual(@as(u8, 0xFF), s_mock_send_frame[5]);
        try std.testing.expectEqual(@as(u8, 0x00), s_mock_send_frame[6]);
        try std.testing.expectEqual(@as(u8, 0x55), s_mock_send_frame[11]);
        try std.testing.expectEqual(@as(u8, 0x08), s_mock_send_frame[12]);
        try std.testing.expectEqual(@as(u8, 0x06), s_mock_send_frame[13]);
        try std.testing.expectEqual(@as(u8, 1), s_mock_send_frame[14]);
        try std.testing.expectEqual(@as(u8, 4), s_mock_send_frame[17]);
        try std.testing.expectEqual(@as(u8, 0), s_mock_send_frame[18]);
        try std.testing.expectEqual(@as(u8, 0), s_mock_send_frame[59]);

        s_req.nx_ip_driver_command = nt.NX_LINK_DISABLE;
        drv.nx_ether_driver_netif(&s_req);
        s_req.nx_ip_driver_command = nt.NX_LINK_ARP_SEND;
        drv.nx_ether_driver_netif(&s_req);
        try std.testing.expectEqual(@as(nt.UINT, nt.NX_NOT_SUCCESSFUL), s_req.nx_ip_driver_status);
        try std.testing.expectEqual(@as(u32, 2), s_tx_release_calls);

        s_req.nx_ip_driver_command = nt.NX_LINK_ENABLE;
        drv.nx_ether_driver_netif(&s_req);
        s_send_rc = fw_core.err.busy;
        s_req.nx_ip_driver_command = nt.NX_LINK_PACKET_SEND;
        drv.nx_ether_driver_netif(&s_req);
        try std.testing.expectEqual(@as(nt.UINT, nt.NX_NOT_SUCCESSFUL), s_req.nx_ip_driver_status);
    }

    fn testGetStatusAndRx() !void {
        var link: nt.ULONG = 9;
        s_req.nx_ip_driver_command = nt.NX_LINK_GET_STATUS;
        s_req.nx_ip_driver_return_ptr = &link;
        drv.nx_ether_driver_netif(&s_req);
        try std.testing.expectEqual(@as(nt.UINT, nt.NX_SUCCESS), s_req.nx_ip_driver_status);
        try std.testing.expectEqual(@as(nt.ULONG, nt.NX_TRUE), link);
        s_req.nx_ip_driver_command = nt.NX_LINK_DISABLE;
        drv.nx_ether_driver_netif(&s_req);
        s_req.nx_ip_driver_command = nt.NX_LINK_GET_STATUS;
        drv.nx_ether_driver_netif(&s_req);
        try std.testing.expectEqual(@as(nt.ULONG, nt.NX_TRUE), link);
        s_req.nx_ip_driver_command = nt.NX_LINK_UNINITIALIZE;
        drv.nx_ether_driver_netif(&s_req);
        s_req.nx_ip_driver_command = nt.NX_LINK_GET_STATUS;
        drv.nx_ether_driver_netif(&s_req);
        try std.testing.expectEqual(@as(nt.ULONG, nt.NX_FALSE), link);

        resetAll();
        try std.testing.expectEqual(fw_core.err.ok, drv.nx_ether_driver_netif_bind(&s_mock_netif, &s_ops_b));
        setIfaceMac();
        s_req.nx_ip_driver_command = nt.NX_LINK_INITIALIZE;
        s_req.nx_ip_driver_interface = &s_iface;
        s_req.nx_ip_driver_ptr = &s_ip;
        drv.nx_ether_driver_netif(&s_req);
        try std.testing.expectEqual(@as(nt.ULONG, 1514), s_iface.nx_interface_ip_mtu_size);
        link = 9;
        s_req.nx_ip_driver_command = nt.NX_LINK_GET_STATUS;
        s_req.nx_ip_driver_return_ptr = &link;
        drv.nx_ether_driver_netif(&s_req);
        try std.testing.expectEqual(@as(nt.ULONG, nt.NX_FALSE), link);
        s_req.nx_ip_driver_command = nt.NX_LINK_ENABLE;
        drv.nx_ether_driver_netif(&s_req);
        try std.testing.expectEqual(@as(nt.UINT, nt.NX_TRUE), s_iface.nx_interface_link_up);
        s_req.nx_ip_driver_command = nt.NX_LINK_GET_STATUS;
        drv.nx_ether_driver_netif(&s_req);
        try std.testing.expectEqual(@as(nt.ULONG, nt.NX_TRUE), link);
        s_req.nx_ip_driver_command = nt.NX_LINK_UNINITIALIZE;
        drv.nx_ether_driver_netif(&s_req);
        try std.testing.expectEqual(@as(u32, 0), s_close_calls);
    }

    fn testDeferredRxAndNoOps() !void {
        resetAll();
        setIfaceMac();
        s_req.nx_ip_driver_command = nt.NX_LINK_INITIALIZE;
        s_req.nx_ip_driver_interface = &s_iface;
        s_req.nx_ip_driver_ptr = &s_ip;
        drv.nx_ether_driver_netif(&s_req);
        s_mock_rx_queue[0][12] = 0x08;
        s_mock_rx_queue[0][13] = 0x00;
        s_mock_rx_len[0] = 15;
        s_mock_rx_queue[1][12] = 0x08;
        s_mock_rx_queue[1][13] = 0x06;
        s_mock_rx_len[1] = 15;
        s_mock_rx_queue[2][12] = 0x86;
        s_mock_rx_queue[2][13] = 0xDD;
        s_mock_rx_len[2] = 15;
        s_mock_rx_head = 3;
        s_req.nx_ip_driver_command = nt.NX_LINK_DEFERRED_PROCESSING;
        drv.nx_ether_driver_netif(&s_req);
        try std.testing.expectEqual(@as(nt.UINT, nt.NX_SUCCESS), s_req.nx_ip_driver_status);
        try std.testing.expectEqual(@as(u32, 3), s_alloc_calls);
        try std.testing.expectEqual(@as(u32, 1), s_ip_defer);
        try std.testing.expectEqual(@as(u32, 1), s_arp_defer);
        try std.testing.expectEqual(@as(u32, 0), s_rarp_defer);
        try std.testing.expectEqual(@as(u32, 1), s_release_calls);
        try std.testing.expect(s_last_ip_pkt != null);
        try std.testing.expectEqual(@as(nt.ULONG, 1), s_last_ip_pkt.?.nx_packet_length);
        s_alloc_calls = 0;
        drv.nx_ether_driver_netif(&s_req);
        try std.testing.expectEqual(@as(u32, 0), s_alloc_calls);

        resetAll();
        setIfaceMac();
        s_req.nx_ip_driver_command = nt.NX_LINK_INITIALIZE;
        s_req.nx_ip_driver_interface = &s_iface;
        s_req.nx_ip_driver_ptr = &s_ip;
        drv.nx_ether_driver_netif(&s_req);
        s_req.nx_ip_driver_command = nt.NX_LINK_MULTICAST_JOIN;
        drv.nx_ether_driver_netif(&s_req);
        try std.testing.expectEqual(@as(nt.UINT, nt.NX_SUCCESS), s_req.nx_ip_driver_status);
        s_req.nx_ip_driver_command = nt.NX_LINK_INTERFACE_ATTACH;
        drv.nx_ether_driver_netif(&s_req);
        try std.testing.expectEqual(@as(nt.UINT, nt.NX_SUCCESS), s_req.nx_ip_driver_status);
        s_req.nx_ip_driver_command = 0x99;
        drv.nx_ether_driver_netif(&s_req);
        try std.testing.expectEqual(@as(nt.UINT, nt.NX_NOT_SUCCESSFUL), s_req.nx_ip_driver_status);
        s_req.nx_ip_driver_command = nt.NX_LINK_UNINITIALIZE;
        drv.nx_ether_driver_netif(&s_req);
    }

    fn testSetMacParity() !void {
        resetAll();
        setIfaceMac();
        drv.nx_ether_driver_netif_set_mac(null);
        s_req.nx_ip_driver_command = nt.NX_LINK_INITIALIZE;
        s_req.nx_ip_driver_interface = &s_iface;
        s_req.nx_ip_driver_ptr = &s_ip;
        drv.nx_ether_driver_netif(&s_req);
        try std.testing.expectEqual(@as(nt.UINT, nt.NX_SUCCESS), s_req.nx_ip_driver_status);
        try std.testing.expectEqual(@as(u32, 1), s_open_calls);
        try std.testing.expectEqual(@as(u8, 0x00), s_open_mac[0]);
        try std.testing.expectEqual(@as(u8, 0x55), s_open_mac[5]);
        s_req.nx_ip_driver_command = nt.NX_LINK_UNINITIALIZE;
        drv.nx_ether_driver_netif(&s_req);
        try std.testing.expectEqual(fw_core.err.ok, drv.nx_ether_driver_netif_bind(&s_mock_netif, &s_ops_a));
        const app_mac = [_]u8{ 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF };
        drv.nx_ether_driver_netif_set_mac(&app_mac);
        s_req.nx_ip_driver_command = nt.NX_LINK_INITIALIZE;
        drv.nx_ether_driver_netif(&s_req);
        try std.testing.expectEqual(@as(nt.UINT, nt.NX_SUCCESS), s_req.nx_ip_driver_status);
        try std.testing.expectEqual(@as(u32, 2), s_open_calls);
        try std.testing.expectEqualSlices(u8, &app_mac, &s_open_mac);
        try std.testing.expectEqual((@as(nt.ULONG, 0xAA) << 8) | 0xBB, s_iface.nx_interface_physical_address_msw);
        try std.testing.expectEqual((@as(nt.ULONG, 0xCC) << 24) | (@as(nt.ULONG, 0xDD) << 16) | (@as(nt.ULONG, 0xEE) << 8) | 0xFF, s_iface.nx_interface_physical_address_lsw);
        s_req.nx_ip_driver_command = nt.NX_LINK_UNINITIALIZE;
        drv.nx_ether_driver_netif(&s_req);
        try std.testing.expectEqual(@as(u32, 1), s_close_calls);
    }

    test "nx_ether_driver_netif end-to-end state and frame flow" {
        nt.setHooks(.{
            .packet_allocate = mock_nx_packet_allocate,
            .packet_data_append = mock_nx_packet_data_append,
            .packet_release = mock_nx_packet_release,
            .packet_transmit_release = mock_nx_packet_transmit_release,
            .ip_deferred_receive = mock__nx_ip_packet_deferred_receive,
            .arp_deferred_receive = mock__nx_arp_packet_deferred_receive,
            .rarp_deferred_receive = mock__nx_rarp_packet_deferred_receive,
        });
        defer nt.resetHooks();
        nt.tx.setOps(.{ .txe_thread_create = mockTxeThreadCreate });
        defer nt.tx.resetOps();
        drv.setIoOps(.{ .send = mockNetifSend, .poll = mockNetifPoll });
        defer drv.resetIoOps();
        try testBindAndInitA();
        try testSendAndStatusA();
        try testGetStatusAndRx();
        try testDeferredRxAndNoOps();
        try testSetMacParity();
    }

    var s_eth_open_calls: u32 = 0;
    var s_eth_close_calls: u32 = 0;
    var s_eth_link_up: u8 = 1;

    fn mockPalEthInit() u16 {
        s_eth_open_calls += 1;
        return fw_core.err.ok;
    }
    fn mockPalEthDeinit() u16 {
        s_eth_close_calls += 1;
        return fw_core.err.ok;
    }
    fn mockPalEthLinkStatus(out: *ra8_net_pal.EthLink) u16 {
        out.link_up = s_eth_link_up;
        out.speed_mbps = 100;
        out.full_duplex = 1;
        return fw_core.err.ok;
    }

    test "netif backend glue ops contracts (c6 and net_pal)" {
        ra8_net_pal.setHooks(.{
            .eth_init = mockPalEthInit,
            .eth_deinit = mockPalEthDeinit,
            .eth_link_status = mockPalEthLinkStatus,
        });
        defer ra8_net_pal.resetHooks();
        const c6_ops = glue_c6.nx_ether_driver_netif_c6_ops();
        try std.testing.expectEqual(@as(u16, 1514), c6_ops.mtu);
        try std.testing.expect(c6_ops.close == null);
        try std.testing.expect(c6_ops.link_up == null);
        var mac = [_]u8{ 1, 2, 3, 4, 5, 6 };
        try std.testing.expectEqual(fw_core.err.ok, c6_ops.open.?(&mac));

        const np_ops = glue_net_pal.nx_ether_driver_netif_net_pal_ops();
        try std.testing.expectEqual(@as(u16, 128), np_ops.mtu);
        try std.testing.expectEqual(fw_core.err.ok, np_ops.open.?(&mac));
        try std.testing.expectEqual(@as(u32, 1), s_eth_open_calls);
        s_eth_link_up = 1;
        try std.testing.expect(np_ops.link_up.?());
        s_eth_link_up = 0;
        try std.testing.expect(!np_ops.link_up.?());
        np_ops.close.?();
        try std.testing.expectEqual(@as(u32, 1), s_eth_close_calls);
    }
};
