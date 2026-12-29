//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure core of the ST LSM6DSO 6-DoF IMU driver: register addresses, the
//! CTRL1_XL / CTRL2_G bit-field encoders, the little-endian sample decoders,
//! the temperature conversion and the FIFO depth arithmetic.
//!
//! Nothing here touches the transport. Every register citation points at
//! LSM6DSO DS12140 Rev 4 (Sept 2019).

const std = @import("std");

/// Three-axis raw sample (`fw_lsm6dso_xyz_t`).
pub const Xyz = extern struct {
    x: i16 = 0,
    y: i16 = 0,
    z: i16 = 0,
};

// Register addresses this driver touches (DS12140 sec 9.x).
pub const reg_who_am_i: u8 = 0x0F;
pub const reg_ctrl1_xl: u8 = 0x10;
pub const reg_ctrl2_g: u8 = 0x11;
pub const reg_out_temp_l: u8 = 0x20;
pub const reg_outx_l_g: u8 = 0x22;
pub const reg_outx_l_a: u8 = 0x28;
pub const reg_fifo_status1: u8 = 0x3A;
pub const reg_fifo_data_out: u8 = 0x78;

/// WHO_AM_I reply of a genuine LSM6DSO (DS12140 sec 9.11).
pub const who_am_i_value: u8 = 0x6C;

// Field masks and shifts shared by CTRL1_XL (sec 9.12) and CTRL2_G (sec 9.13).
pub const mask_odr: u8 = 0xF0;
pub const mask_fs_xl: u8 = 0x0C;
pub const mask_fs_g_full: u8 = 0x0E;
pub const mask_nibble: u8 = 0x0F;
pub const mask_diff_fifo_hi: u8 = 0x03;
pub const shift_odr: u3 = 4;
pub const shift_fs_xl: u3 = 2;
pub const shift_fs_g: u3 = 2;
pub const shift_fs_125: u3 = 1;

// Highest accepted enumerator of each configuration enum.
pub const xl_fs_cap: u8 = 0x03; // k_lsm6dso_xl_fs_8g
pub const g_fs_cap: u8 = 0x04; // k_lsm6dso_g_fs_2000dps
pub const odr_cap: u8 = 0x0A; // k_lsm6dso_odr_6660hz

// Gyro full-scale enumerators that the FS encoder branches on.
pub const g_fs_125dps: u8 = 0x00;
pub const g_fs_250dps: u8 = 0x01;

// Burst sizes.
pub const xyz_burst_bytes: u32 = 6; // 3 axes * 2 bytes (sec 9.29 / 9.35)
pub const temp_burst_bytes: u32 = 2; // OUT_TEMP_L + OUT_TEMP_H (sec 9.27)
pub const fifo_status_bytes: u32 = 2; // FIFO_STATUS1 + FIFO_STATUS2 (sec 9.44)
pub const fifo_bytes_word: u32 = 7; // TAG + 6 sample bytes (sec 9.7)

// Temperature conversion, DS12140 sec 4.3: T[degC] = raw / 256 + 25.
pub const temp_offset_centi_c: i32 = 2500;
pub const temp_scale_num: i32 = 100;
pub const temp_scale_den: i32 = 256;

/// Compose the FS_G + FS_125 sub-field [3:1] of CTRL2_G, pre-shifted.
///
/// DS12140 Table 47: FS_125 (bit 1) wins outright and leaves FS_G[1:0] a
/// don't-care; the wider scales map 250/500/1000/2000 dps onto FS_G 0..3 by
/// subtracting the 125 dps slot.
pub fn gyroFsBits(fs: u8) u8 {
    if (fs == g_fs_125dps) {
        return @as(u8, 1) << shift_fs_125;
    }
    const fs_g_field: u8 = fs -% g_fs_250dps;
    return (fs_g_field & 0x03) << shift_fs_g;
}

/// Merge an accel full-scale code into a live CTRL1_XL byte (FS_XL[3:2]).
pub fn accelFsMerge(current: u8, fs: u8) u8 {
    return (current & ~mask_fs_xl) | ((fs & 0x03) << shift_fs_xl);
}

/// Merge a gyro full-scale code into a live CTRL2_G byte (FS_G + FS_125).
pub fn gyroFsMerge(current: u8, fs: u8) u8 {
    return (current & ~mask_fs_g_full) | gyroFsBits(fs);
}

/// Pre-shift an ODR code into bits [7:4].
pub fn odrBits(odr: u8) u8 {
    return (odr & mask_nibble) << shift_odr;
}

/// Merge a pre-shifted ODR nibble into a live CTRL byte, keeping [3:0].
pub fn odrMerge(current: u8, odr_bits: u8) u8 {
    return (current & ~mask_odr) | odr_bits;
}

/// Combine a little-endian two's-complement pair into a signed sample.
pub fn combineLe(low: u8, high: u8) i16 {
    const raw: u16 = (@as(u16, high) << 8) | @as(u16, low);
    return @bitCast(raw);
}

/// Unpack a 6-byte XYZ burst (X_L, X_H, Y_L, Y_H, Z_L, Z_H).
pub fn unpackXyz(bytes: *const [6]u8) Xyz {
    return .{
        .x = combineLe(bytes[0], bytes[1]),
        .y = combineLe(bytes[2], bytes[3]),
        .z = combineLe(bytes[4], bytes[5]),
    };
}

/// Convert a raw OUT_TEMP sample into centi-degrees Celsius.
///
/// Integer division truncates toward zero, matching the C's `/` on int32.
pub fn tempCentiC(raw: i16) i32 {
    return @divTrunc(@as(i32, raw) * temp_scale_num, temp_scale_den) + temp_offset_centi_c;
}

/// Extract DIFF_FIFO[9:0] from FIFO_STATUS1 + FIFO_STATUS2 (sec 9.44 / 9.45).
pub fn fifoDepth(status1: u8, status2: u8) u32 {
    return @as(u32, status1) | (@as(u32, status2 & mask_diff_fifo_hi) << 8);
}

/// Clamp the live FIFO depth to the caller's word cap.
pub fn wordsToRead(live: u32, max_words: u32) u32 {
    return if (live > max_words) max_words else live;
}

/// Byte span of `n_words` FIFO records. Wrapping matches the C's uint32_t
/// multiply; the 10-bit depth field caps the real value at 7161 bytes.
pub fn fifoTotalBytes(n_words: u32) u32 {
    return n_words * fifo_bytes_word;
}

test "CTRL bitfields, little-endian XYZ unpacking, temperature, and FIFO depth math" {
    try std.testing.expectEqual(@as(u8, 0x02), gyroFsBits(g_fs_125dps));
    try std.testing.expectEqual(@as(u8, 0x00), gyroFsBits(g_fs_250dps));
    try std.testing.expectEqual(@as(u8, 0x0C), gyroFsBits(g_fs_cap));
    try std.testing.expectEqual(@as(u8, 0xA4), odrMerge(0x04, odrBits(0x0A)));

    const xyz = unpackXyz(&.{ 0x01, 0x00, 0xFF, 0xFF, 0x00, 0x80 });
    try std.testing.expectEqual(@as(i16, 1), xyz.x);
    try std.testing.expectEqual(@as(i16, -1), xyz.y);
    try std.testing.expectEqual(@as(i16, -32768), xyz.z);

    try std.testing.expectEqual(@as(i32, 2500), tempCentiC(0));
    try std.testing.expectEqual(@as(i32, 2600), tempCentiC(256));
    try std.testing.expectEqual(@as(u32, 0x3FF), fifoDepth(0xFF, 0xFF));
    try std.testing.expectEqual(@as(u32, 4), wordsToRead(12, 4));
    try std.testing.expectEqual(@as(u32, 28), fifoTotalBytes(4));
}

const implementation = @This();
const testing = std.testing;

test "gyro FS: 125 dps takes the FS_125 bit and no FS_G field" {
    try testing.expectEqual(@as(u8, 0x02), implementation.gyroFsBits(0x00));
}

test "gyro FS: 250 dps encodes FS_G = 0 with FS_125 clear" {
    try testing.expectEqual(@as(u8, 0x00), implementation.gyroFsBits(0x01));
}

test "gyro FS: 500 dps encodes FS_G = 1" {
    try testing.expectEqual(@as(u8, 0x04), implementation.gyroFsBits(0x02));
}

test "gyro FS: 1000 dps encodes FS_G = 2" {
    try testing.expectEqual(@as(u8, 0x08), implementation.gyroFsBits(0x03));
}

test "gyro FS: 2000 dps encodes FS_G = 3" {
    try testing.expectEqual(@as(u8, 0x0C), implementation.gyroFsBits(0x04));
}

test "gyro FS: every accepted code lands inside bits [3:1]" {
    var fs: u8 = 0;
    while (fs <= implementation.g_fs_cap) : (fs += 1) {
        const bits = implementation.gyroFsBits(fs);
        try testing.expectEqual(@as(u8, 0), bits & ~implementation.mask_fs_g_full);
    }
}

test "accel FS merge keeps the ODR nibble and the untouched low bits" {
    // ODR = 4 (104 Hz) pre-seeded, FS_XL currently 0b11.
    const merged = implementation.accelFsMerge(0x4D, 0x02);
    try testing.expectEqual(@as(u8, 0x49), merged);
}

test "accel FS merge masks the code down to two bits" {
    try testing.expectEqual(@as(u8, 0x0C), implementation.accelFsMerge(0x00, 0x07));
}

test "accel FS merge writes 2 g as an all-clear field" {
    try testing.expectEqual(@as(u8, 0xF0), implementation.accelFsMerge(0xFC, 0x00));
}

test "gyro FS merge clears FS_G and FS_125 before OR-ing the new field" {
    // CTRL2_G holding ODR 5, FS_G = 3, FS_125 = 1 -> retarget at 250 dps.
    try testing.expectEqual(@as(u8, 0x50), implementation.gyroFsMerge(0x5E, 0x01));
}

test "gyro FS merge preserves the ODR nibble when selecting 125 dps" {
    try testing.expectEqual(@as(u8, 0xA2), implementation.gyroFsMerge(0xA0, 0x00));
}

test "ODR bits shift the code into [7:4]" {
    try testing.expectEqual(@as(u8, 0xA0), implementation.odrBits(0x0A));
    try testing.expectEqual(@as(u8, 0x10), implementation.odrBits(0x01));
    try testing.expectEqual(@as(u8, 0x00), implementation.odrBits(0x00));
}

test "ODR bits mask the code to a nibble" {
    try testing.expectEqual(@as(u8, 0x30), implementation.odrBits(0xF3));
}

test "ODR merge replaces [7:4] and keeps [3:0]" {
    try testing.expectEqual(@as(u8, 0x6C), implementation.odrMerge(0x2C, 0x60));
}

test "ODR merge to power-down clears the nibble only" {
    try testing.expectEqual(@as(u8, 0x0E), implementation.odrMerge(0xFE, 0x00));
}

test "ODR merge over a full sweep never disturbs the low nibble" {
    var odr: u8 = 0;
    while (odr <= implementation.odr_cap) : (odr += 1) {
        const merged = implementation.odrMerge(0x0D, implementation.odrBits(odr));
        try testing.expectEqual(@as(u8, 0x0D), merged & implementation.mask_nibble);
        try testing.expectEqual(odr, merged >> 4);
    }
}

test "little-endian combine: positive sample" {
    try testing.expectEqual(@as(i16, 0x1234), implementation.combineLe(0x34, 0x12));
}

test "little-endian combine: minus one" {
    try testing.expectEqual(@as(i16, -1), implementation.combineLe(0xFF, 0xFF));
}

test "little-endian combine: most negative sample" {
    try testing.expectEqual(@as(i16, -32768), implementation.combineLe(0x00, 0x80));
}

test "little-endian combine: most positive sample" {
    try testing.expectEqual(@as(i16, 32767), implementation.combineLe(0xFF, 0x7F));
}

test "little-endian combine: zero" {
    try testing.expectEqual(@as(i16, 0), implementation.combineLe(0x00, 0x00));
}

test "XYZ unpack reads the three axes in burst order" {
    const bytes = [6]u8{ 0x34, 0x12, 0xFF, 0xFF, 0x00, 0x80 };
    const sample = implementation.unpackXyz(&bytes);
    try testing.expectEqual(@as(i16, 0x1234), sample.x);
    try testing.expectEqual(@as(i16, -1), sample.y);
    try testing.expectEqual(@as(i16, -32768), sample.z);
}

test "XYZ unpack of an all-zero burst is the origin" {
    const bytes: [6]u8 = @splat(0);
    const sample = implementation.unpackXyz(&bytes);
    try testing.expectEqual(@as(i16, 0), sample.x);
    try testing.expectEqual(@as(i16, 0), sample.y);
    try testing.expectEqual(@as(i16, 0), sample.z);
}

test "temperature: raw zero is the +25 C zero offset" {
    try testing.expectEqual(@as(i32, 2500), implementation.tempCentiC(0));
}

test "temperature: one full LSB step is +1 C" {
    try testing.expectEqual(@as(i32, 2600), implementation.tempCentiC(256));
}

test "temperature: negative raw sits below the offset" {
    try testing.expectEqual(@as(i32, 2400), implementation.tempCentiC(-256));
}

test "temperature: division truncates toward zero on both signs" {
    try testing.expectEqual(@as(i32, 2500), implementation.tempCentiC(1));
    try testing.expectEqual(@as(i32, 2500), implementation.tempCentiC(-1));
}

test "temperature: extremes stay in range" {
    try testing.expectEqual(@as(i32, 2500 + 12799), implementation.tempCentiC(32767));
    try testing.expectEqual(@as(i32, 2500 - 12800), implementation.tempCentiC(-32768));
}

test "FIFO depth combines the low byte with the status2 nibble" {
    try testing.expectEqual(@as(u32, 0x123), implementation.fifoDepth(0x23, 0x01));
}

test "FIFO depth ignores reserved and flag bits above DIFF_FIFO[9:8]" {
    try testing.expectEqual(@as(u32, 0x2AA), implementation.fifoDepth(0xAA, 0xF2));
    try testing.expectEqual(@as(u32, 0x000), implementation.fifoDepth(0x00, 0xFC));
    try testing.expectEqual(@as(u32, 0x3FF), implementation.fifoDepth(0xFF, 0xFF));
}

test "FIFO depth saturates the 10-bit field at 1023" {
    try testing.expectEqual(@as(u32, 1023), implementation.fifoDepth(0xFF, 0x03));
}

test "FIFO depth of an empty FIFO is zero" {
    try testing.expectEqual(@as(u32, 0), implementation.fifoDepth(0x00, 0xF0));
}

test "words to read clamps the live depth to the caller cap" {
    try testing.expectEqual(@as(u32, 4), implementation.wordsToRead(9, 4));
}

test "words to read passes a shallow FIFO through untouched" {
    try testing.expectEqual(@as(u32, 3), implementation.wordsToRead(3, 128));
}

test "words to read: equal depth and cap reads everything" {
    try testing.expectEqual(@as(u32, 7), implementation.wordsToRead(7, 7));
}

test "words to read: an empty FIFO reads nothing" {
    try testing.expectEqual(@as(u32, 0), implementation.wordsToRead(0, 128));
}

test "FIFO byte span is seven bytes per record" {
    try testing.expectEqual(@as(u32, 7), implementation.fifoTotalBytes(1));
    try testing.expectEqual(@as(u32, 896), implementation.fifoTotalBytes(128));
    try testing.expectEqual(@as(u32, 7161), implementation.fifoTotalBytes(1023));
}

test "register map matches DS12140" {
    try testing.expectEqual(@as(u8, 0x0F), implementation.reg_who_am_i);
    try testing.expectEqual(@as(u8, 0x10), implementation.reg_ctrl1_xl);
    try testing.expectEqual(@as(u8, 0x11), implementation.reg_ctrl2_g);
    try testing.expectEqual(@as(u8, 0x20), implementation.reg_out_temp_l);
    try testing.expectEqual(@as(u8, 0x22), implementation.reg_outx_l_g);
    try testing.expectEqual(@as(u8, 0x28), implementation.reg_outx_l_a);
    try testing.expectEqual(@as(u8, 0x3A), implementation.reg_fifo_status1);
    try testing.expectEqual(@as(u8, 0x78), implementation.reg_fifo_data_out);
    try testing.expectEqual(@as(u8, 0x6C), implementation.who_am_i_value);
}
