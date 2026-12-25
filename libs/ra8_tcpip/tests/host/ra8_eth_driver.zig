//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host behavioral tests for `nx_ether_driver_ra8_eth` mutex serialization,
//! zero lock-nesting during deferred RX dispatch, and MTU=1500/MSS=1460 parity.

const std = @import("std");
const fw_core = @import("fw_core");
const ra8_hal = @import("ra8_hal");
const nt = @import("net_types");
const drv = @import("nx_ether_driver_ra8_eth");
const net_ip = @import("net_ip");

test {
    std.testing.refAllDecls(drv);
    std.testing.refAllDecls(net_ip);
}

const Mock = struct {
    var mtx_create_calls: u32 = 0;
    var mtx_create_inherit_ok: u32 = 0;
    var active_mutexes: i32 = 0;
    var tx_write_calls: u32 = 0;
    var tx_write_locked: bool = false;
    var rx_read_calls: u32 = 0;
    var rx_read_locked: bool = false;
    var rx_pending: bool = false;
    var close_calls: u32 = 0;
    var pkt_storage: [1600]u8 = @splat(0);
    var pkt_cb: nt.NxPacket = .{};
    var rx_frame: [64]u8 = blk: {
        var f: [64]u8 = @splat(0xAA);
        f[12] = 0x08;
        f[13] = 0x00;
        break :blk f;
    };

    fn reset() void {
        mtx_create_calls = 0;
        mtx_create_inherit_ok = 0;
        active_mutexes = 0;
        tx_write_calls = 0;
        tx_write_locked = false;
        rx_read_calls = 0;
        rx_read_locked = false;
        rx_pending = false;
        close_calls = 0;
        pkt_cb = .{
            .nx_packet_data_start = &pkt_storage,
            .nx_packet_data_end = @ptrFromInt(@intFromPtr(&pkt_storage) + pkt_storage.len),
            .nx_packet_prepend_ptr = @ptrFromInt(@intFromPtr(&pkt_storage) + 32),
            .nx_packet_append_ptr = @ptrFromInt(@intFromPtr(&pkt_storage) + 32),
            .nx_packet_length = 0,
        };
    }
};

export fn _txe_mutex_create(m: ?*nt.TxMutex, _: ?[*:0]nt.CHAR, inherit: nt.UINT, _: nt.UINT) callconv(.c) nt.UINT {
    Mock.mtx_create_calls += 1;
    if (inherit == nt.TX_INHERIT) Mock.mtx_create_inherit_ok += 1;
    if (m) |mp| mp.tx_mutex_id = 0x4D55_5445;
    return nt.TX_SUCCESS;
}
export fn _tx_mutex_create(m: *anyopaque, _: [*]u8, inherit: u32) callconv(.c) u32 {
    _ = m;
    if (inherit == nt.TX_INHERIT) Mock.mtx_create_inherit_ok += 1;
    Mock.mtx_create_calls += 1;
    return nt.TX_SUCCESS;
}
export fn _tx_mutex_delete(_: *anyopaque) callconv(.c) u32 {
    return nt.TX_SUCCESS;
}
export fn _tx_mutex_get(_: ?*nt.TxMutex, _: nt.ULONG) callconv(.c) nt.UINT {
    Mock.active_mutexes += 1;
    return nt.TX_SUCCESS;
}
export fn _tx_mutex_put(_: ?*nt.TxMutex) callconv(.c) nt.UINT {
    Mock.active_mutexes -= 1;
    return nt.TX_SUCCESS;
}
export fn _tx_thread_create(_: *anyopaque, _: [*]u8, _: *const fn (usize) callconv(.c) void, _: usize, _: ?*anyopaque, _: usize, _: u32, _: u32, _: usize, _: u32) callconv(.c) u32 {
    return nt.TX_SUCCESS;
}
export fn _txe_thread_create(_: ?*nt.TxThread, _: ?[*:0]nt.CHAR, _: *const fn (nt.ULONG) callconv(.c) void, _: nt.ULONG, _: ?*anyopaque, _: nt.ULONG, _: nt.UINT, _: nt.UINT, _: nt.ULONG, _: nt.UINT, _: nt.UINT) callconv(.c) nt.UINT {
    return nt.TX_SUCCESS;
}
export fn _tx_thread_terminate(_: *anyopaque) callconv(.c) u32 {
    return nt.TX_SUCCESS;
}
export fn _tx_thread_delete(_: *anyopaque) callconv(.c) u32 {
    return nt.TX_SUCCESS;
}
export fn _tx_thread_sleep(_: nt.ULONG) callconv(.c) nt.UINT {
    return nt.TX_SUCCESS;
}
export fn ra8_eth_open(_: *const ra8_hal.eth.Cfg) callconv(.c) u16 {
    return fw_core.err.k_ra8_ok;
}
export fn ra8_eth_close() callconv(.c) u16 {
    Mock.close_calls += 1;
    return fw_core.err.k_ra8_ok;
}
export fn ra8_eth_write(_: [*]const u8, _: u32) callconv(.c) u16 {
    Mock.tx_write_calls += 1;
    Mock.tx_write_locked = (Mock.active_mutexes == 1);
    return fw_core.err.k_ra8_ok;
}
export fn ra8_eth_read(buf: [*]u8, max_len: u32, got: *u32) callconv(.c) u16 {
    Mock.rx_read_calls += 1;
    Mock.rx_read_locked = (Mock.active_mutexes == 1);
    if (!Mock.rx_pending or max_len < Mock.rx_frame.len) {
        got.* = 0;
        return fw_core.err.k_ra8_err_no_data;
    }
    Mock.rx_pending = false;
    @memcpy(buf[0..Mock.rx_frame.len], &Mock.rx_frame);
    got.* = Mock.rx_frame.len;
    return fw_core.err.k_ra8_ok;
}
export fn ra8_eth_link_status(out: *ra8_hal.eth.Link) callconv(.c) u16 {
    out.link_up = 1;
    return fw_core.err.k_ra8_ok;
}

var s_pool_mem: [16 * 2048]u8 align(8) = @splat(0);

test "ra8_eth driver locks staging buffers with TX_INHERIT and sets MTU=1500" {
    Mock.reset();
    var pool: nt.NxPacketPool = .{};
    var ip: nt.NxIp = .{};
    var ip_stack: [4096]u8 align(8) = @splat(0);
    var pool_name = "pool".*;
    var ip_name = "ip".*;
    const mac = [6]u8{ 0x02, 0x00, 0x00, 0x00, 0x00, 0x01 };
    drv.nx_ether_driver_ra8_eth_set_mac(&mac);

    try std.testing.expectEqual(nt.NX_SUCCESS, nt._nx_packet_pool_create(&pool, &pool_name, 1568, &s_pool_mem, s_pool_mem.len));
    try std.testing.expectEqual(
        nt.NX_SUCCESS,
        net_ip._nx_ip_create(&ip, &ip_name, 0xC0A8_012A, 0xFFFF_FF00, &pool, drv.nx_ether_driver_ra8_eth, &ip_stack, ip_stack.len, 1),
    );
    try std.testing.expectEqual(@as(usize, 1500), ip.nx_ip_interface[0].nx_interface_ip_mtu_size);
    try std.testing.expectEqual(nt.NX_TRUE, ip.nx_ip_interface[0].nx_interface_link_up);
    try std.testing.expectEqual(@as(u32, 3), Mock.mtx_create_calls);
    try std.testing.expectEqual(@as(u32, 3), Mock.mtx_create_inherit_ok);
    try std.testing.expectEqual(nt.NX_SUCCESS, net_ip.nx_ip_fragment_enable(&ip));
    try std.testing.expectEqual(nt.NX_PTR_ERROR, net_ip.nx_ip_fragment_enable(null));
    try std.testing.expect(!net_ip.fragmentation_supported);
    try std.testing.expectEqual(@as(usize, 1500), net_ip.effectiveMtu(0));
    try std.testing.expectEqual(@as(usize, 1500), net_ip.effectiveMtu(9000));
    try std.testing.expectEqual(@as(u16, 1460), net_ip.effectiveTcpMss(1500));
    try std.testing.expectEqual(@as(u16, 1240), net_ip.effectiveTcpMss(1280));

    // TX holds s_tx_mtx during ra8_eth_write and releases before returning.
    var tx_pkt_opt: ?*nt.NxPacket = null;
    try std.testing.expectEqual(nt.NX_SUCCESS, nt.nx_packet_allocate(&pool, &tx_pkt_opt, 0, nt.NX_NO_WAIT));
    const tx_pkt = tx_pkt_opt.?;
    var payload = "hello-eth".*;
    try std.testing.expectEqual(nt.NX_SUCCESS, nt.nx_packet_data_append(tx_pkt, @ptrCast(&payload), payload.len, &pool, nt.NX_NO_WAIT));
    var req = nt.NxIpDriver{
        .nx_ip_driver_command = nt.NX_LINK_PACKET_SEND,
        .nx_ip_driver_ptr = &ip,
        .nx_ip_driver_interface = &ip.nx_ip_interface[0],
        .nx_ip_driver_packet = tx_pkt,
    };
    drv.nx_ether_driver_ra8_eth(&req);
    try std.testing.expectEqual(nt.NX_SUCCESS, req.nx_ip_driver_status);
    try std.testing.expectEqual(@as(u32, 1), Mock.tx_write_calls);
    try std.testing.expect(Mock.tx_write_locked);
    try std.testing.expectEqual(@as(i32, 0), Mock.active_mutexes);

    // RX holds s_rx_mtx during ra8_eth_read and releases before dispatch into net_ip.
    const avail_before_rx = pool.nx_packet_pool_available;
    Mock.rx_pending = true;
    req.nx_ip_driver_command = nt.NX_LINK_DEFERRED_PROCESSING;
    req.nx_ip_driver_packet = null;
    drv.nx_ether_driver_ra8_eth(&req);
    try std.testing.expectEqual(nt.NX_SUCCESS, req.nx_ip_driver_status);
    try std.testing.expect(Mock.rx_read_locked);
    try std.testing.expectEqual(@as(i32, 0), Mock.active_mutexes);
    try std.testing.expectEqual(avail_before_rx, pool.nx_packet_pool_available);

    // Mock _tx_thread_create never executes ipWorkerThread; signal worker exit before delete.
    @atomicStore(bool, &net_ip.s_ip_slots[0].worker_done, true, .release);
    // Delete calls driver uninit which drains via both mutexes before closing.
    try std.testing.expectEqual(nt.NX_SUCCESS, net_ip.nx_ip_delete(&ip));
    try std.testing.expectEqual(@as(u32, 1), Mock.close_calls);
    try std.testing.expectEqual(@as(i32, 0), Mock.active_mutexes);
    try std.testing.expectEqual(pool.nx_packet_pool_total, pool.nx_packet_pool_available);
}
