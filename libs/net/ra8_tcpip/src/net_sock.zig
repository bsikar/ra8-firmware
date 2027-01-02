//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native Zig UDP and TCP socket runtime backed by `ra8_tcpip` and `fw_rtos`.

const std = @import("std");
const tcpip = @import("ra8_tcpip_stack");
const nt = @import("net_types.zig");
const rtos = @import("rtos_sync.zig");
const pool_mod = @import("net_pool.zig");
const ip_mod = @import("net_ip.zig");

const types = tcpip.types;
const tcp_mod = tcpip.tcp;
const udp_mod = tcpip.udp;

const tcp_magic: u32 = 0x5443_5020;
const udp_magic: u32 = 0x5544_5020;

const TcpSlot = struct {
    in_use: bool = false,
    sock_ptr: ?*nt.TcpSocket = null,
    ip_slot_idx: usize = 0,
    is_listener: bool = false,
    listen_port: u16 = 0,
    listen_handle: ?tcp_mod.SocketHandle = null,
    conn_handle: ?tcp_mod.SocketHandle = null,
};

const UdpSlot = struct {
    in_use: bool = false,
    sock_ptr: ?*nt.UdpSocket = null,
    ip_slot_idx: usize = 0,
    handle: ?udp_mod.SocketHandle = null,
};

var s_tcp_slots: [8]TcpSlot = @splat(.{});
var s_udp_slots: [8]UdpSlot = @splat(.{});

fn findTcpSlot(sock: *const nt.TcpSocket) ?usize {
    if (sock.magic != tcp_magic) return null;
    for (&s_tcp_slots, 0..) |*s, i| {
        if (s.in_use and s.sock_ptr == sock) return i;
    }
    return null;
}

fn findUdpSlot(sock: *const nt.UdpSocket) ?usize {
    if (sock.magic != udp_magic) return null;
    for (&s_udp_slots, 0..) |*s, i| {
        if (s.in_use and s.sock_ptr == sock) return i;
    }
    return null;
}

fn mapCloseError(err: types.Error, invalid_handle_err: nt.NetError) nt.NetError {
    return switch (err) {
        error.InvalidHandle => invalid_handle_err,
        error.NotConnected, error.InvalidState => error.NotConnected,
        else => error.Failed,
    };
}

pub fn udpInit(sock: *nt.UdpSocket, ip: *nt.IpStack, _: nt.UdpSocketConfig) nt.NetError!void {
    const idx = ip_mod.findIpSlot(ip) orelse return error.InvalidArg;
    if (!ip_mod.s_ip_slots[idx].udp_enabled) return error.NotEnabled;
    for (&s_udp_slots) |*us| {
        if (!us.in_use) {
            sock.* = .{ .magic = udp_magic };
            us.* = .{ .in_use = true, .sock_ptr = sock, .ip_slot_idx = idx };
            return;
        }
    }
    return error.InvalidSize;
}

pub fn udpDeinit(sock: *nt.UdpSocket) nt.NetError!void {
    const ui = findUdpSlot(sock) orelse return error.InvalidArg;
    const us = &s_udp_slots[ui];
    var close_err: ?nt.NetError = null;
    if (us.handle) |h| {
        const slot = &ip_mod.s_ip_slots[us.ip_slot_idx];
        slot.lock();
        slot.stack.udpUnbind(h) catch |err| {
            close_err = mapCloseError(err, error.NotBound);
        };
        slot.unlock();
        us.handle = null;
    }
    us.* = .{};
    sock.magic = 0;
    if (close_err) |e| return e;
}

pub fn tcpInit(sock: *nt.TcpSocket, ip: *nt.IpStack, _: nt.TcpSocketConfig) nt.NetError!void {
    const idx = ip_mod.findIpSlot(ip) orelse return error.InvalidArg;
    if (!ip_mod.s_ip_slots[idx].tcp_enabled) return error.NotEnabled;
    for (&s_tcp_slots) |*ts| {
        if (!ts.in_use) {
            sock.* = .{ .magic = tcp_magic };
            ts.* = .{ .in_use = true, .sock_ptr = sock, .ip_slot_idx = idx };
            return;
        }
    }
    return error.InvalidSize;
}

pub fn tcpDeinit(sock: *nt.TcpSocket) nt.NetError!void {
    const ti = findTcpSlot(sock) orelse return error.InvalidArg;
    const ts = &s_tcp_slots[ti];
    const slot = &ip_mod.s_ip_slots[ts.ip_slot_idx];
    var close_err: ?nt.NetError = null;
    slot.lock();
    if (ts.conn_handle) |h| {
        slot.stack.tcpAbort(h) catch |err| {
            close_err = mapCloseError(err, error.NotConnected);
        };
        ts.conn_handle = null;
    }
    if (ts.listen_handle) |h| {
        slot.stack.tcpAbort(h) catch |err| {
            if (close_err == null) close_err = mapCloseError(err, error.NotConnected);
        };
        ts.listen_handle = null;
    }
    slot.unlock();
    ts.* = .{};
    sock.magic = 0;
    if (close_err) |e| return e;
}

pub fn tcpBindClient(sock: *nt.TcpSocket, _: u16) nt.NetError!void {
    if (findTcpSlot(sock) == null) return error.InvalidArg;
}

pub fn tcpConnect(sock: *nt.TcpSocket, server_ip: u32, server_port: u16, wait_ticks: usize) nt.NetError!void {
    const ti = findTcpSlot(sock) orelse return error.InvalidArg;
    const ts = &s_tcp_slots[ti];
    const slot = &ip_mod.s_ip_slots[ts.ip_slot_idx];

    slot.lock();
    const res = slot.stack.tcpConnect(.{
        .ip = types.Ipv4Addr.fromU32(server_ip),
        .port = server_port,
    }, slot.now_ms);
    slot.unlock();
    const h = res catch return error.Failed;
    ts.conn_handle = h;
    ip_mod.flushTx(slot);

    var elapsed: usize = 0;
    while (true) {
        slot.lock();
        const st = slot.stack.tcpState(h) catch .closed;
        slot.unlock();
        if (st == .established or st == .close_wait) return;
        if (st == .closed) return error.NotConnected;
        if (wait_ticks == nt.no_wait) return error.Failed;
        if (wait_ticks != nt.wait_forever and elapsed >= wait_ticks) return error.Timeout;
        rtos.sleepTicks(ip_mod.tick_sleep_ticks);
        elapsed +|= ip_mod.tick_sleep_ticks;
    }
}

pub fn tcpListen(sock: *nt.TcpSocket, ip: *nt.IpStack, port: u16, _: u32) nt.NetError!void {
    const ti = findTcpSlot(sock) orelse return error.InvalidArg;
    const ip_idx = ip_mod.findIpSlot(ip) orelse return error.InvalidArg;
    const ts = &s_tcp_slots[ti];
    if (ts.ip_slot_idx != ip_idx) return error.InvalidArg;
    const slot = &ip_mod.s_ip_slots[ip_idx];

    slot.lock();
    const h = slot.stack.tcpListen(port) catch {
        slot.unlock();
        return error.Failed;
    };
    slot.unlock();
    ts.is_listener = true;
    ts.listen_port = port;
    ts.listen_handle = h;
}

pub fn tcpAccept(sock: *nt.TcpSocket, wait_ticks: usize) nt.NetError!void {
    const ti = findTcpSlot(sock) orelse return error.InvalidArg;
    const ts = &s_tcp_slots[ti];
    const lh = ts.listen_handle orelse return error.NotBound;
    const slot = &ip_mod.s_ip_slots[ts.ip_slot_idx];

    var elapsed: usize = 0;
    while (true) {
        slot.lock();
        const ch = slot.stack.tcpAccept(lh) catch null;
        slot.unlock();
        if (ch) |h| {
            ts.conn_handle = h;
            return;
        }
        if (wait_ticks == nt.no_wait) return error.NotConnected;
        if (wait_ticks != nt.wait_forever and elapsed >= wait_ticks) return error.NotConnected;
        rtos.sleepTicks(ip_mod.tick_sleep_ticks);
        elapsed +|= ip_mod.tick_sleep_ticks;
    }
}

pub fn tcpUnaccept(sock: *nt.TcpSocket) nt.NetError!void {
    const ti = findTcpSlot(sock) orelse return error.InvalidArg;
    const ts = &s_tcp_slots[ti];
    var close_err: ?nt.NetError = null;
    if (ts.conn_handle) |h| {
        const slot = &ip_mod.s_ip_slots[ts.ip_slot_idx];
        slot.lock();
        slot.stack.tcpClose(h) catch |err| {
            close_err = mapCloseError(err, error.NotConnected);
        };
        slot.unlock();
        ip_mod.flushTx(slot);
        ts.conn_handle = null;
    }
    if (close_err) |e| return e;
}

pub fn tcpRelisten(sock: *nt.TcpSocket, _: u16) nt.NetError!void {
    if (findTcpSlot(sock) == null) return error.InvalidArg;
}

pub fn tcpSend(sock: *nt.TcpSocket, pkt: *nt.Packet, wait_ticks: usize) nt.NetError!void {
    const ti = findTcpSlot(sock) orelse return error.InvalidArg;
    const ts = &s_tcp_slots[ti];
    const h = ts.conn_handle orelse return error.NotConnected;
    const slot = &ip_mod.s_ip_slots[ts.ip_slot_idx];

    const total_len: usize = pkt.length;
    var chunk_buf: [256]u8 = undefined;
    var sent: usize = 0;
    var elapsed: usize = 0;

    while (sent < total_len) {
        const want = @min(chunk_buf.len, total_len - sent);
        const copied = try pool_mod.extractOffset(pkt, sent, chunk_buf[0..want]);
        if (copied == 0) break;

        slot.lock();
        const chunk = slot.stack.tcpSend(h, chunk_buf[0..copied]) catch |err| {
            slot.unlock();
            return if (err == error.NotConnected or err == error.InvalidState) error.NotConnected else error.WindowOverflow;
        };
        slot.unlock();
        if (chunk > 0) {
            sent += @min(chunk, total_len - sent);
            ip_mod.flushTx(slot);
        } else {
            if (wait_ticks == nt.no_wait) return error.WindowOverflow;
            if (wait_ticks != nt.wait_forever and elapsed >= wait_ticks) return error.WindowOverflow;
            rtos.sleepTicks(ip_mod.tick_sleep_ticks);
            elapsed +|= ip_mod.tick_sleep_ticks;
        }
    }
    pool_mod.release(pkt) catch {};
}

pub fn tcpSendOwned(sock: *nt.TcpSocket, pkt_ptr: *?*nt.Packet, wait_ticks: usize) nt.NetError!void {
    const pkt = pkt_ptr.* orelse return error.InvalidArg;
    try tcpSend(sock, pkt, wait_ticks);
    pkt_ptr.* = null;
}

pub fn tcpReceive(sock: *nt.TcpSocket, wait_ticks: usize) nt.NetError!*nt.Packet {
    const ti = findTcpSlot(sock) orelse return error.InvalidArg;
    const ts = &s_tcp_slots[ti];
    const h = ts.conn_handle orelse return error.NotConnected;
    const slot = &ip_mod.s_ip_slots[ts.ip_slot_idx];
    const pool = (slot.ip_ptr orelse return error.InvalidArg).default_pool orelse return error.InvalidArg;

    var elapsed: usize = 0;
    while (true) {
        slot.lock();
        const got = slot.stack.tcpRecv(h, slot.tx_buf[0..types.ethernet_mtu]) catch 0;
        if (got > 0) {
            const pkt = pool_mod.allocate(pool) catch {
                slot.unlock();
                return error.NoPacket;
            };
            pool_mod.append(pkt, slot.tx_buf[0..got]) catch {
                slot.unlock();
                pool_mod.release(pkt) catch {};
                return error.InvalidSize;
            };
            slot.unlock();
            return pkt;
        }
        const st = slot.stack.tcpState(h) catch .closed;
        slot.unlock();

        if (st == .closed or st == .close_wait or st == .time_wait or st == .last_ack) return error.NotConnected;
        if (wait_ticks == nt.no_wait) return error.NoPacket;
        if (wait_ticks != nt.wait_forever and elapsed >= wait_ticks) return error.NoPacket;
        rtos.sleepTicks(ip_mod.tick_sleep_ticks);
        elapsed +|= ip_mod.tick_sleep_ticks;
    }
}

pub fn tcpDisconnect(sock: *nt.TcpSocket, _: usize) nt.NetError!void {
    const ti = findTcpSlot(sock) orelse return error.InvalidArg;
    const ts = &s_tcp_slots[ti];
    var close_err: ?nt.NetError = null;
    if (ts.conn_handle) |h| {
        const slot = &ip_mod.s_ip_slots[ts.ip_slot_idx];
        slot.lock();
        slot.stack.tcpClose(h) catch |err| {
            close_err = mapCloseError(err, error.NotConnected);
        };
        slot.unlock();
        ip_mod.flushTx(slot);
        ts.conn_handle = null;
    }
    if (close_err) |e| return e;
}

pub fn tcpPeerInfo(sock: *const nt.TcpSocket) nt.NetError!nt.PeerEndpoint {
    const ti = findTcpSlot(sock) orelse return error.InvalidArg;
    const ts = &s_tcp_slots[ti];
    const h = ts.conn_handle orelse return error.NotConnected;
    const slot = &ip_mod.s_ip_slots[ts.ip_slot_idx];
    slot.lock();
    defer slot.unlock();
    const remote = slot.stack.tcp_mgr.remoteEndpoint(h) catch return error.NotConnected;
    return .{
        .ip = remote.ip.toU32(),
        .port = remote.port,
    };
}

test {
    std.testing.refAllDecls(net_sock_host_tests);
}

const net_sock_host_tests = struct {
    const testing = std.testing;
    const net_ip = nt.net_ip;

    fn setupIpSlot(ip: *nt.IpStack) *net_ip.IpSlot {
        const slot = &net_ip.s_ip_slots[0];
        @memset(std.mem.asBytes(slot), 0);
        slot.in_use = true;
        slot.ip_ptr = ip;
        slot.stack.initInPlace(.{
            .mac = tcpip.types.MacAddr.init(.{ 0x02, 0x00, 0x00, 0x00, 0x00, 0x02 }),
            .ip = tcpip.types.Ipv4Addr.init(192, 0, 2, 20),
            .subnet_mask = tcpip.types.Ipv4Addr.init(255, 255, 255, 0),
            .gateway = tcpip.types.Ipv4Addr.init(192, 0, 2, 1),
        });
        slot.udp_enabled = true;
        slot.tcp_enabled = true;
        return slot;
    }

    test "TcpSocket disconnect, unaccept, and deinit propagate stale handle errors" {
        var ip: nt.IpStack = .{};
        const slot = setupIpSlot(&ip);
        defer slot.in_use = false;

        var sock: nt.TcpSocket = .{};
        try sock.init(&ip, .{ .recv_window = 1024 });

        // Start a non-blocking TCP connect so conn_handle is populated, then abort it directly in the stack.
        try testing.expectError(error.Failed, sock.connect(0xC000_0201, 8080, nt.no_wait));
        try slot.stack.tcpAbort(.{ .index = 0, .generation = 1 });
        try testing.expectError(error.NotConnected, sock.disconnect(nt.no_wait));

        // Re-connect and stale-abort for unaccept path.
        try testing.expectError(error.Failed, sock.connect(0xC000_0201, 8081, nt.no_wait));
        try slot.stack.tcpAbort(.{ .index = 0, .generation = 2 });
        try testing.expectError(error.NotConnected, sock.unaccept());

        // Re-connect and stale-abort for deinit path; slot must still be cleared.
        try testing.expectError(error.Failed, sock.connect(0xC000_0201, 8082, nt.no_wait));
        try slot.stack.tcpAbort(.{ .index = 0, .generation = 3 });
        try testing.expectError(error.NotConnected, sock.deinit());
        try testing.expectEqual(@as(u32, 0), sock.magic);
    }

    test "UdpSocket deinit succeeds on unbound socket and clears magic" {
        var ip: nt.IpStack = .{};
        const slot = setupIpSlot(&ip);
        defer slot.in_use = false;

        var sock: nt.UdpSocket = .{};
        try sock.init(&ip, .{});
        try sock.deinit();
        try testing.expectEqual(@as(u32, 0), sock.magic);
    }
};
