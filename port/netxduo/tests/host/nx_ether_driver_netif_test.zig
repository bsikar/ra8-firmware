//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host unit tests for the unified NetX Duo driver (`nx_ether_driver_netif`).

const std = @import("std");
const c = @import("c");
const drv = @import("nx_ether_driver_netif");
const glue_c6 = @import("glue_c6");
const glue_net_pal = @import("glue_net_pal");

var s_alloc_calls: u32 = 0;
var s_append_calls: u32 = 0;
var s_release_calls: u32 = 0;
var s_tx_release_calls: u32 = 0;
var s_ip_defer: u32 = 0;
var s_arp_defer: u32 = 0;
var s_rarp_defer: u32 = 0;
var s_thread_create_calls: u32 = 0;
var s_last_ip_pkt: ?*c.NX_PACKET = null;
var s_pkt: c.NX_PACKET = std.mem.zeroes(c.NX_PACKET);
var s_pkt_buf: [1600]u8 = @splat(0);
var s_alloc_rc: c.UINT = 0;
var s_append_rc: c.UINT = 0;
var s_send_rc: c.ra8_err_t = 0;

export fn nx_packet_allocate(_: ?*c.NX_PACKET_POOL, pkt: [*c]?*c.NX_PACKET, _: c.UINT, _: c.ULONG) callconv(.c) c.UINT {
    s_alloc_calls += 1;
    pkt[0] = &s_pkt;
    return s_alloc_rc;
}

export fn nx_packet_data_append(pkt: *c.NX_PACKET, d: ?*anyopaque, n: c.ULONG, _: ?*c.NX_PACKET_POOL, _: c.ULONG) callconv(.c) c.UINT {
    s_append_calls += 1;
    const dst: [*]u8 = @ptrCast(pkt.nx_packet_prepend_ptr);
    const src: [*]const u8 = @ptrCast(d.?);
    @memcpy(dst[0..n], src[0..n]);
    pkt.nx_packet_length = n;
    pkt.nx_packet_append_ptr = @ptrCast(dst + n);
    return s_append_rc;
}

export fn nx_packet_release(_: ?*c.NX_PACKET) callconv(.c) c.UINT {
    s_release_calls += 1;
    return 0;
}

export fn nx_packet_transmit_release(_: ?*c.NX_PACKET) callconv(.c) c.UINT {
    s_tx_release_calls += 1;
    return 0;
}

export fn _nx_ip_packet_deferred_receive(_: ?*c.NX_IP, pkt: ?*c.NX_PACKET) callconv(.c) void {
    s_ip_defer += 1;
    s_last_ip_pkt = pkt;
}

export fn _nx_arp_packet_deferred_receive(_: ?*c.NX_IP, _: ?*c.NX_PACKET) callconv(.c) void {
    s_arp_defer += 1;
}

export fn _nx_rarp_packet_deferred_receive(_: ?*c.NX_IP, _: ?*c.NX_PACKET) callconv(.c) void {
    s_rarp_defer += 1;
}

export fn tx_thread_create(_: ?*c.TX_THREAD, _: [*c]c.CHAR, _: ?*const fn (c.ULONG) callconv(.c) void, _: c.ULONG, _: ?*anyopaque, _: c.ULONG, _: c.UINT, _: c.UINT, _: c.ULONG, _: c.UINT) callconv(.c) c.UINT {
    s_thread_create_calls += 1;
    return 0;
}

export fn tx_thread_sleep(_: c.ULONG) callconv(.c) void {}

var s_mock_send_frame: [1600]u8 = @splat(0);
var s_mock_send_len: u16 = 0;
var s_mock_rx_queue: [4][1600]u8 = @splat(@splat(0));
var s_mock_rx_len: [4]u16 = @splat(0);
var s_mock_rx_head: usize = 0;
var s_mock_rx_tail: usize = 0;
var s_poll_calls: u32 = 0;
var s_mock_netif: c.ra8_io_netif_t = .{
    .iface = @ptrFromInt(1),
    .ctx = @ptrFromInt(1),
};

export fn ra8_io_netif_send(_: ?*const c.ra8_io_netif_t, frame: [*]const u8, len: u16) callconv(.c) c.ra8_err_t {
    @memcpy(s_mock_send_frame[0..len], frame[0..len]);
    s_mock_send_len = len;
    return s_send_rc;
}

export fn ra8_io_netif_poll(_: ?*const c.ra8_io_netif_t, out_buf: [*]u8, inout_len: *u16) callconv(.c) c.ra8_err_t {
    s_poll_calls += 1;
    if (s_mock_rx_head == s_mock_rx_tail) {
        return c.k_ra8_err_no_data;
    }
    const len = s_mock_rx_len[s_mock_rx_tail];
    @memcpy(out_buf[0..len], s_mock_rx_queue[s_mock_rx_tail][0..len]);
    inout_len.* = len;
    s_mock_rx_tail += 1;
    return c.k_ra8_ok;
}

var s_open_calls: u32 = 0;
var s_close_calls: u32 = 0;
var s_open_mac: [6]u8 = @splat(0);

fn fakeOpenA(mac: [*c]const u8) callconv(.c) c.ra8_err_t {
    s_open_calls += 1;
    @memcpy(&s_open_mac, mac[0..6]);
    return c.k_ra8_ok;
}
fn fakeCloseA() callconv(.c) void {
    s_close_calls += 1;
}
fn fakeLinkA() callconv(.c) bool {
    return true;
}
const s_ops_a = c.nx_netif_backend_ops_t{
    .open = fakeOpenA,
    .close = fakeCloseA,
    .link_up = fakeLinkA,
    .mtu = 128,
};

fn fakeOpenB(_: [*c]const u8) callconv(.c) c.ra8_err_t {
    s_open_calls += 1;
    return c.k_ra8_ok;
}
const s_ops_b = c.nx_netif_backend_ops_t{
    .open = fakeOpenB,
    .close = null,
    .link_up = null,
    .mtu = 1514,
};

var s_ip: c.NX_IP = std.mem.zeroes(c.NX_IP);
var s_pool: c.NX_PACKET_POOL = std.mem.zeroes(c.NX_PACKET_POOL);
var s_iface: c.NX_INTERFACE = std.mem.zeroes(c.NX_INTERFACE);
var s_req: c.NX_IP_DRIVER = std.mem.zeroes(c.NX_IP_DRIVER);

fn resetAll() void {
    s_pkt = std.mem.zeroes(c.NX_PACKET);
    s_pkt_buf = @splat(0);
    s_pkt.nx_packet_prepend_ptr = &s_pkt_buf[8];
    s_pkt.nx_packet_append_ptr = s_pkt.nx_packet_prepend_ptr;
    s_iface = std.mem.zeroes(c.NX_INTERFACE);
    s_req = std.mem.zeroes(c.NX_IP_DRIVER);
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
    s_send_rc = c.k_ra8_ok;
    s_alloc_rc = 0;
    s_append_rc = 0;
    s_mock_send_frame = @splat(0);
    s_mock_send_len = 0;
    s_ip.nx_ip_default_packet_pool = &s_pool;
}

fn setIfaceMac() void {
    s_iface.nx_interface_physical_address_msw = (@as(c.ULONG, 0x00) << 8) | 0x11;
    s_iface.nx_interface_physical_address_lsw = (@as(c.ULONG, 0x22) << 24) |
        (@as(c.ULONG, 0x33) << 16) |
        (@as(c.ULONG, 0x44) << 8) |
        0x55;
}

test "nx_ether_driver_netif end-to-end state and frame flow" {
    // 1. Bind guards
    resetAll();
    s_req.nx_ip_driver_command = c.NX_LINK_INITIALIZE;
    s_req.nx_ip_driver_interface = &s_iface;
    drv.nx_ether_driver_netif(&s_req);
    try std.testing.expectEqual(@as(c.UINT, c.NX_NOT_SUCCESSFUL), s_req.nx_ip_driver_status);
    try std.testing.expectEqual(@as(u32, 0), s_open_calls);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, drv.nx_ether_driver_netif_bind(null, &s_ops_a));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, drv.nx_ether_driver_netif_bind(&s_mock_netif, null));
    try std.testing.expectEqual(c.k_ra8_ok, drv.nx_ether_driver_netif_bind(&s_mock_netif, &s_ops_a));

    // 2. Init / uninit backend A
    resetAll();
    setIfaceMac();
    s_req.nx_ip_driver_command = c.NX_LINK_INITIALIZE;
    s_req.nx_ip_driver_interface = &s_iface;
    s_req.nx_ip_driver_ptr = &s_ip;
    drv.nx_ether_driver_netif(&s_req);
    try std.testing.expectEqual(@as(c.UINT, c.NX_SUCCESS), s_req.nx_ip_driver_status);
    try std.testing.expectEqual(@as(u32, 1), s_open_calls);
    try std.testing.expectEqualSlices(u8, &.{ 0x00, 0x11, 0x22, 0x33, 0x44, 0x55 }, &s_open_mac);
    try std.testing.expectEqual(@as(c.ULONG, 128), s_iface.nx_interface_ip_mtu_size);
    try std.testing.expectEqual(@as(c.UINT, c.NX_TRUE), s_iface.nx_interface_address_mapping_needed);
    try std.testing.expectEqual(@as(u32, 1), s_thread_create_calls);
    s_req.nx_ip_driver_command = c.NX_LINK_UNINITIALIZE;
    drv.nx_ether_driver_netif(&s_req);
    try std.testing.expectEqual(@as(u32, 1), s_close_calls);

    // 3. Send header, runt padding, and enable/disable gates
    resetAll();
    setIfaceMac();
    s_req.nx_ip_driver_command = c.NX_LINK_INITIALIZE;
    s_req.nx_ip_driver_interface = &s_iface;
    s_req.nx_ip_driver_ptr = &s_ip;
    drv.nx_ether_driver_netif(&s_req);
    s_req.nx_ip_driver_command = c.NX_LINK_ENABLE;
    drv.nx_ether_driver_netif(&s_req);
    const body = [_]u8{ 1, 2, 3, 4 };
    const prepend: [*]u8 = @ptrCast(s_pkt.nx_packet_prepend_ptr);
    @memcpy(prepend[0..4], &body);
    s_pkt.nx_packet_append_ptr = @ptrCast(prepend + 4);
    s_pkt.nx_packet_length = 4;
    s_req.nx_ip_driver_command = c.NX_LINK_ARP_SEND;
    s_req.nx_ip_driver_packet = &s_pkt;
    s_req.nx_ip_driver_physical_address_msw = (@as(c.ULONG, 0xAA) << 8) | 0xBB;
    s_req.nx_ip_driver_physical_address_lsw = (@as(c.ULONG, 0xCC) << 24) | (@as(c.ULONG, 0xDD) << 16) | (@as(c.ULONG, 0xEE) << 8) | 0xFF;
    drv.nx_ether_driver_netif(&s_req);
    try std.testing.expectEqual(@as(c.UINT, c.NX_SUCCESS), s_req.nx_ip_driver_status);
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

    s_req.nx_ip_driver_command = c.NX_LINK_DISABLE;
    drv.nx_ether_driver_netif(&s_req);
    s_req.nx_ip_driver_command = c.NX_LINK_ARP_SEND;
    drv.nx_ether_driver_netif(&s_req);
    try std.testing.expectEqual(@as(c.UINT, c.NX_NOT_SUCCESSFUL), s_req.nx_ip_driver_status);
    try std.testing.expectEqual(@as(u32, 2), s_tx_release_calls);

    s_req.nx_ip_driver_command = c.NX_LINK_ENABLE;
    drv.nx_ether_driver_netif(&s_req);
    s_send_rc = c.k_ra8_err_busy;
    s_req.nx_ip_driver_command = c.NX_LINK_PACKET_SEND;
    drv.nx_ether_driver_netif(&s_req);
    try std.testing.expectEqual(@as(c.UINT, c.NX_NOT_SUCCESSFUL), s_req.nx_ip_driver_status);

    // 4. GET_STATUS net_pal shape
    var link: c.ULONG = 9;
    s_req.nx_ip_driver_command = c.NX_LINK_GET_STATUS;
    s_req.nx_ip_driver_return_ptr = &link;
    drv.nx_ether_driver_netif(&s_req);
    try std.testing.expectEqual(@as(c.UINT, c.NX_SUCCESS), s_req.nx_ip_driver_status);
    try std.testing.expectEqual(@as(c.ULONG, c.NX_TRUE), link);
    s_req.nx_ip_driver_command = c.NX_LINK_DISABLE;
    drv.nx_ether_driver_netif(&s_req);
    s_req.nx_ip_driver_command = c.NX_LINK_GET_STATUS;
    drv.nx_ether_driver_netif(&s_req);
    try std.testing.expectEqual(@as(c.ULONG, c.NX_TRUE), link);
    s_req.nx_ip_driver_command = c.NX_LINK_UNINITIALIZE;
    drv.nx_ether_driver_netif(&s_req);
    s_req.nx_ip_driver_command = c.NX_LINK_GET_STATUS;
    drv.nx_ether_driver_netif(&s_req);
    try std.testing.expectEqual(@as(c.ULONG, c.NX_FALSE), link);

    // 5. GET_STATUS mirror shape (c6link)
    resetAll();
    try std.testing.expectEqual(c.k_ra8_ok, drv.nx_ether_driver_netif_bind(&s_mock_netif, &s_ops_b));
    setIfaceMac();
    s_req.nx_ip_driver_command = c.NX_LINK_INITIALIZE;
    s_req.nx_ip_driver_interface = &s_iface;
    s_req.nx_ip_driver_ptr = &s_ip;
    drv.nx_ether_driver_netif(&s_req);
    try std.testing.expectEqual(@as(c.ULONG, 1514), s_iface.nx_interface_ip_mtu_size);
    link = 9;
    s_req.nx_ip_driver_command = c.NX_LINK_GET_STATUS;
    s_req.nx_ip_driver_return_ptr = &link;
    drv.nx_ether_driver_netif(&s_req);
    try std.testing.expectEqual(@as(c.ULONG, c.NX_FALSE), link);
    s_req.nx_ip_driver_command = c.NX_LINK_ENABLE;
    drv.nx_ether_driver_netif(&s_req);
    try std.testing.expectEqual(@as(c.UINT, c.NX_TRUE), s_iface.nx_interface_link_up);
    s_req.nx_ip_driver_command = c.NX_LINK_GET_STATUS;
    drv.nx_ether_driver_netif(&s_req);
    try std.testing.expectEqual(@as(c.ULONG, c.NX_TRUE), link);
    s_req.nx_ip_driver_command = c.NX_LINK_UNINITIALIZE;
    drv.nx_ether_driver_netif(&s_req);
    try std.testing.expectEqual(@as(u32, 0), s_close_calls);

    // 6. Deferred RX dispatch
    resetAll();
    setIfaceMac();
    s_req.nx_ip_driver_command = c.NX_LINK_INITIALIZE;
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
    s_req.nx_ip_driver_command = c.NX_LINK_DEFERRED_PROCESSING;
    drv.nx_ether_driver_netif(&s_req);
    try std.testing.expectEqual(@as(c.UINT, c.NX_SUCCESS), s_req.nx_ip_driver_status);
    try std.testing.expectEqual(@as(u32, 3), s_alloc_calls);
    try std.testing.expectEqual(@as(u32, 1), s_ip_defer);
    try std.testing.expectEqual(@as(u32, 1), s_arp_defer);
    try std.testing.expectEqual(@as(u32, 0), s_rarp_defer);
    try std.testing.expectEqual(@as(u32, 1), s_release_calls);
    try std.testing.expect(s_last_ip_pkt != null);
    try std.testing.expectEqual(@as(c.ULONG, 1), s_last_ip_pkt.?.nx_packet_length);
    s_alloc_calls = 0;
    drv.nx_ether_driver_netif(&s_req);
    try std.testing.expectEqual(@as(u32, 0), s_alloc_calls);

    // 7. No-op commands + unknown default
    resetAll();
    setIfaceMac();
    s_req.nx_ip_driver_command = c.NX_LINK_INITIALIZE;
    s_req.nx_ip_driver_interface = &s_iface;
    s_req.nx_ip_driver_ptr = &s_ip;
    drv.nx_ether_driver_netif(&s_req);
    s_req.nx_ip_driver_command = c.NX_LINK_MULTICAST_JOIN;
    drv.nx_ether_driver_netif(&s_req);
    try std.testing.expectEqual(@as(c.UINT, c.NX_SUCCESS), s_req.nx_ip_driver_status);
    s_req.nx_ip_driver_command = c.NX_LINK_INTERFACE_ATTACH;
    drv.nx_ether_driver_netif(&s_req);
    try std.testing.expectEqual(@as(c.UINT, c.NX_SUCCESS), s_req.nx_ip_driver_status);
    s_req.nx_ip_driver_command = 0x99;
    drv.nx_ether_driver_netif(&s_req);
    try std.testing.expectEqual(@as(c.UINT, c.NX_NOT_SUCCESSFUL), s_req.nx_ip_driver_status);
    s_req.nx_ip_driver_command = c.NX_LINK_UNINITIALIZE;
    drv.nx_ether_driver_netif(&s_req);

    // 8. set_mac parity
    resetAll();
    setIfaceMac();
    drv.nx_ether_driver_netif_set_mac(null);
    s_req.nx_ip_driver_command = c.NX_LINK_INITIALIZE;
    s_req.nx_ip_driver_interface = &s_iface;
    s_req.nx_ip_driver_ptr = &s_ip;
    drv.nx_ether_driver_netif(&s_req);
    try std.testing.expectEqual(@as(c.UINT, c.NX_SUCCESS), s_req.nx_ip_driver_status);
    try std.testing.expectEqual(@as(u32, 1), s_open_calls);
    try std.testing.expectEqual(@as(u8, 0x00), s_open_mac[0]);
    try std.testing.expectEqual(@as(u8, 0x55), s_open_mac[5]);
    s_req.nx_ip_driver_command = c.NX_LINK_UNINITIALIZE;
    drv.nx_ether_driver_netif(&s_req);
    try std.testing.expectEqual(c.k_ra8_ok, drv.nx_ether_driver_netif_bind(&s_mock_netif, &s_ops_a));
    const app_mac = [_]u8{ 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF };
    drv.nx_ether_driver_netif_set_mac(&app_mac);
    s_req.nx_ip_driver_command = c.NX_LINK_INITIALIZE;
    drv.nx_ether_driver_netif(&s_req);
    try std.testing.expectEqual(@as(c.UINT, c.NX_SUCCESS), s_req.nx_ip_driver_status);
    try std.testing.expectEqual(@as(u32, 2), s_open_calls);
    try std.testing.expectEqualSlices(u8, &app_mac, &s_open_mac);
    try std.testing.expectEqual((@as(c.ULONG, 0xAA) << 8) | 0xBB, s_iface.nx_interface_physical_address_msw);
    try std.testing.expectEqual((@as(c.ULONG, 0xCC) << 24) | (@as(c.ULONG, 0xDD) << 16) | (@as(c.ULONG, 0xEE) << 8) | 0xFF, s_iface.nx_interface_physical_address_lsw);
    s_req.nx_ip_driver_command = c.NX_LINK_UNINITIALIZE;
    drv.nx_ether_driver_netif(&s_req);
    try std.testing.expectEqual(@as(u32, 1), s_close_calls);
}

var s_pal_init_calls: u32 = 0;
var s_pal_deinit_calls: u32 = 0;
var s_pal_link_state: c.ra8_net_pal_link_state_t = c.k_ra8_net_pal_link_up;

export fn ra8_net_pal_init(_: ?*const c.ra8_net_pal_mac_t) callconv(.c) c.ra8_err_t {
    s_pal_init_calls += 1;
    return c.k_ra8_ok;
}
export fn ra8_net_pal_deinit() callconv(.c) c.ra8_err_t {
    s_pal_deinit_calls += 1;
    return c.k_ra8_ok;
}
export fn ra8_net_pal_link_status(out: *c.ra8_net_pal_link_state_t) callconv(.c) c.ra8_err_t {
    out.* = s_pal_link_state;
    return c.k_ra8_ok;
}

test "netif backend glue ops contracts (c6 and net_pal)" {
    const c6_ops = glue_c6.nx_ether_driver_netif_c6_ops();
    try std.testing.expectEqual(@as(u16, 1514), c6_ops.mtu);
    try std.testing.expect(c6_ops.close == null);
    try std.testing.expect(c6_ops.link_up == null);
    var mac = [_]u8{ 1, 2, 3, 4, 5, 6 };
    try std.testing.expectEqual(c.k_ra8_ok, c6_ops.open.?(&mac[0]));

    const np_ops = glue_net_pal.nx_ether_driver_netif_net_pal_ops();
    try std.testing.expectEqual(@as(u16, 128), np_ops.mtu);
    try std.testing.expectEqual(c.k_ra8_ok, np_ops.open.?(&mac[0]));
    try std.testing.expectEqual(@as(u32, 1), s_pal_init_calls);
    try std.testing.expect(np_ops.link_up.?());
    s_pal_link_state = c.k_ra8_net_pal_link_down;
    try std.testing.expect(!np_ops.link_up.?());
    np_ops.close.?();
    try std.testing.expectEqual(@as(u32, 1), s_pal_deinit_calls);
}
