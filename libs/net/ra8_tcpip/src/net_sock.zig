//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NetX Duo C-ABI UDP/TCP socket compatibility layer backed by `ra8_tcpip`.

const std = @import("std");
const tcpip = @import("ra8_tcpip_stack");
const nt = @import("net_types.zig");
const pool_compat = @import("net_pool.zig");
const ip_compat = @import("net_ip.zig");

const types = tcpip.types;
const tcp_mod = tcpip.tcp;
const udp_mod = tcpip.udp;

const TcpSlot = struct {
    in_use: bool = false,
    sock_ptr: ?*nt.NxTcpSocket = null,
    ip_slot_idx: usize = 0,
    is_listener: bool = false,
    listen_port: u16 = 0,
    listen_handle: ?tcp_mod.SocketHandle = null,
    conn_handle: ?tcp_mod.SocketHandle = null,
};

const UdpSlot = struct {
    in_use: bool = false,
    sock_ptr: ?*nt.NxUdpSocket = null,
    ip_slot_idx: usize = 0,
    handle: ?udp_mod.SocketHandle = null,
};

var s_tcp_slots: [8]TcpSlot = @splat(.{});
var s_udp_slots: [8]UdpSlot = @splat(.{});

fn findTcpSlot(sock_opt: ?*const nt.NxTcpSocket) ?usize {
    const sock = sock_opt orelse return null;
    if (sock.nx_tcp_socket_id != nt.NX_TCP_ID) return null;
    for (&s_tcp_slots, 0..) |*s, i| {
        if (s.in_use and s.sock_ptr == sock) return i;
    }
    return null;
}

fn findUdpSlot(sock_opt: ?*const nt.NxUdpSocket) ?usize {
    const sock = sock_opt orelse return null;
    if (sock.nx_udp_socket_id != nt.NX_UDP_ID) return null;
    for (&s_udp_slots, 0..) |*s, i| {
        if (s.in_use and s.sock_ptr == sock) return i;
    }
    return null;
}

fn mapCloseError(err: types.Error, invalid_handle_code: u32) u32 {
    return switch (err) {
        error.InvalidHandle => invalid_handle_code,
        error.NotConnected, error.InvalidState => nt.NX_NOT_CONNECTED,
        else => nt.NX_NOT_SUCCESSFUL,
    };
}

pub fn _nx_udp_socket_create(
    ip_opt: ?*nt.NxIp,
    sock_opt: ?*nt.NxUdpSocket,
    _: ?[*:0]u8,
    _: usize,
    _: usize,
    _: u32,
    _: usize,
) u32 {
    const idx = ip_compat.findIpSlot(ip_opt) orelse return nt.NX_PTR_ERROR;
    const sock = sock_opt orelse return nt.NX_PTR_ERROR;
    if (!ip_compat.s_ip_slots[idx].udp_enabled) return nt.NX_NOT_ENABLED;
    for (&s_udp_slots) |*us| {
        if (!us.in_use) {
            sock.* = .{ .nx_udp_socket_id = nt.NX_UDP_ID };
            us.* = .{ .in_use = true, .sock_ptr = sock, .ip_slot_idx = idx };
            return nt.NX_SUCCESS;
        }
    }
    return nt.NX_SIZE_ERROR;
}

pub fn _nxe_udp_socket_create(
    ip_opt: ?*nt.NxIp,
    sock_opt: ?*nt.NxUdpSocket,
    name: ?[*:0]u8,
    tos: usize,
    frag: usize,
    ttl: u32,
    qmax: usize,
    cb_size: u32,
) u32 {
    if (cb_size != @sizeOf(nt.NxUdpSocket)) return nt.NX_PTR_ERROR;
    return _nx_udp_socket_create(ip_opt, sock_opt, name, tos, frag, ttl, qmax);
}

pub fn nx_udp_socket_delete(sock_opt: ?*nt.NxUdpSocket) u32 {
    const sock = sock_opt orelse return nt.NX_PTR_ERROR;
    const ui = findUdpSlot(sock) orelse return nt.NX_PTR_ERROR;
    const us = &s_udp_slots[ui];
    var status: u32 = nt.NX_SUCCESS;
    if (us.handle) |h| {
        const slot = &ip_compat.s_ip_slots[us.ip_slot_idx];
        slot.lock();
        slot.stack.udpUnbind(h) catch |err| {
            status = mapCloseError(err, nt.NX_NOT_BOUND);
        };
        slot.unlock();
        us.handle = null;
    }
    us.* = .{};
    sock.nx_udp_socket_id = 0;
    return status;
}

pub fn _nx_tcp_socket_create(
    ip_opt: ?*nt.NxIp,
    sock_opt: ?*nt.NxTcpSocket,
    _: ?[*:0]u8,
    _: usize,
    _: usize,
    _: u32,
    _: usize,
    _: ?*const anyopaque,
    _: ?*const anyopaque,
) u32 {
    const idx = ip_compat.findIpSlot(ip_opt) orelse return nt.NX_PTR_ERROR;
    const sock = sock_opt orelse return nt.NX_PTR_ERROR;
    if (!ip_compat.s_ip_slots[idx].tcp_enabled) return nt.NX_NOT_ENABLED;
    for (&s_tcp_slots) |*ts| {
        if (!ts.in_use) {
            sock.* = .{ .nx_tcp_socket_id = nt.NX_TCP_ID };
            ts.* = .{ .in_use = true, .sock_ptr = sock, .ip_slot_idx = idx };
            return nt.NX_SUCCESS;
        }
    }
    return nt.NX_SIZE_ERROR;
}

pub fn _nxe_tcp_socket_create(
    ip_opt: ?*nt.NxIp,
    sock_opt: ?*nt.NxTcpSocket,
    name: ?[*:0]u8,
    tos: usize,
    frag: usize,
    ttl: u32,
    win: usize,
    urg: ?*const anyopaque,
    disc: ?*const anyopaque,
    cb_size: u32,
) u32 {
    if (cb_size != @sizeOf(nt.NxTcpSocket)) return nt.NX_PTR_ERROR;
    return _nx_tcp_socket_create(ip_opt, sock_opt, name, tos, frag, ttl, win, urg, disc);
}

pub fn nx_tcp_socket_delete(sock_opt: ?*nt.NxTcpSocket) u32 {
    const sock = sock_opt orelse return nt.NX_PTR_ERROR;
    const ti = findTcpSlot(sock) orelse return nt.NX_PTR_ERROR;
    const ts = &s_tcp_slots[ti];
    const slot = &ip_compat.s_ip_slots[ts.ip_slot_idx];
    var status: u32 = nt.NX_SUCCESS;
    slot.lock();
    if (ts.conn_handle) |h| {
        slot.stack.tcpAbort(h) catch |err| {
            status = mapCloseError(err, nt.NX_NOT_CONNECTED);
        };
        ts.conn_handle = null;
    }
    if (ts.listen_handle) |h| {
        slot.stack.tcpAbort(h) catch |err| {
            if (status == nt.NX_SUCCESS) status = mapCloseError(err, nt.NX_NOT_CONNECTED);
        };
        ts.listen_handle = null;
    }
    slot.unlock();
    ts.* = .{};
    sock.nx_tcp_socket_id = 0;
    return status;
}

pub fn nx_tcp_client_socket_bind(sock_opt: ?*nt.NxTcpSocket, _: u32, _: usize) u32 {
    return if (findTcpSlot(sock_opt) != null) nt.NX_SUCCESS else nt.NX_PTR_ERROR;
}
pub fn _nxe_tcp_client_socket_bind(sock_opt: ?*nt.NxTcpSocket, port: u32, wait_opt: usize) u32 {
    return nx_tcp_client_socket_bind(sock_opt, port, wait_opt);
}

pub fn nx_tcp_client_socket_connect(
    sock_opt: ?*nt.NxTcpSocket,
    server_ip: usize,
    server_port: u32,
    wait_opt: usize,
) u32 {
    const ti = findTcpSlot(sock_opt) orelse return nt.NX_PTR_ERROR;
    const ts = &s_tcp_slots[ti];
    const slot = &ip_compat.s_ip_slots[ts.ip_slot_idx];

    slot.lock();
    if (server_port > std.math.maxInt(u16)) {
        slot.unlock();
        return nt.NX_NOT_SUCCESSFUL;
    }
    const res = slot.stack.tcpConnect(.{
        .ip = types.Ipv4Addr.fromU32(@truncate(server_ip)),
        .port = @intCast(server_port),
    }, slot.now_ms);
    slot.unlock();
    const h = res catch return nt.NX_NOT_SUCCESSFUL;
    ts.conn_handle = h;
    ip_compat.flushTx(slot);

    var elapsed: usize = 0;
    while (true) {
        slot.lock();
        const st = slot.stack.tcpState(h) catch .closed;
        slot.unlock();
        if (st == .established or st == .close_wait) return nt.NX_SUCCESS;
        if (st == .closed) return nt.NX_NOT_CONNECTED;
        if (wait_opt == nt.NX_NO_WAIT) return nt.NX_NOT_SUCCESSFUL;
        if (wait_opt != nt.NX_WAIT_FOREVER and elapsed >= wait_opt) return nt.NX_NOT_SUCCESSFUL;
        _ = nt._tx_thread_sleep(ip_compat.tick_sleep_ticks);
        elapsed +|= ip_compat.tick_sleep_ticks;
    }
}
pub fn _nxe_tcp_client_socket_connect(sock_opt: ?*nt.NxTcpSocket, ip: usize, port: u32, w: usize) u32 {
    return nx_tcp_client_socket_connect(sock_opt, ip, port, w);
}

pub fn nx_tcp_server_socket_listen(
    ip_opt: ?*nt.NxIp,
    port: u32,
    sock_opt: ?*nt.NxTcpSocket,
    _: u32,
    _: ?*const anyopaque,
) u32 {
    const ti = findTcpSlot(sock_opt) orelse return nt.NX_PTR_ERROR;
    const ip_idx = ip_compat.findIpSlot(ip_opt) orelse return nt.NX_PTR_ERROR;
    const ts = &s_tcp_slots[ti];
    if (ts.ip_slot_idx != ip_idx) return nt.NX_PTR_ERROR;
    const slot = &ip_compat.s_ip_slots[ip_idx];

    if (port > std.math.maxInt(u16)) return nt.NX_NOT_SUCCESSFUL;
    slot.lock();
    const h = slot.stack.tcpListen(@intCast(port)) catch {
        slot.unlock();
        return nt.NX_NOT_SUCCESSFUL;
    };
    slot.unlock();
    ts.is_listener = true;
    ts.listen_port = @intCast(port);
    ts.listen_handle = h;
    return nt.NX_SUCCESS;
}
pub fn _nxe_tcp_server_socket_listen(ip_opt: ?*nt.NxIp, port: u32, sock_opt: ?*nt.NxTcpSocket, q: u32, cb: ?*const anyopaque) u32 {
    return nx_tcp_server_socket_listen(ip_opt, port, sock_opt, q, cb);
}

pub fn nx_tcp_server_socket_accept(sock_opt: ?*nt.NxTcpSocket, wait_opt: usize) u32 {
    const ti = findTcpSlot(sock_opt) orelse return nt.NX_PTR_ERROR;
    const ts = &s_tcp_slots[ti];
    const lh = ts.listen_handle orelse return nt.NX_NOT_BOUND;
    const slot = &ip_compat.s_ip_slots[ts.ip_slot_idx];

    var elapsed: usize = 0;
    while (true) {
        slot.lock();
        const ch = slot.stack.tcpAccept(lh) catch null;
        slot.unlock();
        if (ch) |h| {
            ts.conn_handle = h;
            return nt.NX_SUCCESS;
        }
        if (wait_opt == nt.NX_NO_WAIT) return nt.NX_NOT_CONNECTED;
        if (wait_opt != nt.NX_WAIT_FOREVER and elapsed >= wait_opt) return nt.NX_NOT_CONNECTED;
        _ = nt._tx_thread_sleep(ip_compat.tick_sleep_ticks);
        elapsed +|= ip_compat.tick_sleep_ticks;
    }
}
pub fn _nxe_tcp_server_socket_accept(sock_opt: ?*nt.NxTcpSocket, wait_opt: usize) u32 {
    return nx_tcp_server_socket_accept(sock_opt, wait_opt);
}

pub fn nx_tcp_server_socket_unaccept(sock_opt: ?*nt.NxTcpSocket) u32 {
    const ti = findTcpSlot(sock_opt) orelse return nt.NX_PTR_ERROR;
    const ts = &s_tcp_slots[ti];
    var status: u32 = nt.NX_SUCCESS;
    if (ts.conn_handle) |h| {
        const slot = &ip_compat.s_ip_slots[ts.ip_slot_idx];
        slot.lock();
        slot.stack.tcpClose(h) catch |err| {
            status = mapCloseError(err, nt.NX_NOT_CONNECTED);
        };
        slot.unlock();
        ip_compat.flushTx(slot);
        ts.conn_handle = null;
    }
    return status;
}
pub fn _nxe_tcp_server_socket_unaccept(sock_opt: ?*nt.NxTcpSocket) u32 {
    return nx_tcp_server_socket_unaccept(sock_opt);
}

pub fn nx_tcp_server_socket_relisten(_: ?*nt.NxIp, _: u32, sock_opt: ?*nt.NxTcpSocket) u32 {
    return if (findTcpSlot(sock_opt) != null) nt.NX_SUCCESS else nt.NX_PTR_ERROR;
}
pub fn _nxe_tcp_server_socket_relisten(ip_opt: ?*nt.NxIp, port: u32, sock_opt: ?*nt.NxTcpSocket) u32 {
    return nx_tcp_server_socket_relisten(ip_opt, port, sock_opt);
}

pub fn nx_tcp_socket_send(sock_opt: ?*nt.NxTcpSocket, pkt_opt: ?*nt.NxPacket, wait_opt: usize) u32 {
    const ti = findTcpSlot(sock_opt) orelse return nt.NX_PTR_ERROR;
    const pkt = pkt_opt orelse return nt.NX_PTR_ERROR;
    const ts = &s_tcp_slots[ti];
    const h = ts.conn_handle orelse return nt.NX_NOT_CONNECTED;
    const slot = &ip_compat.s_ip_slots[ts.ip_slot_idx];

    const total_len: usize = pkt.nx_packet_length;
    var chunk_buf: [256]u8 = undefined;
    var sent: usize = 0;
    var elapsed: usize = 0;

    while (sent < total_len) {
        var copied: usize = 0;
        const ext_st = pool_compat.nx_packet_data_extract_offset(
            pkt,
            sent,
            &chunk_buf,
            @min(chunk_buf.len, total_len - sent),
            &copied,
        );
        if (ext_st != nt.NX_SUCCESS) return ext_st;
        if (copied == 0) break;

        slot.lock();
        const chunk = slot.stack.tcpSend(h, chunk_buf[0..copied]) catch |err| {
            slot.unlock();
            return if (err == error.NotConnected or err == error.InvalidState) nt.NX_NOT_CONNECTED else nt.NX_WINDOW_OVERFLOW;
        };
        slot.unlock();
        if (chunk > 0) {
            sent += @min(chunk, total_len - sent);
            ip_compat.flushTx(slot);
        } else {
            if (wait_opt == nt.NX_NO_WAIT) return nt.NX_WINDOW_OVERFLOW;
            if (wait_opt != nt.NX_WAIT_FOREVER and elapsed >= wait_opt) return nt.NX_WINDOW_OVERFLOW;
            _ = nt._tx_thread_sleep(ip_compat.tick_sleep_ticks);
            elapsed +|= ip_compat.tick_sleep_ticks;
        }
    }
    _ = pool_compat.nx_packet_release(pkt);
    return nt.NX_SUCCESS;
}

pub fn _nxe_tcp_socket_send(sock_opt: ?*nt.NxTcpSocket, pkt_ptr_opt: ?*?*nt.NxPacket, wait_opt: usize) u32 {
    const pp = pkt_ptr_opt orelse return nt.NX_PTR_ERROR;
    const pkt = pp.* orelse return nt.NX_PTR_ERROR;
    const st = nx_tcp_socket_send(sock_opt, pkt, wait_opt);
    if (st == nt.NX_SUCCESS) pp.* = null;
    return st;
}

pub fn nx_tcp_socket_receive(sock_opt: ?*nt.NxTcpSocket, pkt_out_opt: ?*?*nt.NxPacket, wait_opt: usize) u32 {
    const ti = findTcpSlot(sock_opt) orelse return nt.NX_PTR_ERROR;
    const out = pkt_out_opt orelse return nt.NX_PTR_ERROR;
    out.* = null;
    const ts = &s_tcp_slots[ti];
    const h = ts.conn_handle orelse return nt.NX_NOT_CONNECTED;
    const slot = &ip_compat.s_ip_slots[ts.ip_slot_idx];
    const pool = (slot.ip_ptr orelse return nt.NX_PTR_ERROR).nx_ip_default_packet_pool orelse return nt.NX_PTR_ERROR;

    var elapsed: usize = 0;
    while (true) {
        slot.lock();
        const got = slot.stack.tcpRecv(h, slot.tx_buf[0..types.ethernet_mtu]) catch 0;
        if (got > 0) {
            var pkt_opt: ?*nt.NxPacket = null;
            if (pool_compat.nx_packet_allocate(pool, &pkt_opt, 0, nt.NX_NO_WAIT) != nt.NX_SUCCESS) {
                slot.unlock();
                return nt.NX_NO_PACKET;
            }
            const pkt = pkt_opt orelse {
                slot.unlock();
                return nt.NX_NO_PACKET;
            };
            if (pool_compat.nx_packet_data_append(pkt, &slot.tx_buf, @intCast(got), pool, nt.NX_NO_WAIT) != nt.NX_SUCCESS) {
                slot.unlock();
                _ = pool_compat.nx_packet_release(pkt);
                return nt.NX_SIZE_ERROR;
            }
            slot.unlock();
            out.* = pkt;
            return nt.NX_SUCCESS;
        }
        const st = slot.stack.tcpState(h) catch .closed;
        slot.unlock();

        if (st == .closed or st == .close_wait or st == .time_wait or st == .last_ack) return nt.NX_NOT_CONNECTED;
        if (wait_opt == nt.NX_NO_WAIT) return nt.NX_NO_PACKET;
        if (wait_opt != nt.NX_WAIT_FOREVER and elapsed >= wait_opt) return nt.NX_NO_PACKET;
        _ = nt._tx_thread_sleep(ip_compat.tick_sleep_ticks);
        elapsed +|= ip_compat.tick_sleep_ticks;
    }
}

pub fn _nxe_tcp_socket_receive(sock_opt: ?*nt.NxTcpSocket, pkt_out_opt: ?*?*nt.NxPacket, wait_opt: usize) u32 {
    return nx_tcp_socket_receive(sock_opt, pkt_out_opt, wait_opt);
}

pub fn nx_tcp_socket_disconnect(sock_opt: ?*nt.NxTcpSocket, _: usize) u32 {
    const ti = findTcpSlot(sock_opt) orelse return nt.NX_PTR_ERROR;
    const ts = &s_tcp_slots[ti];
    var status: u32 = nt.NX_SUCCESS;
    if (ts.conn_handle) |h| {
        const slot = &ip_compat.s_ip_slots[ts.ip_slot_idx];
        slot.lock();
        slot.stack.tcpClose(h) catch |err| {
            status = mapCloseError(err, nt.NX_NOT_CONNECTED);
        };
        slot.unlock();
        ip_compat.flushTx(slot);
        ts.conn_handle = null;
    }
    return status;
}
pub fn _nxe_tcp_socket_disconnect(sock_opt: ?*nt.NxTcpSocket, w: usize) u32 {
    return nx_tcp_socket_disconnect(sock_opt, w);
}

pub fn nx_tcp_socket_peer_info_get(sock_opt: ?*nt.NxTcpSocket, ip_out_opt: ?*usize, port_out_opt: ?*usize) u32 {
    const ti = findTcpSlot(sock_opt) orelse return nt.NX_PTR_ERROR;
    const ip_out = ip_out_opt orelse return nt.NX_PTR_ERROR;
    const port_out = port_out_opt orelse return nt.NX_PTR_ERROR;
    const ts = &s_tcp_slots[ti];
    const h = ts.conn_handle orelse return nt.NX_NOT_CONNECTED;
    const slot = &ip_compat.s_ip_slots[ts.ip_slot_idx];
    slot.lock();
    defer slot.unlock();
    const remote = slot.stack.tcp_mgr.remoteEndpoint(h) catch return nt.NX_NOT_CONNECTED;
    ip_out.* = @intCast(remote.ip.toU32());
    port_out.* = @intCast(remote.port);
    return nt.NX_SUCCESS;
}
pub fn _nxe_tcp_socket_peer_info_get(sock_opt: ?*nt.NxTcpSocket, ip_out: ?*usize, port_out: ?*usize) u32 {
    return nx_tcp_socket_peer_info_get(sock_opt, ip_out, port_out);
}

test {
    std.testing.refAllDecls(net_sock_host_tests);
}

const net_sock_host_tests = struct {
    const testing = std.testing;
    const net_ip = nt.net_ip;
    const net_sock = nt.net_sock;

    fn setupIpSlot(ip: *nt.NxIp) *net_ip.IpSlot {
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

    test "nx_tcp_socket_disconnect, unaccept, and delete propagate stale handle errors" {
        var ip: nt.NxIp = .{};
        const slot = setupIpSlot(&ip);
        defer slot.in_use = false;

        var sock: nt.NxTcpSocket = .{};
        try testing.expectEqual(nt.NX_SUCCESS, net_sock._nx_tcp_socket_create(&ip, &sock, null, 0, 0, 64, 1024, null, null));

        // Start a non-blocking TCP connect so conn_handle is populated, then abort it directly in the stack.
        try testing.expectEqual(
            nt.NX_NOT_SUCCESSFUL,
            net_sock.nx_tcp_client_socket_connect(&sock, 0xC000_0201, 8080, nt.NX_NO_WAIT),
        );
        try slot.stack.tcpAbort(.{ .index = 0, .generation = 1 });
        try testing.expectEqual(nt.NX_NOT_CONNECTED, net_sock.nx_tcp_socket_disconnect(&sock, nt.NX_NO_WAIT));

        // Re-connect and stale-abort for unaccept path.
        try testing.expectEqual(
            nt.NX_NOT_SUCCESSFUL,
            net_sock.nx_tcp_client_socket_connect(&sock, 0xC000_0201, 8081, nt.NX_NO_WAIT),
        );
        try slot.stack.tcpAbort(.{ .index = 0, .generation = 2 });
        try testing.expectEqual(nt.NX_NOT_CONNECTED, net_sock.nx_tcp_server_socket_unaccept(&sock));

        // Re-connect and stale-abort for delete path; slot must still be cleared.
        try testing.expectEqual(
            nt.NX_NOT_SUCCESSFUL,
            net_sock.nx_tcp_client_socket_connect(&sock, 0xC000_0201, 8082, nt.NX_NO_WAIT),
        );
        try slot.stack.tcpAbort(.{ .index = 0, .generation = 3 });
        try testing.expectEqual(nt.NX_NOT_CONNECTED, net_sock.nx_tcp_socket_delete(&sock));
        try testing.expectEqual(@as(usize, 0), sock.nx_tcp_socket_id);
    }

    test "nx_udp_socket_delete succeeds on unbound socket and clears socket id" {
        var ip: nt.NxIp = .{};
        const slot = setupIpSlot(&ip);
        defer slot.in_use = false;

        var sock: nt.NxUdpSocket = .{};
        try testing.expectEqual(nt.NX_SUCCESS, net_sock._nx_udp_socket_create(&ip, &sock, null, 0, 0, 64, 4));
        try testing.expectEqual(nt.NX_SUCCESS, net_sock.nx_udp_socket_delete(&sock));
        try testing.expectEqual(@as(usize, 0), sock.nx_udp_socket_id);
    }
};
