//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap HCI H4 + TCP/UDP socket + serial control multiplexer/demultiplexer
//! layered over `ra8_esp_hosted_spi.SpiHostTransport` (RA8FW-2697).
//!
//! Wire framing uses canonical 12-byte ESP-Hosted-MCU `spi_frame.Header` +
//! 16-bit additive header/payload checksum:
//!   - `IfType.hci` (4): BLE HCI H4 packets (`0x01` Cmd, `0x02` ACL, `0x04` Event),
//!     with `header.pkt_type = h4_frame[0]`.
//!   - `if_type_tcp_stream` (9): Byte-stream TCP sockets multiplexed by `header.if_num` (`0..max_sockets-1`).
//!   - `if_type_udp_dgram` (10): Message-framed UDP datagram sockets multiplexed by `header.if_num`.
//!   - `IfType.serial` (3): Coprocessor control / RPC / OTA control channel.
//!   - `IfType.priv` (5): ESP-Hosted `ESP_PRIV_EVENT_INIT` capability announcement.

const std = @import("std");
const spi = @import("ra8_esp_hosted_spi.zig");
const spi_frame = spi.spi_frame;

pub const max_sockets: usize = 8;
pub const socket_stream_cap: usize = 1024;
pub const max_udp_payload: usize = 512;
pub const udp_queue_depth: usize = 4;
pub const hci_ring_cap: usize = 8;
pub const max_hci_frame_bytes: usize = 260;
pub const ctrl_ring_cap: usize = 4;
pub const max_ctrl_frame_bytes: usize = 512;

/// Extended ESP-Hosted `IfType` channel IDs for host-offloaded TCP/UDP sockets.
pub const if_type_tcp_stream: spi_frame.IfType = @fromBackingInt(9);
pub const if_type_udp_dgram: spi_frame.IfType = @fromBackingInt(10);

pub const BridgeError = error{
    InvalidSocket,
    SocketClosed,
    SocketKindMismatch,
    EmptyPayload,
    PayloadTooLarge,
    QueueFull,
    BufferTooSmall,
    TransportError,
};

pub const SocketKind = enum(u8) {
    closed = 0,
    tcp_stream = 1,
    udp_dgram = 2,
};

/// Decoded HCI H4 events/ACL frames commonly consumed by BLE applications.
pub const ParsedHciEvent = union(enum) {
    none,
    le_adv_uuid16: struct { addr: [6]u8, uuid16: u16, rssi: i8 },
    le_conn_complete: struct { status: u8, conn_handle: u16, interval_units: u16 },
    le_conn_update_complete: struct { status: u8, conn_handle: u16, interval_units: u16 },
    disconnection_complete: struct { conn_handle: u16, reason: u8 },
    acl_data: struct { len: u16, data: [max_hci_frame_bytes]u8 },
};

/// Parse a raw HCI H4 frame (`0x02` ACL or `0x04` Event) received over ESP32-C6 SPI.
pub fn parseHciH4(frame: []const u8) ParsedHciEvent {
    if (frame.len < 3) return .none;
    if (frame[0] == 0x02) {
        if (frame.len > max_hci_frame_bytes) return .none;
        var data: [max_hci_frame_bytes]u8 = @splat(0);
        @memcpy(data[0..frame.len], frame);
        return .{ .acl_data = .{ .len = @intCast(frame.len), .data = data } };
    }
    if (frame[0] != 0x04) return .none;
    const evt_code = frame[1];
    const param_len = frame[2];
    if (frame.len < 3 + @as(usize, param_len)) return .none;
    const p = frame[3 .. 3 + param_len];

    // Disconnection Complete (0x05): [status, handle_lo, handle_hi, reason]
    if (evt_code == 0x05 and p.len >= 4) {
        return .{ .disconnection_complete = .{
            .conn_handle = std.mem.readInt(u16, p[1..3], .little) & 0x0FFF,
            .reason = p[3],
        } };
    }
    // LE Meta Event (0x3E)
    if (evt_code == 0x3E and p.len >= 2) {
        const sub = p[0];
        // LE Connection Complete (0x01)
        if (sub == 0x01 and p.len >= 14) {
            return .{ .le_conn_complete = .{
                .status = p[1],
                .conn_handle = std.mem.readInt(u16, p[2..4], .little) & 0x0FFF,
                .interval_units = std.mem.readInt(u16, p[12..14], .little),
            } };
        }
        // LE Advertising Report (0x02)
        if (sub == 0x02 and p.len >= 13) {
            const addr = p[4..10].*;
            const data_len = p[10];
            if (p.len >= 12 + @as(usize, data_len)) {
                const ad = p[11 .. 11 + data_len];
                const rssi: i8 = @bitCast(p[11 + data_len]);
                var i: usize = 0;
                while (i + 1 < ad.len) {
                    const el_len = ad[i];
                    if (el_len == 0 or i + 1 + el_len > ad.len) break;
                    const ad_type = ad[i + 1];
                    if ((ad_type == 0x02 or ad_type == 0x03) and el_len >= 3) {
                        const uuid16 = std.mem.readInt(u16, ad[i + 2 ..][0..2], .little);
                        return .{ .le_adv_uuid16 = .{ .addr = addr, .uuid16 = uuid16, .rssi = rssi } };
                    }
                    i += 1 + el_len;
                }
            }
        }
        // LE Connection Update Complete (0x03)
        if (sub == 0x03 and p.len >= 6) {
            return .{ .le_conn_update_complete = .{
                .status = p[1],
                .conn_handle = std.mem.readInt(u16, p[2..4], .little) & 0x0FFF,
                .interval_units = std.mem.readInt(u16, p[4..6], .little),
            } };
        }
    }
    return .none;
}

/// Static zero-heap ring buffer of length-bounded frames (used for HCI H4, UDP, and Control).
fn FrameRing(comptime capacity: usize, comptime max_len: usize) type {
    return struct {
        const Self = @This();
        const Slot = struct {
            len: u16 = 0,
            data: [max_len]u8 = @splat(0),
        };

        slots: [capacity]Slot = @splat(.{}),
        head: usize = 0,
        tail: usize = 0,
        count: usize = 0,

        pub fn clear(self: *Self) void {
            self.head = 0;
            self.tail = 0;
            self.count = 0;
        }

        pub fn push(self: *Self, payload: []const u8) BridgeError!void {
            if (payload.len == 0) return error.EmptyPayload;
            if (payload.len > max_len) return error.PayloadTooLarge;
            if (self.count >= capacity) return error.QueueFull;
            var slot = &self.slots[self.head];
            slot.len = @intCast(payload.len);
            @memcpy(slot.data[0..payload.len], payload);
            self.head = (self.head + 1) % capacity;
            self.count += 1;
        }

        pub fn peek(self: *const Self) ?[]const u8 {
            if (self.count == 0) return null;
            const slot = &self.slots[self.tail];
            return slot.data[0..slot.len];
        }

        pub fn discard(self: *Self) void {
            if (self.count == 0) return;
            self.tail = (self.tail + 1) % capacity;
            self.count -= 1;
        }

        pub fn pop(self: *Self, out: []u8) BridgeError!?usize {
            const front = self.peek() orelse return null;
            if (out.len < front.len) return error.BufferTooSmall;
            @memcpy(out[0..front.len], front);
            const n = front.len;
            self.discard();
            return n;
        }
    };
}

/// Static zero-heap circular byte ring for TCP stream sockets.
pub const ByteRing = struct {
    buf: [socket_stream_cap]u8 = @splat(0),
    head: usize = 0,
    tail: usize = 0,
    len: usize = 0,

    pub fn clear(self: *ByteRing) void {
        self.head = 0;
        self.tail = 0;
        self.len = 0;
    }

    pub fn available(self: *const ByteRing) usize {
        return self.len;
    }

    pub fn freeSpace(self: *const ByteRing) usize {
        return self.buf.len - self.len;
    }

    pub fn push(self: *ByteRing, data: []const u8) usize {
        const n = @min(data.len, self.freeSpace());
        for (data[0..n]) |b| {
            self.buf[self.head] = b;
            self.head = (self.head + 1) % self.buf.len;
        }
        self.len += n;
        return n;
    }

    pub fn pop(self: *ByteRing, out: []u8) usize {
        const n = @min(out.len, self.len);
        for (out[0..n]) |*b| {
            b.* = self.buf[self.tail];
            self.tail = (self.tail + 1) % self.buf.len;
        }
        self.len -= n;
        return n;
    }
};

const SocketSlot = struct {
    kind: SocketKind = .closed,
    stream_tx: ByteRing = .{},
    stream_rx: ByteRing = .{},
    dgram_tx: FrameRing(udp_queue_depth, max_udp_payload) = .{},
    dgram_rx: FrameRing(udp_queue_depth, max_udp_payload) = .{},

    fn reset(self: *SocketSlot, kind: SocketKind) void {
        self.kind = kind;
        self.stream_tx.clear();
        self.stream_rx.clear();
        self.dgram_tx.clear();
        self.dgram_rx.clear();
    }

    fn hasTxPending(self: *const SocketSlot) bool {
        return switch (self.kind) {
            .closed => false,
            .tcp_stream => self.stream_tx.available() > 0,
            .udp_dgram => self.dgram_tx.count > 0,
        };
    }
};

/// Lightweight non-owning socket handle usable by HTTP/MQTT/SNTP/mDNS clients.
pub const StreamHandle = struct {
    bridge: *SpiSocketBridge,
    socket_id: u4,

    pub fn write(self: StreamHandle, data: []const u8) BridgeError!usize {
        return self.bridge.socketWrite(self.socket_id, data);
    }

    pub fn read(self: StreamHandle, out: []u8) BridgeError!usize {
        return self.bridge.socketRead(self.socket_id, out);
    }

    pub fn rxAvailable(self: StreamHandle) usize {
        return self.bridge.socketRxAvailable(self.socket_id);
    }

    pub fn txAvailable(self: StreamHandle) usize {
        return self.bridge.socketTxAvailable(self.socket_id);
    }
};

/// Optional callback for forwarding raw `.sta` / `.ap` / `.eth` L2 frames.
pub const DataFrameHandler = struct {
    ctx: ?*anyopaque = null,
    onFrame: *const fn (ctx: ?*anyopaque, if_type: spi_frame.IfType, if_num: u4, payload: []const u8) void,
};

pub const BridgeStats = struct {
    hci_tx: u32 = 0,
    hci_rx: u32 = 0,
    hci_rx_drops: u32 = 0,
    ctrl_tx: u32 = 0,
    ctrl_rx: u32 = 0,
    ctrl_rx_drops: u32 = 0,
    tcp_tx_frames: u32 = 0,
    tcp_rx_frames: u32 = 0,
    udp_tx_frames: u32 = 0,
    udp_rx_frames: u32 = 0,
    socket_rx_drops: u32 = 0,
    data_if_rx: u32 = 0,
    priv_init_events: u32 = 0,
};

/// Zero-heap ESP-Hosted-MCU SPI multiplexer/demultiplexer bridging BLE HCI H4,
/// multiplexed TCP/UDP sockets, serial control messages, and optional L2 Wi-Fi frames.
pub const SpiSocketBridge = struct {
    transport: spi.SpiHostTransport,
    hci_tx: FrameRing(hci_ring_cap, max_hci_frame_bytes) = .{},
    hci_rx: FrameRing(hci_ring_cap, max_hci_frame_bytes) = .{},
    ctrl_tx: FrameRing(ctrl_ring_cap, max_ctrl_frame_bytes) = .{},
    ctrl_rx: FrameRing(ctrl_ring_cap, max_ctrl_frame_bytes) = .{},
    sockets: [max_sockets]SocketSlot = @splat(.{}),
    next_socket_rr: usize = 0,
    coprocessor_ready: bool = false,
    coprocessor_caps: ?spi_frame.PrivInit.DecodedCaps = null,
    data_handler: ?DataFrameHandler = null,
    stats: BridgeStats = .{},

    pub fn init(hal: spi.BusHal) SpiSocketBridge {
        return .{ .transport = spi.SpiHostTransport.init(hal) };
    }

    pub fn initWithFrameBytes(hal: spi.BusHal, frame_bytes: u16) spi.TransportError!SpiSocketBridge {
        return .{ .transport = try spi.SpiHostTransport.initWithFrameBytes(hal, frame_bytes) };
    }

    pub fn setDataFrameHandler(self: *SpiSocketBridge, handler: ?DataFrameHandler) void {
        self.data_handler = handler;
    }

    pub fn hardwareReset(self: *SpiSocketBridge, enter_bootloader: bool) void {
        self.coprocessor_ready = false;
        self.coprocessor_caps = null;
        self.transport.hardwareReset(enter_bootloader);
    }

    // -------------------------------------------------------------------------
    // Socket Management (TCP Stream & UDP Datagram)
    // -------------------------------------------------------------------------

    pub fn openSocket(self: *SpiSocketBridge, socket_id: u4, kind: SocketKind) BridgeError!void {
        if (socket_id >= max_sockets) return error.InvalidSocket;
        if (kind == .closed) return error.SocketKindMismatch;
        self.sockets[socket_id].reset(kind);
    }

    pub fn closeSocket(self: *SpiSocketBridge, socket_id: u4) BridgeError!void {
        if (socket_id >= max_sockets) return error.InvalidSocket;
        self.sockets[socket_id].reset(.closed);
    }

    pub fn socketKind(self: *const SpiSocketBridge, socket_id: u4) SocketKind {
        if (socket_id >= max_sockets) return .closed;
        return self.sockets[socket_id].kind;
    }

    pub fn streamFor(self: *SpiSocketBridge, socket_id: u4) StreamHandle {
        return .{ .bridge = self, .socket_id = socket_id };
    }

    pub fn socketWrite(self: *SpiSocketBridge, socket_id: u4, data: []const u8) BridgeError!usize {
        if (socket_id >= max_sockets) return error.InvalidSocket;
        const slot = &self.sockets[socket_id];
        return switch (slot.kind) {
            .closed => error.SocketClosed,
            .tcp_stream => slot.stream_tx.push(data),
            .udp_dgram => {
                try slot.dgram_tx.push(data);
                return data.len;
            },
        };
    }

    pub fn socketRead(self: *SpiSocketBridge, socket_id: u4, out: []u8) BridgeError!usize {
        if (socket_id >= max_sockets) return error.InvalidSocket;
        const slot = &self.sockets[socket_id];
        return switch (slot.kind) {
            .closed => error.SocketClosed,
            .tcp_stream => slot.stream_rx.pop(out),
            .udp_dgram => (try slot.dgram_rx.pop(out)) orelse 0,
        };
    }

    pub fn sendDatagram(self: *SpiSocketBridge, socket_id: u4, payload: []const u8) BridgeError!void {
        if (socket_id >= max_sockets) return error.InvalidSocket;
        const slot = &self.sockets[socket_id];
        if (slot.kind == .closed) return error.SocketClosed;
        if (slot.kind != .udp_dgram) return error.SocketKindMismatch;
        try slot.dgram_tx.push(payload);
    }

    pub fn recvDatagram(self: *SpiSocketBridge, socket_id: u4, out: []u8) BridgeError!?usize {
        if (socket_id >= max_sockets) return error.InvalidSocket;
        const slot = &self.sockets[socket_id];
        if (slot.kind == .closed) return error.SocketClosed;
        if (slot.kind != .udp_dgram) return error.SocketKindMismatch;
        return slot.dgram_rx.pop(out);
    }

    pub fn socketRxAvailable(self: *const SpiSocketBridge, socket_id: u4) usize {
        if (socket_id >= max_sockets) return 0;
        const slot = &self.sockets[socket_id];
        return switch (slot.kind) {
            .closed => 0,
            .tcp_stream => slot.stream_rx.available(),
            .udp_dgram => if (slot.dgram_rx.peek()) |pkt| pkt.len else 0,
        };
    }

    pub fn socketTxAvailable(self: *const SpiSocketBridge, socket_id: u4) usize {
        if (socket_id >= max_sockets) return 0;
        const slot = &self.sockets[socket_id];
        return switch (slot.kind) {
            .closed => 0,
            .tcp_stream => slot.stream_tx.available(),
            .udp_dgram => if (slot.dgram_tx.peek()) |pkt| pkt.len else 0,
        };
    }

    // -------------------------------------------------------------------------
    // HCI H4 & Serial Control Queues
    // -------------------------------------------------------------------------

    pub fn sendHci(self: *SpiSocketBridge, h4_frame: []const u8) BridgeError!void {
        try self.hci_tx.push(h4_frame);
    }

    pub fn popHciRx(self: *SpiSocketBridge, out: []u8) BridgeError!?usize {
        return self.hci_rx.pop(out);
    }

    pub fn hciRxCount(self: *const SpiSocketBridge) usize {
        return self.hci_rx.count;
    }

    pub fn hciTxCount(self: *const SpiSocketBridge) usize {
        return self.hci_tx.count;
    }

    pub fn sendControl(self: *SpiSocketBridge, payload: []const u8) BridgeError!void {
        try self.ctrl_tx.push(payload);
    }

    pub fn popControlRx(self: *SpiSocketBridge, out: []u8) BridgeError!?usize {
        return self.ctrl_rx.pop(out);
    }

    pub fn controlRxCount(self: *const SpiSocketBridge) usize {
        return self.ctrl_rx.count;
    }

    pub fn hasPendingTx(self: *const SpiSocketBridge) bool {
        if (self.hci_tx.count > 0 or self.ctrl_tx.count > 0) return true;
        for (self.sockets) |slot| {
            if (slot.hasTxPending()) return true;
        }
        return false;
    }

    // -------------------------------------------------------------------------
    // Poll / Drain / Wire Demux
    // -------------------------------------------------------------------------

    /// Execute one non-blocking full-duplex ESP-Hosted SPI transaction when
    /// the coprocessor asserts HANDSHAKE or DATA_READY.
    /// Returns `true` if a transaction was clocked, `false` if the link was idle.
    pub fn poll(self: *SpiSocketBridge) spi.TransportError!bool {
        if (!self.transport.isReadyForTransfer()) return false;
        const max_pay: usize = self.transport.maxPayloadBytes();

        // Priority 1: BLE HCI H4 TX
        if (self.hci_tx.peek()) |pkt| {
            var tmp: [max_hci_frame_bytes]u8 = undefined;
            const n = pkt.len;
            @memcpy(tmp[0..n], pkt);
            const rx = try self.transport.transactFrame(.{
                .if_type = .hci,
                .if_num = 0,
                .pkt_type = tmp[0],
            }, tmp[0..n]);
            self.hci_tx.discard();
            self.stats.hci_tx +%= 1;
            self.dispatchRx(rx);
            return true;
        }

        // Priority 2: Serial Control TX
        if (self.ctrl_tx.peek()) |pkt| {
            var tmp: [max_ctrl_frame_bytes]u8 = undefined;
            const n = pkt.len;
            @memcpy(tmp[0..n], pkt);
            const rx = try self.transport.transactFrame(.{
                .if_type = .serial,
                .if_num = 0,
            }, tmp[0..n]);
            self.ctrl_tx.discard();
            self.stats.ctrl_tx +%= 1;
            self.dispatchRx(rx);
            return true;
        }

        // Priority 3: Round-robin active TCP/UDP sockets
        var checked: usize = 0;
        while (checked < max_sockets) : (checked += 1) {
            const idx = (self.next_socket_rr + checked) % max_sockets;
            const slot = &self.sockets[idx];
            const sid: u4 = @intCast(idx);
            switch (slot.kind) {
                .closed => {},
                .tcp_stream => {
                    if (slot.stream_tx.available() > 0) {
                        var chunk: [spi_frame.Frame.max_payload]u8 = undefined;
                        const want = @min(max_pay, chunk.len);
                        const got = slot.stream_tx.pop(chunk[0..want]);
                        if (got > 0) {
                            const rx = try self.transport.transactFrame(.{
                                .if_type = if_type_tcp_stream,
                                .if_num = sid,
                            }, chunk[0..got]);
                            self.stats.tcp_tx_frames +%= 1;
                            self.next_socket_rr = (idx + 1) % max_sockets;
                            self.dispatchRx(rx);
                            return true;
                        }
                    }
                },
                .udp_dgram => {
                    if (slot.dgram_tx.peek()) |pkt| {
                        var tmp: [max_udp_payload]u8 = undefined;
                        const n = pkt.len;
                        @memcpy(tmp[0..n], pkt);
                        const rx = try self.transport.transactFrame(.{
                            .if_type = if_type_udp_dgram,
                            .if_num = sid,
                        }, tmp[0..n]);
                        slot.dgram_tx.discard();
                        self.stats.udp_tx_frames +%= 1;
                        self.next_socket_rr = (idx + 1) % max_sockets;
                        self.dispatchRx(rx);
                        return true;
                    }
                },
            }
        }

        // Priority 4: Clock out pending inbound RX data when DATA_READY is asserted.
        if (self.transport.isDataReady()) {
            const rx = try self.transport.pollIdle();
            self.dispatchRx(rx);
            return true;
        }
        return false;
    }

    /// Run up to `max_txns` transactions while TX queues are non-empty or `DATA_READY` is high.
    pub fn drain(self: *SpiSocketBridge, max_txns: usize) spi.TransportError!usize {
        var count: usize = 0;
        while (count < max_txns) : (count += 1) {
            if (!self.hasPendingTx() and !self.transport.isDataReady()) break;
            if (!try self.poll()) break;
        }
        return count;
    }

    /// Classify and demultiplex a raw ESP-Hosted wire frame directly (useful for replay & tests).
    pub fn ingestWireFrame(self: *SpiSocketBridge, raw: []const u8) bool {
        const rx = self.transport.classifyRx(raw);
        switch (rx) {
            .data, .priv_init => {
                self.dispatchRx(rx);
                return true;
            },
            else => return false,
        }
    }

    fn dispatchRx(self: *SpiSocketBridge, rx: spi.RxFrame) void {
        switch (rx) {
            .idle, .bad_checksum, .malformed => {},
            .priv_init => |p| {
                self.coprocessor_ready = true;
                self.coprocessor_caps = spi_frame.PrivInit.decodeCapabilities(p.payload);
                self.stats.priv_init_events +%= 1;
            },
            .data => |d| {
                self.coprocessor_ready = true;
                if (d.header.if_type == .hci) {
                    self.hci_rx.push(d.payload) catch {
                        self.stats.hci_rx_drops +%= 1;
                        return;
                    };
                    self.stats.hci_rx +%= 1;
                } else if (d.header.if_type == if_type_tcp_stream) {
                    const sid: usize = d.header.if_num;
                    if (sid >= max_sockets or self.sockets[sid].kind != .tcp_stream) {
                        self.stats.socket_rx_drops +%= 1;
                        return;
                    }
                    const pushed = self.sockets[sid].stream_rx.push(d.payload);
                    if (pushed < d.payload.len) self.stats.socket_rx_drops +%= 1;
                    self.stats.tcp_rx_frames +%= 1;
                } else if (d.header.if_type == if_type_udp_dgram) {
                    const sid: usize = d.header.if_num;
                    if (sid >= max_sockets or self.sockets[sid].kind != .udp_dgram) {
                        self.stats.socket_rx_drops +%= 1;
                        return;
                    }
                    self.sockets[sid].dgram_rx.push(d.payload) catch {
                        self.stats.socket_rx_drops +%= 1;
                        return;
                    };
                    self.stats.udp_rx_frames +%= 1;
                } else if (d.header.if_type == .serial) {
                    self.ctrl_rx.push(d.payload) catch {
                        self.stats.ctrl_rx_drops +%= 1;
                        return;
                    };
                    self.stats.ctrl_rx +%= 1;
                } else if (d.header.if_type == .priv) {
                    self.coprocessor_caps = spi_frame.PrivInit.decodeCapabilities(d.payload);
                    self.stats.priv_init_events +%= 1;
                } else if (d.header.if_type == .sta or d.header.if_type == .ap or d.header.if_type == .eth) {
                    self.stats.data_if_rx +%= 1;
                    if (self.data_handler) |h| {
                        h.onFrame(h.ctx, d.header.if_type, d.header.if_num, d.payload);
                    }
                }
            },
        }
    }
};

// =============================================================================
// Host Loopback & Demux Unit Tests
// =============================================================================

test "SpiSocketBridge full-duplex loopback multiplexes HCI H4, TCP streams, UDP datagrams, and control frames" {
    const testing = std.testing;

    const LoopbackSlave = struct {
        const queue_cap = 16;
        rx_to_host: [queue_cap][256]u8 = @splat(@splat(0)),
        rx_head: usize = 0,
        rx_tail: usize = 0,
        rx_count: usize = 0,

        captured_tx: [queue_cap][256]u8 = @splat(@splat(0)),
        captured_count: usize = 0,
        echo_mode: bool = false,
        handshake: bool = true,

        fn hal(self: *@This()) spi.BusHal {
            return .{
                .ctx = @ptrCast(self),
                .readHandshake = &readHs,
                .readDataReady = &readDr,
                .setCs = &setCs,
                .transfer = &xfer,
            };
        }

        fn from(ctx: ?*anyopaque) *@This() {
            return @ptrCast(@alignCast(ctx.?));
        }
        fn readHs(ctx: ?*anyopaque) bool {
            return from(ctx).handshake;
        }
        fn readDr(ctx: ?*anyopaque) bool {
            return from(ctx).rx_count > 0;
        }
        fn setCs(_: ?*anyopaque, _: bool) void {}

        fn enqueueToHost(self: *@This(), opts: spi_frame.SealOptions, payload: []const u8) !void {
            try testing.expect(self.rx_count < queue_cap);
            try testing.expect(spi_frame.packFrame(&self.rx_to_host[self.rx_head], opts, payload));
            self.rx_head = (self.rx_head + 1) % queue_cap;
            self.rx_count += 1;
        }

        fn xfer(ctx: ?*anyopaque, tx: []const u8, rx: []u8) spi.TransportError!void {
            const m = from(ctx);
            if (m.captured_count < queue_cap) {
                @memcpy(m.captured_tx[m.captured_count][0..tx.len], tx);
                m.captured_count += 1;
            }
            if (m.echo_mode) {
                @memcpy(rx, tx);
                return;
            }
            if (m.rx_count > 0) {
                @memcpy(rx, m.rx_to_host[m.rx_tail][0..rx.len]);
                m.rx_tail = (m.rx_tail + 1) % queue_cap;
                m.rx_count -= 1;
            } else {
                spi_frame.writeFiller(rx);
            }
        }
    };

    var slave = LoopbackSlave{};
    var bridge = try SpiSocketBridge.initWithFrameBytes(slave.hal(), 256);

    try bridge.openSocket(0, .tcp_stream); // HTTP
    try bridge.openSocket(1, .tcp_stream); // MQTT
    try bridge.openSocket(2, .udp_dgram); // SNTP
    try bridge.openSocket(3, .udp_dgram); // mDNS

    // 1) Pure loopback: host TX frames echo directly back to host RX across all channels!
    slave.echo_mode = true;
    const hci_acl = [_]u8{ 0x02, 0x40, 0x20, 0x04, 0x00, 0x01, 0x02, 0x03, 0x04 };
    try bridge.sendHci(&hci_acl);
    try bridge.sendControl("{\"cmd\":\"wifi_status\"}");
    _ = try bridge.streamFor(0).write("GET /status HTTP/1.1\r\n");
    _ = try bridge.streamFor(1).write("MQTT-PUB");
    try bridge.sendDatagram(2, "SNTP-REQ-1");
    try bridge.sendDatagram(2, "SNTP-REQ-2");
    try bridge.sendDatagram(3, "MDNS-QUERY");

    const txns = try bridge.drain(16);
    try testing.expectEqual(@as(usize, 7), txns);

    // Verify TX scheduling priority: HCI came first, Control second, then sockets round-robin!
    const first_tx = spi_frame.classify(&slave.captured_tx[0]).data;
    try testing.expectEqual(spi_frame.IfType.hci, first_tx.header.if_type);
    try testing.expectEqual(@as(u8, 0x02), first_tx.header.pkt_type);

    const second_tx = spi_frame.classify(&slave.captured_tx[1]).data;
    try testing.expectEqual(spi_frame.IfType.serial, second_tx.header.if_type);

    // Verify looped-back HCI H4 frame.
    var hci_out: [64]u8 = undefined;
    const hci_len = (try bridge.popHciRx(&hci_out)).?;
    try testing.expectEqualSlices(u8, &hci_acl, hci_out[0..hci_len]);
    switch (parseHciH4(hci_out[0..hci_len])) {
        .acl_data => |acl| try testing.expectEqual(@as(u16, hci_acl.len), acl.len),
        else => return error.TestUnexpectedResult,
    }

    // Verify looped-back Control frame.
    var ctrl_out: [64]u8 = undefined;
    const ctrl_len = (try bridge.popControlRx(&ctrl_out)).?;
    try testing.expectEqualStrings("{\"cmd\":\"wifi_status\"}", ctrl_out[0..ctrl_len]);

    // Verify looped-back TCP streams on sockets 0 and 1 stayed isolated.
    var tcp_buf: [64]u8 = undefined;
    const n0 = try bridge.streamFor(0).read(&tcp_buf);
    try testing.expectEqualStrings("GET /status HTTP/1.1\r\n", tcp_buf[0..n0]);
    const n1 = try bridge.streamFor(1).read(&tcp_buf);
    try testing.expectEqualStrings("MQTT-PUB", tcp_buf[0..n1]);

    // Verify UDP datagram boundaries were preserved strictly on socket 2 and 3.
    var udp_buf: [64]u8 = undefined;
    const u2a = (try bridge.recvDatagram(2, &udp_buf)).?;
    try testing.expectEqualStrings("SNTP-REQ-1", udp_buf[0..u2a]);
    const u2b = (try bridge.recvDatagram(2, &udp_buf)).?;
    try testing.expectEqualStrings("SNTP-REQ-2", udp_buf[0..u2b]);
    try testing.expectEqual(@as(?usize, null), try bridge.recvDatagram(2, &udp_buf));

    const udp3_len = (try bridge.recvDatagram(3, &udp_buf)).?;
    try testing.expectEqualStrings("MDNS-QUERY", udp_buf[0..udp3_len]);

    // 2) Slave-initiated DATA_READY inbound demux (HCI event + priv_init + L2 STA frame).
    slave.echo_mode = false;
    var sta_seen: usize = 0;
    const StaCtx = struct {
        seen: *usize,
        fn onFrame(ctx: ?*anyopaque, if_type: spi_frame.IfType, _: u4, payload: []const u8) void {
            const c: *@This() = @ptrCast(@alignCast(ctx.?));
            if (if_type == .sta and std.mem.eql(u8, payload, "ETH-PAYLOAD")) {
                c.seen.* += 1;
            }
        }
    };
    var sta_ctx = StaCtx{ .seen = &sta_seen };
    bridge.setDataFrameHandler(.{ .ctx = @ptrCast(&sta_ctx), .onFrame = &StaCtx.onFrame });

    const conn_evt = [_]u8{ 0x04, 0x3E, 14, 0x01, 0x00, 0x42, 0x00, 0x00, 0x00, 1, 2, 3, 4, 5, 6, 0x0C, 0x00 };
    try slave.enqueueToHost(.{ .if_type = .hci, .pkt_type = 0x04, .seq_num = 10 }, &conn_evt);
    try slave.enqueueToHost(.{ .if_type = .sta, .if_num = 0, .seq_num = 11 }, "ETH-PAYLOAD");

    var caps_buf: [spi_frame.PrivInit.encoded_len]u8 = undefined;
    const caps = spi_frame.PrivInit.encodeCapabilities(&caps_buf, .{}).?;
    try slave.enqueueToHost(.{ .if_type = .priv, .if_num = 0, .pkt_type = spi_frame.PrivInit.pkt_type_event, .seq_num = 12 }, caps);

    const rx_txns = try bridge.drain(8);
    try testing.expectEqual(@as(usize, 3), rx_txns);
    try testing.expectEqual(@as(usize, 1), sta_seen);
    try testing.expect(bridge.coprocessor_ready);
    try testing.expect(bridge.coprocessor_caps != null);
    try testing.expectEqual(@as(?u8, 0x0D), bridge.coprocessor_caps.?.chip_id);

    const ev_len = (try bridge.popHciRx(&hci_out)).?;
    switch (parseHciH4(hci_out[0..ev_len])) {
        .le_conn_complete => |c| {
            try testing.expectEqual(@as(u16, 0x0042), c.conn_handle);
            try testing.expectEqual(@as(u16, 0x000C), c.interval_units);
        },
        else => return error.TestUnexpectedResult,
    }
}

test "SpiSocketBridge rejects malformed frames, closed sockets, and kind mismatches safely" {
    const testing = std.testing;

    const IdleHal = struct {
        fn hs(_: ?*anyopaque) bool {
            return false;
        }
        fn dr(_: ?*anyopaque) bool {
            return false;
        }
        fn cs(_: ?*anyopaque, _: bool) void {}
        fn xfer(_: ?*anyopaque, _: []const u8, rx: []u8) spi.TransportError!void {
            spi_frame.writeFiller(rx);
        }
    };

    var bridge = try SpiSocketBridge.initWithFrameBytes(.{
        .readHandshake = &IdleHal.hs,
        .readDataReady = &IdleHal.dr,
        .setCs = &IdleHal.cs,
        .transfer = &IdleHal.xfer,
    }, 128);

    // Closed socket errors
    var buf: [16]u8 = undefined;
    try testing.expectError(error.SocketClosed, bridge.socketWrite(0, "abc"));
    try testing.expectError(error.SocketClosed, bridge.socketRead(0, &buf));
    try testing.expectError(error.InvalidSocket, bridge.openSocket(8, .tcp_stream));

    // Kind mismatch errors
    try bridge.openSocket(0, .tcp_stream);
    try testing.expectError(error.SocketKindMismatch, bridge.sendDatagram(0, "abc"));
    try testing.expectError(error.SocketKindMismatch, bridge.recvDatagram(0, &buf));

    // Frame targeting closed socket increments socket_rx_drops without panicking.
    var raw: [128]u8 = @splat(0);
    try testing.expect(spi_frame.packFrame(&raw, .{ .if_type = if_type_tcp_stream, .if_num = 4 }, "orphan"));
    try testing.expect(bridge.ingestWireFrame(&raw));
    try testing.expectEqual(@as(u32, 1), bridge.stats.socket_rx_drops);

    // Bad checksum frame is rejected and counted on transport.
    raw[spi_frame.Frame.header_bytes] ^= 0x01;
    try testing.expect(!bridge.ingestWireFrame(&raw));
    try testing.expectEqual(@as(u32, 1), bridge.transport.stats.bad_checksum);

    // Parse HCI H4 Disconnection Complete & LE Advertising Report UUID16.
    const disc_evt = [_]u8{ 0x04, 0x05, 0x04, 0x00, 0x55, 0x00, 0x13 };
    switch (parseHciH4(&disc_evt)) {
        .disconnection_complete => |d| {
            try testing.expectEqual(@as(u16, 0x0055), d.conn_handle);
            try testing.expectEqual(@as(u8, 0x13), d.reason);
        },
        else => return error.TestUnexpectedResult,
    }

    const adv_evt = [_]u8{
        0x04, 0x3E, 16,   0x02, 0x01, 0x00, 0x01,
        0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF, 0x04,
        0x03, 0x03, 0xF0, 0xFF, 0xC8,
    };
    switch (parseHciH4(&adv_evt)) {
        .le_adv_uuid16 => |a| {
            try testing.expectEqual(@as(u16, 0xFFF0), a.uuid16);
            try testing.expectEqual(@as(i8, -56), a.rssi);
            try testing.expectEqual(@as(u8, 0xAA), a.addr[0]);
        },
        else => return error.TestUnexpectedResult,
    }
}
