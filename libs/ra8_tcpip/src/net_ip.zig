//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NetX Duo C-ABI IP / ARP / ICMP / DHCP runtime backed by `ra8_tcpip`.

const std = @import("std");
const tcpip = @import("ra8_tcpip");
const nt = @import("net_types");
const pool_compat = @import("net_pool.zig");

const types = tcpip.types;
const stack_mod = tcpip.stack;
const tcp_mod = tcpip.tcp;
const udp_mod = tcpip.udp;

pub const k_max_ips: usize = 2;
pub const k_tick_step_ms: u64 = 10;
pub const k_tick_sleep_ticks: usize = 10;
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

pub export var _nx_ip_created_count: usize = 0;

pub extern fn _tx_thread_create(
    thread_ptr: *anyopaque,
    name_ptr: [*]u8,
    entry_function: *const fn (usize) callconv(.c) void,
    entry_input: usize,
    stack_start: ?*anyopaque,
    stack_size: usize,
    priority: u32,
    preempt_threshold: u32,
    time_slice: usize,
    auto_start: u32,
) callconv(.c) u32;
pub extern fn _tx_thread_terminate(thread_ptr: *anyopaque) callconv(.c) u32;
pub extern fn _tx_thread_delete(thread_ptr: *anyopaque) callconv(.c) u32;
pub extern fn _tx_thread_sleep(timer_ticks: usize) callconv(.c) u32;
pub extern fn _tx_mutex_create(mutex_ptr: *anyopaque, name_ptr: [*]u8, inherit: u32) callconv(.c) u32;
pub extern fn _tx_mutex_delete(mutex_ptr: *anyopaque) callconv(.c) u32;
pub extern fn _tx_mutex_get(mutex_ptr: *anyopaque, wait_option: usize) callconv(.c) u32;
pub extern fn _tx_mutex_put(mutex_ptr: *anyopaque) callconv(.c) u32;

pub const DriverFn = *const fn (?*nt.NxIpDriver) callconv(.c) void;

pub const IpSlot = struct {
    in_use: bool = false,
    ip_ptr: ?*nt.NxIp = null,
    driver: ?DriverFn = null,
    stack: stack_mod.Stack = stack_mod.Stack.init(.{
        .mac = types.MacAddr.zero,
        .ip = types.Ipv4Addr.unspecified,
        .subnet_mask = types.Ipv4Addr.unspecified,
        .gateway = types.Ipv4Addr.unspecified,
    }),
    arp_enabled: bool = false,
    udp_enabled: bool = false,
    tcp_enabled: bool = false,
    icmp_enabled: bool = false,
    resolved: bool = false,
    dhcp_active: bool = false,
    dhcp_server: types.Ipv4Addr = types.Ipv4Addr.unspecified,
    running: bool = false,
    worker_done: bool = true,
    now_ms: u64 = 0,
    thread: [384]u8 align(16) = @splat(0),
    thread_created: bool = false,
    mutex: [128]u8 align(16) = @splat(0),
    mutex_created: bool = false,
    mutex_name: [12]u8 = "nx_ip_mtx\x00\x00\x00".*,
    thread_name: [12]u8 = "nx_ip_thr\x00\x00\x00".*,
    tx_buf: [types.ethernet_frame_max]u8 = @splat(0),

    pub fn lock(self: *IpSlot) void {
        if (self.mutex_created) _ = _tx_mutex_get(&self.mutex, nt.NX_WAIT_FOREVER);
    }

    pub fn unlock(self: *IpSlot) void {
        if (self.mutex_created) _ = _tx_mutex_put(&self.mutex);
    }
};

const DhcpSlot = struct {
    in_use: bool = false,
    dhcp_ptr: ?*nt.NxDhcp = null,
    ip_slot_idx: usize = 0,
    started: bool = false,
};

pub var s_ip_slots: [k_max_ips]IpSlot = @splat(.{});
var s_dhcp_slots: [2]DhcpSlot = @splat(.{});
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

fn ipWorkerThread(arg: usize) callconv(.c) void {
    const idx: usize = @intCast(arg);
    const slot = &s_ip_slots[idx];
    while (@atomicLoad(bool, &slot.running, .acquire)) {
        slot.lock();
        slot.now_ms +%= k_tick_step_ms;
        slot.stack.tick(slot.now_ms);
        if (slot.dhcp_active and !slot.stack.config.ip.isUnspecified()) {
            slot.resolved = true;
            if (slot.stack.dhcp_client.lease) |l| slot.dhcp_server = l.server_id;
        }
        slot.unlock();
        flushTx(slot);
        _ = _tx_thread_sleep(k_tick_sleep_ticks);
    }
    @atomicStore(bool, &slot.worker_done, true, .release);
}

pub export fn nx_system_initialize() callconv(.c) void {}
pub export fn _nx_system_initialize() callconv(.c) void {}

pub export fn _nx_ip_create(
    ip_opt: ?*nt.NxIp,
    _: ?[*:0]u8,
    ip_address: usize,
    network_mask: usize,
    pool_opt: ?*nt.NxPacketPool,
    driver_opt: ?DriverFn,
    memory_opt: ?*anyopaque,
    memory_size: usize,
    priority: u32,
) callconv(.c) u32 {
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

    if (_tx_mutex_create(&slot.mutex, &slot.mutex_name, 1) == 0) {
        slot.mutex_created = true;
    }

    if (memory_opt != null and memory_size >= 512) {
        if (_tx_thread_create(
            &slot.thread,
            &slot.thread_name,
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

    _nx_ip_created_count += 1;
    return nt.NX_SUCCESS;
}

pub export fn _nxe_ip_create(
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
) callconv(.c) u32 {
    if (cb_size != @sizeOf(nt.NxIp)) return nt.NX_PTR_ERROR;
    return _nx_ip_create(ip_opt, name, ip_address, network_mask, pool_opt, driver_opt, memory_opt, memory_size, priority);
}

pub export fn nx_ip_delete(ip_opt: ?*nt.NxIp) callconv(.c) u32 {
    const idx = findIpSlot(ip_opt) orelse return nt.NX_PTR_ERROR;
    const slot = &s_ip_slots[idx];
    @atomicStore(bool, &slot.running, false, .release);
    var worker_stopped = !slot.thread_created;
    if (slot.thread_created) {
        var waits: usize = 0;
        while (!@atomicLoad(bool, &slot.worker_done, .acquire) and waits < 100) : (waits += 1) {
            _ = _tx_thread_sleep(5);
        }
        worker_stopped = @atomicLoad(bool, &slot.worker_done, .acquire);
        if (worker_stopped) {
            _ = _tx_thread_terminate(&slot.thread);
            _ = _tx_thread_delete(&slot.thread);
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
        _ = _tx_mutex_delete(&slot.mutex);
        slot.mutex_created = false;
    }
    @atomicStore(bool, &slot.in_use, false, .release);
    slot.ip_ptr = null;
    if (_nx_ip_created_count > 0) _ = @atomicRmw(usize, &_nx_ip_created_count, .Sub, 1, .acq_rel);
    return nt.NX_SUCCESS;
}

pub export fn nx_ip_address_get(ip_opt: ?*nt.NxIp, ip_out_opt: ?*usize, mask_out_opt: ?*usize) callconv(.c) u32 {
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

pub export fn nx_ip_gateway_address_set(ip_opt: ?*nt.NxIp, gw: usize) callconv(.c) u32 {
    const idx = findIpSlot(ip_opt) orelse return nt.NX_PTR_ERROR;
    const slot = &s_ip_slots[idx];
    slot.lock();
    defer slot.unlock();
    slot.stack.config.gateway = types.Ipv4Addr.fromU32(@truncate(gw));
    return nt.NX_SUCCESS;
}
pub export fn _nxe_ip_gateway_address_set(ip_opt: ?*nt.NxIp, gw: usize) callconv(.c) u32 {
    return nx_ip_gateway_address_set(ip_opt, gw);
}

pub export fn nx_ip_gateway_address_get(ip_opt: ?*nt.NxIp, gw_out_opt: ?*usize) callconv(.c) u32 {
    const idx = findIpSlot(ip_opt) orelse return nt.NX_PTR_ERROR;
    const gw_out = gw_out_opt orelse return nt.NX_PTR_ERROR;
    const slot = &s_ip_slots[idx];
    slot.lock();
    defer slot.unlock();
    gw_out.* = @intCast(slot.stack.config.gateway.toU32());
    return nt.NX_SUCCESS;
}

pub export fn nx_ip_interface_physical_address_set(
    ip_opt: ?*nt.NxIp,
    iface_idx: u32,
    msw: usize,
    lsw: usize,
    _: u32,
) callconv(.c) u32 {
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
pub export fn _nxe_ip_interface_physical_address_set(ip_opt: ?*nt.NxIp, iface_idx: u32, msw: usize, lsw: usize, update: u32) callconv(.c) u32 {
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

pub export fn nx_ip_status_check(ip_opt: ?*nt.NxIp, needed_status: usize, actual_opt: ?*usize, wait_option: usize) callconv(.c) u32 {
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
        _ = _tx_thread_sleep(k_tick_sleep_ticks);
        elapsed +|= k_tick_sleep_ticks;
    }
}

/// Compatibility no-op for NetX callers (e.g. `threadx_netx_tcp_echo`).
/// `ipv4.zig` intentionally rejects fragmented IPv4 packets safely without a
/// reassembly engine, while full 1500-byte Ethernet MTU / 1460-byte TCP MSS
/// matches the wire driver.
pub export fn nx_ip_fragment_enable(ip_opt: ?*nt.NxIp) callconv(.c) u32 {
    return if (findIpSlot(ip_opt) != null) nt.NX_SUCCESS else nt.NX_PTR_ERROR;
}
pub export fn _nxe_ip_fragment_enable(ip_opt: ?*nt.NxIp) callconv(.c) u32 {
    return nx_ip_fragment_enable(ip_opt);
}

pub export fn nx_arp_enable(ip_opt: ?*nt.NxIp, _: ?*anyopaque, size: usize) callconv(.c) u32 {
    const idx = findIpSlot(ip_opt) orelse return nt.NX_PTR_ERROR;
    if (size == 0) return nt.NX_SIZE_ERROR;
    s_ip_slots[idx].arp_enabled = true;
    return nt.NX_SUCCESS;
}
pub export fn _nxe_arp_enable(ip_opt: ?*nt.NxIp, mem: ?*anyopaque, size: usize) callconv(.c) u32 {
    return nx_arp_enable(ip_opt, mem, size);
}

pub export fn nx_icmp_enable(ip_opt: ?*nt.NxIp) callconv(.c) u32 {
    const idx = findIpSlot(ip_opt) orelse return nt.NX_PTR_ERROR;
    s_ip_slots[idx].icmp_enabled = true;
    return nt.NX_SUCCESS;
}
pub export fn _nxe_icmp_enable(ip_opt: ?*nt.NxIp) callconv(.c) u32 {
    return nx_icmp_enable(ip_opt);
}

pub export fn nx_udp_enable(ip_opt: ?*nt.NxIp) callconv(.c) u32 {
    const idx = findIpSlot(ip_opt) orelse return nt.NX_PTR_ERROR;
    s_ip_slots[idx].udp_enabled = true;
    return nt.NX_SUCCESS;
}
pub export fn _nxe_udp_enable(ip_opt: ?*nt.NxIp) callconv(.c) u32 {
    return nx_udp_enable(ip_opt);
}

pub export fn nx_tcp_enable(ip_opt: ?*nt.NxIp) callconv(.c) u32 {
    const idx = findIpSlot(ip_opt) orelse return nt.NX_PTR_ERROR;
    s_ip_slots[idx].tcp_enabled = true;
    return nt.NX_SUCCESS;
}
pub export fn _nxe_tcp_enable(ip_opt: ?*nt.NxIp) callconv(.c) u32 {
    return nx_tcp_enable(ip_opt);
}

pub export fn nx_icmp_ping(
    ip_opt: ?*nt.NxIp,
    ip_address: usize,
    data_opt: ?[*]const u8,
    data_size: usize,
    resp_ptr_opt: ?*?*nt.NxPacket,
    wait_option: usize,
) callconv(.c) u32 {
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
        _ = _tx_thread_sleep(k_tick_sleep_ticks);
        elapsed +|= k_tick_sleep_ticks;
    }
}
pub export fn _nxe_icmp_ping(ip_opt: ?*nt.NxIp, ip_address: usize, data_opt: ?[*]const u8, data_size: usize, resp_ptr_opt: ?*?*nt.NxPacket, wait_option: usize) callconv(.c) u32 {
    return nx_icmp_ping(ip_opt, ip_address, data_opt, data_size, resp_ptr_opt, wait_option);
}

pub export fn nx_dhcp_create(dhcp_opt: ?*nt.NxDhcp, ip_opt: ?*nt.NxIp, _: ?[*:0]u8) callconv(.c) u32 {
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

pub export fn nx_dhcp_start(dhcp_opt: ?*nt.NxDhcp) callconv(.c) u32 {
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

pub export fn nx_dhcp_stop(dhcp_opt: ?*nt.NxDhcp) callconv(.c) u32 {
    const di = findDhcpSlot(dhcp_opt) orelse return nt.NX_PTR_ERROR;
    const ds = &s_dhcp_slots[di];
    const slot = &s_ip_slots[ds.ip_slot_idx];
    slot.lock();
    slot.dhcp_active = false;
    slot.unlock();
    ds.started = false;
    return nt.NX_SUCCESS;
}

pub export fn nx_dhcp_delete(dhcp_opt: ?*nt.NxDhcp) callconv(.c) u32 {
    const di = findDhcpSlot(dhcp_opt) orelse return nt.NX_PTR_ERROR;
    const ds = &s_dhcp_slots[di];
    if (ds.started) _ = nx_dhcp_stop(dhcp_opt);
    ds.in_use = false;
    dhcp_opt.?.nx_dhcp_id = 0;
    return nt.NX_SUCCESS;
}

pub export fn nx_dhcp_server_address_get(dhcp_opt: ?*nt.NxDhcp, srv_out_opt: ?*usize) callconv(.c) u32 {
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

pub export fn _nx_ip_packet_deferred_receive(ip_opt: ?*nt.NxIp, pkt_opt: ?*nt.NxPacket) callconv(.c) void {
    handleDeferredFrame(ip_opt, pkt_opt);
}
pub export fn _nx_arp_packet_deferred_receive(ip_opt: ?*nt.NxIp, pkt_opt: ?*nt.NxPacket) callconv(.c) void {
    handleDeferredFrame(ip_opt, pkt_opt);
}
pub export fn _nx_rarp_packet_deferred_receive(_: ?*nt.NxIp, pkt_opt: ?*nt.NxPacket) callconv(.c) void {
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
