//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NetX Duo network driver bridging onto the RA8 `ra8_eth` frame API.

const std = @import("std");
const builtin = @import("builtin");
const fw_core = @import("fw_core");
const ra8_hal = @import("ra8_hal");
const nt = @import("net_types.zig");
const common = @import("nx_ether_common.zig");

/// IP payload MTU matching Ethernet capacity (`max_frame - hdr_bytes` = 1500) and TCP MSS 1460.
const mtu: nt.ULONG = common.max_frame - common.hdr_bytes;
const worker_stack_bytes: usize = 4096;
const worker_priority: nt.UINT = 4;
const worker_period_ticks: nt.ULONG = 1;
const link_poll_period_ticks: u32 = 25;
const max_rx_drain_burst: usize = 64;

/// Pure-Zig DI seam for `ra8_eth` HAL calls, enabling isolated host unit tests
/// without link-time `export fn ra8_eth_*` symbol overrides.
pub const EthOps = struct {
    open: ?*const fn (*const ra8_hal.eth.Cfg) u16 = null,
    close: ?*const fn () u16 = null,
    write: ?*const fn ([*]const u8, u32) u16 = null,
    read: ?*const fn ([*]u8, u32, *u32) u16 = null,
    link_status: ?*const fn (*ra8_hal.eth.Link) u16 = null,
};

var eth_ops: EthOps = .{};

pub fn setEthOps(next: EthOps) void {
    eth_ops = next;
}

pub fn resetEthOps() void {
    eth_ops = .{};
}

fn callEthOpen(cfg: *const ra8_hal.eth.Cfg) u16 {
    if (eth_ops.open) |f| return f(cfg);
    if (comptime builtin.is_test) return fw_core.err.ok;
    return callEthOpen(cfg);
}

fn callEthClose() u16 {
    if (eth_ops.close) |f| return f();
    if (comptime builtin.is_test) return fw_core.err.ok;
    return callEthClose();
}

fn callEthWrite(buf: [*]const u8, len: u32) u16 {
    if (eth_ops.write) |f| return f(buf, len);
    if (comptime builtin.is_test) return fw_core.err.ok;
    return callEthWrite(buf, len);
}

fn callEthRead(buf: [*]u8, max_len: u32, got: *u32) u16 {
    if (eth_ops.read) |f| return f(buf, max_len, got);
    if (comptime builtin.is_test) {
        got.* = 0;
        return fw_core.err.no_data;
    }
    return callEthRead(buf, max_len, got);
}

fn callEthLinkStatus(link: *ra8_hal.eth.Link) u16 {
    if (eth_ops.link_status) |f| return f(link);
    if (comptime builtin.is_test) return fw_core.err.ok;
    return callEthLinkStatus(link);
}

pub const NxEtherDiag = extern struct {
    dispatch_total: u32 = 0,
    init_total: u32 = 0,
    enable_total: u32 = 0,
    send_total: u32 = 0,
    rx_total: u32 = 0,
    status_total: u32 = 0,
    last_cmd: u32 = 0,
    init_last_status: u32 = 0,
    send_last_status: u32 = 0,
    enable_last_link_up: u32 = 0,
    init_ra8_eth_open_err: u32 = 0,
    init_iface_null_hits: u32 = 0,
};

var diag_state: NxEtherDiag = .{};

pub fn diag() *const NxEtherDiag {
    return &diag_state;
}

pub fn resetDiag() void {
    diag_state = .{};
}

var tx_staging: [common.max_frame]u8 = @splat(0);
var rx_staging: [common.max_frame]u8 = @splat(0);
var ra8_eth_open: bool = false;
var link_up_state: bool = false;
var local_mac: [common.mac_len]u8 = @splat(0);
var local_mac_user_set: bool = false;

var rx_thread: nt.TxThread = .{};
var rx_thread_stack: [worker_stack_bytes]u8 align(8) = @splat(0);
var rx_ip: ?*nt.NxIp = null;
var rx_iface: ?*nt.NxInterface = null;
var rx_thread_made: bool = false;
var rx_link_synced: bool = false;
var rx_link_poll_cnt: u32 = 0;
var thread_name = [_]u8{ 'r', 'a', '8', '_', 'e', 't', 'h', '_', 'r', 'x', 0 };

var tx_mtx: nt.TxMutex = .{};
var tx_mtx_made: bool = false;
var tx_mtx_name = [_:0]u8{ 'r', 'a', '8', '_', 'e', 't', 'h', '_', 't', 'x' };

var rx_mtx: nt.TxMutex = .{};
var rx_mtx_made: bool = false;
var rx_mtx_name = [_:0]u8{ 'r', 'a', '8', '_', 'e', 't', 'h', '_', 'r', 'x', '_', 'm' };

fn ensureMutex(mtx: *nt.TxMutex, name: [:0]u8, made: *bool) bool {
    if (@atomicLoad(bool, made, .acquire)) return true;
    if (nt._txe_mutex_create(mtx, @ptrCast(name.ptr), nt.TX_INHERIT, @intCast(@sizeOf(nt.TxMutex))) == nt.TX_SUCCESS) {
        @atomicStore(bool, made, true, .release);
        return true;
    }
    return false;
}

fn ensureDriverMutexes() bool {
    return ensureMutex(&tx_mtx, &tx_mtx_name, &tx_mtx_made) and
        ensureMutex(&rx_mtx, &rx_mtx_name, &rx_mtx_made);
}

fn sendGuardBlocked(has_pkt: bool, is_open: bool, link_up: bool, mtx_made: bool) bool {
    return !has_pkt or !is_open or !link_up or !mtx_made;
}

pub fn nx_ether_driver_ra8_eth_set_mac(mac: ?[*]const u8) void {
    const src = mac orelse return;
    @memcpy(&local_mac, src[0..common.mac_len]);
    local_mac_user_set = true;
}

const PopRxResult = union(enum) { empty, drop, packet: *nt.NxPacket };

fn popRxPacket(pool: *nt.NxPacketPool, align_prepend: bool) PopRxResult {
    if (!@atomicLoad(bool, &rx_mtx_made, .acquire)) return .empty;
    _ = nt._tx_mutex_get(&rx_mtx, nt.TX_WAIT_FOREVER);
    defer _ = nt._tx_mutex_put(&rx_mtx);
    if (!@atomicLoad(bool, &ra8_eth_open, .acquire)) return .empty;
    var got: u32 = 0;
    if (callEthRead(&rx_staging, rx_staging.len, &got) != fw_core.err.ok or got == 0 or got > rx_staging.len) {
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
    if (nt.nx_packet_data_append(pkt, &rx_staging[0], got, pool, nt.NX_NO_WAIT) != nt.NX_SUCCESS) {
        common.packetRelease(pkt);
        return .drop;
    }
    return .{ .packet = pkt };
}

fn drainRxRing(ip: *nt.NxIp, iface: ?*nt.NxInterface, align_prepend: bool, count_rx: bool) void {
    const pool = ip.nx_ip_default_packet_pool orelse return;
    var budget: usize = max_rx_drain_burst;
    while (budget > 0) : (budget -= 1) {
        const pkt = switch (popRxPacket(pool, align_prepend)) {
            .empty => break,
            .drop => continue,
            .packet => |p| p,
        };
        common.setPacketInterface(pkt, iface);
        _ = common.dispatchToNetx(ip, pkt);
        if (count_rx) _ = @atomicRmw(u32, &diag_state.rx_total, .Add, 1, .monotonic);
    }
}

fn pollLinkSync() void {
    if ((rx_link_poll_cnt % link_poll_period_ticks) == 0) {
        var link: ra8_hal.eth.Link = .{};
        if (callEthLinkStatus(&link) == fw_core.err.ok and link.link_up != 0) {
            rx_link_synced = true;
        }
    }
    rx_link_poll_cnt +%= 1;
}

fn rxWorkerEntry(_: nt.ULONG) void {
    while (true) {
        if (rx_ip) |ip| {
            if (@atomicLoad(bool, &ra8_eth_open, .acquire)) {
                if (!rx_link_synced) {
                    pollLinkSync();
                }
                drainRxRing(ip, rx_iface, true, true);
            }
        }
        _ = nt._tx_thread_sleep(worker_period_ticks);
    }
}

fn spawnRxWorker(ip: ?*nt.NxIp, iface: ?*nt.NxInterface) void {
    if (rx_thread_made) return;
    rx_ip = ip;
    rx_iface = iface;
    const t = common.txThreadCreate(
        &rx_thread,
        @ptrCast(&thread_name),
        rxWorkerEntry,
        0,
        &rx_thread_stack[0],
        rx_thread_stack.len,
        worker_priority,
        worker_priority,
        nt.TX_NO_TIME_SLICE,
        nt.TX_AUTO_START,
    );
    if (t == nt.TX_SUCCESS) {
        rx_thread_made = true;
    }
}

fn handleInit(req: *nt.NxIpDriver) void {
    const iface = req.nx_ip_driver_interface orelse {
        diag_state.init_iface_null_hits +|= 1;
        req.nx_ip_driver_status = nt.NX_NOT_SUCCESSFUL;
        return;
    };
    if (!local_mac_user_set) {
        common.unpackMac(iface, &local_mac);
    }
    common.stampMac(iface, &local_mac);

    var cfg: ra8_hal.eth.Cfg = .{};
    cfg.channel = 1;
    @memcpy(&cfg.mac_address, &local_mac);

    if (!ensureDriverMutexes()) {
        req.nx_ip_driver_status = nt.NX_NOT_SUCCESSFUL;
        return;
    }
    const err = callEthOpen(&cfg);
    diag_state.init_ra8_eth_open_err = @intCast(err);
    if (err != fw_core.err.ok) {
        req.nx_ip_driver_status = nt.NX_NOT_SUCCESSFUL;
        return;
    }
    @atomicStore(bool, &ra8_eth_open, true, .release);
    rx_link_synced = false;
    rx_link_poll_cnt = 0;
    iface.nx_interface_ip_mtu_size = mtu;
    iface.nx_interface_address_mapping_needed = nt.NX_TRUE;
    spawnRxWorker(req.nx_ip_driver_ptr, iface);
    req.nx_ip_driver_status = nt.NX_SUCCESS;
}

fn handleUninit(req: *nt.NxIpDriver) void {
    @atomicStore(bool, &link_up_state, false, .release);
    if (@cmpxchgStrong(bool, &ra8_eth_open, true, false, .acq_rel, .acquire) == null) {
        if (@atomicLoad(bool, &rx_mtx_made, .acquire)) {
            _ = nt._tx_mutex_get(&rx_mtx, nt.TX_WAIT_FOREVER);
            _ = nt._tx_mutex_put(&rx_mtx);
        }
        if (@atomicLoad(bool, &tx_mtx_made, .acquire)) {
            _ = nt._tx_mutex_get(&tx_mtx, nt.TX_WAIT_FOREVER);
            _ = nt._tx_mutex_put(&tx_mtx);
        }
        _ = callEthClose();
    }
    rx_link_synced = false;
    rx_link_poll_cnt = 0;
    req.nx_ip_driver_status = nt.NX_SUCCESS;
}

fn handleSend(req: *nt.NxIpDriver) void {
    const pkt = req.nx_ip_driver_packet orelse {
        req.nx_ip_driver_status = nt.NX_NOT_SUCCESSFUL;
        return;
    };
    const is_open = @atomicLoad(bool, &ra8_eth_open, .acquire);
    const link_up = @atomicLoad(bool, &link_up_state, .acquire);
    const mtx_made = @atomicLoad(bool, &tx_mtx_made, .acquire);
    if (sendGuardBlocked(true, is_open, link_up, mtx_made)) {
        common.packetTransmitRelease(pkt);
        req.nx_ip_driver_status = nt.NX_NOT_SUCCESSFUL;
        return;
    }
    var err: u16 = fw_core.err.invalid_arg;
    var ok = false;
    {
        _ = nt._tx_mutex_get(&tx_mtx, nt.TX_WAIT_FOREVER);
        defer _ = nt._tx_mutex_put(&tx_mtx);
        common.writeEthHeader(&tx_staging, req, &local_mac);
        if (common.packetToBuffer(pkt, tx_staging[common.hdr_bytes..])) |body_len| {
            const len = common.padRunt(&tx_staging, body_len + common.hdr_bytes);
            err = callEthWrite(&tx_staging, len);
            ok = true;
        }
    }
    common.packetTransmitRelease(pkt);
    req.nx_ip_driver_status = if (ok and err == fw_core.err.ok) nt.NX_SUCCESS else nt.NX_NOT_SUCCESSFUL;
}

fn handleDeferredRx(req: *nt.NxIpDriver) void {
    const ip = req.nx_ip_driver_ptr orelse {
        req.nx_ip_driver_status = nt.NX_NOT_SUCCESSFUL;
        return;
    };
    if (!@atomicLoad(bool, &ra8_eth_open, .acquire) or ip.nx_ip_default_packet_pool == null) {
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
    if (!@atomicLoad(bool, &ra8_eth_open, .acquire)) {
        ret.* = nt.NX_FALSE;
        req.nx_ip_driver_status = nt.NX_SUCCESS;
        return;
    }
    var link: ra8_hal.eth.Link = .{};
    if (callEthLinkStatus(&link) != fw_core.err.ok) {
        ret.* = nt.NX_FALSE;
        req.nx_ip_driver_status = nt.NX_NOT_SUCCESSFUL;
        return;
    }
    ret.* = if (link.link_up != 0) nt.NX_TRUE else nt.NX_FALSE;
    req.nx_ip_driver_status = nt.NX_SUCCESS;
}

pub fn nx_ether_driver_ra8_eth(driver_req: ?*nt.NxIpDriver) void {
    const req = driver_req orelse return;
    _ = @atomicRmw(u32, &diag_state.dispatch_total, .Add, 1, .monotonic);
    diag_state.last_cmd = @intCast(req.nx_ip_driver_command);

    switch (req.nx_ip_driver_command) {
        nt.NX_LINK_INITIALIZE => {
            diag_state.init_total +|= 1;
            handleInit(req);
            diag_state.init_last_status = @intCast(req.nx_ip_driver_status);
        },
        nt.NX_LINK_ENABLE => {
            diag_state.enable_total +|= 1;
            diag_state.enable_last_link_up = 1;
            req.nx_ip_driver_status = nt.NX_SUCCESS;
            if (req.nx_ip_driver_interface) |iface| iface.nx_interface_link_up = nt.NX_TRUE;
            @atomicStore(bool, &link_up_state, true, .release);
        },
        nt.NX_LINK_DISABLE => {
            diag_state.enable_last_link_up = 0;
            @atomicStore(bool, &link_up_state, false, .release);
            common.setLinkState(req, &link_up_state, false);
        },
        nt.NX_LINK_PACKET_SEND,
        nt.NX_LINK_PACKET_BROADCAST,
        nt.NX_LINK_ARP_SEND,
        nt.NX_LINK_ARP_RESPONSE_SEND,
        nt.NX_LINK_RARP_SEND,
        => {
            _ = @atomicRmw(u32, &diag_state.send_total, .Add, 1, .monotonic);
            handleSend(req);
            diag_state.send_last_status = @intCast(req.nx_ip_driver_status);
        },
        nt.NX_LINK_DEFERRED_PROCESSING => {
            _ = @atomicRmw(u32, &diag_state.rx_total, .Add, 1, .monotonic);
            handleDeferredRx(req);
        },
        nt.NX_LINK_GET_STATUS => {
            diag_state.status_total +|= 1;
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
    try std.testing.expectEqual(@as(nt.ULONG, 1500), mtu);
    try std.testing.expectEqual(@as(usize, common.max_frame), @as(usize, mtu) + common.hdr_bytes);
    try std.testing.expect(!sendGuardBlocked(true, true, true, true));
    try std.testing.expect(sendGuardBlocked(false, true, true, true));
    try std.testing.expect(sendGuardBlocked(true, false, true, true));
    try std.testing.expect(sendGuardBlocked(true, true, false, true));
    try std.testing.expect(sendGuardBlocked(true, true, true, false));
}

test {
    std.testing.refAllDecls(ra8_eth_driver_host_tests);
}

const ra8_eth_driver_host_tests = struct {
    const drv = nt.driver_ra8_eth;
    const net_ip = nt.net_ip;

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

    fn mockTxeMutexCreate(m: ?*nt.TxMutex, _: ?[*:0]nt.CHAR, inherit: nt.UINT, _: nt.UINT) nt.UINT {
        Mock.mtx_create_calls += 1;
        if (inherit == nt.TX_INHERIT) Mock.mtx_create_inherit_ok += 1;
        if (m) |mp| mp.tx_mutex_id = 0x4D55_5445;
        return nt.TX_SUCCESS;
    }
    fn mockTxMutexCreate(_: ?*nt.TxMutex, _: ?[*:0]nt.CHAR, inherit: nt.UINT) nt.UINT {
        if (inherit == nt.TX_INHERIT) Mock.mtx_create_inherit_ok += 1;
        Mock.mtx_create_calls += 1;
        return nt.TX_SUCCESS;
    }
    fn mockTxMutexGet(_: ?*nt.TxMutex, _: nt.ULONG) nt.UINT {
        Mock.active_mutexes += 1;
        return nt.TX_SUCCESS;
    }
    fn mockTxMutexPut(_: ?*nt.TxMutex) nt.UINT {
        Mock.active_mutexes -= 1;
        return nt.TX_SUCCESS;
    }
    fn mockEthOpen(_: *const ra8_hal.eth.Cfg) u16 {
        return fw_core.err.ok;
    }
    fn mockEthClose() u16 {
        Mock.close_calls += 1;
        return fw_core.err.ok;
    }
    fn mockEthWrite(_: [*]const u8, _: u32) u16 {
        Mock.tx_write_calls += 1;
        Mock.tx_write_locked = (Mock.active_mutexes == 1);
        return fw_core.err.ok;
    }
    fn mockEthRead(buf: [*]u8, max_len: u32, got: *u32) u16 {
        Mock.rx_read_calls += 1;
        Mock.rx_read_locked = (Mock.active_mutexes == 1);
        if (!Mock.rx_pending or max_len < Mock.rx_frame.len) {
            got.* = 0;
            return fw_core.err.no_data;
        }
        Mock.rx_pending = false;
        @memcpy(buf[0..Mock.rx_frame.len], &Mock.rx_frame);
        got.* = Mock.rx_frame.len;
        return fw_core.err.ok;
    }
    fn mockEthLinkStatus(out: *ra8_hal.eth.Link) u16 {
        out.link_up = 1;
        return fw_core.err.ok;
    }

    fn installMocks() void {
        Mock.reset();
        nt.tx.setOps(.{
            .txe_mutex_create = mockTxeMutexCreate,
            .mutex_create = mockTxMutexCreate,
            .mutex_get = mockTxMutexGet,
            .mutex_put = mockTxMutexPut,
        });
        drv.setEthOps(.{
            .open = mockEthOpen,
            .close = mockEthClose,
            .write = mockEthWrite,
            .read = mockEthRead,
            .link_status = mockEthLinkStatus,
        });
    }

    fn clearMocks() void {
        drv.resetEthOps();
        nt.tx.resetOps();
    }

    var s_pool_mem: [16 * 2048]u8 align(8) = @splat(0);

    test "ra8_eth driver locks staging buffers with TX_INHERIT and sets MTU=1500" {
        installMocks();
        defer clearMocks();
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
};
