//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed lock-free Cortex-M85 <-> Cortex-M33 shared-SRAM SPSC ring adapter.
//! Uses 32-byte cacheline-separated producer `head` and consumer `tail`,
//! acquire/release atomic ordering, CRC-32 framed messages, and optional
//! hardware doorbell notification. Zero heap, freestanding ready.

const std = @import("std");

pub const RING_MAGIC: u32 = 0x43504952; // "RIPC" LE
pub const RING_VERSION: u16 = 1;
pub const FRAME_TAG: u16 = 0xA55A;
pub const FRAME_HEADER_BYTES: usize = 8;
pub const FRAME_CRC_BYTES: usize = 4;
pub const FRAME_OVERHEAD: usize = FRAME_HEADER_BYTES + FRAME_CRC_BYTES;

pub const IpcError = error{
    InvalidCapacity,
    UnalignedBuffer,
    BadHeader,
    RingFull,
    PayloadTooLarge,
    BufferTooSmall,
    CorruptFrame,
    CrcMismatch,
    DecodeFailed,
};

/// Optional hardware doorbell / barrier hook (e.g. RA8P1 IPC IRQ trigger).
pub const Doorbell = struct {
    ptr: *anyopaque,
    notify: *const fn (ptr: *anyopaque) void,
};

/// Cacheline-separated (32-byte aligned) shared-SRAM SPSC ring header:
/// - Bytes 0..32:  static metadata (magic, version, capacity)
/// - Bytes 32..64: producer-owned `head` + `dropped_frames`
/// - Bytes 64..96: consumer-owned `tail` + `rx_crc_errors`
pub const SharedRingHeader = extern struct {
    magic: u32 = RING_MAGIC,
    version: u16 = RING_VERSION,
    flags: u16 = 0,
    capacity: u32 = 0,
    _pad0: [20]u8 = @splat(0),

    head: u32 = 0,
    dropped_frames: u32 = 0,
    tx_frames: u32 = 0,
    _pad1: [20]u8 = @splat(0),

    tail: u32 = 0,
    rx_crc_errors: u32 = 0,
    rx_frames: u32 = 0,
    _pad2: [20]u8 = @splat(0),

    comptime {
        if (@sizeOf(SharedRingHeader) != 96) {
            @compileError("SharedRingHeader must be 96 bytes (3 x 32B cachelines)");
        }
        if (@offsetOf(SharedRingHeader, "head") != 32) {
            @compileError("head must start at cacheline offset 32");
        }
        if (@offsetOf(SharedRingHeader, "tail") != 64) {
            @compileError("tail must start at cacheline offset 64");
        }
    }

    pub fn isValid(self: *const SharedRingHeader, data_len: usize) bool {
        if (self.magic != RING_MAGIC or self.version != RING_VERSION) return false;
        if (self.capacity < 32 or !isPowerOfTwo(self.capacity)) return false;
        return self.capacity == data_len;
    }
};

pub const FrameMeta = struct {
    msg_type: u16 = 0,
    flags: u16 = 0,
    payload_len: u16 = 0,
};

/// Single-producer / single-consumer framed byte ring over caller-owned shared SRAM.
pub const SpscByteRing = struct {
    header: *SharedRingHeader,
    data: []u8,
    doorbell: ?Doorbell = null,

    /// Format and initialize a fresh shared-SRAM SPSC ring (called by formatting core).
    pub fn format(header: *SharedRingHeader, data: []u8, doorbell: ?Doorbell) IpcError!SpscByteRing {
        if (data.len < 32 or data.len > std.math.maxInt(u32) or !isPowerOfTwo(@intCast(data.len))) {
            return IpcError.InvalidCapacity;
        }
        header.* = .{
            .magic = RING_MAGIC,
            .version = RING_VERSION,
            .capacity = @intCast(data.len),
        };
        return .{
            .header = header,
            .data = data,
            .doorbell = doorbell,
        };
    }

    /// Attach to an already-formatted shared-SRAM SPSC ring on the peer core.
    pub fn attach(header: *SharedRingHeader, data: []u8, doorbell: ?Doorbell) IpcError!SpscByteRing {
        if (!header.isValid(data.len)) return IpcError.BadHeader;
        return .{
            .header = header,
            .data = data,
            .doorbell = doorbell,
        };
    }

    pub fn capacity(self: *const SpscByteRing) usize {
        return self.data.len;
    }

    pub fn usedBytes(self: *const SpscByteRing) usize {
        const h = @atomicLoad(u32, &self.header.head, .acquire);
        const t = @atomicLoad(u32, &self.header.tail, .acquire);
        return @as(usize, h -% t);
    }

    pub fn freeBytes(self: *const SpscByteRing) usize {
        const used = self.usedBytes();
        return if (used >= self.data.len) 0 else self.data.len - used;
    }

    /// Atomically enqueue one CRC-32 framed message (producer side).
    pub fn pushFrame(self: *SpscByteRing, msg_type: u16, flags: u16, payload: []const u8) IpcError!void {
        if (!self.header.isValid(self.data.len)) return IpcError.BadHeader;
        if (payload.len > std.math.maxInt(u16)) return IpcError.PayloadTooLarge;
        const total = FRAME_OVERHEAD + payload.len;
        if (total > self.data.len) return IpcError.PayloadTooLarge;

        const h = @atomicLoad(u32, &self.header.head, .monotonic);
        const t = @atomicLoad(u32, &self.header.tail, .acquire);
        const used: usize = @as(usize, h -% t);
        if (self.data.len - used < total) {
            self.header.dropped_frames +%= 1;
            return IpcError.RingFull;
        }

        var hdr: [FRAME_HEADER_BYTES]u8 = undefined;
        std.mem.writeInt(u16, hdr[0..2], FRAME_TAG, .little);
        std.mem.writeInt(u16, hdr[2..4], msg_type, .little);
        std.mem.writeInt(u16, hdr[4..6], flags, .little);
        std.mem.writeInt(u16, hdr[6..8], @intCast(payload.len), .little);

        var hasher = std.hash.Crc32.init();
        hasher.update(&hdr);
        hasher.update(payload);
        var crc_bytes: [FRAME_CRC_BYTES]u8 = undefined;
        std.mem.writeInt(u32, &crc_bytes, hasher.final(), .little);

        var wpos = h;
        self.writeWrapped(wpos, &hdr);
        wpos +%= @intCast(hdr.len);
        self.writeWrapped(wpos, payload);
        wpos +%= @intCast(payload.len);
        self.writeWrapped(wpos, &crc_bytes);
        wpos +%= @intCast(crc_bytes.len);

        // Publish updated head with release semantics so all payload bytes are visible first.
        @atomicStore(u32, &self.header.head, wpos, .release);
        self.header.tx_frames +%= 1;
        if (self.doorbell) |db| {
            db.notify(db.ptr);
        }
    }

    /// Pop and CRC-verify the next framed message (consumer side). Returns `null` if empty.
    pub fn popFrame(self: *SpscByteRing, out_payload: []u8) IpcError!?FrameMeta {
        if (!self.header.isValid(self.data.len)) return IpcError.BadHeader;

        const t = @atomicLoad(u32, &self.header.tail, .monotonic);
        const h = @atomicLoad(u32, &self.header.head, .acquire);
        const avail: usize = @as(usize, h -% t);
        if (avail == 0) return null;
        if (avail < FRAME_OVERHEAD) return IpcError.CorruptFrame;

        var hdr: [FRAME_HEADER_BYTES]u8 = undefined;
        self.readWrapped(t, &hdr);
        const tag = std.mem.readInt(u16, hdr[0..2], .little);
        if (tag != FRAME_TAG) return IpcError.CorruptFrame;

        const msg_type = std.mem.readInt(u16, hdr[2..4], .little);
        const flags = std.mem.readInt(u16, hdr[4..6], .little);
        const plen = std.mem.readInt(u16, hdr[6..8], .little);
        const total = FRAME_OVERHEAD + @as(usize, plen);
        if (total > avail) return IpcError.CorruptFrame;
        if (plen > out_payload.len) return IpcError.BufferTooSmall;

        var rpos = t +% @as(u32, FRAME_HEADER_BYTES);
        self.readWrapped(rpos, out_payload[0..plen]);
        rpos +%= @as(u32, plen);

        var crc_bytes: [FRAME_CRC_BYTES]u8 = undefined;
        self.readWrapped(rpos, &crc_bytes);
        rpos +%= @as(u32, FRAME_CRC_BYTES);

        const stored_crc = std.mem.readInt(u32, &crc_bytes, .little);
        var hasher = std.hash.Crc32.init();
        hasher.update(&hdr);
        hasher.update(out_payload[0..plen]);
        if (hasher.final() != stored_crc) {
            self.header.rx_crc_errors +%= 1;
            // Advance tail past corrupt frame so consumer can recover or inspect error.
            @atomicStore(u32, &self.header.tail, rpos, .release);
            return IpcError.CrcMismatch;
        }

        @atomicStore(u32, &self.header.tail, rpos, .release);
        self.header.rx_frames +%= 1;
        return .{
            .msg_type = msg_type,
            .flags = flags,
            .payload_len = plen,
        };
    }

    fn writeWrapped(self: *SpscByteRing, start: u32, bytes: []const u8) void {
        if (bytes.len == 0) return;
        const mask: usize = self.data.len - 1;
        const idx: usize = @as(usize, start) & mask;
        const first = @min(bytes.len, self.data.len - idx);
        @memcpy(self.data[idx .. idx + first], bytes[0..first]);
        if (first < bytes.len) {
            const rem = bytes.len - first;
            @memcpy(self.data[0..rem], bytes[first..]);
        }
    }

    fn readWrapped(self: *const SpscByteRing, start: u32, out: []u8) void {
        if (out.len == 0) return;
        const mask: usize = self.data.len - 1;
        const idx: usize = @as(usize, start) & mask;
        const first = @min(out.len, self.data.len - idx);
        @memcpy(out[0..first], self.data[idx .. idx + first]);
        if (first < out.len) {
            const rem = out.len - first;
            @memcpy(out[first..], self.data[0..rem]);
        }
    }
};

/// Typed bidirectional M85 <-> M33 lock-free channel for `extern struct` or
/// fixed-size value messages (zero heap, strict size + CRC-32 validation).
pub fn TypedChannel(comptime TxMsg: type, comptime RxMsg: type, comptime msg_tag_tx: u16, comptime msg_tag_rx: u16) type {
    return struct {
        const Self = @This();

        tx: SpscByteRing,
        rx: SpscByteRing,

        pub fn init(tx_ring: SpscByteRing, rx_ring: SpscByteRing) Self {
            return .{ .tx = tx_ring, .rx = rx_ring };
        }

        pub fn send(self: *Self, msg: TxMsg) IpcError!void {
            const raw = std.mem.asBytes(&msg);
            return self.tx.pushFrame(msg_tag_tx, 0, raw);
        }

        pub fn tryRecv(self: *Self) IpcError!?RxMsg {
            var buf: [@sizeOf(RxMsg)]u8 align(@alignOf(RxMsg)) = undefined;
            const meta = try self.rx.popFrame(&buf) orelse return null;
            if (meta.msg_type != msg_tag_rx or meta.payload_len != @sizeOf(RxMsg)) {
                return IpcError.DecodeFailed;
            }
            return std.mem.bytesToValue(RxMsg, &buf);
        }

        pub fn txFreeBytes(self: *const Self) usize {
            return self.tx.freeBytes();
        }

        pub fn rxPendingBytes(self: *const Self) usize {
            return self.rx.usedBytes();
        }
    };
}

/// Static dual-ring backing store for symmetric M85 <-> M33 IPC channels.
pub fn DualCoreChannelStorage(comptime ring_bytes: usize) type {
    return struct {
        const Self = @This();

        m85_to_m33_hdr: SharedRingHeader align(32) = .{},
        m85_to_m33_buf: [ring_bytes]u8 align(32) = @splat(0),
        m33_to_m85_hdr: SharedRingHeader align(32) = .{},
        m33_to_m85_buf: [ring_bytes]u8 align(32) = @splat(0),

        pub fn formatM85(self: *Self, doorbell_to_m33: ?Doorbell) IpcError!struct { tx: SpscByteRing, rx: SpscByteRing } {
            const tx = try SpscByteRing.format(&self.m85_to_m33_hdr, &self.m85_to_m33_buf, doorbell_to_m33);
            const rx = try SpscByteRing.format(&self.m33_to_m85_hdr, &self.m33_to_m85_buf, null);
            return .{ .tx = tx, .rx = rx };
        }

        pub fn attachM33(self: *Self, doorbell_to_m85: ?Doorbell) IpcError!struct { tx: SpscByteRing, rx: SpscByteRing } {
            const tx = try SpscByteRing.attach(&self.m33_to_m85_hdr, &self.m33_to_m85_buf, doorbell_to_m85);
            const rx = try SpscByteRing.attach(&self.m85_to_m33_hdr, &self.m85_to_m33_buf, null);
            return .{ .tx = tx, .rx = rx };
        }
    };
}

fn isPowerOfTwo(v: u32) bool {
    return v != 0 and (v & (v - 1)) == 0;
}
