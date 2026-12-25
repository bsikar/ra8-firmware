//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Hardware-neutral storage vtable trait, IEEE CRC-32, LEB128 varint codecs,
//! and deterministic in-memory / power-loss fault-injecting flash backends.
//! Pure freestanding zero-heap Zig.

const std = @import("std");

pub const StorageError = error{
    IoError,
    OutOfBounds,
    ReadOnly,
    WriteFault,
    EraseFault,
    SyncFault,
    PowerLoss,
};

pub const VarintError = error{
    BufferTooSmall,
    Truncated,
    Overflow,
};

/// Pluggable block/flash storage vtable so `fw_library` works identically on
/// QSPI/OSPI NOR flash, SD/FAT files, LittleFS, or host RAM slices with zero
/// cross-library coupling.
pub const Storage = struct {
    ctx: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        read: *const fn (ctx: *anyopaque, offset: u64, out: []u8) StorageError!usize,
        write: *const fn (ctx: *anyopaque, offset: u64, data: []const u8) StorageError!usize,
        erase: *const fn (ctx: *anyopaque, offset: u64, len: u64) StorageError!void,
        sync: *const fn (ctx: *anyopaque) StorageError!void,
        capacity: *const fn (ctx: *anyopaque) u64,
        erase_block_size: *const fn (ctx: *anyopaque) u32,
    };

    pub fn read(self: Storage, offset: u64, out: []u8) StorageError!usize {
        return self.vtable.read(self.ctx, offset, out);
    }

    pub fn readExact(self: Storage, offset: u64, out: []u8) StorageError!void {
        var done: usize = 0;
        while (done < out.len) {
            const n = try self.vtable.read(self.ctx, offset + done, out[done..]);
            if (n == 0) return error.OutOfBounds;
            done += n;
        }
    }

    pub fn write(self: Storage, offset: u64, data: []const u8) StorageError!usize {
        return self.vtable.write(self.ctx, offset, data);
    }

    pub fn writeAll(self: Storage, offset: u64, data: []const u8) StorageError!void {
        var done: usize = 0;
        while (done < data.len) {
            const n = try self.vtable.write(self.ctx, offset + done, data[done..]);
            if (n == 0) return error.WriteFault;
            done += n;
        }
    }

    pub fn erase(self: Storage, offset: u64, len: u64) StorageError!void {
        return self.vtable.erase(self.ctx, offset, len);
    }

    pub fn sync(self: Storage) StorageError!void {
        return self.vtable.sync(self.ctx);
    }

    pub fn capacity(self: Storage) u64 {
        return self.vtable.capacity(self.ctx);
    }

    pub fn eraseBlockSize(self: Storage) u32 {
        return self.vtable.erase_block_size(self.ctx);
    }
};

/// Pluggable read-only text source used by the search engine to verify
/// candidate pages and extract surrounding UTF-8 snippets without holding the
/// entire book corpus in RAM.
pub const TextSource = struct {
    ctx: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        read_text: *const fn (ctx: *anyopaque, book_id: u32, text_offset: u32, out: []u8) StorageError!usize,
    };

    pub fn readText(self: TextSource, book_id: u32, text_offset: u32, out: []u8) StorageError!usize {
        return self.vtable.read_text(self.ctx, book_id, text_offset, out);
    }
};

/// Simple `TextSource` backed by a contiguous byte slice (or `Storage`).
pub const SliceTextSource = struct {
    data: []const u8,

    pub fn textSource(self: *const SliceTextSource) TextSource {
        return .{
            .ctx = @ptrCast(@constCast(self)),
            .vtable = &vtable,
        };
    }

    const vtable = TextSource.VTable{
        .read_text = readTextImpl,
    };

    fn readTextImpl(ctx: *anyopaque, _: u32, text_offset: u32, out: []u8) StorageError!usize {
        const self: *const SliceTextSource = @ptrCast(@alignCast(ctx));
        if (text_offset >= self.data.len) return 0;
        const avail = self.data.len - text_offset;
        const n = @min(avail, out.len);
        @memcpy(out[0..n], self.data[text_offset .. text_offset + n]);
        return n;
    }
};

/// `TextSource` backed by any `Storage` implementation (e.g. flash partition).
pub const StorageTextSource = struct {
    storage: Storage,
    base_offset: u64 = 0,

    pub fn textSource(self: *const StorageTextSource) TextSource {
        return .{
            .ctx = @ptrCast(@constCast(self)),
            .vtable = &vtable,
        };
    }

    const vtable = TextSource.VTable{
        .read_text = readTextImpl,
    };

    fn readTextImpl(ctx: *anyopaque, _: u32, text_offset: u32, out: []u8) StorageError!usize {
        const self: *const StorageTextSource = @ptrCast(@alignCast(ctx));
        const off = self.base_offset + text_offset;
        const cap = self.storage.capacity();
        if (off >= cap) return 0;
        const n: usize = @intCast(@min(@as(u64, out.len), cap - off));
        return self.storage.read(off, out[0..n]);
    }
};

// --- IEEE 802.3 CRC-32 ---

const crc32_table: [256]u32 = blk: {
    @setEvalBranchQuota(4000);
    var table: [256]u32 = undefined;
    for (0..256) |i| {
        var c: u32 = @intCast(i);
        for (0..8) |_| {
            if ((c & 1) != 0) {
                c = 0xEDB88320 ^ (c >> 1);
            } else {
                c >>= 1;
            }
        }
        table[i] = c;
    }
    break :blk table;
};

pub const Crc32 = struct {
    state: u32 = 0xFFFF_FFFF,

    pub fn update(self: *Crc32, bytes: []const u8) void {
        var s = self.state;
        for (bytes) |b| {
            s = crc32_table[@as(u8, @truncate(s)) ^ b] ^ (s >> 8);
        }
        self.state = s;
    }

    pub fn final(self: Crc32) u32 {
        return ~self.state;
    }
};

pub fn crc32(bytes: []const u8) u32 {
    var h = Crc32{};
    h.update(bytes);
    return h.final();
}

// --- Unsigned LEB128 varint codecs ---

pub const VarintU32 = struct {
    value: u32,
    len: usize,
};

pub const VarintU64 = struct {
    value: u64,
    len: usize,
};

pub fn encodeVarintU32(value: u32, out: []u8) VarintError!usize {
    var v = value;
    var i: usize = 0;
    while (true) {
        if (i >= out.len) return error.BufferTooSmall;
        const byte: u8 = @truncate(v & 0x7F);
        v >>= 7;
        if (v == 0) {
            out[i] = byte;
            return i + 1;
        }
        out[i] = byte | 0x80;
        i += 1;
    }
}

pub fn decodeVarintU32(in: []const u8) VarintError!VarintU32 {
    var result: u32 = 0;
    var shift: u6 = 0;
    for (in, 0..) |byte, i| {
        if (i >= 5) return error.Overflow;
        if (i == 4 and (byte & 0xF0) != 0) return error.Overflow;
        result |= @as(u32, byte & 0x7F) << @as(u5, @intCast(shift));
        if ((byte & 0x80) == 0) {
            return .{ .value = result, .len = i + 1 };
        }
        shift += 7;
    }
    return error.Truncated;
}

pub fn encodeVarintU64(value: u64, out: []u8) VarintError!usize {
    var v = value;
    var i: usize = 0;
    while (true) {
        if (i >= out.len) return error.BufferTooSmall;
        const byte: u8 = @truncate(v & 0x7F);
        v >>= 7;
        if (v == 0) {
            out[i] = byte;
            return i + 1;
        }
        out[i] = byte | 0x80;
        i += 1;
    }
}

pub fn decodeVarintU64(in: []const u8) VarintError!VarintU64 {
    var result: u64 = 0;
    var shift: u7 = 0;
    for (in, 0..) |byte, i| {
        if (i >= 10) return error.Overflow;
        if (i == 9 and (byte & 0xFE) != 0) return error.Overflow;
        result |= @as(u64, byte & 0x7F) << @as(u6, @intCast(shift));
        if ((byte & 0x80) == 0) {
            return .{ .value = result, .len = i + 1 };
        }
        shift += 7;
    }
    return error.Truncated;
}

// --- Little-endian binary helpers ---

pub fn writeU16(buf: []u8, val: u16) void {
    std.mem.writeInt(u16, buf[0..2], val, .little);
}

pub fn writeU32(buf: []u8, val: u32) void {
    std.mem.writeInt(u32, buf[0..4], val, .little);
}

pub fn writeU64(buf: []u8, val: u64) void {
    std.mem.writeInt(u64, buf[0..8], val, .little);
}

pub fn readU16(buf: []const u8) u16 {
    return std.mem.readInt(u16, buf[0..2], .little);
}

pub fn readU32(buf: []const u8) u32 {
    return std.mem.readInt(u32, buf[0..4], .little);
}

pub fn readU64(buf: []const u8) u64 {
    return std.mem.readInt(u64, buf[0..8], .little);
}

// --- In-memory flash storage backends ---

/// Caller-backed slice storage with optional NOR-flash semantics (erase sets
/// `0xFF`, programming only clears 1->0 bits when `nor_flash_mode = true`).
pub const SliceStorage = struct {
    buf: []u8,
    block_size: u32 = 4096,
    nor_flash_mode: bool = false,
    read_only: bool = false,
    bytes_read: u64 = 0,
    bytes_written: u64 = 0,
    erase_ops: u64 = 0,
    sync_ops: u64 = 0,

    pub fn init(buf: []u8, block_size: u32) SliceStorage {
        return .{
            .buf = buf,
            .block_size = if (block_size == 0) 4096 else block_size,
        };
    }

    pub fn initErased(buf: []u8, block_size: u32) SliceStorage {
        @memset(buf, 0xFF);
        return init(buf, block_size);
    }

    pub fn storage(self: *SliceStorage) Storage {
        return .{
            .ctx = @ptrCast(self),
            .vtable = &vtable,
        };
    }

    const vtable = Storage.VTable{
        .read = readImpl,
        .write = writeImpl,
        .erase = eraseImpl,
        .sync = syncImpl,
        .capacity = capacityImpl,
        .erase_block_size = blockSizeImpl,
    };

    fn readImpl(ctx: *anyopaque, offset: u64, out: []u8) StorageError!usize {
        const self: *SliceStorage = @ptrCast(@alignCast(ctx));
        if (offset > self.buf.len) return error.OutOfBounds;
        const off: usize = @intCast(offset);
        const avail = self.buf.len - off;
        const n = @min(avail, out.len);
        @memcpy(out[0..n], self.buf[off .. off + n]);
        self.bytes_read += n;
        return n;
    }

    fn writeImpl(ctx: *anyopaque, offset: u64, data: []const u8) StorageError!usize {
        const self: *SliceStorage = @ptrCast(@alignCast(ctx));
        if (self.read_only) return error.ReadOnly;
        if (offset + data.len > self.buf.len) return error.OutOfBounds;
        const off: usize = @intCast(offset);
        if (self.nor_flash_mode) {
            for (data, 0..) |b, i| {
                self.buf[off + i] &= b;
            }
        } else {
            @memcpy(self.buf[off .. off + data.len], data);
        }
        self.bytes_written += data.len;
        return data.len;
    }

    fn eraseImpl(ctx: *anyopaque, offset: u64, len: u64) StorageError!void {
        const self: *SliceStorage = @ptrCast(@alignCast(ctx));
        if (self.read_only) return error.ReadOnly;
        if (offset + len > self.buf.len) return error.OutOfBounds;
        const off: usize = @intCast(offset);
        const n: usize = @intCast(len);
        @memset(self.buf[off .. off + n], 0xFF);
        self.erase_ops += 1;
    }

    fn syncImpl(ctx: *anyopaque) StorageError!void {
        const self: *SliceStorage = @ptrCast(@alignCast(ctx));
        self.sync_ops += 1;
    }

    fn capacityImpl(ctx: *anyopaque) u64 {
        const self: *SliceStorage = @ptrCast(@alignCast(ctx));
        return self.buf.len;
    }

    fn blockSizeImpl(ctx: *anyopaque) u32 {
        const self: *SliceStorage = @ptrCast(@alignCast(ctx));
        return self.block_size;
    }
};

/// Deterministic power-loss & bit-corruption fault injector wrapping a
/// `SliceStorage`. Used to verify crash recovery at arbitrary byte boundaries.
pub const FaultStorage = struct {
    inner: *SliceStorage,
    /// When set, trips `error.PowerLoss` once total written bytes since arming
    /// reaches this budget, committing only the prefix before the cut.
    fail_after_write_bytes: ?u64 = null,
    /// Optional corrupt mask XORed into the last byte written right before power loss.
    torn_last_byte_xor: u8 = 0,
    /// When set, trips `error.PowerLoss` on the Nth erase call (0 = immediate).
    fail_on_erase_index: ?u64 = null,
    /// When set, trips `error.PowerLoss` on the Nth sync call.
    fail_on_sync_index: ?u64 = null,
    written_since_arm: u64 = 0,
    erases_since_arm: u64 = 0,
    syncs_since_arm: u64 = 0,
    power_lost: bool = false,

    pub fn init(inner: *SliceStorage) FaultStorage {
        return .{ .inner = inner };
    }

    pub fn armWriteCut(self: *FaultStorage, after_bytes: u64, torn_xor: u8) void {
        self.fail_after_write_bytes = after_bytes;
        self.torn_last_byte_xor = torn_xor;
        self.fail_on_erase_index = null;
        self.fail_on_sync_index = null;
        self.written_since_arm = 0;
        self.erases_since_arm = 0;
        self.syncs_since_arm = 0;
        self.power_lost = false;
    }

    pub fn armEraseCut(self: *FaultStorage, erase_index: u64) void {
        self.fail_after_write_bytes = null;
        self.fail_on_erase_index = erase_index;
        self.fail_on_sync_index = null;
        self.written_since_arm = 0;
        self.erases_since_arm = 0;
        self.syncs_since_arm = 0;
        self.power_lost = false;
    }

    pub fn disarm(self: *FaultStorage) void {
        self.fail_after_write_bytes = null;
        self.fail_on_erase_index = null;
        self.fail_on_sync_index = null;
        self.torn_last_byte_xor = 0;
        self.power_lost = false;
    }

    pub fn storage(self: *FaultStorage) Storage {
        return .{
            .ctx = @ptrCast(self),
            .vtable = &vtable,
        };
    }

    const vtable = Storage.VTable{
        .read = readImpl,
        .write = writeImpl,
        .erase = eraseImpl,
        .sync = syncImpl,
        .capacity = capacityImpl,
        .erase_block_size = blockSizeImpl,
    };

    fn readImpl(ctx: *anyopaque, offset: u64, out: []u8) StorageError!usize {
        const self: *FaultStorage = @ptrCast(@alignCast(ctx));
        return self.inner.storage().read(offset, out);
    }

    fn writeImpl(ctx: *anyopaque, offset: u64, data: []const u8) StorageError!usize {
        const self: *FaultStorage = @ptrCast(@alignCast(ctx));
        if (self.power_lost) return error.PowerLoss;
        if (self.fail_after_write_bytes) |limit| {
            if (self.written_since_arm >= limit) {
                self.power_lost = true;
                return error.PowerLoss;
            }
            const remaining = limit - self.written_since_arm;
            if (data.len > remaining) {
                const partial: usize = @intCast(remaining);
                if (partial > 0) {
                    _ = try self.inner.storage().write(offset, data[0..partial]);
                    if (self.torn_last_byte_xor != 0) {
                        const idx: usize = @intCast(offset + partial - 1);
                        self.inner.buf[idx] ^= self.torn_last_byte_xor;
                    }
                    self.written_since_arm += partial;
                }
                self.power_lost = true;
                return error.PowerLoss;
            }
        }
        const n = try self.inner.storage().write(offset, data);
        self.written_since_arm += n;
        return n;
    }

    fn eraseImpl(ctx: *anyopaque, offset: u64, len: u64) StorageError!void {
        const self: *FaultStorage = @ptrCast(@alignCast(ctx));
        if (self.power_lost) return error.PowerLoss;
        if (self.fail_on_erase_index) |target| {
            if (self.erases_since_arm == target) {
                // Simulate partial erase of first half before power dies.
                const half = len / 2;
                if (half > 0) {
                    try self.inner.storage().erase(offset, half);
                }
                self.power_lost = true;
                return error.PowerLoss;
            }
        }
        self.erases_since_arm += 1;
        return self.inner.storage().erase(offset, len);
    }

    fn syncImpl(ctx: *anyopaque) StorageError!void {
        const self: *FaultStorage = @ptrCast(@alignCast(ctx));
        if (self.power_lost) return error.PowerLoss;
        if (self.fail_on_sync_index) |target| {
            if (self.syncs_since_arm == target) {
                self.power_lost = true;
                return error.PowerLoss;
            }
        }
        self.syncs_since_arm += 1;
        return self.inner.storage().sync();
    }

    fn capacityImpl(ctx: *anyopaque) u64 {
        const self: *FaultStorage = @ptrCast(@alignCast(ctx));
        return self.inner.storage().capacity();
    }

    fn blockSizeImpl(ctx: *anyopaque) u32 {
        const self: *FaultStorage = @ptrCast(@alignCast(ctx));
        return self.inner.storage().eraseBlockSize();
    }
};

test "crc32 matches standard IEEE check value 0xCBF43926" {
    try std.testing.expectEqual(@as(u32, 0xCBF43926), crc32("123456789"));
    var streaming = Crc32{};
    streaming.update("1234");
    streaming.update("56789");
    try std.testing.expectEqual(@as(u32, 0xCBF43926), streaming.final());
}

test "varint u32 and u64 round-trip boundary values" {
    const vals32 = [_]u32{ 0, 1, 127, 128, 255, 16383, 16384, 0x001F_FFFF, 0xFFFF_FFFF };
    var buf: [16]u8 = undefined;
    for (vals32) |v| {
        const n = try encodeVarintU32(v, &buf);
        const dec = try decodeVarintU32(buf[0..n]);
        try std.testing.expectEqual(v, dec.value);
        try std.testing.expectEqual(n, dec.len);
    }
    const vals64 = [_]u64{ 0, 127, 128, 0xFFFF_FFFF, 0x1_0000_0000, 0xFFFF_FFFF_FFFF_FFFF };
    for (vals64) |v| {
        const n = try encodeVarintU64(v, &buf);
        const dec = try decodeVarintU64(buf[0..n]);
        try std.testing.expectEqual(v, dec.value);
        try std.testing.expectEqual(n, dec.len);
    }
    try std.testing.expectError(error.Truncated, decodeVarintU32(&[_]u8{ 0x80, 0x80 }));
    try std.testing.expectError(error.Overflow, decodeVarintU32(&[_]u8{ 0x80, 0x80, 0x80, 0x80, 0x10 }));
}

test "SliceStorage and FaultStorage simulate partial torn writes on power loss" {
    var backing: [256]u8 = undefined;
    var slice_store = SliceStorage.initErased(&backing, 64);
    var fault = FaultStorage.init(&slice_store);
    fault.armWriteCut(5, 0x0F);

    const payload = "ABCDEFGHIJ";
    try std.testing.expectError(error.PowerLoss, fault.storage().writeAll(16, payload));
    try std.testing.expect(fault.power_lost);
    // First 4 bytes intact, 5th byte torn, remaining bytes still erased 0xFF.
    try std.testing.expectEqualStrings("ABCD", backing[16..20]);
    try std.testing.expectEqual(@as(u8, 'E' ^ 0x0F), backing[20]);
    try std.testing.expectEqual(@as(u8, 0xFF), backing[21]);
}

test "inline storage varint u64 boundary round-trip and overflow refusal" {
    const vals = [_]u64{ 0, 1, 127, 128, 16_383, 16_384, std.math.maxInt(u64) };
    var buf: [10]u8 = undefined;
    for (vals) |v| {
        const n = try encodeVarintU64(v, &buf);
        const dec = try decodeVarintU64(buf[0..n]);
        try std.testing.expectEqual(v, dec.value);
        try std.testing.expectEqual(n, dec.len);
    }
    try std.testing.expectError(error.BufferTooSmall, encodeVarintU64(128, buf[0..1]));
    const bad_overflow = [_]u8{ 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x02 };
    try std.testing.expectError(error.Overflow, decodeVarintU64(&bad_overflow));
}
