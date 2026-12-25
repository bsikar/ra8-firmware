//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Per-unit audio factory/user calibration (`ACAL` 24-byte IEEE CRC-32 NVM
//! codec): L/R channel balance trim, per-channel DC-offset microvolt trim, SE
//! IEM attenuation safety floor, and headphone impedance-gain profiles
//! covering `16..600 Ohm`.

const std = @import("std");
const amp_relays = @import("amp_relays.zig");
const es = @import("es9039q2m.zig");
const mock = @import("mock.zig");

pub const record_magic: [4]u8 = .{ 'A', 'C', 'A', 'L' };
pub const record_version: u8 = 1;
pub const record_bytes: usize = 24;

pub const min_impedance_ohm: u16 = 16;
pub const max_impedance_ohm: u16 = 600;
pub const max_balance_half_db: i8 = 12; // +/- 6.0 dB in 0.5 dB steps
pub const max_dc_trim_uv: i16 = 2_000; // +/- 2.0 mV

pub const Error = es.Error || error{
    ImpedanceOutOfRange,
    BalanceOutOfRange,
    DcTrimOutOfRange,
    CorruptCalibrationRecord,
};

pub const ImpedanceBand = enum(u8) {
    /// Sensitive low-impedance IEMs (`16..31 Ohm`).
    iem_low_z,
    /// Portable headphones & planar/dynamic mid-Z (`32..79 Ohm`).
    portable_mid_z,
    /// Studio / high-Z headphones (`80..249 Ohm`).
    studio_high_z,
    /// Reference high-impedance headphones (`250..600 Ohm`).
    reference_600,
};

pub const ImpedanceGainProfile = struct {
    band: ImpedanceBand,
    recommended_mode: amp_relays.AmpMode,
    recommended_gain: amp_relays.Gain,
    /// Safe target RMS voltage ceiling in millivolts.
    max_vrms_mv: u16,
    /// Safe starting DAC attenuation (0.5 dB steps) when plugging this load.
    safe_start_atten_half_db: u8,
};

/// Selects the optimal safe amplifier stage, gain, and voltage ceiling for a
/// headphone load in `16..600 Ohm`, respecting 3.5 mm SE HV lockout and USB-PD
/// capability for ±12.0V desktop rails.
pub fn profileForImpedance(
    impedance_ohm: u16,
    jack: amp_relays.OutputJack,
    pd_desktop_capable: bool,
) Error!ImpedanceGainProfile {
    if (impedance_ohm < min_impedance_ohm or impedance_ohm > max_impedance_ohm) {
        return error.ImpedanceOutOfRange;
    }

    const band: ImpedanceBand = if (impedance_ohm < 32)
        .iem_low_z
    else if (impedance_ohm < 80)
        .portable_mid_z
    else if (impedance_ohm < 250)
        .studio_high_z
    else
        .reference_600;

    if (jack == .se_3_5mm or jack == .none) {
        return switch (band) {
            .iem_low_z => .{
                .band = .iem_low_z,
                .recommended_mode = .portable,
                .recommended_gain = .low,
                .max_vrms_mv = 700,
                .safe_start_atten_half_db = 90, // -45.0 dB
            },
            .portable_mid_z => .{
                .band = .portable_mid_z,
                .recommended_mode = .portable,
                .recommended_gain = .low,
                .max_vrms_mv = 1_400,
                .safe_start_atten_half_db = 70, // -35.0 dB
            },
            .studio_high_z => .{
                .band = .studio_high_z,
                .recommended_mode = .portable,
                .recommended_gain = .high,
                .max_vrms_mv = 2_200,
                .safe_start_atten_half_db = 56, // -28.0 dB
            },
            .reference_600 => .{
                .band = .reference_600,
                .recommended_mode = .portable,
                .recommended_gain = .high,
                .max_vrms_mv = 2_500,
                .safe_start_atten_half_db = 48, // -24.0 dB
            },
        };
    }

    // 4.4 mm balanced output: Portable quiet stage for sensitive IEMs; Desktop HV for mid/high-Z.
    return switch (band) {
        .iem_low_z => .{
            .band = .iem_low_z,
            .recommended_mode = .portable,
            .recommended_gain = .low,
            .max_vrms_mv = 1_000,
            .safe_start_atten_half_db = 96, // -48.0 dB
        },
        .portable_mid_z => .{
            .band = .portable_mid_z,
            .recommended_mode = .desktop_8v5,
            .recommended_gain = .low,
            .max_vrms_mv = 4_500,
            .safe_start_atten_half_db = 76, // -38.0 dB
        },
        .studio_high_z => .{
            .band = .studio_high_z,
            .recommended_mode = if (pd_desktop_capable) .desktop_12v0 else .desktop_8v5,
            .recommended_gain = .high,
            .max_vrms_mv = if (pd_desktop_capable) 8_500 else 6_000,
            .safe_start_atten_half_db = 64, // -32.0 dB
        },
        .reference_600 => .{
            .band = .reference_600,
            .recommended_mode = if (pd_desktop_capable) .desktop_12v0 else .desktop_8v5,
            .recommended_gain = .high,
            .max_vrms_mv = if (pd_desktop_capable) 12_000 else 6_900,
            .safe_start_atten_half_db = 56, // -28.0 dB
        },
    };
}

pub const StereoAtten = struct {
    ch1_half_db: u8,
    ch2_half_db: u8,
};

pub const UnitCalibration = struct {
    /// Channel balance in 0.5 dB steps (`-12..+12`; positive attenuates L/Ch1,
    /// negative attenuates R/Ch2 so digital volume never boosts above 0.0 dBFS).
    balance_half_db: i8 = 0,
    balance_enabled: bool = true,
    /// Per-unit analog DC-offset trim in microvolts (`-2000..+2000 uV`).
    dc_trim_l_uv: i16 = 0,
    dc_trim_r_uv: i16 = 0,
    dc_trim_enabled: bool = true,
    /// Configured or measured headphone load impedance (`16..600 Ohm`).
    impedance_ohm: u16 = 32,
    /// Minimum attenuation floor enforced on 3.5 mm SE output (`0.5 dB` steps).
    se_atten_floor_half_db: u8 = 12,
    /// Factory unit serial hash binding calibration to this PCB.
    unit_serial_hash: u32 = 0,

    pub fn validate(self: UnitCalibration) Error!void {
        if (self.balance_half_db < -max_balance_half_db or self.balance_half_db > max_balance_half_db) {
            return error.BalanceOutOfRange;
        }
        if (self.dc_trim_l_uv < -max_dc_trim_uv or self.dc_trim_l_uv > max_dc_trim_uv or
            self.dc_trim_r_uv < -max_dc_trim_uv or self.dc_trim_r_uv > max_dc_trim_uv)
        {
            return error.DcTrimOutOfRange;
        }
        if (self.impedance_ohm < min_impedance_ohm or self.impedance_ohm > max_impedance_ohm) {
            return error.ImpedanceOutOfRange;
        }
    }

    /// Computes attenuation-only L/R channel values (respecting `se_atten_floor_half_db`
    /// when driving `3.5 mm` SE earbuds).
    pub fn applyBalance(self: UnitCalibration, base_atten_half_db: u8, jack: amp_relays.OutputJack) StereoAtten {
        const floored: u8 = if (jack == .se_3_5mm)
            @max(base_atten_half_db, self.se_atten_floor_half_db)
        else
            base_atten_half_db;

        if (!self.balance_enabled or self.balance_half_db == 0) {
            return .{ .ch1_half_db = floored, .ch2_half_db = floored };
        }
        if (self.balance_half_db > 0) {
            const delta: u8 = @intCast(self.balance_half_db);
            return .{
                .ch1_half_db = floored +| delta,
                .ch2_half_db = floored,
            };
        }
        const delta: u8 = @intCast(-@as(i16, self.balance_half_db));
        return .{
            .ch1_half_db = floored,
            .ch2_half_db = floored +| delta,
        };
    }

    /// Applies balanced & floored stereo attenuation directly to `Es9039q2m`.
    pub fn applyVolumeToDac(
        self: UnitCalibration,
        dac: *es.Es9039q2m,
        base_atten_half_db: u8,
        jack: amp_relays.OutputJack,
    ) Error!StereoAtten {
        try self.validate();
        const pair = self.applyBalance(base_atten_half_db, jack);
        try dac.setVolumeHalfDb(pair.ch1_half_db, pair.ch2_half_db);
        return pair;
    }

    /// Encodes a canonical 24-byte `'ACAL'` v1 IEEE CRC-32 NVM record.
    pub fn encode(self: UnitCalibration, out: *[record_bytes]u8) Error!void {
        try self.validate();
        @memcpy(out[0..4], &record_magic);
        out[4] = record_version;
        var flags: u8 = 0;
        if (self.balance_enabled) flags |= 0x01;
        if (self.dc_trim_enabled) flags |= 0x02;
        out[5] = flags;
        out[6] = @bitCast(self.balance_half_db);
        out[7] = 0;
        writeI16Le(out[8..10], self.dc_trim_l_uv);
        writeI16Le(out[10..12], self.dc_trim_r_uv);
        writeU16Le(out[12..14], self.impedance_ohm);
        out[14] = self.se_atten_floor_half_db;
        out[15] = 0;
        writeU32Le(out[16..20], self.unit_serial_hash);
        const crc = ieeeCrc32(out[0..20]);
        writeU32Le(out[20..24], crc);
    }

    pub fn decode(in: *const [record_bytes]u8) Error!UnitCalibration {
        if (!std.mem.eql(u8, in[0..4], &record_magic)) return error.CorruptCalibrationRecord;
        if (in[4] != record_version) return error.CorruptCalibrationRecord;
        if (ieeeCrc32(in[0..20]) != readU32Le(in[20..24])) return error.CorruptCalibrationRecord;
        if ((in[5] & 0xFC) != 0) return error.CorruptCalibrationRecord;

        const cal = UnitCalibration{
            .balance_enabled = (in[5] & 0x01) != 0,
            .dc_trim_enabled = (in[5] & 0x02) != 0,
            .balance_half_db = @bitCast(in[6]),
            .dc_trim_l_uv = readI16Le(in[8..10]),
            .dc_trim_r_uv = readI16Le(in[10..12]),
            .impedance_ohm = readU16Le(in[12..14]),
            .se_atten_floor_half_db = in[14],
            .unit_serial_hash = readU32Le(in[16..20]),
        };
        try cal.validate();
        return cal;
    }
};

fn writeI16Le(dst: *[2]u8, val: i16) void {
    writeU16Le(dst, @bitCast(val));
}

fn readI16Le(src: *const [2]u8) i16 {
    return @bitCast(readU16Le(src));
}

fn writeU16Le(dst: *[2]u8, val: u16) void {
    dst[0] = @truncate(val);
    dst[1] = @truncate(val >> 8);
}

fn readU16Le(src: *const [2]u8) u16 {
    return @as(u16, src[0]) | (@as(u16, src[1]) << 8);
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

test "ACAL 24-byte calibration record encodes, decodes, and rejects corruption or out-of-range fields" {
    comptime std.debug.assert(record_bytes == 24);

    const cal = UnitCalibration{
        .balance_half_db = -3,
        .balance_enabled = true,
        .dc_trim_l_uv = -450,
        .dc_trim_r_uv = 320,
        .dc_trim_enabled = true,
        .impedance_ohm = 300,
        .se_atten_floor_half_db = 16,
        .unit_serial_hash = 0x5241_3845,
    };
    var blob: [record_bytes]u8 = undefined;
    try cal.encode(&blob);
    try std.testing.expectEqualStrings("ACAL", blob[0..4]);

    const decoded = try UnitCalibration.decode(&blob);
    try std.testing.expectEqual(cal, decoded);

    // Corrupting any payload byte fails CRC-32.
    blob[12] ^= 0x01;
    try std.testing.expectError(error.CorruptCalibrationRecord, UnitCalibration.decode(&blob));

    // Bounds checks on balance, DC trim, and impedance.
    var bad_bal = cal;
    bad_bal.balance_half_db = 13;
    try std.testing.expectError(error.BalanceOutOfRange, bad_bal.validate());

    var bad_dc = cal;
    bad_dc.dc_trim_l_uv = -2_001;
    try std.testing.expectError(error.DcTrimOutOfRange, bad_dc.validate());

    var bad_z = cal;
    bad_z.impedance_ohm = 15;
    try std.testing.expectError(error.ImpedanceOutOfRange, bad_z.validate());
    bad_z.impedance_ohm = 601;
    try std.testing.expectError(error.ImpedanceOutOfRange, bad_z.validate());
}

test "Impedance-gain profiles cover 16..600 Ohm and enforce SE HV and PD safety rules" {
    try std.testing.expectError(error.ImpedanceOutOfRange, profileForImpedance(8, .bal_4_4mm, true));
    try std.testing.expectError(error.ImpedanceOutOfRange, profileForImpedance(640, .bal_4_4mm, true));

    // 16 Ohm IEMs always stay in Portable low gain even on 4.4 mm BAL with PD.
    const iem = try profileForImpedance(16, .bal_4_4mm, true);
    try std.testing.expectEqual(ImpedanceBand.iem_low_z, iem.band);
    try std.testing.expectEqual(amp_relays.AmpMode.portable, iem.recommended_mode);
    try std.testing.expectEqual(amp_relays.Gain.low, iem.recommended_gain);

    // 32 Ohm balanced uses Desktop ±8.5V low-Z.
    const p32 = try profileForImpedance(32, .bal_4_4mm, true);
    try std.testing.expectEqual(amp_relays.AmpMode.desktop_8v5, p32.recommended_mode);

    // 300/600 Ohm balanced uses ±12.0V when PD active, falls back to ±8.5V on battery.
    const p600_pd = try profileForImpedance(600, .bal_4_4mm, true);
    try std.testing.expectEqual(amp_relays.AmpMode.desktop_12v0, p600_pd.recommended_mode);
    try std.testing.expectEqual(amp_relays.Gain.high, p600_pd.recommended_gain);

    const p600_batt = try profileForImpedance(600, .bal_4_4mm, false);
    try std.testing.expectEqual(amp_relays.AmpMode.desktop_8v5, p600_batt.recommended_mode);

    // 600 Ohm on 3.5 mm SE NEVER recommends Desktop HV.
    const p600_se = try profileForImpedance(600, .se_3_5mm, true);
    try std.testing.expectEqual(amp_relays.AmpMode.portable, p600_se.recommended_mode);
}

test "UnitCalibration applies attenuation-only L/R balance and SE safety floor to ES9039Q2M" {
    var clk = mock.MockClock{};
    var i2c = mock.MockI2cBus{};
    const dev = i2c.addDevice(es.default_i2c_addr).?;
    dev.regs[es.reg.chip_id_read] = es.expected_chip_id;
    dev.on_write = struct {
        fn cb(d: *mock.MockI2cBus.Device, r: u8, val: u8) void {
            if (r == es.reg.system_config and (val & es.reg.sys_soft_reset_bit) != 0) {
                d.regs[r] = val & ~es.reg.sys_soft_reset_bit;
            }
        }
    }.cb;

    var dac = try es.Es9039q2m.init(i2c.i2cBus(), clk.clock(), .{});
    const cal = UnitCalibration{ .balance_half_db = 4, .se_atten_floor_half_db = 14 };

    // On 3.5 mm SE, requesting 4 half-dB is clamped to floor 14; +4 balance adds 4 to Ch1.
    const pair_se = try cal.applyVolumeToDac(&dac, 4, .se_3_5mm);
    try std.testing.expectEqual(@as(u8, 18), pair_se.ch1_half_db);
    try std.testing.expectEqual(@as(u8, 14), pair_se.ch2_half_db);
    try std.testing.expectEqual(@as(u8, 18), dev.regs[es.reg.volume_ch1]);
    try std.testing.expectEqual(@as(u8, 14), dev.regs[es.reg.volume_ch2]);

    // On 4.4 mm BAL, SE floor does not apply.
    const pair_bal = try cal.applyVolumeToDac(&dac, 4, .bal_4_4mm);
    try std.testing.expectEqual(@as(u8, 8), pair_bal.ch1_half_db);
    try std.testing.expectEqual(@as(u8, 4), pair_bal.ch2_half_db);
}
