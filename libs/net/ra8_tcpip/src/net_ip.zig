//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NetX Duo C-ABI IP / ARP / ICMP / DHCP runtime backed by `ra8_tcpip`.

const builtin = @import("builtin");
const std = @import("std");
const tcpip = @import("ra8_tcpip_stack");
const nt = @import("net_types.zig");
const pool_compat = @import("net_pool.zig");

const types = tcpip.types;
const stack_mod = tcpip.stack;
const tcp_mod = tcpip.tcp;
const udp_mod = tcpip.udp;

pub const max_ips: usize = if (builtin.target.os.tag == .freestanding) 1 else 2;
pub const tick_step_ms: u64 = 10;
pub const tick_sleep_ticks: usize = 10;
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

pub const DriverFn = *const fn (?*nt.NxIpDriver) void;

pub const IpSlot = struct {
    in_use: bool = false,
    ip_ptr: ?*nt.NxIp = null,
    driver: ?DriverFn = null,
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
    thread: [384]u8 align(16) = @splat(0),
    thread_created: bool = false,
    mutex: [128]u8 align(16) = @splat(0),
    mutex_created: bool = false,
    mutex_name: [12]u8 = @splat(0),
    thread_name: [12]u8 = @splat(0),
    tx_buf: [types.ethernet_frame_max]u8 = @splat(0),

    pub fn lock(self: *IpSlot) void {
        if (self.mutex_created) _ = nt._tx_mutex_get(@ptrCast(&self.mutex), nt.NX_WAIT_FOREVER);
    }

    pub fn unlock(self: *IpSlot) void {
        if (self.mutex_created) _ = nt._tx_mutex_put(@ptrCast(&self.mutex));
    }
};

const DhcpSlot = struct {
    in_use: bool = false,
    dhcp_ptr: ?*nt.NxDhcp = null,
    ip_slot_idx: usize = 0,
    started: bool = false,
};

/// Zero-initialized so the static IP slot table resides in `.bss` (not `.data`/MRAM);
/// `_nx_ip_create` initializes every active slot in place via `Stack.initInPlace`.
pub var s_ip_slots: [max_ips]IpSlot = std.mem.zeroes([max_ips]IpSlot);
var s_dhcp_slots: [max_ips]DhcpSlot = @splat(.{});
var s_ping_seq: u16 = 1;

pub fn findIpSlot(ip_opt: ?*const nt.NxIp) ?usize {
    const ip = ip_opt orelse return null;
    for (&s_ip_slots, 0..) |*s, i| {
        if (s.in_use and s.ip_ptr == ip) return i;
    }
    return null;
}

fn findDhcpSlot(dhcp_opt: ?*const nt.NxDhcp) ?usize {
    const d = dhcp_opt orelse return null;
    if (d.nx_dhcp_id != nt.NX_DHCP_ID) return null;
    for (&s_dhcp_slots, 0..) |*s, i| {
        if (s.in_use and s.dhcp_ptr == d) return i;
    }
    return null;
}

fn readMacFromIface(iface: *const nt.NxInterface) types.MacAddr {
    const msw = iface.nx_interface_physical_address_msw;
    const lsw = iface.nx_interface_physical_address_lsw;
    return types.MacAddr.init(.{
        @truncate(msw >> 8),
        @truncate(msw),
        @truncate(lsw >> 24),
        @truncate(lsw >> 16),
        @truncate(lsw >> 8),
        @truncate(lsw),
    });
}

fn callDriverSimple(driver: DriverFn, ip: *nt.NxIp, cmd: u32) u32 {
    var req = nt.NxIpDriver{
        .nx_ip_driver_command = cmd,
        .nx_ip_driver_ptr = ip,
        .nx_ip_driver_interface = &ip.nx_ip_interface[0],
        .nx_ip_driver_status = nt.NX_NOT_SUCCESSFUL,
    };
    driver(&req);
    return req.nx_ip_driver_status;
}

pub fn flushTx(slot: *IpSlot) void {
    const driver = slot.driver orelse return;
    const ip = slot.ip_ptr orelse return;
    const pool = ip.nx_ip_default_packet_pool orelse return;
    for (0..16) |_| {
        var pkt_opt: ?*nt.NxPacket = null;
        if (pool_compat.nx_packet_allocate(pool, &pkt_opt, 0, nt.NX_NO_WAIT) != nt.NX_SUCCESS) break;
        const pkt = pkt_opt orelse break;

        slot.lock();
        const maybe_n = slot.stack.popTxFrame(&slot.tx_buf);
        const n = maybe_n orelse {
            slot.unlock();
            _ = pool_compat.nx_packet_release(pkt);
            break;
        };
        if (n < types.ethernet_header_len) {
            slot.unlock();
            _ = pool_compat.nx_packet_release(pkt);
            continue;
        }
        const payload = slot.tx_buf[types.ethernet_header_len..n];
        const append_st = pool_compat.nx_packet_data_append(pkt, payload.ptr, @intCast(payload.len), pool, nt.NX_NO_WAIT);
        const et: u16 = (@as(u16, slot.tx_buf[12]) << 8) | @as(u16, slot.tx_buf[13]);
        const msw: usize = (@as(usize, slot.tx_buf[0]) << 8) | @as(usize, slot.tx_buf[1]);
        const lsw: usize = (@as(usize, slot.tx_buf[2]) << 24) |
            (@as(usize, slot.tx_buf[3]) << 16) |
            (@as(usize, slot.tx_buf[4]) << 8) |
            @as(usize, slot.tx_buf[5]);
        slot.unlock();
        if (append_st != nt.NX_SUCCESS) {
            _ = pool_compat.nx_packet_release(pkt);
            continue;
        }
        var req = nt.NxIpDriver{
            .nx_ip_driver_command = if (et == 0x0806) nt.NX_LINK_ARP_SEND else nt.NX_LINK_PACKET_SEND,
            .nx_ip_driver_ptr = ip,
            .nx_ip_driver_packet = pkt,
            .nx_ip_driver_interface = &ip.nx_ip_interface[0],
            .nx_ip_driver_physical_address_msw = msw,
            .nx_ip_driver_physical_address_lsw = lsw,
            .nx_ip_driver_status = nt.NX_NOT_SUCCESSFUL,
        };
        driver(&req);
    }
}

fn ipWorkerThread(arg: usize) void {
    const idx: usize = @intCast(arg);
    const slot = &s_ip_slots[idx];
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
        _ = nt._tx_thread_sleep(tick_sleep_ticks);
    }
    @atomicStore(bool, &slot.worker_done, true, .release);
}

pub fn nx_system_initialize() void {}
pub fn _nx_system_initialize() void {}

pub fn _nx_ip_create(
    ip_opt: ?*nt.NxIp,
    _: ?[*:0]u8,
    ip_address: usize,
    network_mask: usize,
    pool_opt: ?*nt.NxPacketPool,
    driver_opt: ?DriverFn,
    memory_opt: ?*anyopaque,
    memory_size: usize,
    priority: u32,
) u32 {
    const ip = ip_opt orelse return nt.NX_PTR_ERROR;
    const pool = pool_opt orelse return nt.NX_PTR_ERROR;
    const driver = driver_opt orelse return nt.NX_PTR_ERROR;
    if (findIpSlot(ip) != null) return nt.NX_PTR_ERROR;

    var free_idx: ?usize = null;
    for (&s_ip_slots, 0..) |*s, i| {
        if (!s.in_use) {
            free_idx = i;
            break;
        }
    }
    const idx = free_idx orelse return nt.NX_SIZE_ERROR;

    ip.* = .{};
    ip.nx_ip_default_packet_pool = pool;
    ip.nx_ip_interface[0].nx_interface_ip_mtu_size = types.ethernet_mtu;
    ip.nx_ip_interface[0].nx_interface_address_mapping_needed = nt.NX_TRUE;

    _ = callDriverSimple(driver, ip, nt.NX_LINK_INTERFACE_ATTACH);
    const init_st = callDriverSimple(driver, ip, nt.NX_LINK_INITIALIZE);
    if (init_st != nt.NX_SUCCESS) return init_st;
    ip.nx_ip_interface[0].nx_interface_ip_mtu_size = effectiveMtu(ip.nx_ip_interface[0].nx_interface_ip_mtu_size);
    _ = callDriverSimple(driver, ip, nt.NX_LINK_ENABLE);

    const slot = &s_ip_slots[idx];
    const mac = readMacFromIface(&ip.nx_ip_interface[0]);
    const ip_u32: u32 = @truncate(ip_address);
    const mask_u32: u32 = @truncate(network_mask);

    @memset(std.mem.asBytes(slot), 0);
    slot.mutex_name = "nx_ip_mtx\x00\x00\x00".*;
    slot.thread_name = "nx_ip_thr\x00\x00\x00".*;
    slot.in_use = true;
    slot.ip_ptr = ip;
    slot.driver = driver;
    slot.stack.initInPlace(.{
        .mac = mac,
        .ip = types.Ipv4Addr.fromU32(ip_u32),
        .subnet_mask = types.Ipv4Addr.fromU32(mask_u32),
        .gateway = types.Ipv4Addr.unspecified,
    });
    slot.resolved = (ip_u32 != 0);
    slot.running = true;
    slot.worker_done = false;

    if (nt._tx_mutex_create(@ptrCast(&slot.mutex), @ptrCast(&slot.mutex_name), 1) == 0) {
        slot.mutex_created = true;
    }

    if (memory_opt != null and memory_size >= 512) {
        if (nt._tx_thread_create(
            @ptrCast(&slot.thread),
            @ptrCast(&slot.thread_name),
            ipWorkerThread,
            @intCast(idx),
            memory_opt,
            memory_size,
            priority,
            priority,
            0,
            1,
        ) == 0) {
            slot.thread_created = true;
        } else {
            slot.worker_done = true;
        }
    } else {
        slot.worker_done = true;
    }

    ip_created_count += 1;
    return nt.NX_SUCCESS;
}

pub fn _nxe_ip_create(
    ip_opt: ?*nt.NxIp,
    name: ?[*:0]u8,
    ip_address: usize,
    network_mask: usize,
    pool_opt: ?*nt.NxPacketPool,
    driver_opt: ?DriverFn,
    memory_opt: ?*anyopaque,
    memory_size: usize,
    priority: u32,
    cb_size: u32,
) u32 {
    if (cb_size != @sizeOf(nt.NxIp)) return nt.NX_PTR_ERROR;
    return _nx_ip_create(ip_opt, name, ip_address, network_mask, pool_opt, driver_opt, memory_opt, memory_size, priority);
}

pub fn nx_ip_delete(ip_opt: ?*nt.NxIp) u32 {
    const idx = findIpSlot(ip_opt) orelse return nt.NX_PTR_ERROR;
    const slot = &s_ip_slots[idx];
    @atomicStore(bool, &slot.running, false, .release);
    var worker_stopped = !slot.thread_created;
    if (slot.thread_created) {
        var waits: usize = 0;
        while (!@atomicLoad(bool, &slot.worker_done, .acquire) and waits < 100) : (waits += 1) {
            _ = nt._tx_thread_sleep(5);
        }
        worker_stopped = @atomicLoad(bool, &slot.worker_done, .acquire);
        if (worker_stopped) {
            _ = nt._tx_thread_terminate(@ptrCast(&slot.thread));
            _ = nt._tx_thread_delete(@ptrCast(&slot.thread));
            slot.thread_created = false;
        }
    }
    if (!worker_stopped) return nt.NX_NOT_SUCCESSFUL;
    if (slot.driver) |drv| {
        if (slot.ip_ptr) |ip| {
            _ = callDriverSimple(drv, ip, nt.NX_LINK_DISABLE);
            _ = callDriverSimple(drv, ip, nt.NX_LINK_UNINITIALIZE);
        }
    }
    slot.stack.drainAllQueues();
    if (slot.mutex_created) {
        _ = nt._tx_mutex_delete(@ptrCast(&slot.mutex));
        slot.mutex_created = false;
    }
    @atomicStore(bool, &slot.in_use, false, .release);
    slot.ip_ptr = null;
    if (ip_created_count > 0) _ = @atomicRmw(usize, &ip_created_count, .Sub, 1, .acq_rel);
    return nt.NX_SUCCESS;
}

pub fn nx_ip_address_get(ip_opt: ?*nt.NxIp, ip_out_opt: ?*usize, mask_out_opt: ?*usize) u32 {
    const idx = findIpSlot(ip_opt) orelse return nt.NX_PTR_ERROR;
    const ip_out = ip_out_opt orelse return nt.NX_PTR_ERROR;
    const mask_out = mask_out_opt orelse return nt.NX_PTR_ERROR;
    const slot = &s_ip_slots[idx];
    slot.lock();
    defer slot.unlock();
    ip_out.* = @intCast(slot.stack.config.ip.toU32());
    mask_out.* = @intCast(slot.stack.config.subnet_mask.toU32());
    return nt.NX_SUCCESS;
}

pub fn nx_ip_gateway_address_set(ip_opt: ?*nt.NxIp, gw: usize) u32 {
    const idx = findIpSlot(ip_opt) orelse return nt.NX_PTR_ERROR;
    const slot = &s_ip_slots[idx];
    slot.lock();
    defer slot.unlock();
    slot.stack.config.gateway = types.Ipv4Addr.fromU32(@truncate(gw));
    return nt.NX_SUCCESS;
}
pub fn _nxe_ip_gateway_address_set(ip_opt: ?*nt.NxIp, gw: usize) u32 {
    return nx_ip_gateway_address_set(ip_opt, gw);
}

pub fn nx_ip_gateway_address_get(ip_opt: ?*nt.NxIp, gw_out_opt: ?*usize) u32 {
    const idx = findIpSlot(ip_opt) orelse return nt.NX_PTR_ERROR;
    const gw_out = gw_out_opt orelse return nt.NX_PTR_ERROR;
    const slot = &s_ip_slots[idx];
    slot.lock();
    defer slot.unlock();
    gw_out.* = @intCast(slot.stack.config.gateway.toU32());
    return nt.NX_SUCCESS;
}

pub fn nx_ip_interface_physical_address_set(
    ip_opt: ?*nt.NxIp,
    iface_idx: u32,
    msw: usize,
    lsw: usize,
    _: u32,
) u32 {
    const idx = findIpSlot(ip_opt) orelse return nt.NX_PTR_ERROR;
    if (iface_idx >= 2) return nt.NX_PTR_ERROR;
    const slot = &s_ip_slots[idx];
    const ip = ip_opt.?;
    ip.nx_ip_interface[iface_idx].nx_interface_physical_address_msw = msw;
    ip.nx_ip_interface[iface_idx].nx_interface_physical_address_lsw = lsw;
    const mac = readMacFromIface(&ip.nx_ip_interface[iface_idx]);
    slot.lock();
    slot.stack.config.mac = mac;
    slot.stack.dhcp_client.mac = mac;
    slot.unlock();
    return nt.NX_SUCCESS;
}
pub fn _nxe_ip_interface_physical_address_set(ip_opt: ?*nt.NxIp, iface_idx: u32, msw: usize, lsw: usize, update: u32) u32 {
    return nx_ip_interface_physical_address_set(ip_opt, iface_idx, msw, lsw, update);
}

fn currentStatusFlags(slot: *IpSlot) usize {
    var st: usize = nt.NX_IP_INITIALIZE_DONE | nt.NX_IP_LINK_ENABLED;
    if (slot.resolved or !slot.stack.config.ip.isUnspecified()) st |= nt.NX_IP_ADDRESS_RESOLVED;
    if (slot.arp_enabled) st |= nt.NX_IP_ARP_ENABLED;
    if (slot.udp_enabled) st |= nt.NX_IP_UDP_ENABLED;
    if (slot.tcp_enabled) st |= nt.NX_IP_TCP_ENABLED;
    return st;
}

pub fn nx_ip_status_check(ip_opt: ?*nt.NxIp, needed_status: usize, actual_opt: ?*usize, wait_option: usize) u32 {
    const idx = findIpSlot(ip_opt) orelse return nt.NX_PTR_ERROR;
    const actual = actual_opt orelse return nt.NX_PTR_ERROR;
    const slot = &s_ip_slots[idx];
    var elapsed: usize = 0;
    while (true) {
        slot.lock();
        const cur = currentStatusFlags(slot);
        slot.unlock();
        actual.* = cur;
        if ((cur & needed_status) == needed_status) return nt.NX_SUCCESS;
        if (wait_option == nt.NX_NO_WAIT) return nt.NX_NOT_SUCCESSFUL;
        if (wait_option != nt.NX_WAIT_FOREVER and elapsed >= wait_option) return nt.NX_NOT_SUCCESSFUL;
        _ = nt._tx_thread_sleep(tick_sleep_ticks);
        elapsed +|= tick_sleep_ticks;
    }
}

/// Compatibility no-op for `nx_ip_*` callers.
/// `ipv4.zig` intentionally rejects fragmented IPv4 packets safely without a
/// reassembly engine, while full 1500-byte Ethernet MTU / 1460-byte TCP MSS
/// matches the wire driver.
pub fn nx_ip_fragment_enable(ip_opt: ?*nt.NxIp) u32 {
    return if (findIpSlot(ip_opt) != null) nt.NX_SUCCESS else nt.NX_PTR_ERROR;
}
pub fn _nxe_ip_fragment_enable(ip_opt: ?*nt.NxIp) u32 {
    return nx_ip_fragment_enable(ip_opt);
}

pub fn nx_arp_enable(ip_opt: ?*nt.NxIp, _: ?*anyopaque, size: usize) u32 {
    const idx = findIpSlot(ip_opt) orelse return nt.NX_PTR_ERROR;
    if (size == 0) return nt.NX_SIZE_ERROR;
    s_ip_slots[idx].arp_enabled = true;
    return nt.NX_SUCCESS;
}
pub fn _nxe_arp_enable(ip_opt: ?*nt.NxIp, mem: ?*anyopaque, size: usize) u32 {
    return nx_arp_enable(ip_opt, mem, size);
}

pub fn nx_icmp_enable(ip_opt: ?*nt.NxIp) u32 {
    const idx = findIpSlot(ip_opt) orelse return nt.NX_PTR_ERROR;
    s_ip_slots[idx].icmp_enabled = true;
    return nt.NX_SUCCESS;
}
pub fn _nxe_icmp_enable(ip_opt: ?*nt.NxIp) u32 {
    return nx_icmp_enable(ip_opt);
}

pub fn nx_udp_enable(ip_opt: ?*nt.NxIp) u32 {
    const idx = findIpSlot(ip_opt) orelse return nt.NX_PTR_ERROR;
    s_ip_slots[idx].udp_enabled = true;
    return nt.NX_SUCCESS;
}
pub fn _nxe_udp_enable(ip_opt: ?*nt.NxIp) u32 {
    return nx_udp_enable(ip_opt);
}

pub fn nx_tcp_enable(ip_opt: ?*nt.NxIp) u32 {
    const idx = findIpSlot(ip_opt) orelse return nt.NX_PTR_ERROR;
    s_ip_slots[idx].tcp_enabled = true;
    return nt.NX_SUCCESS;
}
pub fn _nxe_tcp_enable(ip_opt: ?*nt.NxIp) u32 {
    return nx_tcp_enable(ip_opt);
}

pub fn nx_icmp_ping(
    ip_opt: ?*nt.NxIp,
    ip_address: usize,
    data_opt: ?[*]const u8,
    data_size: usize,
    resp_ptr_opt: ?*?*nt.NxPacket,
    wait_option: usize,
) u32 {
    const idx = findIpSlot(ip_opt) orelse return nt.NX_PTR_ERROR;
    const resp_out = resp_ptr_opt orelse return nt.NX_PTR_ERROR;
    resp_out.* = null;
    const slot = &s_ip_slots[idx];
    if (!slot.icmp_enabled) return nt.NX_NOT_ENABLED;

    const seq = s_ping_seq;
    s_ping_seq +%= 1;
    const id: u16 = 0x5241;
    const payload = if (data_opt != null and data_size > 0) data_opt.?[0..@intCast(data_size)] else &[_]u8{};

    slot.lock();
    const sent = slot.stack.sendPing(types.Ipv4Addr.fromU32(@truncate(ip_address)), id, seq, payload, slot.now_ms);
    slot.unlock();
    sent catch return nt.NX_NOT_SUCCESSFUL;
    flushTx(slot);

    var elapsed: usize = 0;
    while (true) {
        slot.lock();
        const rtt = slot.stack.ping.getReplyRtt(id, seq);
        slot.unlock();
        if (rtt != null) {
            if (ip_opt.?.nx_ip_default_packet_pool) |pool| {
                var pkt: ?*nt.NxPacket = null;
                if (pool_compat.nx_packet_allocate(pool, &pkt, 0, nt.NX_NO_WAIT) == nt.NX_SUCCESS) resp_out.* = pkt;
            }
            return nt.NX_SUCCESS;
        }
        if (wait_option == nt.NX_NO_WAIT) return nt.NX_NOT_SUCCESSFUL;
        if (wait_option != nt.NX_WAIT_FOREVER and elapsed >= wait_option) return nt.NX_NOT_SUCCESSFUL;
        _ = nt._tx_thread_sleep(tick_sleep_ticks);
        elapsed +|= tick_sleep_ticks;
    }
}
pub fn _nxe_icmp_ping(ip_opt: ?*nt.NxIp, ip_address: usize, data_opt: ?[*]const u8, data_size: usize, resp_ptr_opt: ?*?*nt.NxPacket, wait_option: usize) u32 {
    return nx_icmp_ping(ip_opt, ip_address, data_opt, data_size, resp_ptr_opt, wait_option);
}

pub fn nx_dhcp_create(dhcp_opt: ?*nt.NxDhcp, ip_opt: ?*nt.NxIp, _: ?[*:0]u8) u32 {
    const d = dhcp_opt orelse return nt.NX_PTR_ERROR;
    const ip_idx = findIpSlot(ip_opt) orelse return nt.NX_PTR_ERROR;
    for (&s_dhcp_slots) |*ds| {
        if (!ds.in_use) {
            d.* = .{ .nx_dhcp_id = nt.NX_DHCP_ID };
            ds.* = .{ .in_use = true, .dhcp_ptr = d, .ip_slot_idx = ip_idx, .started = false };
            return nt.NX_SUCCESS;
        }
    }
    return nt.NX_SIZE_ERROR;
}

pub fn nx_dhcp_start(dhcp_opt: ?*nt.NxDhcp) u32 {
    const di = findDhcpSlot(dhcp_opt) orelse return nt.NX_PTR_ERROR;
    const ds = &s_dhcp_slots[di];
    const slot = &s_ip_slots[ds.ip_slot_idx];
    slot.lock();
    slot.dhcp_active = true;
    slot.stack.startDhcp(slot.now_ms);
    slot.unlock();
    ds.started = true;
    flushTx(slot);
    return nt.NX_SUCCESS;
}

pub fn nx_dhcp_stop(dhcp_opt: ?*nt.NxDhcp) u32 {
    const di = findDhcpSlot(dhcp_opt) orelse return nt.NX_PTR_ERROR;
    const ds = &s_dhcp_slots[di];
    const slot = &s_ip_slots[ds.ip_slot_idx];
    slot.lock();
    slot.dhcp_active = false;
    slot.unlock();
    ds.started = false;
    return nt.NX_SUCCESS;
}

pub fn nx_dhcp_delete(dhcp_opt: ?*nt.NxDhcp) u32 {
    const di = findDhcpSlot(dhcp_opt) orelse return nt.NX_PTR_ERROR;
    const ds = &s_dhcp_slots[di];
    if (ds.started) _ = nx_dhcp_stop(dhcp_opt);
    ds.in_use = false;
    dhcp_opt.?.nx_dhcp_id = 0;
    return nt.NX_SUCCESS;
}

pub fn nx_dhcp_server_address_get(dhcp_opt: ?*nt.NxDhcp, srv_out_opt: ?*usize) u32 {
    const di = findDhcpSlot(dhcp_opt) orelse return nt.NX_PTR_ERROR;
    const srv_out = srv_out_opt orelse return nt.NX_PTR_ERROR;
    const slot = &s_ip_slots[s_dhcp_slots[di].ip_slot_idx];
    slot.lock();
    defer slot.unlock();
    srv_out.* = @intCast(slot.dhcp_server.toU32());
    return nt.NX_SUCCESS;
}

fn handleDeferredFrame(ip_opt: ?*nt.NxIp, pkt_opt: ?*nt.NxPacket) void {
    const pkt = pkt_opt orelse return;
    const idx = findIpSlot(ip_opt) orelse {
        _ = pool_compat.nx_packet_release(pkt);
        return;
    };
    const slot = &s_ip_slots[idx];
    const hdr_bytes: usize = types.ethernet_header_len;
    if (pkt.nx_packet_prepend_ptr) |prep| {
        if (pkt.nx_packet_data_start) |ds| {
            const prep_addr = @intFromPtr(prep);
            const ds_addr = @intFromPtr(ds);
            if (prep_addr >= ds_addr and prep_addr - ds_addr >= hdr_bytes) {
                const frame_addr = prep_addr - hdr_bytes;
                const frame_ptr: [*]const u8 = @ptrFromInt(frame_addr);
                const total_len = std.math.add(usize, pkt.nx_packet_length, hdr_bytes) catch types.ethernet_frame_max + 1;
                const in_bounds = if (pkt.nx_packet_data_end) |de|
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
    _ = pool_compat.nx_packet_release(pkt);
}

pub fn _nx_ip_packet_deferred_receive(ip_opt: ?*nt.NxIp, pkt_opt: ?*nt.NxPacket) void {
    handleDeferredFrame(ip_opt, pkt_opt);
}
pub fn _nx_arp_packet_deferred_receive(ip_opt: ?*nt.NxIp, pkt_opt: ?*nt.NxPacket) void {
    handleDeferredFrame(ip_opt, pkt_opt);
}
pub fn _nx_rarp_packet_deferred_receive(_: ?*nt.NxIp, pkt_opt: ?*nt.NxPacket) void {
    _ = pool_compat.nx_packet_release(pkt_opt);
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
    try std.testing.expect(std.mem.allEqual(u8, &zero_slot.mutex_name, 0));
    try std.testing.expect(std.mem.allEqual(u8, &zero_slot.thread_name, 0));
    try std.testing.expectEqual(@as(u16, 0), zero_slot.stack.ip_id);
    try std.testing.expect(zero_slot.stack.config.ip.isUnspecified());
    try std.testing.expectEqual(@as(u64, 0), zero_slot.stack.arp.ttl_ms);
    try std.testing.expectEqual(@as(u32, 0), zero_slot.stack.tcp_mgr.next_iss);
    try std.testing.expectEqual(@as(u16, 0), zero_slot.stack.udp_store.next_ephemeral);
}
