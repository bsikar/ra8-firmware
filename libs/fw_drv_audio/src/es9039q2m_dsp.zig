//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Phase 2 DSP, calibration, and click-free mode-switch controller for the ESS
//! ES9039Q2M stereo DAC:
//! - Complete metadata & name lookup for all 8 SABRE HyperStream IV digital
//!   filter presets, plus click-free muted filter switching with readback.
//! - Per-output-stage H2/H3 THD compensation profiles with modulator-safe
//!   coefficient clamping, hardware readback verification, and IEEE CRC-32
//!   zero-heap NVM serialization.
//! - Safe PCM / DoP / DSD-Native mode switcher enforcing mute-before-switch,
//!   MCLK oscillator family handoff (`45.1584 MHz` vs `49.152 MHz`), hardware
//!   lock & DSD/DoP status verification, and clean muted rollback on timeout.

const std = @import("std");
const es = @import("es9039q2m.zig");
const mock = @import("mock.zig");

pub const max_thd_coeff: i16 = 16_384;
pub const thd_record_magic: [4]u8 = .{ 'E', 'S', 'T', 'H' };
pub const thd_record_version: u8 = 1;
pub const thd_record_bytes: usize = 20;

pub const DspError = es.Error || error{
    ThdCoeffOutOfRange,
    FilterReadbackMismatch,
    LockTimeout,
    ModeDetectMismatch,
    CorruptCalibrationRecord,
};

pub const FilterMetadata = struct {
    preset: es.FilterPreset,
    short_name: []const u8,
    /// Approximate group delay in samples at 48 kHz.
    group_delay_samples: u16,
    /// Stopband rejection in dB.
    stopband_db: u8,
    /// True for linear-phase filters (symmetric pre/post-ringing).
    linear_phase: bool,
};

pub const all_filters = [_]FilterMetadata{
    .{ .preset = .minimum_phase, .short_name = "min-phase", .group_delay_samples = 6, .stopband_db = 90, .linear_phase = false },
    .{ .preset = .linear_phase_fast_apodizing, .short_name = "lin-apod", .group_delay_samples = 35, .stopband_db = 105, .linear_phase = true },
    .{ .preset = .linear_phase_fast, .short_name = "lin-fast", .group_delay_samples = 36, .stopband_db = 110, .linear_phase = true },
    .{ .preset = .linear_phase_fast_low_ripple, .short_name = "lin-fast-lr", .group_delay_samples = 42, .stopband_db = 115, .linear_phase = true },
    .{ .preset = .linear_phase_slow, .short_name = "lin-slow", .group_delay_samples = 11, .stopband_db = 82, .linear_phase = true },
    .{ .preset = .minimum_phase_fast, .short_name = "min-fast", .group_delay_samples = 7, .stopband_db = 105, .linear_phase = false },
    .{ .preset = .minimum_phase_slow, .short_name = "min-slow", .group_delay_samples = 5, .stopband_db = 80, .linear_phase = false },
    .{ .preset = .minimum_phase_slow_low_dispersion, .short_name = "min-slow-ld", .group_delay_samples = 9, .stopband_db = 84, .linear_phase = false },
};

pub fn filterInfo(preset: es.FilterPreset) FilterMetadata {
    return all_filters[@backingInt(preset)];
}

pub fn filterFromName(name: []const u8) ?es.FilterPreset {
    for (all_filters) |entry| {
        if (std.ascii.eqlIgnoreCase(entry.short_name, name)) return entry.preset;
    }
    return null;
}

/// Output stage identity for per-stage H2/H3 harmonic compensation profiles.
pub const OutputStage = enum(u8) {
    se_portable_opa1622 = 0,
    bal_portable_opa1622 = 1,
    bal_desktop_8v5 = 2,
    bal_desktop_12v0 = 3,
};

pub const ThdProfile = struct {
    stage: OutputStage = .se_portable_opa1622,
    comp: es.ThdComp = .{},

    pub fn validate(self: ThdProfile) DspError!void {
        const coeffs = [_]i16{ self.comp.c2_ch1, self.comp.c2_ch2, self.comp.c3_ch1, self.comp.c3_ch2 };
        for (coeffs) |c| {
            if (c > max_thd_coeff or c < -max_thd_coeff) return error.ThdCoeffOutOfRange;
        }
    }

    pub fn clamped(self: ThdProfile) ThdProfile {
        return .{
            .stage = self.stage,
            .comp = .{
                .c2_ch1 = clampCoeff(self.comp.c2_ch1),
                .c2_ch2 = clampCoeff(self.comp.c2_ch2),
                .c3_ch1 = clampCoeff(self.comp.c3_ch1),
                .c3_ch2 = clampCoeff(self.comp.c3_ch2),
                .enabled = self.comp.enabled,
            },
        };
    }

    /// Encodes a 20-byte CRC-32 protected NVM calibration record.
    pub fn encode(self: ThdProfile, out: *[thd_record_bytes]u8) DspError!void {
        try self.validate();
        @memcpy(out[0..4], &thd_record_magic);
        out[4] = thd_record_version;
        out[5] = @backingInt(self.stage);
        out[6] = if (self.comp.enabled) 1 else 0;
        out[7] = 0;
        writeI16Le(out[8..10], self.comp.c2_ch1);
        writeI16Le(out[10..12], self.comp.c2_ch2);
        writeI16Le(out[12..14], self.comp.c3_ch1);
        writeI16Le(out[14..16], self.comp.c3_ch2);
        const crc = ieeeCrc32(out[0..16]);
        writeU32Le(out[16..20], crc);
    }

    pub fn decode(in: *const [thd_record_bytes]u8) DspError!ThdProfile {
        if (!std.mem.eql(u8, in[0..4], &thd_record_magic)) return error.CorruptCalibrationRecord;
        if (in[4] != thd_record_version) return error.CorruptCalibrationRecord;
        const expected_crc = readU32Le(in[16..20]);
        if (ieeeCrc32(in[0..16]) != expected_crc) return error.CorruptCalibrationRecord;
        const stage = stageFromU8(in[5]) orelse return error.CorruptCalibrationRecord;
        if (in[6] > 1) return error.CorruptCalibrationRecord;

        const profile = ThdProfile{
            .stage = stage,
            .comp = .{
                .c2_ch1 = readI16Le(in[8..10]),
                .c2_ch2 = readI16Le(in[10..12]),
                .c3_ch1 = readI16Le(in[12..14]),
                .c3_ch2 = readI16Le(in[14..16]),
                .enabled = in[6] == 1,
            },
        };
        try profile.validate();
        return profile;
    }
};

/// Optional callback invoked while muted whenever a mode switch changes the
/// required MCLK oscillator family (`true` = 45.1584 MHz, `false` = 49.152 MHz).
pub const MclkFamilyHook = struct {
    ptr: *anyopaque,
    selectFamily: *const fn (ptr: *anyopaque, is_44k1_family: bool) void,

    pub fn call(self: MclkFamilyHook, is_44k1_family: bool) void {
        self.selectFamily(self.ptr, is_44k1_family);
    }
};

pub const ModeSwitchConfig = struct {
    mute_settle_ms: u32 = 15,
    lock_timeout_ms: u32 = 60,
    verify_dsd_detect: bool = true,
    unmute_after: bool = true,
    mclk_hook: ?MclkFamilyHook = null,
};

pub const ModeSwitchResult = struct {
    mode: es.InputMode,
    rate: es.SampleRate,
    depth: es.BitDepth,
    mclk_is_44k1_family: bool,
    status: es.ChipStatus,
};

/// Applies a digital filter preset with optional click-free mute guard and
/// verifies the hardware register readback matches.
pub fn applyFilterVerified(dac: *es.Es9039q2m, preset: es.FilterPreset, mute_settle_ms: u32) DspError!void {
    if (!dac.initialized) return error.NotInitialized;
    const was_muted = dac.isMuted();
    if (!was_muted) {
        try dac.mute();
        if (mute_settle_ms > 0) dac.clock.delayMs(mute_settle_ms);
    }
    try dac.setFilter(preset);
    const raw = try dac.i2c.readReg(dac.cfg.i2c_addr, es.reg.filter_shape);
    if ((raw & 0x07) != @backingInt(preset)) {
        return error.FilterReadbackMismatch;
    }
    if (!was_muted) {
        try dac.unmute();
    }
}

/// Validates and programs a per-stage H2/H3 THD compensation profile onto the
/// ES9039Q2M and reads back all 9 THD registers to confirm programming.
pub fn applyThdProfileVerified(dac: *es.Es9039q2m, profile: ThdProfile) DspError!es.ThdComp {
    if (!dac.initialized) return error.NotInitialized;
    try profile.validate();
    try dac.setThdComp(profile.comp);
    return readThdComp(dac);
}

pub fn readThdComp(dac: *const es.Es9039q2m) DspError!es.ThdComp {
    if (!dac.initialized) return error.NotInitialized;
    const c2_1: i16 = @bitCast(try dac.i2c.readReg16Le(dac.cfg.i2c_addr, es.reg.thd_c2_ch1_lsb));
    const c2_2: i16 = @bitCast(try dac.i2c.readReg16Le(dac.cfg.i2c_addr, es.reg.thd_c2_ch2_lsb));
    const c3_1: i16 = @bitCast(try dac.i2c.readReg16Le(dac.cfg.i2c_addr, es.reg.thd_c3_ch1_lsb));
    const c3_2: i16 = @bitCast(try dac.i2c.readReg16Le(dac.cfg.i2c_addr, es.reg.thd_c3_ch2_lsb));
    const bypass = try dac.i2c.readReg(dac.cfg.i2c_addr, es.reg.thd_bypass);
    return .{
        .c2_ch1 = c2_1,
        .c2_ch2 = c2_2,
        .c3_ch1 = c3_1,
        .c3_ch2 = c3_2,
        .enabled = (bypass & 0x01) == 0,
    };
}

/// Click-free PCM / DoP / DSD-Native switcher:
/// 1. Mutes DAC and waits `mute_settle_ms`.
/// 2. Calls optional `mclk_hook` for 45.1584 vs 49.152 MHz clock family handoff.
/// 3. Programs `configureFormat(mode, rate, depth)`.
/// 4. Polls `readStatus()` until locked (and DSD/DoP detected when requested).
/// 5. Unmutes only after lock succeeds; stays safely muted on any error!
pub fn switchAudioMode(
    dac: *es.Es9039q2m,
    mode: es.InputMode,
    rate: es.SampleRate,
    depth: es.BitDepth,
    cfg: ModeSwitchConfig,
) DspError!ModeSwitchResult {
    if (!dac.initialized) return error.NotInitialized;

    try dac.mute();
    if (cfg.mute_settle_ms > 0) dac.clock.delayMs(cfg.mute_settle_ms);

    const is_44k1 = rate.is44k1Family();
    if (cfg.mclk_hook) |hook| hook.call(is_44k1);

    try dac.configureFormat(mode, rate, depth);

    const start = dac.clock.nowMs();
    var final_status: es.ChipStatus = undefined;
    while (true) {
        const st = try dac.readStatus();
        if (st.locked) {
            if (cfg.verify_dsd_detect) {
                switch (mode) {
                    .dsd_native => if (!st.dsd_detected) return error.ModeDetectMismatch,
                    .dop => if (!st.dop_detected) return error.ModeDetectMismatch,
                    .i2s_pcm, .lj_pcm, .rj_pcm => if (st.dsd_detected or st.dop_detected) return error.ModeDetectMismatch,
                }
            }
            final_status = st;
            break;
        }
        if (dac.clock.elapsedMs(start) >= cfg.lock_timeout_ms) {
            return error.LockTimeout;
        }
        dac.clock.delayMs(1);
    }

    if (cfg.unmute_after) {
        try dac.unmute();
    }

    return .{
        .mode = mode,
        .rate = rate,
        .depth = depth,
        .mclk_is_44k1_family = is_44k1,
        .status = final_status,
    };
}

fn clampCoeff(val: i16) i16 {
    if (val > max_thd_coeff) return max_thd_coeff;
    if (val < -max_thd_coeff) return -max_thd_coeff;
    return val;
}

fn stageFromU8(raw: u8) ?OutputStage {
    return switch (raw) {
        0 => .se_portable_opa1622,
        1 => .bal_portable_opa1622,
        2 => .bal_desktop_8v5,
        3 => .bal_desktop_12v0,
        else => null,
    };
}

fn writeI16Le(dst: *[2]u8, val: i16) void {
    const bits: u16 = @bitCast(val);
    dst[0] = @truncate(bits);
    dst[1] = @truncate(bits >> 8);
}

fn readI16Le(src: *const [2]u8) i16 {
    const bits: u16 = @as(u16, src[0]) | (@as(u16, src[1]) << 8);
    return @bitCast(bits);
}

fn writeU32Le(dst: *[4]u8, val: u32) void {
    dst[0] = @truncate(val);
    dst[1] = @truncate(val >> 8);
    dst[2] = @truncate(val >> 16);
    dst[3] = @truncate(val >> 24);
}

fn readU32Le(src: *const [4]u8) u32 {
    return @as(u32, src[0]) |
        (@as(u32, src[1]) << 8) |
        (@as(u32, src[2]) << 16) |
        (@as(u32, src[3]) << 24);
}

fn ieeeCrc32(data: []const u8) u32 {
    var crc: u32 = 0xFFFF_FFFF;
    for (data) |byte| {
        crc ^= byte;
        var bit: u4 = 0;
        while (bit < 8) : (bit += 1) {
            const mask: u32 = @as(u32, 0) -% (crc & 1);
            crc = (crc >> 1) ^ (0xEDB8_8320 & mask);
        }
    }
    return ~crc;
}

fn simDacBehavior(dev: *mock.MockI2cBus.Device, r: u8, val: u8) void {
    if (r == es.reg.system_config and (val & es.reg.sys_soft_reset_bit) != 0) {
        dev.regs[r] = val & ~es.reg.sys_soft_reset_bit;
    } else if (r == es.reg.data_path_config) {
        if (val == 0x02) {
            dev.regs[es.reg.status_read] = es.reg.status_locked_bit | es.reg.status_dsd_bit;
        } else if (val == 0x01) {
            dev.regs[es.reg.status_read] = es.reg.status_locked_bit | es.reg.status_dop_bit;
        } else {
            dev.regs[es.reg.status_read] = es.reg.status_locked_bit;
        }
    }
}

test "ES9039Q2M all 8 filter presets expose metadata, name lookup, and click-free verified switching" {
    var log = mock.EventLog{};
    var clk = mock.MockClock{ .log = &log };
    var i2c = mock.MockI2cBus{ .clock = &clk, .log = &log };
    const dev = i2c.addDevice(es.default_i2c_addr).?;
    dev.regs[es.reg.chip_id_read] = es.expected_chip_id;
    dev.on_write = simDacBehavior;

    var dac = try es.Es9039q2m.init(i2c.i2cBus(), clk.clock(), .{});
    try dac.unmute();

    for (all_filters) |meta| {
        try std.testing.expectEqual(meta.preset, filterFromName(meta.short_name).?);
        try std.testing.expectEqual(meta.stopband_db, filterInfo(meta.preset).stopband_db);
        try applyFilterVerified(&dac, meta.preset, 5);
        try std.testing.expectEqual(meta.preset, dac.filter);
        try std.testing.expect(!dac.isMuted());
    }
    try std.testing.expect(filterFromName("unknown-filter") == null);
}

test "ES9039Q2M H2/H3 THD profile clamping, CRC-32 NVM round-trip, and hardware readback" {
    var clk = mock.MockClock{};
    var i2c = mock.MockI2cBus{};
    const dev = i2c.addDevice(es.default_i2c_addr).?;
    dev.regs[es.reg.chip_id_read] = es.expected_chip_id;
    dev.on_write = simDacBehavior;

    var dac = try es.Es9039q2m.init(i2c.i2cBus(), clk.clock(), .{});

    const bad = ThdProfile{
        .stage = .bal_desktop_12v0,
        .comp = .{ .c2_ch1 = max_thd_coeff + 1, .enabled = true },
    };
    try std.testing.expectError(error.ThdCoeffOutOfRange, applyThdProfileVerified(&dac, bad));
    const safe = bad.clamped();
    try std.testing.expectEqual(max_thd_coeff, safe.comp.c2_ch1);

    const cal = ThdProfile{
        .stage = .bal_desktop_12v0,
        .comp = .{ .c2_ch1 = -420, .c2_ch2 = 385, .c3_ch1 = -95, .c3_ch2 = 110, .enabled = true },
    };
    var blob: [thd_record_bytes]u8 = undefined;
    try cal.encode(&blob);
    const decoded = try ThdProfile.decode(&blob);
    try std.testing.expectEqual(cal.stage, decoded.stage);
    try std.testing.expectEqual(cal.comp, decoded.comp);

    // Bit flip corrupts CRC-32.
    blob[9] ^= 0x04;
    try std.testing.expectError(error.CorruptCalibrationRecord, ThdProfile.decode(&blob));

    const readback = try applyThdProfileVerified(&dac, decoded);
    try std.testing.expectEqual(cal.comp, readback);
}

test "ES9039Q2M click-free PCM, DoP, and DSD-Native mode switching with MCLK hook and lock rollback" {
    var clk = mock.MockClock{};
    var i2c = mock.MockI2cBus{};
    const dev = i2c.addDevice(es.default_i2c_addr).?;
    dev.regs[es.reg.chip_id_read] = es.expected_chip_id;
    dev.on_write = simDacBehavior;

    var dac = try es.Es9039q2m.init(i2c.i2cBus(), clk.clock(), .{});

    const HookState = struct {
        calls: usize = 0,
        last_44k1: bool = false,
        fn cb(ptr: *anyopaque, is_44k1: bool) void {
            const self: *@This() = @ptrCast(@alignCast(ptr));
            self.calls += 1;
            self.last_44k1 = is_44k1;
        }
    };
    var hs = HookState{};
    const hook = MclkFamilyHook{ .ptr = &hs, .selectFamily = HookState.cb };

    // PCM 768 kHz -> 49.152 MHz family.
    const r_pcm = try switchAudioMode(&dac, .i2s_pcm, .pcm_768k, .bits_32, .{ .mclk_hook = hook });
    try std.testing.expect(!r_pcm.mclk_is_44k1_family);
    try std.testing.expect(!hs.last_44k1);
    try std.testing.expect(!dac.isMuted());

    // Switch to native DSD512 -> 45.1584 MHz family, dsd_detected verified.
    const r_dsd = try switchAudioMode(&dac, .dsd_native, .dsd512, .bits_32, .{ .mclk_hook = hook });
    try std.testing.expect(r_dsd.mclk_is_44k1_family);
    try std.testing.expect(hs.last_44k1);
    try std.testing.expect(r_dsd.status.dsd_detected);
    try std.testing.expect(!dac.isMuted());

    // Switch to DoP DSD256 -> dop_detected verified.
    const r_dop = try switchAudioMode(&dac, .dop, .dsd256, .bits_24, .{ .mclk_hook = hook });
    try std.testing.expect(r_dop.status.dop_detected);
    try std.testing.expectEqual(@as(usize, 3), hs.calls);

    // Lock timeout keeps DAC safely muted.
    dev.on_write = null;
    dev.regs[es.reg.status_read] = 0x00;
    try std.testing.expectError(
        error.LockTimeout,
        switchAudioMode(&dac, .i2s_pcm, .pcm_48k, .bits_24, .{ .lock_timeout_ms = 5 }),
    );
    try std.testing.expect(dac.isMuted());

    // Mode detect mismatch (status claims PCM while requesting DSD) stays muted.
    dev.regs[es.reg.status_read] = es.reg.status_locked_bit;
    try std.testing.expectError(
        error.ModeDetectMismatch,
        switchAudioMode(&dac, .dsd_native, .dsd128, .bits_32, .{ .verify_dsd_detect = true }),
    );
    try std.testing.expect(dac.isMuted());
}
