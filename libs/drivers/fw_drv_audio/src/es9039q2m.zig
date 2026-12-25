//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ESS ES9039Q2M stereo HyperStream IV DAC I2C driver (default 7-bit address
//! `0x48` on `I2C_SENS`, alternate strapping `0x49`).
//!
//! Supports chip ID verification, soft-reset with bounded poll, PCM up to
//! 768 kHz, native DSD512 and DoP up to DSD256, all 8 digital filter presets,
//! 0.5 dB volume attenuation with stepped ramp and mute, and per-channel 2nd/3rd
//! harmonic distortion (THD) compensation coefficients.

const std = @import("std");
const bus = @import("bus.zig");
const mock = @import("mock.zig");

pub const default_i2c_addr: u7 = 0x48;
pub const alt_i2c_addr: u7 = 0x49;
pub const expected_chip_id: u8 = 0x39;

pub const reg = struct {
    pub const system_config: u8 = 0x00;
    pub const sys_mode_config: u8 = 0x01;
    pub const clock_config: u8 = 0x04;
    pub const dac_clock_div: u8 = 0x05;
    pub const input_selection: u8 = 0x1D;
    pub const data_path_config: u8 = 0x39;
    pub const volume_ch1: u8 = 0x4A;
    pub const volume_ch2: u8 = 0x4B;
    pub const vol_up_rate: u8 = 0x4E;
    pub const vol_down_rate: u8 = 0x4F;
    pub const dac_mute: u8 = 0x56;
    pub const filter_shape: u8 = 0x58;
    pub const thd_c2_ch1_lsb: u8 = 0x5B;
    pub const thd_c2_ch1_msb: u8 = 0x5C;
    pub const thd_c2_ch2_lsb: u8 = 0x5D;
    pub const thd_c2_ch2_msb: u8 = 0x5E;
    pub const thd_c3_ch1_lsb: u8 = 0x5F;
    pub const thd_c3_ch1_msb: u8 = 0x60;
    pub const thd_c3_ch2_lsb: u8 = 0x61;
    pub const thd_c3_ch2_msb: u8 = 0x62;
    pub const thd_bypass: u8 = 0x63;
    pub const status_read: u8 = 0xE0;
    pub const chip_id_read: u8 = 0xE1;

    pub const sys_soft_reset_bit: u8 = 0x80;
    pub const sys_dac_enable_bit: u8 = 0x02;
    pub const sys_auto_clk_gear_bit: u8 = 0x01;

    pub const mode_sync_bit: u8 = 0x01;
    pub const mode_dsd_bit: u8 = 0x02;
    pub const mode_dop_bit: u8 = 0x04;
    pub const mode_mclk_en_bit: u8 = 0x80;

    pub const mute_ch1_bit: u8 = 0x01;
    pub const mute_ch2_bit: u8 = 0x02;
    pub const mute_both_mask: u8 = mute_ch1_bit | mute_ch2_bit;

    pub const status_locked_bit: u8 = 0x01;
    pub const status_automute_ch1_bit: u8 = 0x02;
    pub const status_automute_ch2_bit: u8 = 0x04;
    pub const status_dsd_bit: u8 = 0x08;
    pub const status_dop_bit: u8 = 0x10;
};

pub const Error = bus.I2cError || error{
    UnexpectedChipId,
    ResetTimeout,
    NotInitialized,
    InvalidFormat,
    InvalidVolume,
    InvalidRampStep,
};

pub const ClockGear = enum(u2) {
    div_1 = 0,
    div_2 = 1,
    div_4 = 2,
    div_8 = 3,
};

pub const SampleRate = enum(u8) {
    pcm_44k1,
    pcm_48k,
    pcm_88k2,
    pcm_96k,
    pcm_176k4,
    pcm_192k,
    pcm_352k8,
    pcm_384k,
    pcm_705k6,
    pcm_768k,
    dsd64,
    dsd128,
    dsd256,
    dsd512,

    pub fn hz(self: SampleRate) u32 {
        return switch (self) {
            .pcm_44k1 => 44_100,
            .pcm_48k => 48_000,
            .pcm_88k2 => 88_200,
            .pcm_96k => 96_000,
            .pcm_176k4 => 176_400,
            .pcm_192k => 192_000,
            .pcm_352k8 => 352_800,
            .pcm_384k => 384_000,
            .pcm_705k6 => 705_600,
            .pcm_768k => 768_000,
            .dsd64 => 2_822_400,
            .dsd128 => 5_644_800,
            .dsd256 => 11_289_600,
            .dsd512 => 22_579_200,
        };
    }

    pub fn isDsd(self: SampleRate) bool {
        return switch (self) {
            .dsd64, .dsd128, .dsd256, .dsd512 => true,
            else => false,
        };
    }

    /// True when the sample rate belongs to the 45.1584 MHz oscillator family.
    pub fn is44k1Family(self: SampleRate) bool {
        return switch (self) {
            .pcm_44k1,
            .pcm_88k2,
            .pcm_176k4,
            .pcm_352k8,
            .pcm_705k6,
            .dsd64,
            .dsd128,
            .dsd256,
            .dsd512,
            => true,
            else => false,
        };
    }

    pub fn recommendedClockGear(self: SampleRate) ClockGear {
        return switch (self) {
            .pcm_44k1, .pcm_48k => .div_4,
            .pcm_88k2, .pcm_96k, .pcm_176k4, .pcm_192k => .div_2,
            .pcm_352k8, .pcm_384k, .pcm_705k6, .pcm_768k, .dsd64, .dsd128, .dsd256, .dsd512 => .div_1,
        };
    }
};

pub const InputMode = enum(u3) {
    i2s_pcm = 0,
    lj_pcm = 1,
    rj_pcm = 2,
    dop = 3,
    dsd_native = 4,
};

pub const BitDepth = enum(u2) {
    bits_16 = 0,
    bits_24 = 1,
    bits_32 = 2,
};

pub const FilterPreset = enum(u3) {
    minimum_phase = 0,
    linear_phase_fast_apodizing = 1,
    linear_phase_fast = 2,
    linear_phase_fast_low_ripple = 3,
    linear_phase_slow = 4,
    minimum_phase_fast = 5,
    minimum_phase_slow = 6,
    minimum_phase_slow_low_dispersion = 7,
};

pub const ThdComp = struct {
    c2_ch1: i16 = 0,
    c2_ch2: i16 = 0,
    c3_ch1: i16 = 0,
    c3_ch2: i16 = 0,
    enabled: bool = false,
};

pub const RampConfig = struct {
    step_half_db: u8 = 2,
    step_delay_ms: u32 = 2,
};

pub const ChipStatus = struct {
    locked: bool,
    automute_ch1: bool,
    automute_ch2: bool,
    dsd_detected: bool,
    dop_detected: bool,
};

pub const Config = struct {
    i2c_addr: u7 = default_i2c_addr,
    /// Initial attenuation in 0.5 dB steps (`0` = 0.0 dB, `255` = -127.5 dB).
    initial_atten_half_db: u8 = 120,
    initial_filter: FilterPreset = .linear_phase_fast_apodizing,
    reset_settle_ms: u32 = 5,
    reset_timeout_ms: u32 = 50,
};

/// Converts a signed attenuation in tenths of a dB (`-1275..=0`) into the
/// ES9039Q2M 0.5 dB attenuation register encoding (`0..=255`).
pub fn attenFromDbTenth(db_tenths: i16) Error!u8 {
    if (db_tenths > 0 or db_tenths < -1275) return error.InvalidVolume;
    const mag: u16 = @intCast(-db_tenths);
    const half_db: u16 = (mag + 2) / 5;
    return @intCast(@min(half_db, 255));
}

/// Converts a register attenuation value (`0..=255`) into signed tenths of dB.
pub fn attenToDbTenth(atten_half_db: u8) i16 {
    return -(@as(i16, atten_half_db) * 5);
}

pub const Es9039q2m = struct {
    i2c: bus.I2cBus,
    clock: bus.Clock,
    cfg: Config,
    initialized: bool = false,
    muted: bool = true,
    vol_ch1_half_db: u8 = 255,
    vol_ch2_half_db: u8 = 255,
    filter: FilterPreset = .linear_phase_fast_apodizing,
    input_mode: InputMode = .i2s_pcm,
    sample_rate: SampleRate = .pcm_48k,
    bit_depth: BitDepth = .bits_32,
    thd: ThdComp = .{},

    pub fn init(i2c: bus.I2cBus, clock: bus.Clock, cfg: Config) Error!Es9039q2m {
        var self = Es9039q2m{
            .i2c = i2c,
            .clock = clock,
            .cfg = cfg,
        };
        const chip_id = try self.readChipId();
        if (chip_id != expected_chip_id) return error.UnexpectedChipId;

        try self.softReset();
        try self.i2c.writeReg(self.cfg.i2c_addr, reg.dac_mute, reg.mute_both_mask);
        self.muted = true;

        try self.i2c.writeReg(self.cfg.i2c_addr, reg.volume_ch1, self.cfg.initial_atten_half_db);
        try self.i2c.writeReg(self.cfg.i2c_addr, reg.volume_ch2, self.cfg.initial_atten_half_db);
        self.vol_ch1_half_db = self.cfg.initial_atten_half_db;
        self.vol_ch2_half_db = self.cfg.initial_atten_half_db;

        try self.i2c.writeReg(self.cfg.i2c_addr, reg.vol_up_rate, 0x04);
        try self.i2c.writeReg(self.cfg.i2c_addr, reg.vol_down_rate, 0x04);
        try self.i2c.writeReg(self.cfg.i2c_addr, reg.filter_shape, @backingInt(self.cfg.initial_filter));
        self.filter = self.cfg.initial_filter;

        try self.i2c.writeReg(
            self.cfg.i2c_addr,
            reg.system_config,
            reg.sys_dac_enable_bit | reg.sys_auto_clk_gear_bit,
        );
        self.initialized = true;
        try self.configureFormat(.i2s_pcm, .pcm_48k, .bits_32);
        return self;
    }

    pub fn readChipId(self: *const Es9039q2m) Error!u8 {
        return self.i2c.readReg(self.cfg.i2c_addr, reg.chip_id_read);
    }

    pub fn softReset(self: *Es9039q2m) Error!void {
        try self.i2c.writeReg(self.cfg.i2c_addr, reg.system_config, reg.sys_soft_reset_bit);
        self.clock.delayMs(self.cfg.reset_settle_ms);
        const start = self.clock.nowMs();
        while (true) {
            const val = try self.i2c.readReg(self.cfg.i2c_addr, reg.system_config);
            if ((val & reg.sys_soft_reset_bit) == 0) break;
            if (self.clock.elapsedMs(start) >= self.cfg.reset_timeout_ms) {
                return error.ResetTimeout;
            }
            self.clock.delayMs(1);
        }
        self.muted = true;
        self.vol_ch1_half_db = 255;
        self.vol_ch2_half_db = 255;
        self.thd = .{};
    }

    pub fn configureFormat(
        self: *Es9039q2m,
        mode: InputMode,
        rate: SampleRate,
        depth: BitDepth,
    ) Error!void {
        if (!self.initialized) return error.NotInitialized;
        switch (mode) {
            .i2s_pcm, .lj_pcm, .rj_pcm => {
                if (rate.isDsd()) return error.InvalidFormat;
            },
            .dop => {
                if (!rate.isDsd() or rate == .dsd512) return error.InvalidFormat;
                if (depth == .bits_16) return error.InvalidFormat;
            },
            .dsd_native => {
                if (!rate.isDsd()) return error.InvalidFormat;
            },
        }

        const gear = rate.recommendedClockGear();
        const clk_reg: u8 = @as(u8, @backingInt(gear)) << 2;
        try self.i2c.writeReg(self.cfg.i2c_addr, reg.clock_config, clk_reg);

        const div_val: u8 = switch (rate) {
            .pcm_705k6, .pcm_768k, .dsd512 => 0x00,
            .pcm_352k8, .pcm_384k, .dsd256 => 0x01,
            .pcm_176k4, .pcm_192k, .dsd128 => 0x03,
            else => 0x07,
        };
        try self.i2c.writeReg(self.cfg.i2c_addr, reg.dac_clock_div, div_val);

        const input_reg: u8 = (@as(u8, @backingInt(mode)) << 4) | (@as(u8, @backingInt(depth)) << 2);
        try self.i2c.writeReg(self.cfg.i2c_addr, reg.input_selection, input_reg);

        var sys_mode: u8 = reg.mode_mclk_en_bit | reg.mode_sync_bit;
        var data_path: u8 = 0x00;
        switch (mode) {
            .dsd_native => {
                sys_mode |= reg.mode_dsd_bit;
                data_path = 0x02;
            },
            .dop => {
                sys_mode |= reg.mode_dop_bit;
                data_path = 0x01;
            },
            else => {},
        }
        try self.i2c.writeReg(self.cfg.i2c_addr, reg.sys_mode_config, sys_mode);
        try self.i2c.writeReg(self.cfg.i2c_addr, reg.data_path_config, data_path);

        self.input_mode = mode;
        self.sample_rate = rate;
        self.bit_depth = depth;
    }

    pub fn setFilter(self: *Es9039q2m, preset: FilterPreset) Error!void {
        if (!self.initialized) return error.NotInitialized;
        try self.i2c.writeReg(self.cfg.i2c_addr, reg.filter_shape, @backingInt(preset));
        self.filter = preset;
    }

    pub fn setVolumeHalfDb(self: *Es9039q2m, ch1_atten: u8, ch2_atten: u8) Error!void {
        if (!self.initialized) return error.NotInitialized;
        try self.i2c.writeReg(self.cfg.i2c_addr, reg.volume_ch1, ch1_atten);
        try self.i2c.writeReg(self.cfg.i2c_addr, reg.volume_ch2, ch2_atten);
        self.vol_ch1_half_db = ch1_atten;
        self.vol_ch2_half_db = ch2_atten;
    }

    pub fn setStereoVolumeHalfDb(self: *Es9039q2m, atten: u8) Error!void {
        return self.setVolumeHalfDb(atten, atten);
    }

    /// Smoothly steps both channels from current attenuation toward `target_atten`
    /// in bounded `0.5 dB` increments, delaying `ramp.step_delay_ms` per step.
    pub fn rampVolumeHalfDb(self: *Es9039q2m, target_atten: u8, ramp: RampConfig) Error!void {
        if (!self.initialized) return error.NotInitialized;
        if (ramp.step_half_db == 0) return error.InvalidRampStep;

        var ch1 = self.vol_ch1_half_db;
        var ch2 = self.vol_ch2_half_db;
        var guard: usize = 0;
        while ((ch1 != target_atten or ch2 != target_atten) and guard < 256) : (guard += 1) {
            ch1 = stepToward(ch1, target_atten, ramp.step_half_db);
            ch2 = stepToward(ch2, target_atten, ramp.step_half_db);
            try self.setVolumeHalfDb(ch1, ch2);
            if (ramp.step_delay_ms > 0 and (ch1 != target_atten or ch2 != target_atten)) {
                self.clock.delayMs(ramp.step_delay_ms);
            }
        }
    }

    pub fn mute(self: *Es9039q2m) Error!void {
        if (!self.initialized) return error.NotInitialized;
        try self.i2c.writeReg(self.cfg.i2c_addr, reg.dac_mute, reg.mute_both_mask);
        self.muted = true;
    }

    pub fn unmute(self: *Es9039q2m) Error!void {
        if (!self.initialized) return error.NotInitialized;
        try self.i2c.writeReg(self.cfg.i2c_addr, reg.dac_mute, 0x00);
        self.muted = false;
    }

    pub fn isMuted(self: *const Es9039q2m) bool {
        return self.muted;
    }

    pub fn setThdComp(self: *Es9039q2m, comp: ThdComp) Error!void {
        if (!self.initialized) return error.NotInitialized;
        try self.i2c.writeReg16Le(self.cfg.i2c_addr, reg.thd_c2_ch1_lsb, @bitCast(comp.c2_ch1));
        try self.i2c.writeReg16Le(self.cfg.i2c_addr, reg.thd_c2_ch2_lsb, @bitCast(comp.c2_ch2));
        try self.i2c.writeReg16Le(self.cfg.i2c_addr, reg.thd_c3_ch1_lsb, @bitCast(comp.c3_ch1));
        try self.i2c.writeReg16Le(self.cfg.i2c_addr, reg.thd_c3_ch2_lsb, @bitCast(comp.c3_ch2));
        try self.i2c.writeReg(self.cfg.i2c_addr, reg.thd_bypass, if (comp.enabled) 0x00 else 0x01);
        self.thd = comp;
    }

    pub fn readStatus(self: *const Es9039q2m) Error!ChipStatus {
        if (!self.initialized) return error.NotInitialized;
        const raw = try self.i2c.readReg(self.cfg.i2c_addr, reg.status_read);
        return .{
            .locked = (raw & reg.status_locked_bit) != 0,
            .automute_ch1 = (raw & reg.status_automute_ch1_bit) != 0,
            .automute_ch2 = (raw & reg.status_automute_ch2_bit) != 0,
            .dsd_detected = (raw & reg.status_dsd_bit) != 0,
            .dop_detected = (raw & reg.status_dop_bit) != 0,
        };
    }
};

fn stepToward(current: u8, target: u8, step: u8) u8 {
    if (current < target) {
        const diff = target - current;
        return current + @min(diff, step);
    }
    if (current > target) {
        const diff = current - target;
        return current - @min(diff, step);
    }
    return current;
}

fn autoClearResetOnWrite(dev: *mock.MockI2cBus.Device, r: u8, val: u8) void {
    if (r == reg.system_config and (val & reg.sys_soft_reset_bit) != 0) {
        dev.regs[reg.system_config] = val & ~reg.sys_soft_reset_bit;
    }
}

test "ES9039Q2M init verifies chip ID, soft-resets, and starts safely muted" {
    var i2c = mock.MockI2cBus{};
    var clk = mock.MockClock{};
    const dev = i2c.addDevice(default_i2c_addr).?;
    dev.regs[reg.chip_id_read] = expected_chip_id;
    dev.on_write = autoClearResetOnWrite;

    var dac = try Es9039q2m.init(i2c.i2cBus(), clk.clock(), .{});
    try std.testing.expect(dac.initialized);
    try std.testing.expect(dac.isMuted());
    try std.testing.expectEqual(@as(u8, reg.mute_both_mask), dev.regs[reg.dac_mute]);
    try std.testing.expectEqual(@as(u8, 120), dev.regs[reg.volume_ch1]);
    try std.testing.expectEqual(@as(u8, 120), dev.regs[reg.volume_ch2]);
    try std.testing.expectEqual(@as(u64, 5), clk.total_delay_ms);

    try dac.unmute();
    try std.testing.expect(!dac.isMuted());
    try std.testing.expectEqual(@as(u8, 0x00), dev.regs[reg.dac_mute]);
    try dac.mute();
    try std.testing.expect(dac.isMuted());
    try std.testing.expectEqual(@as(u8, reg.mute_both_mask), dev.regs[reg.dac_mute]);
}

test "ES9039Q2M rejects wrong chip ID and detects soft-reset timeout" {
    var i2c = mock.MockI2cBus{};
    var clk = mock.MockClock{ .auto_step_on_now_ms = 2 };
    const dev = i2c.addDevice(default_i2c_addr).?;
    dev.regs[reg.chip_id_read] = 0x11;

    try std.testing.expectError(
        error.UnexpectedChipId,
        Es9039q2m.init(i2c.i2cBus(), clk.clock(), .{}),
    );

    dev.regs[reg.chip_id_read] = expected_chip_id;
    dev.on_write = null; // Leave soft_reset bit stuck high.
    try std.testing.expectError(
        error.ResetTimeout,
        Es9039q2m.init(i2c.i2cBus(), clk.clock(), .{ .reset_timeout_ms = 10 }),
    );
}

test "ES9039Q2M configures PCM768, DSD512, DoP, and rejects invalid format combos" {
    var i2c = mock.MockI2cBus{};
    var clk = mock.MockClock{};
    const dev = i2c.addDevice(default_i2c_addr).?;
    dev.regs[reg.chip_id_read] = expected_chip_id;
    dev.on_write = autoClearResetOnWrite;

    var dac = try Es9039q2m.init(i2c.i2cBus(), clk.clock(), .{});

    try dac.configureFormat(.i2s_pcm, .pcm_768k, .bits_32);
    try std.testing.expectEqual(@as(u32, 768_000), dac.sample_rate.hz());
    try std.testing.expect(!dac.sample_rate.is44k1Family());
    try std.testing.expectEqual(@as(u8, 0x00), dev.regs[reg.dac_clock_div]);
    try std.testing.expectEqual(@as(u8, 0x00), dev.regs[reg.data_path_config]);

    try dac.configureFormat(.dsd_native, .dsd512, .bits_32);
    try std.testing.expect(dac.sample_rate.isDsd());
    try std.testing.expect(dac.sample_rate.is44k1Family());
    try std.testing.expect((dev.regs[reg.sys_mode_config] & reg.mode_dsd_bit) != 0);
    try std.testing.expectEqual(@as(u8, 0x02), dev.regs[reg.data_path_config]);

    try dac.configureFormat(.dop, .dsd256, .bits_24);
    try std.testing.expect((dev.regs[reg.sys_mode_config] & reg.mode_dop_bit) != 0);
    try std.testing.expectEqual(@as(u8, 0x01), dev.regs[reg.data_path_config]);

    try std.testing.expectError(error.InvalidFormat, dac.configureFormat(.i2s_pcm, .dsd64, .bits_24));
    try std.testing.expectError(error.InvalidFormat, dac.configureFormat(.dsd_native, .pcm_192k, .bits_32));
    try std.testing.expectError(error.InvalidFormat, dac.configureFormat(.dop, .dsd512, .bits_24));
    try std.testing.expectError(error.InvalidFormat, dac.configureFormat(.dop, .dsd64, .bits_16));
}

test "ES9039Q2M 0.5 dB volume conversions, stepped ramp, filters, THD, and status" {
    try std.testing.expectEqual(@as(u8, 0), try attenFromDbTenth(0));
    try std.testing.expectEqual(@as(u8, 1), try attenFromDbTenth(-5));
    try std.testing.expectEqual(@as(u8, 40), try attenFromDbTenth(-200));
    try std.testing.expectEqual(@as(u8, 255), try attenFromDbTenth(-1275));
    try std.testing.expectEqual(@as(i16, -200), attenToDbTenth(40));
    try std.testing.expectError(error.InvalidVolume, attenFromDbTenth(5));
    try std.testing.expectError(error.InvalidVolume, attenFromDbTenth(-1280));

    var log = mock.EventLog{};
    var clk = mock.MockClock{ .log = &log };
    var i2c = mock.MockI2cBus{ .clock = &clk, .log = &log };
    const dev = i2c.addDevice(default_i2c_addr).?;
    dev.regs[reg.chip_id_read] = expected_chip_id;
    dev.on_write = autoClearResetOnWrite;

    var dac = try Es9039q2m.init(i2c.i2cBus(), clk.clock(), .{ .initial_atten_half_db = 40 });
    try std.testing.expectError(error.InvalidRampStep, dac.rampVolumeHalfDb(20, .{ .step_half_db = 0 }));

    const t0 = clk.now_ms;
    try dac.rampVolumeHalfDb(30, .{ .step_half_db = 3, .step_delay_ms = 2 });
    try std.testing.expectEqual(@as(u8, 30), dac.vol_ch1_half_db);
    try std.testing.expectEqual(@as(u8, 30), dac.vol_ch2_half_db);
    // 40 -> 37 -> 34 -> 31 -> 30 (4 steps, 3 inter-step delays = 6 ms).
    try std.testing.expectEqual(@as(u64, 6), clk.now_ms - t0);

    try dac.setFilter(.minimum_phase_slow_low_dispersion);
    try std.testing.expectEqual(@as(u8, 7), dev.regs[reg.filter_shape]);

    try dac.setThdComp(.{ .c2_ch1 = -120, .c2_ch2 = 85, .c3_ch1 = -15, .c3_ch2 = 300, .enabled = true });
    try std.testing.expectEqual(@as(u8, 0x00), dev.regs[reg.thd_bypass]);
    const c2_ch1_raw = try i2c.i2cBus().readReg16Le(default_i2c_addr, reg.thd_c2_ch1_lsb);
    try std.testing.expectEqual(@as(i16, -120), @as(i16, @bitCast(c2_ch1_raw)));
    const c3_ch2_raw = try i2c.i2cBus().readReg16Le(default_i2c_addr, reg.thd_c3_ch2_lsb);
    try std.testing.expectEqual(@as(i16, 300), @as(i16, @bitCast(c3_ch2_raw)));

    dev.regs[reg.status_read] = reg.status_locked_bit | reg.status_dsd_bit;
    const st = try dac.readStatus();
    try std.testing.expect(st.locked);
    try std.testing.expect(st.dsd_detected);
    try std.testing.expect(!st.automute_ch1);
}

test "ES9039Q2M propagates I2C NACK and guards uninitialized usage" {
    var i2c = mock.MockI2cBus{};
    var clk = mock.MockClock{};
    try std.testing.expectError(error.Nack, Es9039q2m.init(i2c.i2cBus(), clk.clock(), .{}));

    var uninit = Es9039q2m{ .i2c = i2c.i2cBus(), .clock = clk.clock(), .cfg = .{} };
    try std.testing.expectError(error.NotInitialized, uninit.mute());
    try std.testing.expectError(error.NotInitialized, uninit.setFilter(.linear_phase_fast));
    try std.testing.expectError(error.NotInitialized, uninit.readStatus());
}

test "ES9039Q2M asymmetric ramp, no-op ramp, THD bypass, alt address, and post-init softReset" {
    var i2c = mock.MockI2cBus{};
    var clk = mock.MockClock{};
    const dev = i2c.addDevice(alt_i2c_addr).?;
    dev.regs[reg.chip_id_read] = expected_chip_id;
    dev.on_write = autoClearResetOnWrite;

    var dac = try Es9039q2m.init(i2c.i2cBus(), clk.clock(), .{ .i2c_addr = alt_i2c_addr });
    try dac.setVolumeHalfDb(10, 20);

    // Ramp up (quieter) from asymmetric (10, 20) to (24, 24).
    try dac.rampVolumeHalfDb(24, .{ .step_half_db = 4, .step_delay_ms = 1 });
    try std.testing.expectEqual(@as(u8, 24), dac.vol_ch1_half_db);
    try std.testing.expectEqual(@as(u8, 24), dac.vol_ch2_half_db);

    // Already-at-target ramp performs zero delays.
    const t_before = clk.now_ms;
    try dac.rampVolumeHalfDb(24, .{ .step_half_db = 2, .step_delay_ms = 5 });
    try std.testing.expectEqual(t_before, clk.now_ms);

    // Disable THD compensation sets bypass register to 0x01.
    try dac.setThdComp(.{ .c2_ch1 = 10, .enabled = false });
    try std.testing.expectEqual(@as(u8, 0x01), dev.regs[reg.thd_bypass]);

    // Post-init softReset restores muted / max attenuation state.
    try dac.unmute();
    try dac.softReset();
    try std.testing.expect(dac.isMuted());
    try std.testing.expectEqual(@as(u8, 255), dac.vol_ch1_half_db);
}
