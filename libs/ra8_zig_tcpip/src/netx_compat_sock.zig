//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NetX Duo C-ABI UDP/TCP socket compatibility layer backed by `ra8_zig_tcpip`.

const tcpip = @import("ra8_zig_tcpip");
const nt = @import("netx_compat_types.zig");
const pool_compat = @import("netx_compat_pool.zig");
const ip_compat = @import("netx_compat_ip.zig");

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

pub export fn _nx_udp_socket_create(
    ip_opt: ?*nt.NxIp,
    sock_opt: ?*nt.NxUdpSocket,
    _: ?[*:0]u8,
    _: c_ulong,
    _: c_ulong,
    _: c_uint,
    _: c_ulong,
) callconv(.c) c_uint {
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

pub export fn _nxe_udp_socket_create(
    ip_opt: ?*nt.NxIp,
    sock_opt: ?*nt.NxUdpSocket,
    name: ?[*:0]u8,
    tos: c_ulong,
    frag: c_ulong,
    ttl: c_uint,
    qmax: c_ulong,
    cb_size: c_uint,
) callconv(.c) c_uint {
    if (cb_size != @sizeOf(nt.NxUdpSocket)) return nt.NX_PTR_ERROR;
    return _nx_udp_socket_create(ip_opt, sock_opt, name, tos, frag, ttl, qmax);
}

pub export fn nx_udp_socket_delete(sock_opt: ?*nt.NxUdpSocket) callconv(.c) c_uint {
    const ui = findUdpSlot(sock_opt) orelse return nt.NX_PTR_ERROR;
    const us = &s_udp_slots[ui];
    if (us.handle) |h| {
        const slot = &ip_compat.s_ip_slots[us.ip_slot_idx];
        slot.lock();
        slot.stack.udpUnbind(h) catch {};
        slot.unlock();
    }
    us.in_use = false;
    sock_opt.?.nx_udp_socket_id = 0;
    return nt.NX_SUCCESS;
}

pub export fn _nx_tcp_socket_create(
    ip_opt: ?*nt.NxIp,
    sock_opt: ?*nt.NxTcpSocket,
    _: ?[*:0]u8,
    _: c_ulong,
    _: c_ulong,
    _: c_uint,
    _: c_ulong,
    _: ?*const anyopaque,
    _: ?*const anyopaque,
) callconv(.c) c_uint {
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

pub export fn _nxe_tcp_socket_create(
    ip_opt: ?*nt.NxIp,
    sock_opt: ?*nt.NxTcpSocket,
    name: ?[*:0]u8,
    tos: c_ulong,
    frag: c_ulong,
    ttl: c_uint,
    win: c_ulong,
    urg: ?*const anyopaque,
    disc: ?*const anyopaque,
    cb_size: c_uint,
) callconv(.c) c_uint {
    if (cb_size != @sizeOf(nt.NxTcpSocket)) return nt.NX_PTR_ERROR;
    return _nx_tcp_socket_create(ip_opt, sock_opt, name, tos, frag, ttl, win, urg, disc);
}

pub export fn nx_tcp_socket_delete(sock_opt: ?*nt.NxTcpSocket) callconv(.c) c_uint {
    const ti = findTcpSlot(sock_opt) orelse return nt.NX_PTR_ERROR;
    const ts = &s_tcp_slots[ti];
    const slot = &ip_compat.s_ip_slots[ts.ip_slot_idx];
    slot.lock();
    if (ts.conn_handle) |h| slot.stack.tcpAbort(h) catch {};
    if (ts.listen_handle) |h| slot.stack.tcpAbort(h) catch {};
    slot.unlock();
    ts.in_use = false;
    sock_opt.?.nx_tcp_socket_id = 0;
    return nt.NX_SUCCESS;
}

pub export fn nx_tcp_client_socket_bind(sock_opt: ?*nt.NxTcpSocket, _: c_uint, _: c_ulong) callconv(.c) c_uint {
    return if (findTcpSlot(sock_opt) != null) nt.NX_SUCCESS else nt.NX_PTR_ERROR;
}
pub export fn _nxe_tcp_client_socket_bind(sock_opt: ?*nt.NxTcpSocket, port: c_uint, wait_opt: c_ulong) callconv(.c) c_uint {
    return nx_tcp_client_socket_bind(sock_opt, port, wait_opt);
}

pub export fn nx_tcp_client_socket_connect(
    sock_opt: ?*nt.NxTcpSocket,
    server_ip: c_ulong,
    server_port: c_uint,
    wait_opt: c_ulong,
) callconv(.c) c_uint {
    const ti = findTcpSlot(sock_opt) orelse return nt.NX_PTR_ERROR;
    const ts = &s_tcp_slots[ti];
    const slot = &ip_compat.s_ip_slots[ts.ip_slot_idx];

    slot.lock();
    const res = slot.stack.tcpConnect(.{
        .ip = types.Ipv4Addr.fromU32(@truncate(server_ip)),
        .port = @intCast(server_port),
    }, slot.now_ms);
    slot.unlock();
    const h = res catch return nt.NX_NOT_SUCCESSFUL;
    ts.conn_handle = h;
    ip_compat.flushTx(slot);

    var elapsed: c_ulong = 0;
    while (true) {
        slot.lock();
        const st = slot.stack.tcpState(h) catch .closed;
        slot.unlock();
        if (st == .established or st == .close_wait) return nt.NX_SUCCESS;
        if (st == .closed) return nt.NX_NOT_CONNECTED;
        if (wait_opt == nt.NX_NO_WAIT) return nt.NX_NOT_SUCCESSFUL;
        if (wait_opt != nt.NX_WAIT_FOREVER and elapsed >= wait_opt) return nt.NX_NOT_SUCCESSFUL;
        _ = ip_compat._tx_thread_sleep(ip_compat.k_tick_sleep_ticks);
        elapsed +|= ip_compat.k_tick_sleep_ticks;
    }
}
pub export fn _nxe_tcp_client_socket_connect(sock_opt: ?*nt.NxTcpSocket, ip: c_ulong, port: c_uint, w: c_ulong) callconv(.c) c_uint {
    return nx_tcp_client_socket_connect(sock_opt, ip, port, w);
}

pub export fn nx_tcp_server_socket_listen(
    ip_opt: ?*nt.NxIp,
    port: c_uint,
    sock_opt: ?*nt.NxTcpSocket,
    _: c_uint,
    _: ?*const anyopaque,
) callconv(.c) c_uint {
    const ti = findTcpSlot(sock_opt) orelse return nt.NX_PTR_ERROR;
    const ip_idx = ip_compat.findIpSlot(ip_opt) orelse return nt.NX_PTR_ERROR;
    const ts = &s_tcp_slots[ti];
    if (ts.ip_slot_idx != ip_idx) return nt.NX_PTR_ERROR;
    const slot = &ip_compat.s_ip_slots[ip_idx];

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
pub export fn _nxe_tcp_server_socket_listen(ip_opt: ?*nt.NxIp, port: c_uint, sock_opt: ?*nt.NxTcpSocket, q: c_uint, cb: ?*const anyopaque) callconv(.c) c_uint {
    return nx_tcp_server_socket_listen(ip_opt, port, sock_opt, q, cb);
}

pub export fn nx_tcp_server_socket_accept(sock_opt: ?*nt.NxTcpSocket, wait_opt: c_ulong) callconv(.c) c_uint {
    const ti = findTcpSlot(sock_opt) orelse return nt.NX_PTR_ERROR;
    const ts = &s_tcp_slots[ti];
    const lh = ts.listen_handle orelse return nt.NX_NOT_BOUND;
    const slot = &ip_compat.s_ip_slots[ts.ip_slot_idx];

    var elapsed: c_ulong = 0;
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
        _ = ip_compat._tx_thread_sleep(ip_compat.k_tick_sleep_ticks);
        elapsed +|= ip_compat.k_tick_sleep_ticks;
    }
}
pub export fn _nxe_tcp_server_socket_accept(sock_opt: ?*nt.NxTcpSocket, wait_opt: c_ulong) callconv(.c) c_uint {
    return nx_tcp_server_socket_accept(sock_opt, wait_opt);
}

pub export fn nx_tcp_server_socket_unaccept(sock_opt: ?*nt.NxTcpSocket) callconv(.c) c_uint {
    const ti = findTcpSlot(sock_opt) orelse return nt.NX_PTR_ERROR;
    const ts = &s_tcp_slots[ti];
    if (ts.conn_handle) |h| {
        const slot = &ip_compat.s_ip_slots[ts.ip_slot_idx];
        slot.lock();
        slot.stack.tcpClose(h) catch {};
        slot.unlock();
        ip_compat.flushTx(slot);
        ts.conn_handle = null;
    }
    return nt.NX_SUCCESS;
}
pub export fn _nxe_tcp_server_socket_unaccept(sock_opt: ?*nt.NxTcpSocket) callconv(.c) c_uint {
    return nx_tcp_server_socket_unaccept(sock_opt);
}

pub export fn nx_tcp_server_socket_relisten(_: ?*nt.NxIp, _: c_uint, sock_opt: ?*nt.NxTcpSocket) callconv(.c) c_uint {
    return if (findTcpSlot(sock_opt) != null) nt.NX_SUCCESS else nt.NX_PTR_ERROR;
}
pub export fn _nxe_tcp_server_socket_relisten(ip_opt: ?*nt.NxIp, port: c_uint, sock_opt: ?*nt.NxTcpSocket) callconv(.c) c_uint {
    return nx_tcp_server_socket_relisten(ip_opt, port, sock_opt);
}

pub export fn nx_tcp_socket_send(sock_opt: ?*nt.NxTcpSocket, pkt_opt: ?*nt.NxPacket, wait_opt: c_ulong) callconv(.c) c_uint {
    const ti = findTcpSlot(sock_opt) orelse return nt.NX_PTR_ERROR;
    const pkt = pkt_opt orelse return nt.NX_PTR_ERROR;
    const ts = &s_tcp_slots[ti];
    const h = ts.conn_handle orelse return nt.NX_NOT_CONNECTED;
    const slot = &ip_compat.s_ip_slots[ts.ip_slot_idx];

    var buf: [types.ethernet_mtu]u8 = undefined;
    var copied: c_ulong = 0;
    _ = pool_compat.nx_packet_data_retrieve(pkt, &buf, &copied);
    const data = buf[0..@intCast(copied)];
    var sent: usize = 0;
    var elapsed: c_ulong = 0;

    while (sent < data.len) {
        slot.lock();
        const chunk = slot.stack.tcpSend(h, data[sent..]) catch |err| {
            slot.unlock();
            return if (err == error.NotConnected or err == error.InvalidState) nt.NX_NOT_CONNECTED else nt.NX_WINDOW_OVERFLOW;
        };
        slot.unlock();
        if (chunk > 0) {
            sent += chunk;
            ip_compat.flushTx(slot);
        } else {
            if (wait_opt == nt.NX_NO_WAIT) return nt.NX_WINDOW_OVERFLOW;
            if (wait_opt != nt.NX_WAIT_FOREVER and elapsed >= wait_opt) return nt.NX_WINDOW_OVERFLOW;
            _ = ip_compat._tx_thread_sleep(ip_compat.k_tick_sleep_ticks);
            elapsed +|= ip_compat.k_tick_sleep_ticks;
        }
    }
    _ = pool_compat.nx_packet_release(pkt);
    return nt.NX_SUCCESS;
}

pub export fn _nxe_tcp_socket_send(sock_opt: ?*nt.NxTcpSocket, pkt_ptr_opt: ?*?*nt.NxPacket, wait_opt: c_ulong) callconv(.c) c_uint {
    const pp = pkt_ptr_opt orelse return nt.NX_PTR_ERROR;
    const pkt = pp.* orelse return nt.NX_PTR_ERROR;
    const st = nx_tcp_socket_send(sock_opt, pkt, wait_opt);
    if (st == nt.NX_SUCCESS) pp.* = null;
    return st;
}

pub export fn nx_tcp_socket_receive(sock_opt: ?*nt.NxTcpSocket, pkt_out_opt: ?*?*nt.NxPacket, wait_opt: c_ulong) callconv(.c) c_uint {
    const ti = findTcpSlot(sock_opt) orelse return nt.NX_PTR_ERROR;
    const out = pkt_out_opt orelse return nt.NX_PTR_ERROR;
    out.* = null;
    const ts = &s_tcp_slots[ti];
    const h = ts.conn_handle orelse return nt.NX_NOT_CONNECTED;
    const slot = &ip_compat.s_ip_slots[ts.ip_slot_idx];
    const pool = (slot.ip_ptr orelse return nt.NX_PTR_ERROR).nx_ip_default_packet_pool orelse return nt.NX_PTR_ERROR;

    var rx_buf: [types.ethernet_mtu]u8 = undefined;
    var elapsed: c_ulong = 0;
    while (true) {
        slot.lock();
        const got = slot.stack.tcpRecv(h, &rx_buf) catch 0;
        const st = slot.stack.tcpState(h) catch .closed;
        slot.unlock();

        if (got > 0) {
            var pkt_opt: ?*nt.NxPacket = null;
            if (pool_compat.nx_packet_allocate(pool, &pkt_opt, 0, nt.NX_NO_WAIT) != nt.NX_SUCCESS) return nt.NX_NO_PACKET;
            const pkt = pkt_opt orelse return nt.NX_NO_PACKET;
            if (pool_compat.nx_packet_data_append(pkt, &rx_buf, @intCast(got), pool, nt.NX_NO_WAIT) != nt.NX_SUCCESS) {
                _ = pool_compat.nx_packet_release(pkt);
                return nt.NX_SIZE_ERROR;
            }
            out.* = pkt;
            return nt.NX_SUCCESS;
        }
        if (st == .closed or st == .close_wait or st == .time_wait or st == .last_ack) return nt.NX_NOT_CONNECTED;
        if (wait_opt == nt.NX_NO_WAIT) return nt.NX_NO_PACKET;
        if (wait_opt != nt.NX_WAIT_FOREVER and elapsed >= wait_opt) return nt.NX_NO_PACKET;
        _ = ip_compat._tx_thread_sleep(ip_compat.k_tick_sleep_ticks);
        elapsed +|= ip_compat.k_tick_sleep_ticks;
    }
}

pub export fn _nxe_tcp_socket_receive(sock_opt: ?*nt.NxTcpSocket, pkt_out_opt: ?*?*nt.NxPacket, wait_opt: c_ulong) callconv(.c) c_uint {
    return nx_tcp_socket_receive(sock_opt, pkt_out_opt, wait_opt);
}

pub export fn nx_tcp_socket_disconnect(sock_opt: ?*nt.NxTcpSocket, _: c_ulong) callconv(.c) c_uint {
    const ti = findTcpSlot(sock_opt) orelse return nt.NX_PTR_ERROR;
    const ts = &s_tcp_slots[ti];
    if (ts.conn_handle) |h| {
        const slot = &ip_compat.s_ip_slots[ts.ip_slot_idx];
        slot.lock();
        slot.stack.tcpClose(h) catch {};
        slot.unlock();
        ip_compat.flushTx(slot);
        ts.conn_handle = null;
    }
    return nt.NX_SUCCESS;
}
pub export fn _nxe_tcp_socket_disconnect(sock_opt: ?*nt.NxTcpSocket, w: c_ulong) callconv(.c) c_uint {
    return nx_tcp_socket_disconnect(sock_opt, w);
}

pub export fn nx_tcp_socket_peer_info_get(sock_opt: ?*nt.NxTcpSocket, ip_out_opt: ?*c_ulong, port_out_opt: ?*c_ulong) callconv(.c) c_uint {
    const ti = findTcpSlot(sock_opt) orelse return nt.NX_PTR_ERROR;
    const ip_out = ip_out_opt orelse return nt.NX_PTR_ERROR;
    const port_out = port_out_opt orelse return nt.NX_PTR_ERROR;
    const ts = &s_tcp_slots[ti];
    const h = ts.conn_handle orelse return nt.NX_NOT_CONNECTED;
    const slot = &ip_compat.s_ip_slots[ts.ip_slot_idx];
    slot.lock();
    defer slot.unlock();
    const tcb = slot.stack.tcp_mgr.tcbs[h.index];
    ip_out.* = @intCast(tcb.remote.ip.toU32());
    port_out.* = @intCast(tcb.remote.port);
    return nt.NX_SUCCESS;
}
pub export fn _nxe_tcp_socket_peer_info_get(sock_opt: ?*nt.NxTcpSocket, ip_out: ?*c_ulong, port_out: ?*c_ulong) callconv(.c) c_uint {
    return nx_tcp_socket_peer_info_get(sock_opt, ip_out, port_out);
}
