//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unified static UDP RX datagram pool shared between IPv4-only (`udpBind`)
//! and dual-stack (`dualUdpBind`) sockets inside `Stack`. Eliminates the
//! duplicate ~46.5 KiB RX payload buffer array while preserving exact
//! per-socket queue bounds and public IPv4 / dual-stack handle semantics.

const std = @import("std");
const types = @import("types.zig");
const udp = @import("udp.zig");
const ipv6 = @import("ipv6.zig");

pub const SharedUdpStore = struct {
    pub const max_sockets: usize = udp.SocketTable.max_sockets;
    pub const rx_queue_depth: usize = udp.SocketTable.rx_queue_depth;
    pub const max_payload: usize = udp.SocketTable.max_datagram_payload;
    pub const pool_capacity: usize = max_sockets * rx_queue_depth;

    const PoolSlot = struct {
        in_use: bool = false,
        is_v6: bool = false,
        ip_bytes: [16]u8 = @splat(0),
        src_port: u16 = 0,
        len: u16 = 0,
        data: [max_payload]u8 = @splat(0),
    };

    const V4Socket = struct {
        in_use: bool = false,
        generation: u16 = 1,
        local_port: u16 = 0,
        rx_head: u8 = 0,
        rx_count: u8 = 0,
        rx_dropped: u32 = 0,
        rx_slots: [rx_queue_depth]u8 = @splat(0),
    };

    const DualSocket = struct {
        in_use: bool = false,
        generation: u16 = 1,
        local_port: u16 = 0,
        v6_only: bool = false,
        rx_head: u8 = 0,
        rx_count: u8 = 0,
        rx_slots: [rx_queue_depth]u8 = @splat(0),
    };

    v4_sockets: [max_sockets]V4Socket = @splat(.{}),
    dual_sockets: [max_sockets]DualSocket = @splat(.{}),
    next_ephemeral: u16 = udp.SocketTable.ephemeral_start,
    dropped_dual_rx: u64 = 0,
    rx_pool: [pool_capacity]PoolSlot = @splat(.{}),

    /// Initialize non-zero defaults after zeroing storage in place.
    pub fn initInPlace(self: *SharedUdpStore) void {
        for (&self.v4_sockets) |*s| s.generation = 1;
        for (&self.dual_sockets) |*s| s.generation = 1;
        self.next_ephemeral = udp.SocketTable.ephemeral_start;
    }

    // ---- IPv4 UDP API ----

    pub fn bindV4(self: *SharedUdpStore, port: u16) types.Error!udp.SocketHandle {
        if (port == 0) return self.bindV4Ephemeral();
        if (self.isV4PortInUse(port)) return error.PortInUse;

        for (&self.v4_sockets, 0..) |*sock, i| {
            if (!sock.in_use) {
                sock.in_use = true;
                sock.local_port = port;
                sock.rx_head = 0;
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

    fn bindV4Ephemeral(self: *SharedUdpStore) types.Error!udp.SocketHandle {
        var attempts: usize = 0;
        const span: usize = @as(usize, udp.SocketTable.ephemeral_end - udp.SocketTable.ephemeral_start) + 1;
        while (attempts < span) : (attempts += 1) {
            const candidate = self.next_ephemeral;
            self.next_ephemeral = if (candidate == udp.SocketTable.ephemeral_end)
                udp.SocketTable.ephemeral_start
            else
                candidate + 1;
            if (!self.isV4PortInUse(candidate)) {
                return self.bindV4(candidate);
            }
        }
        return error.PortInUse;
    }

    pub fn unbindV4(self: *SharedUdpStore, handle: udp.SocketHandle) types.Error!void {
        const sock = try self.getV4Mut(handle);
        self.releaseQueued(&sock.rx_slots, sock.rx_head, sock.rx_count);
        sock.in_use = false;
        sock.local_port = 0;
        sock.rx_head = 0;
        sock.rx_count = 0;
        const next_gen = sock.generation +% 1;
        sock.generation = if (next_gen == 0) 1 else next_gen;
    }

    pub fn localPortV4(self: *const SharedUdpStore, handle: udp.SocketHandle) types.Error!u16 {
        const sock = try self.getV4Const(handle);
        return sock.local_port;
    }

    pub fn deliverV4(self: *SharedUdpStore, src_ip: types.Ipv4Addr, dgram: udp.Datagram) bool {
        if (dgram.payload.len > max_payload) return false;
        for (&self.v4_sockets) |*sock| {
            if (sock.in_use and sock.local_port == dgram.header.dst_port) {
                if (sock.rx_count >= rx_queue_depth) {
                    sock.rx_dropped +|= 1;
                    return true;
                }
                const slot_idx = self.allocSlot() orelse {
                    sock.rx_dropped +|= 1;
                    return true;
                };
                const slot = &self.rx_pool[slot_idx];
                slot.is_v6 = false;
                @memcpy(slot.ip_bytes[0..4], &src_ip.octets);
                slot.src_port = dgram.header.src_port;
                slot.len = @intCast(dgram.payload.len);
                @memcpy(slot.data[0..dgram.payload.len], dgram.payload);
                const tail = (@as(usize, sock.rx_head) + @as(usize, sock.rx_count)) % rx_queue_depth;
                sock.rx_slots[tail] = slot_idx;
                sock.rx_count += 1;
                return true;
            }
        }
        return false;
    }

    pub fn recvFromV4(self: *SharedUdpStore, handle: udp.SocketHandle, out_buf: []u8) types.Error!?udp.RecvResult {
        const sock = try self.getV4Mut(handle);
        if (sock.rx_count == 0) return null;
        const slot_idx = sock.rx_slots[sock.rx_head];
        const slot = &self.rx_pool[slot_idx];
        const n: usize = slot.len;
        if (out_buf.len < n) return error.BufferTooSmall;
        @memcpy(out_buf[0..n], slot.data[0..n]);
        const result: udp.RecvResult = .{
            .src = .{
                .ip = .{ .octets = slot.ip_bytes[0..4].* },
                .port = slot.src_port,
            },
            .len = n,
        };
        slot.in_use = false;
        sock.rx_head = @intCast((@as(usize, sock.rx_head) + 1) % rx_queue_depth);
        sock.rx_count -= 1;
        return result;
    }

    // ---- Dual-stack (IPv4 + IPv6) UDP API ----

    pub fn bindDual(self: *SharedUdpStore, port: u16, v6_only: bool) types.Error!ipv6.DualUdpTable.Handle {
        if (port == 0) return error.InvalidAddress;
        for (&self.dual_sockets) |*s| {
            if (s.in_use and s.local_port == port) return error.PortInUse;
        }
        for (&self.dual_sockets, 0..) |*s, idx| {
            if (!s.in_use) {
                s.in_use = true;
                s.local_port = port;
                s.v6_only = v6_only;
                s.rx_head = 0;
                s.rx_count = 0;
                return .{ .index = @intCast(idx), .generation = s.generation };
            }
        }
        return error.SocketLimitReached;
    }

    pub fn closeDual(self: *SharedUdpStore, h: ipv6.DualUdpTable.Handle) types.Error!void {
        const s = try self.getDualMut(h);
        self.releaseQueued(&s.rx_slots, s.rx_head, s.rx_count);
        s.in_use = false;
        s.rx_head = 0;
        s.rx_count = 0;
        const next_gen = s.generation +% 1;
        s.generation = if (next_gen == 0) 1 else next_gen;
    }

    pub fn deliverDual(self: *SharedUdpStore, dst_port: u16, src: ipv6.DualEndpoint, payload: []const u8) bool {
        if (payload.len > ipv6.DualUdpTable.max_payload) return false;
        for (&self.dual_sockets) |*s| {
            if (!s.in_use or s.local_port != dst_port) continue;
            if (s.v6_only and !src.ip.isV6()) return false;
            if (s.rx_count >= rx_queue_depth) {
                self.dropped_dual_rx +|= 1;
                return false;
            }
            const slot_idx = self.allocSlot() orelse {
                self.dropped_dual_rx +|= 1;
                return false;
            };
            const slot = &self.rx_pool[slot_idx];
            switch (src.ip) {
                .v4 => |ip4| {
                    slot.is_v6 = false;
                    @memcpy(slot.ip_bytes[0..4], &ip4.octets);
                },
                .v6 => |ip6| {
                    slot.is_v6 = true;
                    slot.ip_bytes = ip6.bytes;
                },
            }
            slot.src_port = src.port;
            slot.len = @intCast(payload.len);
            @memcpy(slot.data[0..payload.len], payload);
            const tail = (@as(usize, s.rx_head) + @as(usize, s.rx_count)) % rx_queue_depth;
            s.rx_slots[tail] = slot_idx;
            s.rx_count += 1;
            return true;
        }
        return false;
    }

    pub fn recvFromDual(
        self: *SharedUdpStore,
        h: ipv6.DualUdpTable.Handle,
        out: []u8,
    ) types.Error!?ipv6.DualUdpTable.RxDatagram {
        const s = try self.getDualMut(h);
        if (s.rx_count == 0) return null;
        const slot_idx = s.rx_slots[s.rx_head];
        const slot = &self.rx_pool[slot_idx];
        const n: usize = slot.len;
        if (out.len < n) return error.BufferTooSmall;
        @memcpy(out[0..n], slot.data[0..n]);
        const src: ipv6.DualEndpoint = .{
            .ip = if (slot.is_v6)
                .{ .v6 = ipv6.Ipv6Addr.fromBytes(slot.ip_bytes) }
            else
                .{ .v4 = .{ .octets = slot.ip_bytes[0..4].* } },
            .port = slot.src_port,
        };
        slot.in_use = false;
        s.rx_head = @intCast((@as(usize, s.rx_head) + 1) % rx_queue_depth);
        s.rx_count -= 1;
        return .{ .src = src, .len = n };
    }

    // ---- Internal pool helpers ----

    fn allocSlot(self: *SharedUdpStore) ?u8 {
        for (&self.rx_pool, 0..) |*slot, i| {
            if (!slot.in_use) {
                slot.in_use = true;
                return @intCast(i);
            }
        }
        return null;
    }

    fn releaseQueued(self: *SharedUdpStore, ring: *const [rx_queue_depth]u8, head: u8, count: u8) void {
        var i: usize = 0;
        while (i < count) : (i += 1) {
            const idx = ring[(@as(usize, head) + i) % rx_queue_depth];
            self.rx_pool[idx].in_use = false;
        }
    }

    fn isV4PortInUse(self: *const SharedUdpStore, port: u16) bool {
        for (&self.v4_sockets) |*sock| {
            if (sock.in_use and sock.local_port == port) return true;
        }
        return false;
    }

    fn getV4Const(self: *const SharedUdpStore, handle: udp.SocketHandle) types.Error!*const V4Socket {
        if (handle.index >= max_sockets) return error.InvalidHandle;
        const sock = &self.v4_sockets[handle.index];
        if (!sock.in_use or sock.generation != handle.generation) return error.InvalidHandle;
        return sock;
    }

    fn getV4Mut(self: *SharedUdpStore, handle: udp.SocketHandle) types.Error!*V4Socket {
        if (handle.index >= max_sockets) return error.InvalidHandle;
        const sock = &self.v4_sockets[handle.index];
        if (!sock.in_use or sock.generation != handle.generation) return error.InvalidHandle;
        return sock;
    }

    fn getDualMut(self: *SharedUdpStore, h: ipv6.DualUdpTable.Handle) types.Error!*DualSocket {
        if (h.index >= max_sockets) return error.InvalidHandle;
        const s = &self.dual_sockets[h.index];
        if (!s.in_use or s.generation != h.generation) return error.InvalidHandle;
        return s;
    }
};

test "SharedUdpStore shares pool cleanly across IPv4 and dual-stack sockets" {
    const testing = std.testing;
    var store: SharedUdpStore = .{};

    const h4 = try store.bindV4(5000);
    const hd = try store.bindDual(6000, false);

    const ip4 = types.Ipv4Addr.init(10, 0, 0, 2);
    const ip6 = try ipv6.Ipv6Addr.parse("2001:db8::9");

    try testing.expect(store.deliverV4(ip4, .{
        .header = .{ .src_port = 1234, .dst_port = 5000, .length = 13, .checksum = 0 },
        .payload = "hello",
    }));
    try testing.expect(store.deliverDual(6000, .{ .ip = .{ .v6 = ip6 }, .port = 4321 }, "world!"));

    var small: [2]u8 = undefined;
    try testing.expectError(error.BufferTooSmall, store.recvFromV4(h4, &small));
    try testing.expectError(error.BufferTooSmall, store.recvFromDual(hd, &small));

    var out: [32]u8 = undefined;
    const r4 = (try store.recvFromV4(h4, &out)).?;
    try testing.expectEqualStrings("hello", out[0..r4.len]);
    try testing.expectEqual(@as(u16, 1234), r4.src.port);
    try testing.expect(r4.src.ip.eql(ip4));

    const rd = (try store.recvFromDual(hd, &out)).?;
    try testing.expectEqualStrings("world!", out[0..rd.len]);
    try testing.expectEqual(@as(u16, 4321), rd.src.port);
    try testing.expect(rd.src.ip.v6.eql(ip6));

    // Unbind/close releases queued pool slots without leaking.
    try testing.expect(store.deliverV4(ip4, .{
        .header = .{ .src_port = 1, .dst_port = 5000, .length = 10, .checksum = 0 },
        .payload = "ab",
    }));
    try store.unbindV4(h4);
    try store.closeDual(hd);
    for (store.rx_pool) |slot| {
        try testing.expect(!slot.in_use);
    }
    try testing.expect(@sizeOf(SharedUdpStore) < @sizeOf(udp.SocketTable) + @sizeOf(ipv6.DualUdpTable) - 40_000);
}
