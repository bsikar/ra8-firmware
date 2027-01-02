//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unified `ra8_tcpip` link driver over the RA8 `ra8_io_netif` seam.

const std = @import("std");
const builtin = @import("builtin");
const fw_core = @import("fw_core");
const ra8_io = @import("ra8_io");
const nt = @import("net_types.zig");
const rtos = @import("rtos_sync.zig");
const common = @import("eth_driver_common.zig");

const worker_stack_bytes: usize = 4096;
const worker_priority: u32 = 4;
const worker_period_ticks: u32 = 1;

/// Zig DI seam for `ra8_io_netif` calls, enabling isolated host unit tests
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
    return ra8_io.netif_mod.ra8_io_netif_send(netif, frame, len);
}

fn callNetifPoll(netif: ?*const ra8_io.Netif, out_buf: ?[*]u8, inout_len: ?*u16) u16 {
    if (io_ops.poll) |f| return f(netif, out_buf, inout_len);
    if (comptime builtin.is_test) {
        if (inout_len) |l| l.* = 0;
        return fw_core.err.no_data;
    }
    return ra8_io.netif_mod.ra8_io_netif_poll(netif, out_buf, inout_len);
}

var s_netif: ?*const ra8_io.Netif = null;
var s_ops: ?*const nt.NetifBackendOps = null;
var is_open: bool = false;
var is_link_up: bool = false;
var s_local_mac: [common.mac_len]u8 = @splat(0);
var local_mac_user_set: bool = false;

var s_rx_thread: rtos.Thread = .{};
var s_rx_thread_stack: [worker_stack_bytes]u8 align(8) = @splat(0);
var s_netif_ip: ?*nt.IpStack = null;
var s_netif_iface: ?*nt.NetInterface = null;
var s_rx_frame: [common.max_frame]u8 = @splat(0);
var s_tx_staging: [common.max_frame]u8 = @splat(0);

fn rxPacket(pool: *nt.PacketPool, frame: []const u8) ?*nt.Packet {
    const pkt = nt.packetAllocate(pool) catch return null;
    const p = pkt.prepend_ptr orelse {
        common.packetRelease(pkt);
        return null;
    };
    pkt.prepend_ptr = p + common.rx_align;
    pkt.append_ptr = pkt.prepend_ptr;
    nt.packetAppend(pkt, frame) catch {
        common.packetRelease(pkt);
        return null;
    };
    common.setPacketInterface(pkt, s_netif_iface);
    return pkt;
}

fn rxDrain() void {
    const ip = s_netif_ip orelse return;
    const pool = ip.default_pool orelse return;
    while (true) {
        var len: u16 = common.max_frame;
        if (callNetifPoll(s_netif, &s_rx_frame, &len) != fw_core.err.ok or len == 0) {
            break;
        }
        const pkt = rxPacket(pool, s_rx_frame[0..len]) orelse continue;
        _ = common.dispatchFrame(ip, pkt);
    }
}

fn rxWorkerEntry(_: usize) void {
    while (true) {
        if (s_netif_ip != null and is_open) {
            rxDrain();
        }
        rtos.sleepTicks(worker_period_ticks);
    }
}

fn spawnRxWorker(ip: ?*nt.IpStack, iface: ?*nt.NetInterface) void {
    if (s_rx_thread.isCreated()) return;
    s_netif_ip = ip;
    s_netif_iface = iface;
    _ = s_rx_thread.spawn(.{
        .name = "ra8_netif_rx",
        .entry = rxWorkerEntry,
        .arg = 0,
        .stack = &s_rx_thread_stack,
        .priority = worker_priority,
    });
}

pub fn setMac(mac: ?[*]const u8) void {
    const src = mac orelse return;
    @memcpy(&s_local_mac, src[0..common.mac_len]);
    local_mac_user_set = true;
}

fn handleInit(req: *nt.LinkRequest) void {
    const iface = req.iface orelse {
        req.ok = false;
        return;
    };
    const ops = s_ops orelse {
        req.ok = false;
        return;
    };
    if (s_netif == null) {
        req.ok = false;
        return;
    }
    if (!local_mac_user_set) {
        common.unpackMac(iface, &s_local_mac);
    }
    common.stampMac(iface, &s_local_mac);
    const open_fn = ops.open orelse {
        req.ok = false;
        return;
    };
    if (open_fn(&s_local_mac) != fw_core.err.ok) {
        req.ok = false;
        return;
    }
    is_open = true;
    iface.mtu = ops.mtu;
    iface.address_mapping_needed = true;
    spawnRxWorker(req.ip, iface);
    req.ok = true;
}

fn handleUninit(req: *nt.LinkRequest) void {
    if (is_open) {
        if (s_ops) |ops| {
            if (ops.close) |close_fn| {
                close_fn();
            }
        }
    }
    is_open = false;
    is_link_up = false;
    req.ok = true;
}

fn handleSend(req: *nt.LinkRequest) void {
    const pkt = req.packet orelse {
        req.ok = false;
        return;
    };
    if (!is_open or !is_link_up) {
        common.packetTransmitRelease(pkt);
        req.ok = false;
        return;
    }
    common.writeEthHeader(&s_tx_staging, req, &s_local_mac);
    const body_len = common.packetToBuffer(pkt, s_tx_staging[common.hdr_bytes..]) orelse {
        common.packetTransmitRelease(pkt);
        req.ok = false;
        return;
    };
    const len = common.padRunt(&s_tx_staging, body_len + common.hdr_bytes);
    const err = callNetifSend(s_netif, &s_tx_staging, @truncate(len));
    common.packetTransmitRelease(pkt);
    req.ok = (err == fw_core.err.ok);
}

fn handleDeferredRx(req: *nt.LinkRequest) void {
    if (req.ip == null or !is_open) {
        req.ok = false;
        return;
    }
    s_netif_iface = req.iface;
    rxDrain();
    req.ok = true;
}

fn handleGetStatus(req: *nt.LinkRequest) void {
    const ret = req.link_up_out orelse {
        req.ok = false;
        return;
    };
    if (!is_open) {
        ret.* = false;
        req.ok = true;
        return;
    }
    if (s_ops) |ops| {
        if (ops.link_up) |link_up_fn| {
            ret.* = link_up_fn();
        } else {
            ret.* = is_link_up;
        }
    } else {
        ret.* = is_link_up;
    }
    req.ok = true;
}

pub fn bind(
    netif: ?*const ra8_io.Netif,
    ops: ?*const nt.NetifBackendOps,
) u16 {
    if (netif == null or ops == null) return fw_core.err.null_ptr;
    if (is_open) return fw_core.err.busy;
    s_netif = netif;
    s_ops = ops;
    return fw_core.err.ok;
}

pub fn ethDriverNetif(req: *nt.LinkRequest) void {
    switch (req.command) {
        .initialize => handleInit(req),
        .enable => common.setLinkState(req, &is_link_up, true),
        .disable => common.setLinkState(req, &is_link_up, false),
        .send_ipv4, .send_broadcast, .send_arp, .send_arp_response, .send_rarp => handleSend(req),
        .deferred_rx => handleDeferredRx(req),
        .get_status => handleGetStatus(req),
        .uninitialize => handleUninit(req),
        .multicast_join, .multicast_leave, .interface_attach, .interface_detach, .set_physical_address => req.ok = true,
    }
}

test {
    std.testing.refAllDecls(eth_driver_netif_host_tests);
}

const eth_driver_netif_host_tests = struct {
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
    var s_last_ip_pkt: ?*nt.Packet = null;
    var s_pkt: nt.Packet = .{};
    var s_pkt_buf: [1600]u8 = @splat(0);
    var s_alloc_fail: bool = false;
    var s_append_fail: bool = false;
    var s_send_rc: u16 = 0;

    fn mockPacketAllocate(_: *nt.PacketPool) nt.NetError!*nt.Packet {
        s_alloc_calls += 1;
        if (s_alloc_fail) return error.NoPacket;
        return &s_pkt;
    }

    fn mockPacketAppend(pkt: *nt.Packet, data: []const u8) nt.NetError!void {
        s_append_calls += 1;
        if (s_append_fail) return error.Failed;
        const dst = pkt.prepend_ptr orelse return error.Failed;
        @memcpy(dst[0..data.len], data);
        pkt.length = data.len;
        pkt.append_ptr = dst + data.len;
    }

    fn mockPacketRelease(_: *nt.Packet) nt.NetError!void {
        s_release_calls += 1;
    }

    fn mockPacketTransmitRelease(_: *nt.Packet) nt.NetError!void {
        s_tx_release_calls += 1;
    }

    fn mockDeliverIp(_: ?*nt.IpStack, pkt: *nt.Packet) void {
        s_ip_defer += 1;
        s_last_ip_pkt = pkt;
    }

    fn mockDeliverArp(_: ?*nt.IpStack, _: *nt.Packet) void {
        s_arp_defer += 1;
    }

    fn mockDeliverRarp(_: ?*nt.IpStack, _: *nt.Packet) void {
        s_rarp_defer += 1;
    }

    fn mockThreadSpawn(_: *rtos.Thread, _: rtos.ThreadConfig) bool {
        s_thread_create_calls += 1;
        return true;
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
    const s_ops_a = nt.NetifBackendOps{
        .open = fakeOpenA,
        .close = fakeCloseA,
        .link_up = fakeLinkA,
        .mtu = 128,
    };

    fn fakeOpenB(_: ?[*]const u8) u16 {
        s_open_calls += 1;
        return fw_core.err.ok;
    }
    const s_ops_b = nt.NetifBackendOps{
        .open = fakeOpenB,
        .close = null,
        .link_up = null,
        .mtu = 1514,
    };

    var s_ip: nt.IpStack = .{};
    var s_pool: nt.PacketPool = .{};
    var s_iface: nt.NetInterface = .{};
    var s_req: nt.LinkRequest = .{};

    fn resetAll() void {
        s_pkt = .{};
        s_pkt_buf = @splat(0);
        s_pkt.prepend_ptr = s_pkt_buf[8..].ptr;
        s_pkt.append_ptr = s_pkt.prepend_ptr;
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
        s_alloc_fail = false;
        s_append_fail = false;
        s_mock_send_frame = @splat(0);
        s_mock_send_len = 0;
        s_ip.default_pool = &s_pool;
    }

    fn setIfaceMac() void {
        s_iface.mac = .{ 0x00, 0x11, 0x22, 0x33, 0x44, 0x55 };
    }

    fn testBindAndInitA() !void {
        resetAll();
        s_req.command = .initialize;
        s_req.iface = &s_iface;
        drv.ethDriverNetif(&s_req);
        try std.testing.expect(!s_req.ok);
        try std.testing.expectEqual(@as(u32, 0), s_open_calls);
        try std.testing.expectEqual(fw_core.err.null_ptr, drv.bind(null, &s_ops_a));
        try std.testing.expectEqual(fw_core.err.null_ptr, drv.bind(&s_mock_netif, null));
        try std.testing.expectEqual(fw_core.err.ok, drv.bind(&s_mock_netif, &s_ops_a));

        resetAll();
        setIfaceMac();
        s_req.command = .initialize;
        s_req.iface = &s_iface;
        s_req.ip = &s_ip;
        drv.ethDriverNetif(&s_req);
        try std.testing.expect(s_req.ok);
        try std.testing.expectEqual(@as(u32, 1), s_open_calls);
        try std.testing.expectEqualSlices(u8, &.{ 0x00, 0x11, 0x22, 0x33, 0x44, 0x55 }, &s_open_mac);
        try std.testing.expectEqual(@as(usize, 128), s_iface.mtu);
        try std.testing.expect(s_iface.address_mapping_needed);
        try std.testing.expectEqual(@as(u32, 1), s_thread_create_calls);
        s_req.command = .uninitialize;
        drv.ethDriverNetif(&s_req);
        try std.testing.expectEqual(@as(u32, 1), s_close_calls);
    }

    fn testSendAndStatusA() !void {
        resetAll();
        setIfaceMac();
        s_req.command = .initialize;
        s_req.iface = &s_iface;
        s_req.ip = &s_ip;
        drv.ethDriverNetif(&s_req);
        s_req.command = .enable;
        drv.ethDriverNetif(&s_req);
        const body = [_]u8{ 1, 2, 3, 4 };
        const prepend = s_pkt.prepend_ptr.?;
        @memcpy(prepend[0..4], &body);
        s_pkt.append_ptr = prepend + 4;
        s_pkt.length = 4;
        s_req.command = .send_arp;
        s_req.packet = &s_pkt;
        s_req.dst_mac = .{ 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF };
        drv.ethDriverNetif(&s_req);
        try std.testing.expect(s_req.ok);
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

        s_req.command = .disable;
        drv.ethDriverNetif(&s_req);
        s_req.command = .send_arp;
        drv.ethDriverNetif(&s_req);
        try std.testing.expect(!s_req.ok);
        try std.testing.expectEqual(@as(u32, 2), s_tx_release_calls);

        s_req.command = .enable;
        drv.ethDriverNetif(&s_req);
        s_send_rc = fw_core.err.busy;
        s_req.command = .send_ipv4;
        drv.ethDriverNetif(&s_req);
        try std.testing.expect(!s_req.ok);
    }

    fn testGetStatusAndRx() !void {
        var link: bool = false;
        s_req.command = .get_status;
        s_req.link_up_out = &link;
        drv.ethDriverNetif(&s_req);
        try std.testing.expect(s_req.ok);
        try std.testing.expect(link);
        s_req.command = .disable;
        drv.ethDriverNetif(&s_req);
        s_req.command = .get_status;
        drv.ethDriverNetif(&s_req);
        try std.testing.expect(link);
        s_req.command = .uninitialize;
        drv.ethDriverNetif(&s_req);
        s_req.command = .get_status;
        drv.ethDriverNetif(&s_req);
        try std.testing.expect(!link);

        resetAll();
        try std.testing.expectEqual(fw_core.err.ok, drv.bind(&s_mock_netif, &s_ops_b));
        setIfaceMac();
        s_req.command = .initialize;
        s_req.iface = &s_iface;
        s_req.ip = &s_ip;
        drv.ethDriverNetif(&s_req);
        try std.testing.expectEqual(@as(usize, 1514), s_iface.mtu);
        link = true;
        s_req.command = .get_status;
        s_req.link_up_out = &link;
        drv.ethDriverNetif(&s_req);
        try std.testing.expect(!link);
        s_req.command = .enable;
        drv.ethDriverNetif(&s_req);
        try std.testing.expect(s_iface.link_up);
        s_req.command = .get_status;
        drv.ethDriverNetif(&s_req);
        try std.testing.expect(link);
        s_req.command = .uninitialize;
        drv.ethDriverNetif(&s_req);
        try std.testing.expectEqual(@as(u32, 0), s_close_calls);
    }

    fn testDeferredRxAndNoOps() !void {
        resetAll();
        setIfaceMac();
        s_req.command = .initialize;
        s_req.iface = &s_iface;
        s_req.ip = &s_ip;
        drv.ethDriverNetif(&s_req);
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
        s_req.command = .deferred_rx;
        drv.ethDriverNetif(&s_req);
        try std.testing.expect(s_req.ok);
        try std.testing.expectEqual(@as(u32, 3), s_alloc_calls);
        try std.testing.expectEqual(@as(u32, 1), s_ip_defer);
        try std.testing.expectEqual(@as(u32, 1), s_arp_defer);
        try std.testing.expectEqual(@as(u32, 0), s_rarp_defer);
        try std.testing.expectEqual(@as(u32, 1), s_release_calls);
        try std.testing.expect(s_last_ip_pkt != null);
        try std.testing.expectEqual(@as(usize, 1), s_last_ip_pkt.?.length);
        s_alloc_calls = 0;
        drv.ethDriverNetif(&s_req);
        try std.testing.expectEqual(@as(u32, 0), s_alloc_calls);

        resetAll();
        setIfaceMac();
        s_req.command = .initialize;
        s_req.iface = &s_iface;
        s_req.ip = &s_ip;
        drv.ethDriverNetif(&s_req);
        s_req.command = .multicast_join;
        drv.ethDriverNetif(&s_req);
        try std.testing.expect(s_req.ok);
        s_req.command = .interface_attach;
        drv.ethDriverNetif(&s_req);
        try std.testing.expect(s_req.ok);
        s_req.command = .uninitialize;
        drv.ethDriverNetif(&s_req);
    }

    fn testSetMacParity() !void {
        resetAll();
        setIfaceMac();
        drv.setMac(null);
        s_req.command = .initialize;
        s_req.iface = &s_iface;
        s_req.ip = &s_ip;
        drv.ethDriverNetif(&s_req);
        try std.testing.expect(s_req.ok);
        try std.testing.expectEqual(@as(u32, 1), s_open_calls);
        try std.testing.expectEqual(@as(u8, 0x00), s_open_mac[0]);
        try std.testing.expectEqual(@as(u8, 0x55), s_open_mac[5]);
        s_req.command = .uninitialize;
        drv.ethDriverNetif(&s_req);
        try std.testing.expectEqual(fw_core.err.ok, drv.bind(&s_mock_netif, &s_ops_a));
        const app_mac = [_]u8{ 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF };
        drv.setMac(&app_mac);
        s_req.command = .initialize;
        drv.ethDriverNetif(&s_req);
        try std.testing.expect(s_req.ok);
        try std.testing.expectEqual(@as(u32, 2), s_open_calls);
        try std.testing.expectEqualSlices(u8, &app_mac, &s_open_mac);
        try std.testing.expectEqualSlices(u8, &app_mac, &s_iface.mac);
        s_req.command = .uninitialize;
        drv.ethDriverNetif(&s_req);
        try std.testing.expectEqual(@as(u32, 1), s_close_calls);
    }

    test "eth_driver_netif end-to-end state and frame flow" {
        nt.setHooks(.{
            .packet_allocate = mockPacketAllocate,
            .packet_append = mockPacketAppend,
            .packet_release = mockPacketRelease,
            .packet_transmit_release = mockPacketTransmitRelease,
            .ip_deferred_receive = mockDeliverIp,
            .arp_deferred_receive = mockDeliverArp,
            .rarp_deferred_receive = mockDeliverRarp,
        });
        defer nt.resetHooks();
        rtos.setOps(.{ .thread_spawn = mockThreadSpawn });
        defer rtos.resetOps();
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
        const c6_ops = glue_c6.c6Ops();
        try std.testing.expectEqual(@as(u16, 1514), c6_ops.mtu);
        try std.testing.expect(c6_ops.close == null);
        try std.testing.expect(c6_ops.link_up == null);
        var mac = [_]u8{ 1, 2, 3, 4, 5, 6 };
        try std.testing.expectEqual(fw_core.err.ok, c6_ops.open.?(&mac));

        const np_ops = glue_net_pal.netPalOps();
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
