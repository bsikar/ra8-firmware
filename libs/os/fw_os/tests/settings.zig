//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const testing = std.testing;
const os = @import("fw_os");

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
