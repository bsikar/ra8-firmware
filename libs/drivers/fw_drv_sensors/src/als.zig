//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! TI OPT4001DTSR Ambient Light Sensor I2C driver (`0x44` on `I2C_SENS`,
//! 16-bit big-endian registers). Provides exact integer milli-lux decoding,
//! OPT4001 4-bit CRC validation, pure-integer EMA filtering with rapid jump
//! tracking, and a perceptual auto-frontlight brightness/CCT target curve for
//! dual cool/warm `TPS61165` LED drivers.

const std = @import("std");
const bus = @import("bus.zig");
const mock = @import("mock.zig");

pub const default_addr: u7 = 0x44;
pub const expected_device_id: u12 = 0x121;

/// TI OPT4001 16-bit big-endian register map.
pub const reg = struct {
    pub const result_h: u8 = 0x00;
    pub const result_l: u8 = 0x01;
    pub const threshold_l: u8 = 0x08;
    pub const threshold_h: u8 = 0x09;
    pub const config: u8 = 0x0A;
    pub const flags: u8 = 0x0B;
    pub const status_cfg: u8 = 0x0C;
    pub const device_id: u8 = 0x11;
};

pub const Error = bus.BusError || bus.GpioError || error{
    UnexpectedDeviceId,
    CrcMismatch,
    InvalidConfig,
};

pub const OperatingMode = enum(u2) {
    power_down = 0,
    forced_one_shot = 1,
    continuous = 3,
};

pub const ConversionTime = enum(u4) {
    us600 = 0,
    ms1 = 1,
    ms1_8 = 2,
    ms3_4 = 3,
    ms6_5 = 4,
    ms12_7 = 5,
    ms25 = 6,
    ms50 = 7,
    ms100 = 8,
    ms200 = 9,
    ms400 = 10,
    ms800 = 11,
};

pub const Config = struct {
    quick_wake: bool = false,
    /// `0b1100` (12) selects hardware auto-range.
    range: u4 = 0b1100,
    conv_time: ConversionTime = .ms100,
    mode: OperatingMode = .continuous,
    latch_int: bool = true,
    int_active_high: bool = false,
    fault_count: u2 = 0,

    pub fn encode(self: Config) u16 {
        return (@as(u16, @intFromBool(self.quick_wake)) << 15) |
            (@as(u16, self.range) << 10) |
            (@as(u16, @backingInt(self.conv_time)) << 6) |
            (@as(u16, @backingInt(self.mode)) << 4) |
            (@as(u16, @intFromBool(self.latch_int)) << 3) |
            (@as(u16, @intFromBool(self.int_active_high)) << 2) |
            @as(u16, self.fault_count);
    }
};

pub const Sample = struct {
    exponent: u4,
    mantissa: u20,
    counter: u4,
    milli_lux: u32,
    lux: u32,
    overload: bool,
};

/// Compute TI OPT4001 4-bit sample CRC over `(exponent, mantissa, counter)`.
pub fn computeSampleCrc(exponent: u4, mantissa: u20, counter: u4) u4 {
    const r: u20 = mantissa;
    const e: u4 = exponent;
    const c: u4 = counter;

    const x0: u1 = @truncate(@popCount(e) ^ @popCount(r) ^ @popCount(c));
    const x1: u1 = @truncate(
        @popCount(c & 0b1010) ^
            @popCount(r & 0b01010101010101010101) ^
            @popCount(e & 0b1010),
    );
    const x2: u1 = @truncate(
        @popCount(c & 0b1000) ^
            @popCount(r & 0b00010001000100010001) ^
            @popCount(e & 0b1000),
    );
    const x3: u1 = @truncate(
        @popCount(r & 0b00000001000000010000) ^
            @popCount(e & 0b1000),
    );
    return (@as(u4, x3) << 3) | (@as(u4, x2) << 2) | (@as(u4, x1) << 1) | @as(u4, x0);
}

/// Encode `(exponent, mantissa, counter)` into OPT4001 `(RESULT_H, RESULT_L)` words with valid CRC.
pub fn encodeRawResult(exponent: u4, mantissa: u20, counter: u4) struct { hi: u16, lo: u16 } {
    const msb12: u16 = @intCast(mantissa >> 8);
    const lsb8: u16 = @intCast(mantissa & 0xFF);
    const crc = computeSampleCrc(exponent, mantissa, counter);
    return .{
        .hi = (@as(u16, exponent) << 12) | msb12,
        .lo = (lsb8 << 8) | (@as(u16, counter) << 4) | crc,
    };
}

/// Decode OPT4001 `RESULT_H`/`RESULT_L` into exact milli-lux (`0.4375 mlux/code`).
pub fn decodeRawResult(hi: u16, lo: u16, check_crc: bool) Error!Sample {
    const exponent: u4 = @truncate(hi >> 12);
    const msb12: u20 = hi & 0x0FFF;
    const lsb8: u20 = (lo >> 8) & 0xFF;
    const mantissa: u20 = (msb12 << 8) | lsb8;
    const counter: u4 = @truncate((lo >> 4) & 0x0F);
    const crc_rx: u4 = @truncate(lo & 0x0F);

    if (check_crc and crc_rx != computeSampleCrc(exponent, mantissa, counter)) {
        return Error.CrcMismatch;
    }

    const shift: u6 = @min(@as(u6, exponent), 11);
    const adc_codes: u64 = @as(u64, mantissa) << shift;
    // 0.0004375 lux/code = 0.4375 milli-lux/code = (adc_codes * 4375) / 10_000.
    const mlux_u64: u64 = (adc_codes * 4375) / 10_000;
    const mlux: u32 = @intCast(@min(mlux_u64, std.math.maxInt(u32)));
    return .{
        .exponent = exponent,
        .mantissa = mantissa,
        .counter = counter,
        .milli_lux = mlux,
        .lux = mlux / 1000,
        .overload = exponent >= 12,
    };
}

/// Pure-integer exponential moving average filter for ambient milli-lux.
pub const LuxEmaFilter = struct {
    /// Smoothing weight `alpha = alpha_num / alpha_den` (default `1/4`).
    alpha_num: u16 = 1,
    alpha_den: u16 = 4,
    /// If input jumps by >= `fast_track_ratio`x (or <= 1/ratio), snap immediately.
    fast_track_ratio: u16 = 8,
    initialized: bool = false,
    filtered_milli_lux: u32 = 0,

    pub fn init(alpha_num: u16, alpha_den: u16) Error!LuxEmaFilter {
        if (alpha_num == 0 or alpha_den == 0 or alpha_num > alpha_den) return Error.InvalidConfig;
        return .{ .alpha_num = alpha_num, .alpha_den = alpha_den };
    }

    pub fn reset(self: *LuxEmaFilter) void {
        self.initialized = false;
        self.filtered_milli_lux = 0;
    }

    pub fn update(self: *LuxEmaFilter, raw_milli_lux: u32) u32 {
        if (!self.initialized) {
            self.initialized = true;
            self.filtered_milli_lux = raw_milli_lux;
            return raw_milli_lux;
        }
        const cur: u64 = self.filtered_milli_lux;
        const inp: u64 = raw_milli_lux;
        if (self.fast_track_ratio > 1 and cur > 1000 and
            (inp >= cur * self.fast_track_ratio or cur >= inp * self.fast_track_ratio))
        {
            self.filtered_milli_lux = raw_milli_lux;
            return raw_milli_lux;
        }
        const den: u64 = @max(@as(u64, 1), self.alpha_den);
        const num: u64 = @min(@as(u64, self.alpha_num), den);
        const keep: u64 = den - num;
        const next: u64 = (inp * num + cur * keep) / den;
        self.filtered_milli_lux = @intCast(@min(next, std.math.maxInt(u32)));
        return self.filtered_milli_lux;
    }
};

/// Dual-channel `TPS61165` frontlight brightness & color-temperature target.
pub const FrontlightTarget = struct {
    /// Overall perceptual brightness (`0..1000` permille).
    brightness_permille: u16,
    /// Color warmth mix (`0` = pure cool, `1000` = pure warm).
    warmth_permille: u16,
    /// Split cool LED PWM duty (`0..1000` permille) for `FL_COOL_PWM`.
    cool_pwm_permille: u16,
    /// Split warm LED PWM duty (`0..1000` permille) for `FL_WARM_PWM`.
    warm_pwm_permille: u16,
};

/// Perceptual auto-frontlight curve for reflective E-Ink displays:
/// gentle warm glow in pitch dark, balanced indoor boost, and automatic
/// turn-off in bright daylight (>1500 lux) with hysteresis deadband.
pub const AutoFrontlightPolicy = struct {
    /// User brightness bias in permille (`-200..+200`).
    brightness_bias: i16 = 0,
    /// User warmth bias in permille (`-300..+300`, positive = warmer).
    warmth_bias: i16 = 0,
    /// Ambient lux above which frontlight shuts off completely (reflective E-Ink).
    daylight_off_lux: u32 = 1500,
    /// Ambient lux below which frontlight re-enables after daylight shutoff.
    daylight_on_lux: u32 = 1100,
    daylight_suppressed: bool = false,

    pub fn computeTarget(self: *AutoFrontlightPolicy, filtered_milli_lux: u32) FrontlightTarget {
        const lux: u32 = filtered_milli_lux / 1000;

        if (self.daylight_suppressed) {
            if (lux <= self.daylight_on_lux) self.daylight_suppressed = false;
        } else if (lux >= self.daylight_off_lux) {
            self.daylight_suppressed = true;
        }

        if (self.daylight_suppressed) {
            return .{
                .brightness_permille = 0,
                .warmth_permille = 0,
                .cool_pwm_permille = 0,
                .warm_pwm_permille = 0,
            };
        }

        // Piecewise perceptual brightness (permille) and warmth (permille) curve.
        var base_bright: u16 = 0;
        var base_warm: u16 = 500;
        if (lux <= 2) {
            // Pitch dark bedroom: low non-glare brightness, very warm CCT.
            base_bright = 140;
            base_warm = 850;
        } else if (lux <= 30) {
            // Dim evening room: linear ramp 140..420, warmth 850..650.
            base_bright = @intCast(140 + ((lux - 2) * 280) / 28);
            base_warm = @intCast(850 - ((lux - 2) * 200) / 28);
        } else if (lux <= 250) {
            // Typical indoor lighting: ramp 420..700, warmth 650..400.
            base_bright = @intCast(420 + ((lux - 30) * 280) / 220);
            base_warm = @intCast(650 - ((lux - 30) * 250) / 220);
        } else if (lux <= 800) {
            // Bright indoor / near window: taper 700..300, neutral-cool 400..250.
            base_bright = @intCast(700 - ((lux - 250) * 400) / 550);
            base_warm = @intCast(400 - ((lux - 250) * 150) / 550);
        } else {
            // Very bright ambient approaching daylight cutoff: taper 300..80.
            const span = @max(self.daylight_off_lux -| 800, 1);
            const pos = @min(lux - 800, span);
            base_bright = @intCast(300 - (@as(u64, pos) * 220) / span);
            base_warm = 200;
        }

        const b_adj: i32 = @as(i32, base_bright) + self.brightness_bias;
        const w_adj: i32 = @as(i32, base_warm) + self.warmth_bias;
        const brightness: u16 = @intCast(std.math.clamp(b_adj, 0, 1000));
        const warmth: u16 = @intCast(std.math.clamp(w_adj, 0, 1000));

        const warm_pwm: u16 = @intCast((@as(u32, brightness) * warmth) / 1000);
        const cool_pwm: u16 = brightness - warm_pwm;
        return .{
            .brightness_permille = brightness,
            .warmth_permille = warmth,
            .cool_pwm_permille = cool_pwm,
            .warm_pwm_permille = warm_pwm,
        };
    }
};

pub const Opt4001 = struct {
    i2c: bus.I2cBus,
    addr: u7 = default_addr,
    int_n: ?bus.GpioPin = null,
    verify_crc: bool = true,
    ema: LuxEmaFilter = .{},
    auto_fl: AutoFrontlightPolicy = .{},

    pub fn init(i2c: bus.I2cBus, addr: u7, int_n: ?bus.GpioPin) Opt4001 {
        return .{
            .i2c = i2c,
            .addr = addr,
            .int_n = int_n,
        };
    }

    pub fn verifyDeviceId(self: Opt4001) Error!u16 {
        const raw = try self.i2c.readReg16Be(self.addr, reg.device_id);
        const didh: u12 = @truncate(raw & 0x0FFF);
        if (didh != expected_device_id) return Error.UnexpectedDeviceId;
        return raw;
    }

    pub fn configure(self: Opt4001, cfg: Config) Error!void {
        try self.i2c.writeReg16Be(self.addr, reg.config, cfg.encode());
    }

    pub fn readSample(self: Opt4001) Error!Sample {
        const hi = try self.i2c.readReg16Be(self.addr, reg.result_h);
        const lo = try self.i2c.readReg16Be(self.addr, reg.result_l);
        return decodeRawResult(hi, lo, self.verify_crc);
    }

    /// Read ambient light, filter via EMA, and compute dual-channel `TPS61165` targets.
    pub fn pollFrontlightTarget(self: *Opt4001) Error!FrontlightTarget {
        const s = try self.readSample();
        const filtered = self.ema.update(s.milli_lux);
        return self.auto_fl.computeTarget(filtered);
    }
};

test "opt4001 verifies device ID, validates CRC, and decodes exact milli-lux" {
    var m = mock.MockI2c{};
    const dev = m.addDevice(default_addr);
    dev.word16_be_mode = true;
    dev.setReg16Be(reg.device_id, 0x0121);

    // Exponent=4 (x16), mantissa=20000 -> 320000 codes * 0.4375 mlux = 140_000 mlux (140 lux).
    const raw = encodeRawResult(4, 20_000, 3);
    dev.setReg16Be(reg.result_h, raw.hi);
    dev.setReg16Be(reg.result_l, raw.lo);

    const als = Opt4001.init(m.interface(), default_addr, null);
    try std.testing.expectEqual(@as(u16, 0x0121), try als.verifyDeviceId());
    try als.configure(.{ .mode = .continuous, .conv_time = .ms100 });

    const s = try als.readSample();
    try std.testing.expectEqual(@as(u32, 140_000), s.milli_lux);
    try std.testing.expectEqual(@as(u32, 140), s.lux);
    try std.testing.expectEqual(@as(u4, 3), s.counter);
    try std.testing.expect(!s.overload);

    // Corrupt CRC bit -> must return CrcMismatch.
    dev.setReg16Be(reg.result_l, raw.lo ^ 0x0001);
    try std.testing.expectError(Error.CrcMismatch, als.readSample());
}

test "opt4001 EMA filter smooths jitter and fast-tracks large indoor/outdoor jumps" {
    var ema = try LuxEmaFilter.init(1, 4);
    try std.testing.expectEqual(@as(u32, 100_000), ema.update(100_000));
    try std.testing.expectEqual(@as(u32, 110_000), ema.update(140_000));
    // Sudden step outdoors (10x jump -> 2000 lux) snaps immediately.
    try std.testing.expectEqual(@as(u32, 2_000_000), ema.update(2_000_000));

    try std.testing.expectError(Error.InvalidConfig, LuxEmaFilter.init(0, 4));
    try std.testing.expectError(Error.InvalidConfig, LuxEmaFilter.init(5, 4));
}

test "opt4001 perceptual auto-frontlight curve adapts brightness/CCT and suppresses in daylight" {
    var pol = AutoFrontlightPolicy{};

    // Pitch dark (1 lux): low brightness, high warmth (~85% warm).
    const dark = pol.computeTarget(1_000);
    try std.testing.expectEqual(@as(u16, 140), dark.brightness_permille);
    try std.testing.expectEqual(@as(u16, 850), dark.warmth_permille);
    try std.testing.expect(dark.warm_pwm_permille > dark.cool_pwm_permille);
    try std.testing.expectEqual(dark.brightness_permille, dark.warm_pwm_permille + dark.cool_pwm_permille);

    // Indoor (200 lux): stronger brightness, cooler neutral mix.
    const indoor = pol.computeTarget(200_000);
    try std.testing.expect(indoor.brightness_permille > 550);
    try std.testing.expect(indoor.cool_pwm_permille > indoor.warm_pwm_permille);

    // Direct daylight (1600 lux): turns frontlight off completely; stays off at 1300 lux due to hysteresis.
    const sun = pol.computeTarget(1_600_000);
    try std.testing.expectEqual(@as(u16, 0), sun.brightness_permille);
    try std.testing.expectEqual(@as(u16, 0), pol.computeTarget(1_300_000).brightness_permille);
    // Drops below 1100 lux -> re-enables smoothly.
    try std.testing.expect(pol.computeTarget(1_000_000).brightness_permille > 0);
}

test "LuxEmaFilter and AutoFrontlightPolicy guard degenerate alpha_den and huge lux spans" {
    var ema = LuxEmaFilter{ .alpha_num = 10, .alpha_den = 0 };
    try std.testing.expectEqual(@as(u32, 5_000), ema.update(5_000));
    try std.testing.expectEqual(@as(u32, 6_000), ema.update(6_000));
    var pol = AutoFrontlightPolicy{ .daylight_off_lux = 100_000_000, .daylight_on_lux = 50_000_000 };
    const t = pol.computeTarget(std.math.maxInt(u32));
    try std.testing.expect(t.brightness_permille <= 1000);
}
