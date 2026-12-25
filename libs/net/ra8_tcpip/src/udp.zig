//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RFC 768 UDP datagram codec and static zero-heap UDP socket table with
//! bounded per-socket RX datagram queues.

const std = @import("std");
const types = @import("types.zig");
const checksum = @import("checksum.zig");

pub const Header = struct {
    src_port: u16,
    dst_port: u16,
    length: u16,
    checksum: u16,
};

pub const Datagram = struct {
    header: Header,
    payload: []const u8,
};

/// Parse a UDP segment and verify length + optional IPv4 pseudo-header checksum.
/// Per RFC 768, a zero checksum in IPv4 indicates checksums were not computed.
pub fn parse(src_ip: types.Ipv4Addr, dst_ip: types.Ipv4Addr, buf: []const u8) types.Error!Datagram {
    if (buf.len < types.udp_header_len) return error.MalformedPacket;
    const src_port = std.mem.readInt(u16, buf[0..2], .big);
    const dst_port = std.mem.readInt(u16, buf[2..4], .big);
    const udp_len = std.mem.readInt(u16, buf[4..6], .big);
    const csum = std.mem.readInt(u16, buf[6..8], .big);

    if (udp_len < types.udp_header_len or udp_len > buf.len) {
        return error.MalformedPacket;
    }

    const segment = buf[0..udp_len];
    if (csum != 0) {
        if (checksum.pseudoHeaderChecksum(src_ip, dst_ip, 17, segment) != 0) {
            return error.BadChecksum;
        }
    }

    return .{
        .header = .{
            .src_port = src_port,
            .dst_port = dst_port,
            .length = udp_len,
            .checksum = csum,
        },
        .payload = segment[types.udp_header_len..],
    };
}

/// Encode a UDP datagram (header + payload) with RFC 768 pseudo-header checksum.
pub fn encode(
    out: []u8,
    src_ip: types.Ipv4Addr,
    dst_ip: types.Ipv4Addr,
    src_port: u16,
    dst_port: u16,
    payload: []const u8,
) types.Error!usize {
    const total = types.udp_header_len + payload.len;
    if (total > types.ethernet_mtu - types.ipv4_header_min_len) return error.MessageTooLarge;
    if (out.len < total) return error.BufferTooSmall;

    std.mem.writeInt(u16, out[0..2], src_port, .big);
    std.mem.writeInt(u16, out[2..4], dst_port, .big);
    std.mem.writeInt(u16, out[4..6], @intCast(total), .big);
    out[6] = 0;
    out[7] = 0;
    @memcpy(out[types.udp_header_len..total], payload);

    const csum = checksum.udpChecksum(src_ip, dst_ip, out[0..total]);
    std.mem.writeInt(u16, out[6..8], csum, .big);
    return total;
}

/// Handle to a bound UDP socket.
pub const SocketHandle = struct {
    index: u8,
    generation: u16,
};

pub const RecvResult = struct {
    src: types.Endpoint,
    len: usize,
};

/// Bounded static UDP socket table with per-socket RX ring buffers.
pub const SocketTable = struct {
    pub const max_sockets: usize = 8;
    pub const rx_queue_depth: usize = 4;
    pub const max_datagram_payload: usize = 1472; // 1500 - 20 (IP) - 8 (UDP)
    pub const ephemeral_start: u16 = 49152;
    pub const ephemeral_end: u16 = 65535;

    const QueuedDatagram = struct {
        src: types.Endpoint = .{ .ip = types.Ipv4Addr.unspecified, .port = 0 },
        len: u16 = 0,
        data: [max_datagram_payload]u8 = @splat(0),
    };

    const Socket = struct {
        in_use: bool = false,
        generation: u16 = 1,
        local_port: u16 = 0,
        rx_head: usize = 0,
        rx_tail: usize = 0,
        rx_count: usize = 0,
        rx_dropped: u32 = 0,
        rx_queue: [rx_queue_depth]QueuedDatagram = @splat(.{}),
    };

    sockets: [max_sockets]Socket = @splat(.{}),
    next_ephemeral: u16 = ephemeral_start,

    pub fn init() SocketTable {
        return .{};
    }

    pub fn bind(self: *SocketTable, port: u16) types.Error!SocketHandle {
        if (port == 0) return self.bindEphemeral();
        if (self.isPortInUse(port)) return error.PortInUse;

        for (&self.sockets, 0..) |*sock, i| {
            if (!sock.in_use) {
                sock.in_use = true;
                sock.local_port = port;
                sock.rx_head = 0;
                sock.rx_tail = 0;
                sock.rx_count = 0;
                sock.rx_dropped = 0;
                return .{
                    .index = @intCast(i),
                    .generation = sock.generation,
                };
            }
        }
        return error.SocketLimitReached;
    }

    pub fn bindEphemeral(self: *SocketTable) types.Error!SocketHandle {
        var attempts: usize = 0;
        const span: usize = @as(usize, ephemeral_end - ephemeral_start) + 1;
        while (attempts < span) : (attempts += 1) {
            const candidate = self.next_ephemeral;
            self.next_ephemeral = if (candidate == ephemeral_end) ephemeral_start else candidate + 1;
            if (!self.isPortInUse(candidate)) {
                return self.bind(candidate);
            }
        }
        return error.PortInUse;
    }

    pub fn unbind(self: *SocketTable, handle: SocketHandle) types.Error!void {
        const sock = try self.getSocketMut(handle);
        sock.in_use = false;
        sock.local_port = 0;
        sock.rx_head = 0;
        sock.rx_tail = 0;
        sock.rx_count = 0;
        const next_gen = sock.generation +% 1;
        sock.generation = if (next_gen == 0) 1 else next_gen;
    }

    pub fn localPort(self: *const SocketTable, handle: SocketHandle) types.Error!u16 {
        const sock = try self.getSocketConst(handle);
        return sock.local_port;
    }

    /// Deliver an inbound UDP datagram to the matching bound socket.
    /// Returns `true` if a socket accepted it, `false` if no socket is bound.
    pub fn deliver(self: *SocketTable, src_ip: types.Ipv4Addr, dgram: Datagram) bool {
        if (dgram.payload.len > max_datagram_payload) return false;
        for (&self.sockets) |*sock| {
            if (sock.in_use and sock.local_port == dgram.header.dst_port) {
                if (sock.rx_count >= rx_queue_depth) {
                    sock.rx_dropped +|= 1;
                    return true;
                }
                const slot = &sock.rx_queue[sock.rx_tail];
                slot.src = .{ .ip = src_ip, .port = dgram.header.src_port };
                slot.len = @intCast(dgram.payload.len);
                @memcpy(slot.data[0..dgram.payload.len], dgram.payload);
                sock.rx_tail = (sock.rx_tail + 1) % rx_queue_depth;
                sock.rx_count += 1;
                return true;
            }
        }
        return false;
    }

    /// Pop the oldest received datagram for `handle`. Returns `null` if empty.
    pub fn recvFrom(self: *SocketTable, handle: SocketHandle, out_buf: []u8) types.Error!?RecvResult {
        const sock = try self.getSocketMut(handle);
        if (sock.rx_count == 0) return null;
        const slot = &sock.rx_queue[sock.rx_head];
        if (out_buf.len < slot.len) return error.BufferTooSmall;
        @memcpy(out_buf[0..slot.len], slot.data[0..slot.len]);
        const result: RecvResult = .{
            .src = slot.src,
            .len = slot.len,
        };
        sock.rx_head = (sock.rx_head + 1) % rx_queue_depth;
        sock.rx_count -= 1;
        return result;
    }

    pub fn pendingCount(self: *const SocketTable, handle: SocketHandle) types.Error!usize {
        const sock = try self.getSocketConst(handle);
        return sock.rx_count;
    }

    fn isPortInUse(self: *const SocketTable, port: u16) bool {
        for (&self.sockets) |*sock| {
            if (sock.in_use and sock.local_port == port) return true;
        }
        return false;
    }

    fn getSocketConst(self: *const SocketTable, handle: SocketHandle) types.Error!*const Socket {
        if (handle.index >= max_sockets) return error.InvalidHandle;
        const sock = &self.sockets[handle.index];
        if (!sock.in_use or sock.generation != handle.generation) return error.InvalidHandle;
        return sock;
    }

    fn getSocketMut(self: *SocketTable, handle: SocketHandle) types.Error!*Socket {
        if (handle.index >= max_sockets) return error.InvalidHandle;
        const sock = &self.sockets[handle.index];
        if (!sock.in_use or sock.generation != handle.generation) return error.InvalidHandle;
        return sock;
    }
};
