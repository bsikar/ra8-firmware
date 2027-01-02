//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `ra8_tcpip` Ethernet link driver bridging onto the RA8 `ra8_eth` HAL frame API.

const std = @import("std");
const builtin = @import("builtin");
const fw_core = @import("fw_core");
const ra8_hal = @import("ra8_hal");
const nt = @import("net_types.zig");
const rtos = @import("rtos_sync.zig");
const common = @import("eth_driver_common.zig");

/// IP payload MTU matching Ethernet capacity (`max_frame - hdr_bytes` = 1500) and TCP MSS 1460.
const mtu: usize = common.max_frame - common.hdr_bytes;
const worker_stack_bytes: usize = 4096;
const worker_priority: u32 = 4;
const worker_period_ticks: u32 = 1;
const link_poll_period_ticks: u32 = 25;
const max_rx_drain_burst: usize = 64;

/// Zig DI seam for `ra8_eth` HAL calls, enabling isolated host unit tests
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
    return ra8_hal.abi.ra8_eth_open(cfg);
}

fn callEthClose() u16 {
    if (eth_ops.close) |f| return f();
    if (comptime builtin.is_test) return fw_core.err.ok;
    return ra8_hal.abi.ra8_eth_close();
}

fn callEthWrite(buf: [*]const u8, len: u32) u16 {
    if (eth_ops.write) |f| return f(buf, len);
    if (comptime builtin.is_test) return fw_core.err.ok;
    return ra8_hal.abi.ra8_eth_write(buf, len);
}

fn callEthRead(buf: [*]u8, max_len: u32, got: *u32) u16 {
    if (eth_ops.read) |f| return f(buf, max_len, got);
    if (comptime builtin.is_test) {
        got.* = 0;
        return fw_core.err.no_data;
    }
    return ra8_hal.abi.ra8_eth_read(buf, max_len, got);
}

fn callEthLinkStatus(link: *ra8_hal.eth.Link) u16 {
    if (eth_ops.link_status) |f| return f(link);
    if (comptime builtin.is_test) return fw_core.err.ok;
    return ra8_hal.abi.ra8_eth_link_status(link);
}

pub const EthDriverDiag = struct {
    dispatch_total: u32 = 0,
    init_total: u32 = 0,
    enable_total: u32 = 0,
    send_total: u32 = 0,
    rx_total: u32 = 0,
    status_total: u32 = 0,
    last_cmd: u32 = 0,
    init_last_ok: bool = false,
    send_last_ok: bool = false,
    enable_last_link_up: u32 = 0,
    init_ra8_eth_open_err: u32 = 0,
    init_iface_null_hits: u32 = 0,
};

var diag_state: EthDriverDiag = .{};

pub fn diag() *const EthDriverDiag {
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

var rx_thread: rtos.Thread = .{};
var rx_thread_stack: [worker_stack_bytes]u8 align(8) = @splat(0);
var rx_ip: ?*nt.IpStack = null;
var rx_iface: ?*nt.NetInterface = null;
var rx_link_synced: bool = false;
var rx_link_poll_cnt: u32 = 0;

var tx_mtx: rtos.Mutex = .{};
var rx_mtx: rtos.Mutex = .{};

fn ensureDriverMutexes() bool {
    const tx_ok = if (tx_mtx.isInit()) true else tx_mtx.init("ra8_eth_tx");
    const rx_ok = if (rx_mtx.isInit()) true else rx_mtx.init("ra8_eth_rx_m");
    return tx_ok and rx_ok;
}

fn sendGuardBlocked(has_pkt: bool, is_open: bool, link_up: bool, mtx_made: bool) bool {
    return !has_pkt or !is_open or !link_up or !mtx_made;
}

pub fn setMac(mac: ?[*]const u8) void {
    const src = mac orelse return;
    @memcpy(&local_mac, src[0..common.mac_len]);
    local_mac_user_set = true;
}

const PopRxResult = union(enum) { empty, drop, packet: *nt.Packet };

fn popRxPacket(pool: *nt.PacketPool, align_prepend: bool) PopRxResult {
    if (!rx_mtx.isInit()) return .empty;
    rx_mtx.lock();
    defer rx_mtx.unlock();
    if (!@atomicLoad(bool, &ra8_eth_open, .acquire)) return .empty;
    var got: u32 = 0;
    if (callEthRead(&rx_staging, rx_staging.len, &got) != fw_core.err.ok or got == 0 or got > rx_staging.len) {
        return .empty;
    }
    const pkt = nt.packetAllocate(pool) catch return .drop;
    if (align_prepend) {
        const p = pkt.prepend_ptr orelse {
            common.packetRelease(pkt);
            return .drop;
        };
        pkt.prepend_ptr = p + common.rx_align;
        pkt.append_ptr = pkt.prepend_ptr;
    }
    nt.packetAppend(pkt, rx_staging[0..got]) catch {
        common.packetRelease(pkt);
        return .drop;
    };
    return .{ .packet = pkt };
}

fn drainRxRing(ip: *nt.IpStack, iface: ?*nt.NetInterface, align_prepend: bool, count_rx: bool) void {
    const pool = ip.default_pool orelse return;
    var budget: usize = max_rx_drain_burst;
    while (budget > 0) : (budget -= 1) {
        const pkt = switch (popRxPacket(pool, align_prepend)) {
            .empty => break,
            .drop => continue,
            .packet => |p| p,
        };
        common.setPacketInterface(pkt, iface);
        _ = common.dispatchFrame(ip, pkt);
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

fn rxWorkerEntry(_: usize) void {
    while (true) {
        if (rx_ip) |ip| {
            if (@atomicLoad(bool, &ra8_eth_open, .acquire)) {
                if (!rx_link_synced) {
                    pollLinkSync();
                }
                drainRxRing(ip, rx_iface, true, true);
            }
        }
        rtos.sleepTicks(worker_period_ticks);
    }
}

fn spawnRxWorker(ip: ?*nt.IpStack, iface: ?*nt.NetInterface) void {
    if (rx_thread.isCreated()) return;
    rx_ip = ip;
    rx_iface = iface;
    _ = rx_thread.spawn(.{
        .name = "ra8_eth_rx",
        .entry = rxWorkerEntry,
        .arg = 0,
        .stack = &rx_thread_stack,
        .priority = worker_priority,
    });
}

fn handleInit(req: *nt.LinkRequest) void {
    const iface = req.iface orelse {
        diag_state.init_iface_null_hits +|= 1;
        req.ok = false;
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
        req.ok = false;
        return;
    }
    const err = callEthOpen(&cfg);
    diag_state.init_ra8_eth_open_err = @intCast(err);
    if (err != fw_core.err.ok) {
        req.ok = false;
        return;
    }
    @atomicStore(bool, &ra8_eth_open, true, .release);
    rx_link_synced = false;
    rx_link_poll_cnt = 0;
    iface.mtu = mtu;
    iface.address_mapping_needed = true;
    spawnRxWorker(req.ip, iface);
    req.ok = true;
}

fn handleUninit(req: *nt.LinkRequest) void {
    @atomicStore(bool, &link_up_state, false, .release);
    if (@cmpxchgStrong(bool, &ra8_eth_open, true, false, .acq_rel, .acquire) == null) {
        if (rx_mtx.isInit()) {
            rx_mtx.lock();
            rx_mtx.unlock();
        }
        if (tx_mtx.isInit()) {
            tx_mtx.lock();
            tx_mtx.unlock();
        }
        _ = callEthClose();
    }
    rx_link_synced = false;
    rx_link_poll_cnt = 0;
    req.ok = true;
}

fn handleSend(req: *nt.LinkRequest) void {
    const pkt = req.packet orelse {
        req.ok = false;
        return;
    };
    const is_open = @atomicLoad(bool, &ra8_eth_open, .acquire);
    const link_up = @atomicLoad(bool, &link_up_state, .acquire);
    const mtx_made = tx_mtx.isInit();
    if (sendGuardBlocked(true, is_open, link_up, mtx_made)) {
        common.packetTransmitRelease(pkt);
        req.ok = false;
        return;
    }
    var err: u16 = fw_core.err.invalid_arg;
    var ok = false;
    {
        tx_mtx.lock();
        defer tx_mtx.unlock();
        common.writeEthHeader(&tx_staging, req, &local_mac);
        if (common.packetToBuffer(pkt, tx_staging[common.hdr_bytes..])) |body_len| {
            const len = common.padRunt(&tx_staging, body_len + common.hdr_bytes);
            err = callEthWrite(&tx_staging, len);
            ok = true;
        }
    }
    common.packetTransmitRelease(pkt);
    req.ok = (ok and err == fw_core.err.ok);
}

fn handleDeferredRx(req: *nt.LinkRequest) void {
    const ip = req.ip orelse {
        req.ok = false;
        return;
    };
    if (!@atomicLoad(bool, &ra8_eth_open, .acquire) or ip.default_pool == null) {
        req.ok = false;
        return;
    }
    drainRxRing(ip, req.iface, false, false);
    req.ok = true;
}

fn handleGetStatus(req: *nt.LinkRequest) void {
    const ret = req.link_up_out orelse {
        req.ok = false;
        return;
    };
    if (!@atomicLoad(bool, &ra8_eth_open, .acquire)) {
        ret.* = false;
        req.ok = true;
        return;
    }
    var link: ra8_hal.eth.Link = .{};
    if (callEthLinkStatus(&link) != fw_core.err.ok) {
        ret.* = false;
        req.ok = false;
        return;
    }
    ret.* = (link.link_up != 0);
    req.ok = true;
}

pub fn ethDriverRa8(req: *nt.LinkRequest) void {
    _ = @atomicRmw(u32, &diag_state.dispatch_total, .Add, 1, .monotonic);
    diag_state.last_cmd = @backingInt(req.command);

    switch (req.command) {
        .initialize => {
            diag_state.init_total +|= 1;
            handleInit(req);
            diag_state.init_last_ok = req.ok;
        },
        .enable => {
            diag_state.enable_total +|= 1;
            diag_state.enable_last_link_up = 1;
            req.ok = true;
            if (req.iface) |iface| iface.link_up = true;
            @atomicStore(bool, &link_up_state, true, .release);
        },
        .disable => {
            diag_state.enable_last_link_up = 0;
            @atomicStore(bool, &link_up_state, false, .release);
            common.setLinkState(req, &link_up_state, false);
        },
        .send_ipv4, .send_broadcast, .send_arp, .send_arp_response, .send_rarp => {
            _ = @atomicRmw(u32, &diag_state.send_total, .Add, 1, .monotonic);
            handleSend(req);
            diag_state.send_last_ok = req.ok;
        },
        .deferred_rx => {
            _ = @atomicRmw(u32, &diag_state.rx_total, .Add, 1, .monotonic);
            handleDeferredRx(req);
        },
        .get_status => {
            diag_state.status_total +|= 1;
            handleGetStatus(req);
        },
        .uninitialize => handleUninit(req),
        .multicast_join, .multicast_leave, .interface_attach, .interface_detach, .set_physical_address => req.ok = true,
    }
}

test "ra8_eth driver MTU matches Ethernet frame capacity and send guard checks mutex" {
    try std.testing.expectEqual(@as(usize, 1500), mtu);
    try std.testing.expectEqual(@as(usize, common.max_frame), mtu + common.hdr_bytes);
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
        }
    };

    fn mockMutexInit(_: *rtos.Mutex, _: []const u8, inherit: bool) bool {
        Mock.mtx_create_calls += 1;
        if (inherit) Mock.mtx_create_inherit_ok += 1;
        return true;
    }
    fn mockMutexLock(_: *rtos.Mutex) void {
        Mock.active_mutexes += 1;
    }
    fn mockMutexUnlock(_: *rtos.Mutex) void {
        Mock.active_mutexes -= 1;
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
        rtos.setOps(.{
            .mutex_init = mockMutexInit,
            .mutex_lock = mockMutexLock,
            .mutex_unlock = mockMutexUnlock,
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
        rtos.resetOps();
    }

    var s_pool_mem: [16 * 2048]u8 align(8) = @splat(0);

    test "ra8_eth driver locks staging buffers with priority inheritance and sets MTU=1500" {
        installMocks();
        defer clearMocks();
        var pool: nt.PacketPool = .{};
        var ip: nt.IpStack = .{};
        var ip_stack: [4096]u8 align(8) = @splat(0);
        const mac = [6]u8{ 0x02, 0x00, 0x00, 0x00, 0x00, 0x01 };
        drv.setMac(&mac);

        try pool.init("pool", 1568, &s_pool_mem);
        try ip.init(.{
            .name = "ip",
            .ip_address = 0xC0A8_012A,
            .subnet_mask = 0xFFFF_FF00,
            .pool = &pool,
            .driver = drv.ethDriverRa8,
            .worker_stack = &ip_stack,
            .worker_priority = 1,
        });
        try std.testing.expectEqual(@as(usize, 1500), ip.interfaces[0].mtu);
        try std.testing.expect(ip.interfaces[0].link_up);
        try std.testing.expectEqual(@as(u32, 3), Mock.mtx_create_calls);
        try std.testing.expectEqual(@as(u32, 3), Mock.mtx_create_inherit_ok);
        try std.testing.expect(!net_ip.fragmentation_supported);
        try std.testing.expectEqual(@as(usize, 1500), net_ip.effectiveMtu(0));
        try std.testing.expectEqual(@as(usize, 1500), net_ip.effectiveMtu(9000));
        try std.testing.expectEqual(@as(u16, 1460), net_ip.effectiveTcpMss(1500));
        try std.testing.expectEqual(@as(u16, 1240), net_ip.effectiveTcpMss(1280));

        // TX holds tx_mtx during ra8_eth_write and releases before returning.
        const tx_pkt = try pool.allocate();
        try tx_pkt.append("hello-eth");
        var req = nt.LinkRequest{
            .command = .send_ipv4,
            .ip = &ip,
            .iface = &ip.interfaces[0],
            .packet = tx_pkt,
        };
        drv.ethDriverRa8(&req);
        try std.testing.expect(req.ok);
        try std.testing.expectEqual(@as(u32, 1), Mock.tx_write_calls);
        try std.testing.expect(Mock.tx_write_locked);
        try std.testing.expectEqual(@as(i32, 0), Mock.active_mutexes);

        // RX holds rx_mtx during ra8_eth_read and releases before dispatch into net_ip.
        const avail_before_rx = pool.available;
        Mock.rx_pending = true;
        req.command = .deferred_rx;
        req.packet = null;
        drv.ethDriverRa8(&req);
        try std.testing.expect(req.ok);
        try std.testing.expect(Mock.rx_read_locked);
        try std.testing.expectEqual(@as(i32, 0), Mock.active_mutexes);
        try std.testing.expectEqual(avail_before_rx, pool.available);

        // Mock thread spawn never executes ipWorkerThread; signal worker exit before deinit.
        @atomicStore(bool, &net_ip.s_ip_slots[0].worker_done, true, .release);
        // Deinit calls driver uninit which drains via both mutexes before closing.
        try ip.deinit();
        try std.testing.expectEqual(@as(u32, 1), Mock.close_calls);
        try std.testing.expectEqual(@as(i32, 0), Mock.active_mutexes);
        try std.testing.expectEqual(pool.total, pool.available);
    }
};
