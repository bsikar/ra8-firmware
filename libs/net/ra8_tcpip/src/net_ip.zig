//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native Zig IP / ARP / ICMP / DHCP runtime backed by `ra8_tcpip` and `fw_rtos`.

const builtin = @import("builtin");
const std = @import("std");
const tcpip = @import("ra8_tcpip_stack");
const nt = @import("net_types.zig");
const rtos = @import("rtos_sync.zig");
const pool_mod = @import("net_pool.zig");

const types = tcpip.types;
const stack_mod = tcpip.stack;

const dhcp_magic: u32 = 0x4448_4350;

pub const max_ips: usize = if (builtin.target.os.tag == .freestanding) 1 else 2;
pub const tick_step_ms: u64 = 10;
pub const tick_sleep_ticks: u32 = 10;
/// `ipv4.zig` drops fragmented packets safely; full 1500-byte Ethernet MTU and
/// 1460-byte TCP MSS avoid IP fragmentation on standard Ethernet links.
pub const fragmentation_supported: bool = false;

pub fn effectiveMtu(iface_mtu: usize) usize {
    if (iface_mtu == 0) return types.ethernet_mtu;
    return @min(iface_mtu, types.ethernet_mtu);
}

pub fn effectiveTcpMss(iface_mtu: usize) u16 {
    const hdr_overhead = types.ipv4_header_min_len + types.tcp_header_min_len;
    const mtu = effectiveMtu(iface_mtu);
    if (mtu <= hdr_overhead) return 0;
    return @intCast(@min(mtu - hdr_overhead, types.default_tcp_mss));
}

pub var ip_created_count: usize = 0;

pub const IpSlot = struct {
    in_use: bool = false,
    ip_ptr: ?*nt.IpStack = null,
    driver: ?nt.LinkDriverFn = null,
    stack: stack_mod.Stack = std.mem.zeroes(stack_mod.Stack),
    arp_enabled: bool = false,
    udp_enabled: bool = false,
    tcp_enabled: bool = false,
    icmp_enabled: bool = false,
    resolved: bool = false,
    dhcp_active: bool = false,
    dhcp_server: types.Ipv4Addr = types.Ipv4Addr.unspecified,
    running: bool = false,
    worker_done: bool = false,
    now_ms: u64 = 0,
    thread: rtos.Thread = .{},
    mutex: rtos.Mutex = .{},
    tx_buf: [types.ethernet_frame_max]u8 = @splat(0),

    pub fn lock(self: *IpSlot) void {
        self.mutex.lock();
    }

    pub fn unlock(self: *IpSlot) void {
        self.mutex.unlock();
    }
};

const DhcpSlot = struct {
    in_use: bool = false,
    dhcp_ptr: ?*nt.DhcpClient = null,
    ip_slot_idx: usize = 0,
    started: bool = false,
};

/// Zero-initialized so the static IP slot table resides in `.bss` (not `.data`/MRAM);
/// `init` initializes every active slot in place via `Stack.initInPlace`.
pub var s_ip_slots: [max_ips]IpSlot = std.mem.zeroes([max_ips]IpSlot);
var s_dhcp_slots: [max_ips]DhcpSlot = @splat(.{});
var s_ping_seq: u16 = 1;

pub fn findIpSlot(ip_opt: ?*const nt.IpStack) ?usize {
    const ip = ip_opt orelse return null;
    for (&s_ip_slots, 0..) |*s, i| {
        if (s.in_use and s.ip_ptr == ip) return i;
    }
    return null;
}

fn findDhcpSlot(dhcp: *const nt.DhcpClient) ?usize {
    if (dhcp.magic != dhcp_magic) return null;
    for (&s_dhcp_slots, 0..) |*s, i| {
        if (s.in_use and s.dhcp_ptr == dhcp) return i;
    }
    return null;
}

fn callDriverSimple(driver: nt.LinkDriverFn, ip: *nt.IpStack, cmd: nt.LinkCommand) bool {
    var req = nt.LinkRequest{
        .command = cmd,
        .ip = ip,
        .iface = &ip.interfaces[0],
        .ok = false,
    };
    driver(&req);
    return req.ok;
}

pub fn flushTx(slot: *IpSlot) void {
    const driver = slot.driver orelse return;
    const ip = slot.ip_ptr orelse return;
    const pool = ip.default_pool orelse return;
    for (0..16) |_| {
        const pkt = pool_mod.allocate(pool) catch break;

        slot.lock();
        const maybe_n = slot.stack.popTxFrame(&slot.tx_buf);
        const n = maybe_n orelse {
            slot.unlock();
            pool_mod.release(pkt) catch {};
            break;
        };
        if (n < types.ethernet_header_len) {
            slot.unlock();
            pool_mod.release(pkt) catch {};
            continue;
        }
        const payload = slot.tx_buf[types.ethernet_header_len..n];
        const append_res = pool_mod.append(pkt, payload);
        const et: u16 = (@as(u16, slot.tx_buf[12]) << 8) | @as(u16, slot.tx_buf[13]);
        const dst_mac: [6]u8 = slot.tx_buf[0..6].*;
        slot.unlock();

        append_res catch {
            pool_mod.release(pkt) catch {};
            continue;
        };
        var req = nt.LinkRequest{
            .command = if (et == 0x0806) .send_arp else .send_ipv4,
            .ip = ip,
            .packet = pkt,
            .iface = &ip.interfaces[0],
            .dst_mac = dst_mac,
            .ok = false,
        };
        driver(&req);
    }
}

fn ipWorkerThread(arg: usize) void {
    const slot = &s_ip_slots[arg];
    while (@atomicLoad(bool, &slot.running, .acquire)) {
        slot.lock();
        slot.now_ms +%= tick_step_ms;
        slot.stack.tick(slot.now_ms);
        if (slot.dhcp_active and !slot.stack.config.ip.isUnspecified()) {
            slot.resolved = true;
            if (slot.stack.dhcp_client.lease) |l| slot.dhcp_server = l.server_id;
        }
        slot.unlock();
        flushTx(slot);
        rtos.sleepTicks(tick_sleep_ticks);
    }
    @atomicStore(bool, &slot.worker_done, true, .release);
}

pub fn init(ip: *nt.IpStack, cfg: nt.IpConfig) nt.NetError!void {
    if (findIpSlot(ip) != null) return error.InvalidArg;

    var free_idx: ?usize = null;
    for (&s_ip_slots, 0..) |*s, i| {
        if (!s.in_use) {
            free_idx = i;
            break;
        }
    }
    const idx = free_idx orelse return error.InvalidSize;

    ip.* = .{
        .default_pool = cfg.pool,
    };
    ip.interfaces[0].mtu = types.ethernet_mtu;
    ip.interfaces[0].address_mapping_needed = true;

    _ = callDriverSimple(cfg.driver, ip, .interface_attach);
    if (!callDriverSimple(cfg.driver, ip, .initialize)) return error.Failed;
    ip.interfaces[0].mtu = effectiveMtu(ip.interfaces[0].mtu);
    _ = callDriverSimple(cfg.driver, ip, .enable);

    const slot = &s_ip_slots[idx];
    const mac = types.MacAddr.init(ip.interfaces[0].mac);

    @memset(std.mem.asBytes(slot), 0);
    slot.in_use = true;
    slot.ip_ptr = ip;
    slot.driver = cfg.driver;
    slot.stack.initInPlace(.{
        .mac = mac,
        .ip = types.Ipv4Addr.fromU32(cfg.ip_address),
        .subnet_mask = types.Ipv4Addr.fromU32(cfg.subnet_mask),
        .gateway = types.Ipv4Addr.unspecified,
    });
    slot.resolved = (cfg.ip_address != 0);
    slot.running = true;
    slot.worker_done = false;

    _ = slot.mutex.init("tcpip_mtx");

    if (cfg.worker_stack) |stack_mem| {
        if (stack_mem.len >= 512) {
            if (!slot.thread.spawn(.{
                .name = "tcpip_thr",
                .entry = ipWorkerThread,
                .arg = idx,
                .stack = stack_mem,
                .priority = cfg.worker_priority,
            })) {
                slot.worker_done = true;
            }
        } else {
            slot.worker_done = true;
        }
    } else {
        slot.worker_done = true;
    }

    ip_created_count += 1;
}

pub fn deinit(ip: *nt.IpStack) nt.NetError!void {
    const idx = findIpSlot(ip) orelse return error.InvalidArg;
    const slot = &s_ip_slots[idx];
    @atomicStore(bool, &slot.running, false, .release);
    var worker_stopped = !slot.thread.isCreated();
    if (slot.thread.isCreated()) {
        var waits: usize = 0;
        while (!@atomicLoad(bool, &slot.worker_done, .acquire) and waits < 100) : (waits += 1) {
            rtos.sleepTicks(5);
        }
        worker_stopped = @atomicLoad(bool, &slot.worker_done, .acquire);
        if (worker_stopped) {
            slot.thread.stop();
        }
    }
    if (!worker_stopped) return error.Failed;
    if (slot.driver) |drv| {
        if (slot.ip_ptr) |ip_ptr| {
            _ = callDriverSimple(drv, ip_ptr, .disable);
            _ = callDriverSimple(drv, ip_ptr, .uninitialize);
        }
    }
    slot.stack.drainAllQueues();
    slot.mutex.deinit();
    @atomicStore(bool, &slot.in_use, false, .release);
    slot.ip_ptr = null;
    if (ip_created_count > 0) _ = @atomicRmw(usize, &ip_created_count, .Sub, 1, .acq_rel);
}

pub fn getAddress(ip: *const nt.IpStack) nt.NetError!nt.AddressInfo {
    const idx = findIpSlot(ip) orelse return error.InvalidArg;
    const slot = &s_ip_slots[idx];
    slot.lock();
    defer slot.unlock();
    return .{
        .ip = slot.stack.config.ip.toU32(),
        .mask = slot.stack.config.subnet_mask.toU32(),
    };
}

pub fn setGateway(ip: *nt.IpStack, gw: u32) nt.NetError!void {
    const idx = findIpSlot(ip) orelse return error.InvalidArg;
    const slot = &s_ip_slots[idx];
    slot.lock();
    defer slot.unlock();
    slot.stack.config.gateway = types.Ipv4Addr.fromU32(gw);
}

pub fn getGateway(ip: *const nt.IpStack) nt.NetError!u32 {
    const idx = findIpSlot(ip) orelse return error.InvalidArg;
    const slot = &s_ip_slots[idx];
    slot.lock();
    defer slot.unlock();
    return slot.stack.config.gateway.toU32();
}

pub fn setMac(ip: *nt.IpStack, iface_idx: usize, mac: [6]u8) nt.NetError!void {
    const idx = findIpSlot(ip) orelse return error.InvalidArg;
    if (iface_idx >= ip.interfaces.len) return error.InvalidArg;
    const slot = &s_ip_slots[idx];
    ip.interfaces[iface_idx].mac = mac;
    const mac_addr = types.MacAddr.init(mac);
    slot.lock();
    slot.stack.config.mac = mac_addr;
    slot.stack.dhcp_client.mac = mac_addr;
    slot.unlock();
}

fn currentStatusFlags(slot: *IpSlot) nt.IpStatus {
    return .{
        .initialized = true,
        .link_enabled = true,
        .address_resolved = slot.resolved or !slot.stack.config.ip.isUnspecified(),
        .arp_enabled = slot.arp_enabled,
        .udp_enabled = slot.udp_enabled,
        .tcp_enabled = slot.tcp_enabled,
    };
}

pub fn waitStatus(ip: *const nt.IpStack, needed: nt.IpStatus, wait_ticks: usize) nt.NetError!nt.IpStatus {
    const idx = findIpSlot(ip) orelse return error.InvalidArg;
    const slot = &s_ip_slots[idx];
    var elapsed: usize = 0;
    while (true) {
        slot.lock();
        const cur = currentStatusFlags(slot);
        slot.unlock();
        if (cur.satisfies(needed)) return cur;
        if (wait_ticks == nt.no_wait) return error.Timeout;
        if (wait_ticks != nt.wait_forever and elapsed >= wait_ticks) return error.Timeout;
        rtos.sleepTicks(tick_sleep_ticks);
        elapsed +|= tick_sleep_ticks;
    }
}

pub fn enableArp(ip: *nt.IpStack, cache_bytes: usize) nt.NetError!void {
    const idx = findIpSlot(ip) orelse return error.InvalidArg;
    if (cache_bytes == 0) return error.InvalidSize;
    s_ip_slots[idx].arp_enabled = true;
}

pub fn enableIcmp(ip: *nt.IpStack) nt.NetError!void {
    const idx = findIpSlot(ip) orelse return error.InvalidArg;
    s_ip_slots[idx].icmp_enabled = true;
}

pub fn enableUdp(ip: *nt.IpStack) nt.NetError!void {
    const idx = findIpSlot(ip) orelse return error.InvalidArg;
    s_ip_slots[idx].udp_enabled = true;
}

pub fn enableTcp(ip: *nt.IpStack) nt.NetError!void {
    const idx = findIpSlot(ip) orelse return error.InvalidArg;
    s_ip_slots[idx].tcp_enabled = true;
}

pub fn ping(ip: *nt.IpStack, target_ip: u32, payload: []const u8, wait_ticks: usize) nt.NetError!?*nt.Packet {
    const idx = findIpSlot(ip) orelse return error.InvalidArg;
    const slot = &s_ip_slots[idx];
    if (!slot.icmp_enabled) return error.NotEnabled;

    const seq = s_ping_seq;
    s_ping_seq +%= 1;
    const id: u16 = 0x5241;

    slot.lock();
    const sent = slot.stack.sendPing(types.Ipv4Addr.fromU32(target_ip), id, seq, payload, slot.now_ms);
    slot.unlock();
    sent catch return error.Failed;
    flushTx(slot);

    var elapsed: usize = 0;
    while (true) {
        slot.lock();
        const rtt = slot.stack.ping.getReplyRtt(id, seq);
        slot.unlock();
        if (rtt != null) {
            if (ip.default_pool) |pool| {
                if (pool_mod.allocate(pool)) |pkt| return pkt else |_| {}
            }
            return null;
        }
        if (wait_ticks == nt.no_wait) return error.Timeout;
        if (wait_ticks != nt.wait_forever and elapsed >= wait_ticks) return error.Timeout;
        rtos.sleepTicks(tick_sleep_ticks);
        elapsed +|= tick_sleep_ticks;
    }
}

pub fn dhcpInit(dhcp: *nt.DhcpClient, ip: *nt.IpStack, _: []const u8) nt.NetError!void {
    const ip_idx = findIpSlot(ip) orelse return error.InvalidArg;
    for (&s_dhcp_slots) |*ds| {
        if (!ds.in_use) {
            dhcp.* = .{ .magic = dhcp_magic };
            ds.* = .{ .in_use = true, .dhcp_ptr = dhcp, .ip_slot_idx = ip_idx, .started = false };
            return;
        }
    }
    return error.InvalidSize;
}

pub fn dhcpStart(dhcp: *nt.DhcpClient) nt.NetError!void {
    const di = findDhcpSlot(dhcp) orelse return error.InvalidArg;
    const ds = &s_dhcp_slots[di];
    const slot = &s_ip_slots[ds.ip_slot_idx];
    slot.lock();
    slot.dhcp_active = true;
    slot.stack.startDhcp(slot.now_ms);
    slot.unlock();
    ds.started = true;
    flushTx(slot);
}

pub fn dhcpStop(dhcp: *nt.DhcpClient) nt.NetError!void {
    const di = findDhcpSlot(dhcp) orelse return error.InvalidArg;
    const ds = &s_dhcp_slots[di];
    const slot = &s_ip_slots[ds.ip_slot_idx];
    slot.lock();
    slot.dhcp_active = false;
    slot.unlock();
    ds.started = false;
}

pub fn dhcpDeinit(dhcp: *nt.DhcpClient) nt.NetError!void {
    const di = findDhcpSlot(dhcp) orelse return error.InvalidArg;
    const ds = &s_dhcp_slots[di];
    if (ds.started) dhcpStop(dhcp) catch {};
    ds.in_use = false;
    dhcp.magic = 0;
}

pub fn dhcpServerAddress(dhcp: *const nt.DhcpClient) nt.NetError!u32 {
    const di = findDhcpSlot(dhcp) orelse return error.InvalidArg;
    const slot = &s_ip_slots[s_dhcp_slots[di].ip_slot_idx];
    slot.lock();
    defer slot.unlock();
    return slot.dhcp_server.toU32();
}

fn handleDeferredFrame(ip_opt: ?*nt.IpStack, pkt: *nt.Packet) void {
    const idx = findIpSlot(ip_opt) orelse {
        pool_mod.release(pkt) catch {};
        return;
    };
    const slot = &s_ip_slots[idx];
    const hdr_bytes: usize = types.ethernet_header_len;
    if (pkt.prepend_ptr) |prep| {
        if (pkt.data_start) |ds| {
            const prep_addr = @intFromPtr(prep);
            const ds_addr = @intFromPtr(ds);
            if (prep_addr >= ds_addr and prep_addr - ds_addr >= hdr_bytes) {
                const frame_addr = prep_addr - hdr_bytes;
                const frame_ptr: [*]const u8 = @ptrFromInt(frame_addr);
                const total_len = std.math.add(usize, pkt.length, hdr_bytes) catch types.ethernet_frame_max + 1;
                const in_bounds = if (pkt.data_end) |de|
                    @intFromPtr(de) >= frame_addr and total_len <= @intFromPtr(de) - frame_addr
                else
                    true;
                if (in_bounds and total_len <= types.ethernet_frame_max) {
                    slot.lock();
                    slot.stack.injectFrame(frame_ptr[0..total_len], slot.now_ms);
                    slot.unlock();
                    flushTx(slot);
                }
            }
        }
    }
    pool_mod.release(pkt) catch {};
}

pub fn deliverIpFrame(ip_opt: ?*nt.IpStack, pkt: *nt.Packet) void {
    handleDeferredFrame(ip_opt, pkt);
}

pub fn deliverArpFrame(ip_opt: ?*nt.IpStack, pkt: *nt.Packet) void {
    handleDeferredFrame(ip_opt, pkt);
}

pub fn deliverRarpFrame(_: ?*nt.IpStack, pkt: *nt.Packet) void {
    pool_mod.release(pkt) catch {};
}

test "net_ip effective MTU and TCP MSS reconcile with Ethernet defaults" {
    try std.testing.expect(!fragmentation_supported);
    try std.testing.expectEqual(@as(usize, types.ethernet_mtu), effectiveMtu(0));
    try std.testing.expectEqual(@as(usize, types.ethernet_mtu), effectiveMtu(1500));
    try std.testing.expectEqual(@as(usize, types.ethernet_mtu), effectiveMtu(9000));
    try std.testing.expectEqual(@as(usize, 1280), effectiveMtu(1280));
    try std.testing.expectEqual(@as(u16, types.default_tcp_mss), effectiveTcpMss(1500));
    try std.testing.expectEqual(@as(u16, 1460), effectiveTcpMss(1500));
    try std.testing.expectEqual(@as(u16, 1240), effectiveTcpMss(1280));
    try std.testing.expectEqual(@as(u16, 0), effectiveTcpMss(40));
}

test "net_ip IpSlot default representation is all-zero for .bss placement" {
    const zero_slot: IpSlot = .{};
    try std.testing.expect(!zero_slot.in_use);
    try std.testing.expect(!zero_slot.worker_done);
    try std.testing.expect(zero_slot.ip_ptr == null);
    try std.testing.expect(zero_slot.driver == null);
    try std.testing.expect(!zero_slot.mutex.isInit());
    try std.testing.expect(!zero_slot.thread.isCreated());
    try std.testing.expectEqual(@as(u16, 0), zero_slot.stack.ip_id);
    try std.testing.expect(zero_slot.stack.config.ip.isUnspecified());
    try std.testing.expectEqual(@as(u64, 0), zero_slot.stack.arp.ttl_ms);
    try std.testing.expectEqual(@as(u32, 0), zero_slot.stack.tcp_mgr.next_iss);
    try std.testing.expectEqual(@as(u16, 0), zero_slot.stack.udp_store.next_ephemeral);
}
