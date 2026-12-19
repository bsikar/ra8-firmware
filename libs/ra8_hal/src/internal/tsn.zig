//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! On-die temperature sensor maths (HUM Ch 55). Pure helpers; the HAL export
//! and register access live in tsn.zig (RA8FW-577).

pub const ctrl_base: usize = 0x40235000;
pub const cal_base: usize = 0x02C1EDA0;
/// TEMPRCR (SYSC + 0xADC, HUM Ch 6.2.9 p 264) and TEMPRLR (SYSC + 0xAE0, HUM Ch 6.2.10 p 265).
pub const temprcr_addr: usize = 0x4001EADC;
pub const temprlr_addr: usize = 0x4001EAE0;
pub const temprcr_tsnkeep: u8 = 1 << 3;
pub const temprlr_lock: u8 = 1 << 0;

/// HUM Ch 55.2.1 "TSCR" p 3498: bit 4 = TSOE (output to ADC16H), bit 7 = TSEN (sensor start).
pub const tscr_tsoe: u8 = 1 << 4;
pub const tscr_tsen: u8 = 1 << 7;
pub const tscr_all: u8 = tscr_tsen | tscr_tsoe;
pub const code_mask: u16 = 0x0FFF;

pub const temp_high_125: i16 = 125;
pub const temp_high_105: i16 = 105;
pub const temp_low_n40: i16 = -40;
/// tTSTBL floor, HUM Ch 55.3.2 Figure 55.2.
pub const min_stab_us: u16 = 30;
pub const busy_loops_per_us: u16 = 1000;

pub const avcc_uv: i64 = 3_300_000;
pub const full_scale: i64 = 4096;
pub const uv_per_mv: i64 = 1000;

/// MSTPD22 (k_ra8_mstp_reg_d = 3).
pub const mstp_id: u16 = (3 << 8) | 22;
/// k_ra8_adc_chan_temperature (CNVCS = 0x64).
pub const adc_chan_temperature: u8 = 0x64;

/// Mirror of ra8_tsn_config_t (ra8_tsn_cal_temp_t is enum : int16_t).
pub const Config = extern struct {
    high_ref_degc: i16,
    low_ref_degc: i16,
    stab_us: u16,
};

pub fn configOk(cfg: Config) bool {
    const high_ok = cfg.high_ref_degc == temp_high_125 or cfg.high_ref_degc == temp_high_105;
    return high_ok and cfg.low_ref_degc == temp_low_n40 and cfg.stab_us >= min_stab_us;
}

pub fn maskCode(raw: u16) u16 {
    return raw & code_mask;
}

fn toUv(code: u32) i64 {
    return @divTrunc(avcc_uv * @as(i64, code), full_scale);
}

/// Two-point line through the factory trim (HUM 55.3.1), in milli-degC.
/// Null when both trim codes match, so no slope is computable.
pub fn convert(raw: u16, cal_hi_word: u32, cal_lo_word: u32, high_degc: i16, low_degc: i16) ?i32 {
    const cal_hi = cal_hi_word & code_mask;
    const cal_lo = cal_lo_word & code_mask;
    if (cal_hi == cal_lo) return null;
    const v1 = toUv(cal_hi);
    const v2 = toUv(cal_lo);
    const vs = toUv(raw);
    const t1 = @as(i64, high_degc) * uv_per_mv;
    const t2 = @as(i64, low_degc) * uv_per_mv;
    const result = @divTrunc((vs - v1) * (t1 - t2), v1 - v2) + t1;
    return @truncate(result);
}

// --- tests ---

const std = @import("std");
const tsn = @This();

test "Config mirrors ra8_tsn_config_t" {
    try std.testing.expectEqual(@as(usize, 6), @sizeOf(tsn.Config));
    try std.testing.expectEqual(@as(usize, 4), @offsetOf(tsn.Config, "stab_us"));
}

test "configOk accepts only the factory references and a 30 us floor" {
    try std.testing.expect(tsn.configOk(.{ .high_ref_degc = 125, .low_ref_degc = -40, .stab_us = 30 }));
    try std.testing.expect(tsn.configOk(.{ .high_ref_degc = 105, .low_ref_degc = -40, .stab_us = 100 }));
    try std.testing.expect(!tsn.configOk(.{ .high_ref_degc = 95, .low_ref_degc = -40, .stab_us = 30 }));
    try std.testing.expect(!tsn.configOk(.{ .high_ref_degc = 125, .low_ref_degc = -20, .stab_us = 30 }));
    try std.testing.expect(!tsn.configOk(.{ .high_ref_degc = 125, .low_ref_degc = -40, .stab_us = 29 }));
}

test "maskCode keeps 12 bits" {
    try std.testing.expectEqual(@as(u16, 0x0ABC), tsn.maskCode(0xFABC));
}

test "convert hits both trim points exactly" {
    try std.testing.expectEqual(@as(i32, 125_000), tsn.convert(3000, 3000, 1000, 125, -40).?);
    try std.testing.expectEqual(@as(i32, -40_000), tsn.convert(1000, 3000, 1000, 125, -40).?);
}

test "convert interpolates and masks the trim words" {
    // Midpoint code 2000 sits halfway between -40 and 125: 42.5 degC.
    try std.testing.expectEqual(@as(i32, 42_500), tsn.convert(2000, 0xF000_0BB8, 0x0000_03E8, 125, -40).?);
}

test "convert truncates toward zero like the C" {
    const want: i64 = @divTrunc((tsnUv(1) - tsnUv(3000)) * (125_000 + 40_000), tsnUv(3000) - tsnUv(1001)) + 125_000;
    try std.testing.expectEqual(@as(i32, @intCast(want)), tsn.convert(1, 3000, 1001, 125, -40).?);
}

fn tsnUv(code: i64) i64 {
    return @divTrunc(3_300_000 * code, 4096);
}

test "TSCR bit masks match HUM Ch 55.2.1 (TSOE=bit 4, TSEN=bit 7)" {
    try std.testing.expectEqual(@as(u8, 0x10), tsn.tscr_tsoe);
    try std.testing.expectEqual(@as(u8, 0x80), tsn.tscr_tsen);
    try std.testing.expectEqual(@as(u8, 0x90), tsn.tscr_all);
}

test "convert refuses equal trim codes" {
    try std.testing.expect(tsn.convert(100, 0x1234, 0xF234, 125, -40) == null);
}
