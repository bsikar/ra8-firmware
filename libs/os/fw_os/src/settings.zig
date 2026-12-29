//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap typed settings store with deterministic CRC32 binary persistence
//! and an optional flash/SD storage backend hook.

const std = @import("std");
const types = @import("types.zig");

const Error = types.Error;

pub const STORAGE_MAGIC: u32 = 0x534F5746; // "FWOS" LE
pub const STORAGE_VERSION: u16 = 1;
pub const MAX_STRING_LEN: usize = 32;

pub const SettingKey = enum(u8) {
    frontlight_warm = 0,
    frontlight_cool = 1,
    frontlight_enabled = 2,
    epd_gc16_cadence = 3,
    auto_sleep_sec = 4,
    wifi_enabled = 5,
    bt_enabled = 6,
    reader_font_size = 7,
    reader_line_spacing = 8,
    reader_margin_px = 9,
    reader_rtl_default = 10,
    audio_volume_half_db = 11,
    audio_route = 12,
    audio_amp_mode = 13,
    audio_crossfeed = 14,
    audio_loudness_norm = 15,
    audio_eq_preset = 16,
    custom_0 = 17,
    custom_1 = 18,
    custom_2 = 19,
    custom_3 = 20,
    custom_4 = 21,
    custom_5 = 22,
    custom_6 = 23,
    custom_7 = 24,
    custom_str_0 = 25,
    custom_str_1 = 26,
    custom_str_2 = 27,
    custom_str_3 = 28,
};

pub const KEY_COUNT: usize = @backingInt(SettingKey.custom_str_3) + 1;

pub const ValueKind = enum(u8) {
    u32_val = 0,
    i32_val = 1,
    bool_val = 2,
    str_val = 3,
};

pub const SettingValue = struct {
    kind: ValueKind = .u32_val,
    u32_data: u32 = 0,
    i32_data: i32 = 0,
    bool_data: bool = false,
    str_buf: [MAX_STRING_LEN]u8 = @splat(0),
    str_len: u8 = 0,

    pub fn fromU32(v: u32) SettingValue {
        return .{ .kind = .u32_val, .u32_data = v };
    }

    pub fn fromI32(v: i32) SettingValue {
        return .{ .kind = .i32_val, .i32_data = v };
    }

    pub fn fromBool(v: bool) SettingValue {
        return .{ .kind = .bool_val, .bool_data = v };
    }

    pub fn fromString(s: []const u8) SettingValue {
        var out = SettingValue{ .kind = .str_val };
        const n: usize = @min(s.len, MAX_STRING_LEN);
        @memcpy(out.str_buf[0..n], s[0..n]);
        out.str_len = @intCast(n);
        return out;
    }

    pub fn asSlice(self: *const SettingValue) []const u8 {
        return self.str_buf[0..self.str_len];
    }

    pub fn eql(self: *const SettingValue, other: *const SettingValue) bool {
        if (self.kind != other.kind) return false;
        return switch (self.kind) {
            .u32_val => self.u32_data == other.u32_data,
            .i32_val => self.i32_data == other.i32_data,
            .bool_val => self.bool_data == other.bool_data,
            .str_val => std.mem.eql(u8, self.asSlice(), other.asSlice()),
        };
    }
};

pub const SettingsBackend = struct {
    ptr: *anyopaque,
    load: ?*const fn (ptr: *anyopaque, out_buf: []u8) Error!usize = null,
    save: ?*const fn (ptr: *anyopaque, data: []const u8) Error!void = null,
};

pub const SettingsStore = struct {
    entries: [KEY_COUNT]SettingValue = defaultEntries(),
    dirty: bool = false,
    backend: ?SettingsBackend = null,

    pub fn init(backend: ?SettingsBackend) SettingsStore {
        return .{
            .entries = defaultEntries(),
            .dirty = false,
            .backend = backend,
        };
    }

    pub fn resetDefaults(self: *SettingsStore) void {
        self.entries = defaultEntries();
        self.dirty = true;
    }

    pub fn isDirty(self: *const SettingsStore) bool {
        return self.dirty;
    }

    pub fn getU32(self: *const SettingsStore, key: SettingKey) u32 {
        return self.entries[@backingInt(key)].u32_data;
    }

    pub fn setU32(self: *SettingsStore, key: SettingKey, value: u32) bool {
        const next = SettingValue.fromU32(value);
        const slot = &self.entries[@backingInt(key)];
        if (slot.eql(&next)) return false;
        slot.* = next;
        self.dirty = true;
        return true;
    }

    pub fn getI32(self: *const SettingsStore, key: SettingKey) i32 {
        return self.entries[@backingInt(key)].i32_data;
    }

    pub fn setI32(self: *SettingsStore, key: SettingKey, value: i32) bool {
        const next = SettingValue.fromI32(value);
        const slot = &self.entries[@backingInt(key)];
        if (slot.eql(&next)) return false;
        slot.* = next;
        self.dirty = true;
        return true;
    }

    pub fn getBool(self: *const SettingsStore, key: SettingKey) bool {
        return self.entries[@backingInt(key)].bool_data;
    }

    pub fn setBool(self: *SettingsStore, key: SettingKey, value: bool) bool {
        const next = SettingValue.fromBool(value);
        const slot = &self.entries[@backingInt(key)];
        if (slot.eql(&next)) return false;
        slot.* = next;
        self.dirty = true;
        return true;
    }

    pub fn getString(self: *const SettingsStore, key: SettingKey) []const u8 {
        return self.entries[@backingInt(key)].asSlice();
    }

    pub fn setString(self: *SettingsStore, key: SettingKey, value: []const u8) bool {
        const next = SettingValue.fromString(value);
        const slot = &self.entries[@backingInt(key)];
        if (slot.eql(&next)) return false;
        slot.* = next;
        self.dirty = true;
        return true;
    }

    /// Maximum encoded byte length for all keys plus header and CRC32 trailer.
    pub const MAX_ENCODED_BYTES: usize = 8 + KEY_COUNT * (2 + 4 + MAX_STRING_LEN) + 4;

    /// Serialize all settings into a caller-owned buffer with CRC32 integrity check.
    pub fn serialize(self: *const SettingsStore, out: []u8) Error!usize {
        var pos: usize = 0;
        if (out.len < 8 + 4) return Error.BufferTooSmall;
        std.mem.writeInt(u32, out[pos..][0..4], STORAGE_MAGIC, .little);
        pos += 4;
        std.mem.writeInt(u16, out[pos..][0..2], STORAGE_VERSION, .little);
        pos += 2;
        std.mem.writeInt(u16, out[pos..][0..2], @intCast(KEY_COUNT), .little);
        pos += 2;

        for (self.entries, 0..) |entry, idx| {
            const payload_len: usize = switch (entry.kind) {
                .u32_val, .i32_val => 4,
                .bool_val => 1,
                .str_val => 1 + @as(usize, entry.str_len),
            };
            if (2 + payload_len + 4 > out.len - pos) return Error.BufferTooSmall;
            out[pos] = @intCast(idx);
            out[pos + 1] = @backingInt(entry.kind);
            pos += 2;

            switch (entry.kind) {
                .u32_val => {
                    std.mem.writeInt(u32, out[pos..][0..4], entry.u32_data, .little);
                    pos += 4;
                },
                .i32_val => {
                    std.mem.writeInt(i32, out[pos..][0..4], entry.i32_data, .little);
                    pos += 4;
                },
                .bool_val => {
                    out[pos] = if (entry.bool_data) 1 else 0;
                    pos += 1;
                },
                .str_val => {
                    out[pos] = entry.str_len;
                    pos += 1;
                    @memcpy(out[pos..][0..entry.str_len], entry.str_buf[0..entry.str_len]);
                    pos += entry.str_len;
                },
            }
        }

        const crc = std.hash.Crc32.hash(out[0..pos]);
        std.mem.writeInt(u32, out[pos..][0..4], crc, .little);
        pos += 4;
        return pos;
    }

    /// Validate CRC32 and restore settings atomically (leaves current state untouched on error).
    pub fn deserialize(self: *SettingsStore, data: []const u8) Error!void {
        if (data.len < 12) return Error.CorruptData;
        const payload_end = data.len - 4;
        const expected_crc = std.mem.readInt(u32, data[payload_end..][0..4], .little);
        const actual_crc = std.hash.Crc32.hash(data[0..payload_end]);
        if (expected_crc != actual_crc) return Error.CorruptData;

        const magic = std.mem.readInt(u32, data[0..4], .little);
        const version = std.mem.readInt(u16, data[4..6], .little);
        const count = std.mem.readInt(u16, data[6..8], .little);
        if (magic != STORAGE_MAGIC or version != STORAGE_VERSION) return Error.CorruptData;

        var staging = defaultEntries();
        var pos: usize = 8;
        var seen: usize = 0;
        while (seen < count) : (seen += 1) {
            if (payload_end - pos < 2) return Error.CorruptData;
            const key_raw = data[pos];
            const kind_raw = data[pos + 1];
            pos += 2;
            const kind: ValueKind = switch (kind_raw) {
                0 => .u32_val,
                1 => .i32_val,
                2 => .bool_val,
                3 => .str_val,
                else => return Error.CorruptData,
            };

            const val: SettingValue = switch (kind) {
                .u32_val => blk: {
                    if (payload_end - pos < 4) return Error.CorruptData;
                    const v = std.mem.readInt(u32, data[pos..][0..4], .little);
                    pos += 4;
                    break :blk SettingValue.fromU32(v);
                },
                .i32_val => blk: {
                    if (payload_end - pos < 4) return Error.CorruptData;
                    const v = std.mem.readInt(i32, data[pos..][0..4], .little);
                    pos += 4;
                    break :blk SettingValue.fromI32(v);
                },
                .bool_val => blk: {
                    if (payload_end - pos < 1) return Error.CorruptData;
                    const b = data[pos];
                    if (b > 1) return Error.CorruptData;
                    pos += 1;
                    break :blk SettingValue.fromBool(b == 1);
                },
                .str_val => blk: {
                    if (payload_end - pos < 1) return Error.CorruptData;
                    const slen = data[pos];
                    pos += 1;
                    if (slen > MAX_STRING_LEN or payload_end - pos < slen) return Error.CorruptData;
                    const v = SettingValue.fromString(data[pos..][0..slen]);
                    pos += slen;
                    break :blk v;
                },
            };

            if (key_raw < KEY_COUNT) {
                staging[key_raw] = val;
            }
        }
        if (pos != payload_end) return Error.CorruptData;

        self.entries = staging;
        self.dirty = false;
    }

    pub fn loadFromBackend(self: *SettingsStore) Error!bool {
        const be = self.backend orelse return false;
        const load_fn = be.load orelse return false;
        var buf: [MAX_ENCODED_BYTES]u8 = undefined;
        const n = try load_fn(be.ptr, &buf);
        if (n == 0) return false;
        if (n > buf.len) return Error.CorruptData;
        try self.deserialize(buf[0..n]);
        return true;
    }

    pub fn saveToBackend(self: *SettingsStore) Error!bool {
        const be = self.backend orelse return false;
        const save_fn = be.save orelse return false;
        var buf: [MAX_ENCODED_BYTES]u8 = undefined;
        const n = try self.serialize(&buf);
        try save_fn(be.ptr, buf[0..n]);
        self.dirty = false;
        return true;
    }

    fn defaultEntries() [KEY_COUNT]SettingValue {
        var e: [KEY_COUNT]SettingValue = @splat(SettingValue.fromU32(0));
        e[@backingInt(SettingKey.frontlight_warm)] = SettingValue.fromU32(0);
        e[@backingInt(SettingKey.frontlight_cool)] = SettingValue.fromU32(0);
        e[@backingInt(SettingKey.frontlight_enabled)] = SettingValue.fromBool(false);
        e[@backingInt(SettingKey.epd_gc16_cadence)] = SettingValue.fromU32(12);
        e[@backingInt(SettingKey.auto_sleep_sec)] = SettingValue.fromU32(300);
        e[@backingInt(SettingKey.wifi_enabled)] = SettingValue.fromBool(false);
        e[@backingInt(SettingKey.bt_enabled)] = SettingValue.fromBool(false);
        e[@backingInt(SettingKey.reader_font_size)] = SettingValue.fromU32(20);
        e[@backingInt(SettingKey.reader_line_spacing)] = SettingValue.fromU32(135);
        e[@backingInt(SettingKey.reader_margin_px)] = SettingValue.fromU32(36);
        e[@backingInt(SettingKey.reader_rtl_default)] = SettingValue.fromBool(false);
        e[@backingInt(SettingKey.audio_volume_half_db)] = SettingValue.fromI32(-40);
        e[@backingInt(SettingKey.audio_route)] = SettingValue.fromU32(0);
        e[@backingInt(SettingKey.audio_amp_mode)] = SettingValue.fromU32(0);
        e[@backingInt(SettingKey.audio_crossfeed)] = SettingValue.fromBool(false);
        e[@backingInt(SettingKey.audio_loudness_norm)] = SettingValue.fromBool(false);
        e[@backingInt(SettingKey.audio_eq_preset)] = SettingValue.fromU32(0);
        e[@backingInt(SettingKey.custom_str_0)] = SettingValue.fromString("");
        e[@backingInt(SettingKey.custom_str_1)] = SettingValue.fromString("");
        e[@backingInt(SettingKey.custom_str_2)] = SettingValue.fromString("");
        e[@backingInt(SettingKey.custom_str_3)] = SettingValue.fromString("");
        return e;
    }
};

test "SettingsStore loadFromBackend rejects oversized return length without slice panic" {
    var dummy: u8 = 0;
    var store = SettingsStore.init(.{
        .ptr = &dummy,
        .load = struct {
            fn f(_: *anyopaque, _: []u8) Error!usize {
                return SettingsStore.MAX_ENCODED_BYTES + 64;
            }
        }.f,
        .save = null,
    });
    try std.testing.expectError(Error.CorruptData, store.loadFromBackend());
}

const testing = std.testing;
const os = @import("fw_os.zig");

test "SettingsStore typed get/set, dirty tracking, and factory reset" {
    var store = os.SettingsStore.init(null);
    try testing.expect(!store.isDirty());
    try testing.expectEqual(@as(u32, 12), store.getU32(.epd_gc16_cadence));
    try testing.expectEqual(@as(i32, -40), store.getI32(.audio_volume_half_db));
    try testing.expect(!store.getBool(.reader_rtl_default));

    // No-op write leaves dirty false.
    try testing.expect(!store.setU32(.epd_gc16_cadence, 12));
    try testing.expect(!store.isDirty());

    // Mutations mark dirty.
    try testing.expect(store.setU32(.epd_gc16_cadence, 8));
    try testing.expect(store.setI32(.audio_volume_half_db, -15));
    try testing.expect(store.setBool(.reader_rtl_default, true));
    try testing.expect(store.setString(.custom_str_0, "MyLibrary"));
    try testing.expect(store.isDirty());

    try testing.expectEqual(@as(u32, 8), store.getU32(.epd_gc16_cadence));
    try testing.expectEqual(@as(i32, -15), store.getI32(.audio_volume_half_db));
    try testing.expect(store.getBool(.reader_rtl_default));
    try testing.expectEqualStrings("MyLibrary", store.getString(.custom_str_0));

    store.resetDefaults();
    try testing.expectEqual(@as(u32, 12), store.getU32(.epd_gc16_cadence));
    try testing.expectEqualStrings("", store.getString(.custom_str_0));
}

test "SettingsStore CRC32 binary serialize/deserialize round-trip and corruption rejection" {
    var src = os.SettingsStore.init(null);
    _ = src.setU32(.frontlight_warm, 210);
    _ = src.setU32(.frontlight_cool, 45);
    _ = src.setBool(.frontlight_enabled, true);
    _ = src.setI32(.audio_volume_half_db, -22);
    _ = src.setString(.custom_str_1, "OPDS-Main");

    var small_buf: [8]u8 = undefined;
    try testing.expectError(os.Error.BufferTooSmall, src.serialize(&small_buf));

    var buf: [os.SettingsStore.MAX_ENCODED_BYTES]u8 = undefined;
    const len = try src.serialize(&buf);
    try testing.expect(len > 12);

    var dst = os.SettingsStore.init(null);
    try dst.deserialize(buf[0..len]);
    try testing.expect(!dst.isDirty());
    try testing.expectEqual(@as(u32, 210), dst.getU32(.frontlight_warm));
    try testing.expectEqual(@as(u32, 45), dst.getU32(.frontlight_cool));
    try testing.expect(dst.getBool(.frontlight_enabled));
    try testing.expectEqual(@as(i32, -22), dst.getI32(.audio_volume_half_db));
    try testing.expectEqualStrings("OPDS-Main", dst.getString(.custom_str_1));

    // Flipping any byte must fail CRC32 and leave `dst` untouched.
    buf[10] ^= 0xFF;
    try testing.expectError(os.Error.CorruptData, dst.deserialize(buf[0..len]));
    try testing.expectEqual(@as(u32, 210), dst.getU32(.frontlight_warm));

    // Truncated data fails cleanly.
    try testing.expectError(os.Error.CorruptData, dst.deserialize(buf[0..6]));
}

test "SettingsStore backend save and load round-trip" {
    const FlashMock = struct {
        data: [os.SettingsStore.MAX_ENCODED_BYTES]u8 = undefined,
        len: usize = 0,

        fn save(raw: *anyopaque, bytes: []const u8) os.Error!void {
            const self: *@This() = @ptrCast(@alignCast(raw));
            if (bytes.len > self.data.len) return os.Error.BufferTooSmall;
            @memcpy(self.data[0..bytes.len], bytes);
            self.len = bytes.len;
        }

        fn load(raw: *anyopaque, out: []u8) os.Error!usize {
            const self: *@This() = @ptrCast(@alignCast(raw));
            if (self.len > out.len) return os.Error.BufferTooSmall;
            @memcpy(out[0..self.len], self.data[0..self.len]);
            return self.len;
        }
    };

    var flash = FlashMock{};
    const backend = os.SettingsBackend{
        .ptr = @ptrCast(&flash),
        .save = FlashMock.save,
        .load = FlashMock.load,
    };

    var writer = os.SettingsStore.init(backend);
    _ = writer.setU32(.reader_font_size, 28);
    _ = writer.setString(.custom_str_2, "night");
    try testing.expect(try writer.saveToBackend());
    try testing.expect(!writer.isDirty());

    var reader = os.SettingsStore.init(backend);
    try testing.expect(try reader.loadFromBackend());
    try testing.expectEqual(@as(u32, 28), reader.getU32(.reader_font_size));
    try testing.expectEqualStrings("night", reader.getString(.custom_str_2));
}
