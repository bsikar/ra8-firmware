//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host unit tests for the unified NetX Duo driver (`nx_ether_driver_netif`).

const std = @import("std");
const fw_core = @import("fw_core");
const ra8_io = @import("ra8_io");
const ra8_net_pal = @import("ra8_net_pal");
const nt = @import("net_types");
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

fn mock_nx_packet_allocate(_: ?*nt.NxPacketPool, pkt: ?*?*nt.NxPacket, _: nt.UINT, _: nt.ULONG) callconv(.c) nt.UINT {
    s_alloc_calls += 1;
    if (pkt) |out| out.* = &s_pkt;
    return s_alloc_rc;
}

fn mock_nx_packet_data_append(pkt: ?*nt.NxPacket, d: ?*anyopaque, n: nt.ULONG, _: ?*nt.NxPacketPool, _: nt.ULONG) callconv(.c) nt.UINT {
    s_append_calls += 1;
    const p = pkt orelse return nt.NX_NOT_SUCCESSFUL;
    const dst = p.nx_packet_prepend_ptr orelse return nt.NX_NOT_SUCCESSFUL;
    const src: [*]const u8 = @ptrCast(d.?);
    @memcpy(dst[0..n], src[0..n]);
    p.nx_packet_length = n;
    p.nx_packet_append_ptr = dst + n;
    return s_append_rc;
}

fn mock_nx_packet_release(_: ?*nt.NxPacket) callconv(.c) nt.UINT {
    s_release_calls += 1;
    return 0;
}

fn mock_nx_packet_transmit_release(_: ?*nt.NxPacket) callconv(.c) nt.UINT {
    s_tx_release_calls += 1;
    return 0;
}

fn mock__nx_ip_packet_deferred_receive(_: ?*nt.NxIp, pkt: ?*nt.NxPacket) callconv(.c) void {
    s_ip_defer += 1;
    s_last_ip_pkt = pkt;
}

fn mock__nx_arp_packet_deferred_receive(_: ?*nt.NxIp, _: ?*nt.NxPacket) callconv(.c) void {
    s_arp_defer += 1;
}

fn mock__nx_rarp_packet_deferred_receive(_: ?*nt.NxIp, _: ?*nt.NxPacket) callconv(.c) void {
    s_rarp_defer += 1;
}

export fn _txe_thread_create(
    _: ?*nt.TxThread,
    _: ?[*:0]nt.CHAR,
    _: ?*const fn (nt.ULONG) callconv(.c) void,
    _: nt.ULONG,
    _: ?*anyopaque,
    _: nt.ULONG,
    _: nt.UINT,
    _: nt.UINT,
    _: nt.ULONG,
    _: nt.UINT,
    _: nt.UINT,
) callconv(.c) nt.UINT {
    s_thread_create_calls += 1;
    return nt.TX_SUCCESS;
}

export fn _tx_thread_sleep(_: nt.ULONG) callconv(.c) nt.UINT {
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

export fn ra8_io_netif_send(_: ?*const ra8_io.Netif, frame: ?[*]const u8, len: u16) callconv(.c) u16 {
    const src = frame orelse return fw_core.err.k_ra8_err_null_ptr;
    @memcpy(s_mock_send_frame[0..len], src[0..len]);
    s_mock_send_len = len;
    return s_send_rc;
}

export fn ra8_io_netif_poll(_: ?*const ra8_io.Netif, out_buf: ?[*]u8, inout_len: ?*u16) callconv(.c) u16 {
    s_poll_calls += 1;
    if (s_mock_rx_head == s_mock_rx_tail) {
        return fw_core.err.k_ra8_err_no_data;
    }
    const len = s_mock_rx_len[s_mock_rx_tail];
    @memcpy(out_buf.?[0..len], s_mock_rx_queue[s_mock_rx_tail][0..len]);
    inout_len.?.* = len;
    s_mock_rx_tail += 1;
    return fw_core.err.k_ra8_ok;
}

var s_open_calls: u32 = 0;
var s_close_calls: u32 = 0;
var s_open_mac: [6]u8 = @splat(0);

fn fakeOpenA(mac: ?[*]const u8) callconv(.c) u16 {
    s_open_calls += 1;
    @memcpy(&s_open_mac, mac.?[0..6]);
    return fw_core.err.k_ra8_ok;
}
fn fakeCloseA() callconv(.c) void {
    s_close_calls += 1;
}
fn fakeLinkA() callconv(.c) bool {
    return true;
}
const s_ops_a = nt.NxNetifBackendOps{
    .open = fakeOpenA,
    .close = fakeCloseA,
    .link_up = fakeLinkA,
    .mtu = 128,
};

fn fakeOpenB(_: ?[*]const u8) callconv(.c) u16 {
    s_open_calls += 1;
    return fw_core.err.k_ra8_ok;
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
    s_send_rc = fw_core.err.k_ra8_ok;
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
    try std.testing.expectEqual(fw_core.err.k_ra8_err_null_ptr, drv.nx_ether_driver_netif_bind(null, &s_ops_a));
    try std.testing.expectEqual(fw_core.err.k_ra8_err_null_ptr, drv.nx_ether_driver_netif_bind(&s_mock_netif, null));
    try std.testing.expectEqual(fw_core.err.k_ra8_ok, drv.nx_ether_driver_netif_bind(&s_mock_netif, &s_ops_a));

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
    s_send_rc = fw_core.err.k_ra8_err_busy;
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
    try std.testing.expectEqual(fw_core.err.k_ra8_ok, drv.nx_ether_driver_netif_bind(&s_mock_netif, &s_ops_b));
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
    try std.testing.expectEqual(fw_core.err.k_ra8_ok, drv.nx_ether_driver_netif_bind(&s_mock_netif, &s_ops_a));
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
    try testBindAndInitA();
    try testSendAndStatusA();
    try testGetStatusAndRx();
    try testDeferredRxAndNoOps();
    try testSetMacParity();
}

var s_eth_open_calls: u32 = 0;
var s_eth_close_calls: u32 = 0;
var s_eth_link_up: u8 = 1;

export fn _tx_mutex_get(_: ?*nt.TxMutex, _: nt.ULONG) callconv(.c) nt.UINT {
    return nt.TX_SUCCESS;
}
export fn _tx_mutex_put(_: ?*nt.TxMutex) callconv(.c) nt.UINT {
    return nt.TX_SUCCESS;
}
export fn ra8_log_emit_info(_: [*:0]const u8, _: [*:0]const u8) callconv(.c) void {}
export fn ra8_log_emit_error(_: [*:0]const u8, _: [*:0]const u8) callconv(.c) void {}
export fn ra8_log_emit_error_val(_: [*:0]const u8, _: [*:0]const u8, _: u32) callconv(.c) void {}
export fn ra8_eth_init(_: ?*const anyopaque) callconv(.c) u16 {
    s_eth_open_calls += 1;
    return fw_core.err.k_ra8_ok;
}
export fn ra8_eth_deinit() callconv(.c) u16 {
    s_eth_close_calls += 1;
    return fw_core.err.k_ra8_ok;
}
export fn ra8_eth_attach_handler(_: ?*const anyopaque, _: ?*anyopaque) callconv(.c) u16 {
    return fw_core.err.k_ra8_ok;
}
export fn ra8_eth_link_status(out: ?*extern struct { link_up: u8, speed_mbps: u16, full_duplex: u8 }) callconv(.c) u16 {
    if (out) |o| {
        o.link_up = s_eth_link_up;
        o.speed_mbps = 100;
        o.full_duplex = 1;
    }
    return fw_core.err.k_ra8_ok;
}
export fn ra8_eth_write(_: ?[*]const u8, _: u32) callconv(.c) u16 {
    return fw_core.err.k_ra8_ok;
}
export fn ra8_eth_read(_: ?[*]u8, _: u32, got: ?*u32) callconv(.c) u16 {
    if (got) |g| g.* = 0;
    return fw_core.err.k_ra8_err_no_data;
}

test "netif backend glue ops contracts (c6 and net_pal)" {
    const c6_ops = glue_c6.nx_ether_driver_netif_c6_ops();
    try std.testing.expectEqual(@as(u16, 1514), c6_ops.mtu);
    try std.testing.expect(c6_ops.close == null);
    try std.testing.expect(c6_ops.link_up == null);
    var mac = [_]u8{ 1, 2, 3, 4, 5, 6 };
    try std.testing.expectEqual(fw_core.err.k_ra8_ok, c6_ops.open.?(&mac));

    const np_ops = glue_net_pal.nx_ether_driver_netif_net_pal_ops();
    try std.testing.expectEqual(@as(u16, 128), np_ops.mtu);
    try std.testing.expectEqual(fw_core.err.k_ra8_ok, np_ops.open.?(&mac));
    try std.testing.expectEqual(@as(u32, 1), s_eth_open_calls);
    s_eth_link_up = 1;
    try std.testing.expect(np_ops.link_up.?());
    s_eth_link_up = 0;
    try std.testing.expect(!np_ops.link_up.?());
    np_ops.close.?();
    try std.testing.expectEqual(@as(u32, 1), s_eth_close_calls);
}
