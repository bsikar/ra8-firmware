//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap CRC-32 double-buffered atomic KV store (`StateStore`) with
//! monotonic generation counters, torn-write recovery, and wear-safe commits
//! for OS/app settings, bookmarks, theme, frontlight, and last-opened app.

const std = @import("std");
const types = @import("types.zig");

const Error = types.Error;

pub const SLOT_MAGIC: u32 = 0x564B534F; // "OSKV" LE
pub const SLOT_VERSION: u16 = 1;
pub const COMMIT_SENTINEL: u32 = 0x434F4D54; // "TMOC" LE
pub const HEADER_SIZE: usize = 16;
pub const TRAILER_SIZE: usize = 8;

pub const MAX_ENTRIES: usize = 64;
pub const MAX_VALUE_LEN: usize = 64;
pub const MAX_SLOT_BYTES: usize = HEADER_SIZE + MAX_ENTRIES * (4 + MAX_VALUE_LEN) + TRAILER_SIZE;

pub const SlotId = enum(u1) {
    a = 0,
    b = 1,

    pub fn other(self: SlotId) SlotId {
        return if (self == .a) .b else .a;
    }
};

/// Well-known OS/app state key IDs plus namespaced app key helper.
pub const StateKey = struct {
    pub const THEME_MODE: u16 = 0x0001;
    pub const FRONTLIGHT_WARM: u16 = 0x0002;
    pub const FRONTLIGHT_COOL: u16 = 0x0003;
    pub const FRONTLIGHT_ENABLED: u16 = 0x0004;
    pub const LAST_APP_ID: u16 = 0x0005;
    pub const EPD_GC16_CADENCE: u16 = 0x0006;
    pub const AUDIO_VOLUME_HALF_DB: u16 = 0x0007;
    pub const AUDIO_ROUTE: u16 = 0x0008;
    pub const READER_LAST_BOOK: u16 = 0x0100;
    pub const READER_LAST_PAGE: u16 = 0x0101;
    pub const READER_BOOKMARK_0: u16 = 0x0110;
    pub const READER_BOOKMARK_1: u16 = 0x0111;
    pub const READER_BOOKMARK_2: u16 = 0x0112;
    pub const READER_BOOKMARK_3: u16 = 0x0113;

    pub fn appKey(namespace_id: u8, local_id: u8) u16 {
        return (@as(u16, 0x80 | (namespace_id & 0x7F)) << 8) | @as(u16, local_id);
    }
};

pub const SlotStorage = struct {
    ptr: *anyopaque,
    readSlot: *const fn (ptr: *anyopaque, slot: SlotId, out: []u8) Error!usize,
    writeSlot: *const fn (ptr: *anyopaque, slot: SlotId, data: []const u8) Error!void,
};

/// Built-in in-memory A/B slot backend for host tests and torn-write fuzzing.
pub const MemorySlotStorage = struct {
    slots: [2][MAX_SLOT_BYTES]u8 = @splat(@splat(0xFF)),
    lens: [2]usize = .{ 0, 0 },
    write_counts: [2]u32 = .{ 0, 0 },
    /// When set, the next `writeSlot` writes only the first `torn_bytes` bytes
    /// and returns `Error.BackendFailed`, simulating sudden power loss mid-write.
    next_write_tear_bytes: ?usize = null,

    pub fn storage(self: *MemorySlotStorage) SlotStorage {
        return .{
            .ptr = @ptrCast(self),
            .readSlot = readSlotFn,
            .writeSlot = writeSlotFn,
        };
    }

    pub fn corruptSlotByte(self: *MemorySlotStorage, slot: SlotId, offset: usize) void {
        const idx = @backingInt(slot);
        if (offset < self.slots[idx].len) {
            self.slots[idx][offset] ^= 0xA5;
        }
    }

    pub fn truncateSlot(self: *MemorySlotStorage, slot: SlotId, new_len: usize) void {
        const idx = @backingInt(slot);
        self.lens[idx] = @min(new_len, self.lens[idx]);
    }

    fn readSlotFn(raw: *anyopaque, slot: SlotId, out: []u8) Error!usize {
        const self: *MemorySlotStorage = @ptrCast(@alignCast(raw));
        const idx = @backingInt(slot);
        const len = self.lens[idx];
        if (len > out.len) return Error.BufferTooSmall;
        @memcpy(out[0..len], self.slots[idx][0..len]);
        return len;
    }

    fn writeSlotFn(raw: *anyopaque, slot: SlotId, data: []const u8) Error!void {
        const self: *MemorySlotStorage = @ptrCast(@alignCast(raw));
        const idx = @backingInt(slot);
        if (data.len > self.slots[idx].len) return Error.BufferTooSmall;
        self.write_counts[idx] += 1;

        if (self.next_write_tear_bytes) |tear| {
            self.next_write_tear_bytes = null;
            const n = @min(tear, data.len);
            @memcpy(self.slots[idx][0..n], data[0..n]);
            // Fill remaining bytes with erased NOR flash pattern (0xFF).
            if (n < data.len) {
                @memset(self.slots[idx][n..data.len], 0xFF);
            }
            self.lens[idx] = data.len;
            return Error.BackendFailed;
        }

        @memcpy(self.slots[idx][0..data.len], data);
        self.lens[idx] = data.len;
    }
};

const KvEntry = struct {
    occupied: bool = false,
    key: u16 = 0,
    len: u8 = 0,
    flags: u8 = 0,
    val: [MAX_VALUE_LEN]u8 = @splat(0),
};

pub const MountReport = struct {
    slot_a_valid: bool = false,
    slot_b_valid: bool = false,
    active_slot: SlotId = .a,
    generation: u64 = 0,
    recovered_torn_write: bool = false,
};

pub const StateStore = struct {
    entries: [MAX_ENTRIES]KvEntry = @splat(.{}),
    entry_count: usize = 0,
    active_slot: SlotId = .a,
    has_committed_slot: bool = false,
    generation: u64 = 0,
    dirty: bool = false,
    commits: u32 = 0,
    recovered_torn_writes: u32 = 0,

    pub fn init() StateStore {
        return .{};
    }

    pub fn count(self: *const StateStore) usize {
        return self.entry_count;
    }

    pub fn isDirty(self: *const StateStore) bool {
        return self.dirty;
    }

    pub fn activeSlot(self: *const StateStore) SlotId {
        return self.active_slot;
    }

    pub fn clear(self: *StateStore) void {
        self.entries = @splat(.{});
        self.entry_count = 0;
        self.dirty = true;
    }

    pub fn putBytes(self: *StateStore, key: u16, value: []const u8) Error!bool {
        if (value.len > MAX_VALUE_LEN) return Error.BufferTooSmall;
        if (self.findSlot(key)) |idx| {
            const e = &self.entries[idx];
            if (e.len == value.len and std.mem.eql(u8, e.val[0..e.len], value)) {
                return false;
            }
            @memcpy(e.val[0..value.len], value);
            e.len = @intCast(value.len);
            self.dirty = true;
            return true;
        }
        for (&self.entries) |*e| {
            if (!e.occupied) {
                e.* = .{
                    .occupied = true,
                    .key = key,
                    .len = @intCast(value.len),
                };
                @memcpy(e.val[0..value.len], value);
                self.entry_count += 1;
                self.dirty = true;
                return true;
            }
        }
        return Error.BufferTooSmall;
    }

    pub fn getBytes(self: *const StateStore, key: u16) ?[]const u8 {
        const idx = self.findSlot(key) orelse return null;
        const e = &self.entries[idx];
        return e.val[0..e.len];
    }

    pub fn delete(self: *StateStore, key: u16) bool {
        const idx = self.findSlot(key) orelse return false;
        self.entries[idx] = .{};
        self.entry_count -= 1;
        self.dirty = true;
        return true;
    }

    pub fn putU32(self: *StateStore, key: u16, val: u32) Error!bool {
        var b: [4]u8 = undefined;
        std.mem.writeInt(u32, &b, val, .little);
        return self.putBytes(key, &b);
    }

    pub fn getU32(self: *const StateStore, key: u16) ?u32 {
        const b = self.getBytes(key) orelse return null;
        if (b.len != 4) return null;
        return std.mem.readInt(u32, b[0..4], .little);
    }

    pub fn putI32(self: *StateStore, key: u16, val: i32) Error!bool {
        var b: [4]u8 = undefined;
        std.mem.writeInt(i32, &b, val, .little);
        return self.putBytes(key, &b);
    }

    pub fn getI32(self: *const StateStore, key: u16) ?i32 {
        const b = self.getBytes(key) orelse return null;
        if (b.len != 4) return null;
        return std.mem.readInt(i32, b[0..4], .little);
    }

    pub fn putBool(self: *StateStore, key: u16, val: bool) Error!bool {
        const b = [1]u8{if (val) 1 else 0};
        return self.putBytes(key, &b);
    }

    pub fn getBool(self: *const StateStore, key: u16) ?bool {
        const b = self.getBytes(key) orelse return null;
        if (b.len != 1 or b[0] > 1) return null;
        return b[0] == 1;
    }

    pub fn putString(self: *StateStore, key: u16, s: []const u8) Error!bool {
        return self.putBytes(key, s);
    }

    pub fn getString(self: *const StateStore, key: u16) ?[]const u8 {
        return self.getBytes(key);
    }

    /// Encode current state with `next_gen` into a CRC-32 + sentinel framed slot image.
    pub fn encodeSlot(self: *const StateStore, next_gen: u64, out: []u8) Error!usize {
        if (out.len < HEADER_SIZE + TRAILER_SIZE) return Error.BufferTooSmall;
        var pos: usize = 0;
        std.mem.writeInt(u32, out[pos..][0..4], SLOT_MAGIC, .little);
        pos += 4;
        std.mem.writeInt(u16, out[pos..][0..2], SLOT_VERSION, .little);
        pos += 2;
        std.mem.writeInt(u16, out[pos..][0..2], @intCast(self.entry_count), .little);
        pos += 2;
        std.mem.writeInt(u64, out[pos..][0..8], next_gen, .little);
        pos += 8;

        for (self.entries) |e| {
            if (!e.occupied) continue;
            const need = 4 + @as(usize, e.len) + TRAILER_SIZE;
            if (need > out.len - pos) return Error.BufferTooSmall;
            std.mem.writeInt(u16, out[pos..][0..2], e.key, .little);
            out[pos + 2] = e.len;
            out[pos + 3] = e.flags;
            pos += 4;
            @memcpy(out[pos..][0..e.len], e.val[0..e.len]);
            pos += e.len;
        }

        const crc = std.hash.Crc32.hash(out[0..pos]);
        std.mem.writeInt(u32, out[pos..][0..4], crc, .little);
        pos += 4;
        std.mem.writeInt(u32, out[pos..][0..4], COMMIT_SENTINEL, .little);
        pos += 4;
        return pos;
    }

    /// Decode and verify a single slot image into `staging` (atomic: fails cleanly on any corruption).
    pub fn decodeSlot(data: []const u8, out_gen: *u64, out_entries: *[MAX_ENTRIES]KvEntry, out_count: *usize) Error!void {
        if (data.len < HEADER_SIZE + TRAILER_SIZE) return Error.CorruptData;
        const payload_end = data.len - TRAILER_SIZE;

        const sentinel = std.mem.readInt(u32, data[payload_end + 4 ..][0..4], .little);
        if (sentinel != COMMIT_SENTINEL) return Error.CorruptData;

        const stored_crc = std.mem.readInt(u32, data[payload_end..][0..4], .little);
        const actual_crc = std.hash.Crc32.hash(data[0..payload_end]);
        if (stored_crc != actual_crc) return Error.CorruptData;

        const magic = std.mem.readInt(u32, data[0..4], .little);
        const version = std.mem.readInt(u16, data[4..6], .little);
        const count_u16 = std.mem.readInt(u16, data[6..8], .little);
        const gen = std.mem.readInt(u64, data[8..16], .little);
        if (magic != SLOT_MAGIC or version != SLOT_VERSION or gen == 0 or count_u16 > MAX_ENTRIES) {
            return Error.CorruptData;
        }

        var staging: [MAX_ENTRIES]KvEntry = @splat(.{});
        var pos: usize = HEADER_SIZE;
        var seen: usize = 0;
        while (seen < count_u16) : (seen += 1) {
            if (payload_end - pos < 4) return Error.CorruptData;
            const key = std.mem.readInt(u16, data[pos..][0..2], .little);
            const vlen = data[pos + 2];
            const flags = data[pos + 3];
            pos += 4;
            if (vlen > MAX_VALUE_LEN or payload_end - pos < vlen) return Error.CorruptData;
            for (staging[0..seen]) |prev| {
                if (prev.key == key) return Error.CorruptData;
            }
            staging[seen] = .{
                .occupied = true,
                .key = key,
                .len = vlen,
                .flags = flags,
            };
            @memcpy(staging[seen].val[0..vlen], data[pos..][0..vlen]);
            pos += vlen;
        }
        if (pos != payload_end) return Error.CorruptData;

        out_gen.* = gen;
        out_entries.* = staging;
        out_count.* = count_u16;
    }

    /// Mount A/B storage, recovering cleanly from any torn or corrupted slot.
    pub fn mount(self: *StateStore, storage: SlotStorage) MountReport {
        var buf_a: [MAX_SLOT_BYTES]u8 = undefined;
        var buf_b: [MAX_SLOT_BYTES]u8 = undefined;
        var entries_a: [MAX_ENTRIES]KvEntry = @splat(.{});
        var entries_b: [MAX_ENTRIES]KvEntry = @splat(.{});
        var count_a: usize = 0;
        var count_b: usize = 0;
        var gen_a: u64 = 0;
        var gen_b: u64 = 0;

        const len_a = storage.readSlot(storage.ptr, .a, &buf_a) catch 0;
        const len_b = storage.readSlot(storage.ptr, .b, &buf_b) catch 0;

        const valid_a = if (len_a > 0 and len_a <= buf_a.len) blk: {
            decodeSlot(buf_a[0..len_a], &gen_a, &entries_a, &count_a) catch break :blk false;
            break :blk true;
        } else false;

        const valid_b = if (len_b > 0 and len_b <= buf_b.len) blk: {
            decodeSlot(buf_b[0..len_b], &gen_b, &entries_b, &count_b) catch break :blk false;
            break :blk true;
        } else false;

        const torn = (valid_a and !valid_b and len_b > 0) or (valid_b and !valid_a and len_a > 0);
        if (torn) self.recovered_torn_writes += 1;

        if (valid_a and (!valid_b or gen_a >= gen_b)) {
            self.entries = entries_a;
            self.entry_count = count_a;
            self.active_slot = .a;
            self.has_committed_slot = true;
            self.generation = gen_a;
            self.dirty = false;
        } else if (valid_b) {
            self.entries = entries_b;
            self.entry_count = count_b;
            self.active_slot = .b;
            self.has_committed_slot = true;
            self.generation = gen_b;
            self.dirty = false;
        } else {
            self.entries = @splat(.{});
            self.entry_count = 0;
            self.active_slot = .a;
            self.has_committed_slot = false;
            self.generation = 0;
            self.dirty = false;
        }

        return .{
            .slot_a_valid = valid_a,
            .slot_b_valid = valid_b,
            .active_slot = self.active_slot,
            .generation = self.generation,
            .recovered_torn_write = torn,
        };
    }

    /// Wear-safe atomic commit to the inactive A/B slot. Skips flash write if clean.
    pub fn commit(self: *StateStore, storage: SlotStorage) Error!bool {
        if (!self.dirty) return false;
        const target_slot: SlotId = if (self.has_committed_slot) self.active_slot.other() else .a;
        const next_gen = self.generation + 1;

        var buf: [MAX_SLOT_BYTES]u8 = undefined;
        const encoded_len = try self.encodeSlot(next_gen, &buf);
        try storage.writeSlot(storage.ptr, target_slot, buf[0..encoded_len]);

        self.active_slot = target_slot;
        self.has_committed_slot = true;
        self.generation = next_gen;
        self.dirty = false;
        self.commits += 1;
        return true;
    }

    fn findSlot(self: *const StateStore, key: u16) ?usize {
        for (self.entries, 0..) |e, idx| {
            if (e.occupied and e.key == key) return idx;
        }
        return null;
    }
};

test "StateStore decodeSlot rejects duplicate keys and mount clamps oversized storage lengths" {
    var store = StateStore.init();
    _ = try store.putU32(0x1001, 11);
    _ = try store.putU32(0x1002, 22);
    var raw: [MAX_SLOT_BYTES]u8 = undefined;
    const n = try store.encodeSlot(1, &raw);
    // Overwrite entry 1 key to duplicate entry 0 key (0x1001) with valid CRC + sentinel.
    std.mem.writeInt(u16, raw[HEADER_SIZE + 8 ..][0..2], 0x1001, .little);
    const payload_end = n - TRAILER_SIZE;
    std.mem.writeInt(u32, raw[payload_end..][0..4], std.hash.Crc32.hash(raw[0..payload_end]), .little);
    var gen: u64 = 0;
    var entries: [MAX_ENTRIES]KvEntry = @splat(.{});
    var cnt: usize = 0;
    try std.testing.expectError(Error.CorruptData, StateStore.decodeSlot(raw[0..n], &gen, &entries, &cnt));

    // Oversized readSlot return length (> MAX_SLOT_BYTES) must not panic.
    var dummy: u8 = 0;
    const bad_storage = SlotStorage{
        .ptr = &dummy,
        .readSlot = struct {
            fn f(_: *anyopaque, _: SlotId, _: []u8) Error!usize {
                return MAX_SLOT_BYTES + 128;
            }
        }.f,
        .writeSlot = struct {
            fn f(_: *anyopaque, _: SlotId, _: []const u8) Error!void {}
        }.f,
    };
    var s2 = StateStore.init();
    const rep = s2.mount(bad_storage);
    try std.testing.expect(!rep.slot_a_valid and !rep.slot_b_valid);
}

const testing = std.testing;
const os = @import("fw_os.zig");

test "StateStore A/B ping-pong wear-safe commits and typed persistence" {
    var mem = os.MemorySlotStorage{};
    const storage = mem.storage();

    var store = os.StateStore.init();
    const m0 = store.mount(storage);
    try testing.expect(!m0.slot_a_valid);
    try testing.expect(!m0.slot_b_valid);
    try testing.expectEqual(@as(u64, 0), m0.generation);

    // Clean commit is a wear-safe no-op (0 flash writes).
    try testing.expect(!try store.commit(storage));
    try testing.expectEqual(@as(u32, 0), mem.write_counts[0] + mem.write_counts[1]);

    // Write OS/app state and commit -> goes to Slot A (gen 1).
    try testing.expect(try store.putU32(os.StateKey.FRONTLIGHT_WARM, 195));
    try testing.expect(try store.putU32(os.StateKey.FRONTLIGHT_COOL, 45));
    try testing.expect(try store.putBool(os.StateKey.FRONTLIGHT_ENABLED, true));
    try testing.expect(try store.putString(os.StateKey.LAST_APP_ID, "reader"));
    try testing.expect(try store.putString(os.StateKey.READER_LAST_BOOK, "moby_dick.epub"));
    try testing.expect(try store.putU32(os.StateKey.READER_LAST_PAGE, 142));
    try testing.expect(try store.putI32(os.StateKey.AUDIO_VOLUME_HALF_DB, -24));
    try testing.expect(try store.putString(os.StateKey.appKey(3, 1), "custom-val"));

    // No-op write does not re-dirty.
    try testing.expect(try store.commit(storage));
    try testing.expectEqual(os.SlotId.a, store.activeSlot());
    try testing.expectEqual(@as(u64, 1), store.generation);
    try testing.expect(!try store.putU32(os.StateKey.READER_LAST_PAGE, 142));
    try testing.expect(!try store.commit(storage));
    try testing.expectEqual(@as(u32, 1), mem.write_counts[0]);
    try testing.expectEqual(@as(u32, 0), mem.write_counts[1]);

    // Second mutation commits to Slot B (gen 2) for A/B wear leveling.
    try testing.expect(try store.putU32(os.StateKey.READER_LAST_PAGE, 143));
    try testing.expect(try store.commit(storage));
    try testing.expectEqual(os.SlotId.b, store.activeSlot());
    try testing.expectEqual(@as(u64, 2), store.generation);
    try testing.expectEqual(@as(u32, 1), mem.write_counts[0]);
    try testing.expectEqual(@as(u32, 1), mem.write_counts[1]);

    // Fresh mount selects higher generation (Slot B, gen 2) with all values intact.
    var reloaded = os.StateStore.init();
    const m1 = reloaded.mount(storage);
    try testing.expect(m1.slot_a_valid and m1.slot_b_valid);
    try testing.expectEqual(os.SlotId.b, m1.active_slot);
    try testing.expectEqual(@as(u64, 2), m1.generation);
    try testing.expect(!m1.recovered_torn_write);
    try testing.expectEqual(@as(u32, 143), reloaded.getU32(os.StateKey.READER_LAST_PAGE).?);
    try testing.expectEqual(@as(i32, -24), reloaded.getI32(os.StateKey.AUDIO_VOLUME_HALF_DB).?);
    try testing.expectEqualStrings("reader", reloaded.getString(os.StateKey.LAST_APP_ID).?);
    try testing.expectEqualStrings("custom-val", reloaded.getString(os.StateKey.appKey(3, 1)).?);

    // Delete works and commits to Slot A (gen 3).
    try testing.expect(reloaded.delete(os.StateKey.appKey(3, 1)));
    try testing.expect(try reloaded.commit(storage));
    try testing.expectEqual(os.SlotId.a, reloaded.activeSlot());
    try testing.expect(reloaded.getString(os.StateKey.appKey(3, 1)) == null);
}

test "StateStore torn-write fuzz sweep recovers previous generation at every cut byte" {
    var mem = os.MemorySlotStorage{};
    const storage = mem.storage();

    var store = os.StateStore.init();
    _ = try store.putString(os.StateKey.LAST_APP_ID, "reader");
    _ = try store.putU32(os.StateKey.READER_LAST_PAGE, 55);
    _ = try store.putU32(os.StateKey.THEME_MODE, 1);
    try testing.expect(try store.commit(storage)); // Slot A = gen 1

    // Measure encoded size for gen 2.
    _ = try store.putU32(os.StateKey.READER_LAST_PAGE, 99);
    var probe_buf: [os.state_store_mod.MAX_SLOT_BYTES]u8 = undefined;
    const total_len = try store.encodeSlot(2, &probe_buf);

    // Sweep EVERY possible power-loss tear point from 0 .. total_len - 1 bytes!
    var tear: usize = 0;
    while (tear < total_len) : (tear += 1) {
        mem.next_write_tear_bytes = tear;
        try testing.expectError(os.Error.BackendFailed, store.commit(storage));

        // Mount fresh instance: MUST recover clean Slot A (gen 1, page = 55).
        var recovered = os.StateStore.init();
        const rep = recovered.mount(storage);
        try testing.expect(rep.slot_a_valid);
        try testing.expect(!rep.slot_b_valid);
        try testing.expectEqual(os.SlotId.a, rep.active_slot);
        try testing.expectEqual(@as(u64, 1), rep.generation);
        try testing.expect(rep.recovered_torn_write);
        try testing.expectEqual(@as(u32, 55), recovered.getU32(os.StateKey.READER_LAST_PAGE).?);
        try testing.expectEqualStrings("reader", recovered.getString(os.StateKey.LAST_APP_ID).?);
    }

    // Corrupting the older slot byte while newer slot is intact also recovers cleanly.
    mem.next_write_tear_bytes = null;
    try testing.expect(try store.commit(storage)); // Slot B = gen 2 (page = 99)
    mem.corruptSlotByte(.a, 12);
    var check_b = os.StateStore.init();
    const rep_b = check_b.mount(storage);
    try testing.expect(!rep_b.slot_a_valid);
    try testing.expect(rep_b.slot_b_valid);
    try testing.expectEqual(@as(u64, 2), rep_b.generation);
    try testing.expectEqual(@as(u32, 99), check_b.getU32(os.StateKey.READER_LAST_PAGE).?);
}

test "StateStore handles double-slot corruption gracefully without panic" {
    var mem = os.MemorySlotStorage{};
    const storage = mem.storage();

    var store = os.StateStore.init();
    _ = try store.putU32(os.StateKey.THEME_MODE, 1);
    _ = try store.commit(storage);
    _ = try store.putU32(os.StateKey.THEME_MODE, 0);
    _ = try store.commit(storage);

    mem.corruptSlotByte(.a, 20);
    mem.corruptSlotByte(.b, 20);

    var clean = os.StateStore.init();
    const rep = clean.mount(storage);
    try testing.expect(!rep.slot_a_valid and !rep.slot_b_valid);
    try testing.expectEqual(@as(u64, 0), rep.generation);
    try testing.expectEqual(@as(usize, 0), clean.count());
}
