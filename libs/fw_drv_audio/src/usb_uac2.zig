//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! XMOS XU316 UAC2 asynchronous feedback and control bridge:
//! - Explicit USB 2.0 High-Speed 16.16 fixed-point asynchronous feedback
//!   calculation from DMA ring fill level with anti-windup PI drift control
//!   clamped strictly inside UAC2 ppm bounds.
//! - Host sample-rate (`44.1..768 kHz`, DoP, DSD64..DSD512) and host volume /
//!   mute synchronization to `ES9039Q2M` (0.5 dB steps, optional `ACAL` balance
//!   & SE attenuation floor).
//! - Exclusive USB-DAC mode ownership lock preventing concurrent DAP/BT
//!   interference while USB-DAC streaming is active.

const std = @import("std");
const amp_relays = @import("amp_relays.zig");
const calibration = @import("calibration.zig");
const es = @import("es9039q2m.zig");
const es_dsp = @import("es9039q2m_dsp.zig");
const mock = @import("mock.zig");
const xu = @import("xu316_usb.zig");

/// USB 2.0 High-Speed microframe rate (8000 microframes / second = 125 us period).
pub const usb_hs_uframes_per_sec: u32 = 8_000;

pub const Error = xu.Error || es_dsp.DspError || calibration.Error || error{
    ExclusiveLockHeld,
    NotLockOwner,
    InvalidDmaCapacity,
    UnsupportedHostFormat,
};

pub const FeedbackConfig = struct {
    /// Maximum feedback pull in parts-per-million (`1000` = +/-0.1%, well inside USB HS spec).
    max_ppm: u32 = 1_000,
    /// Proportional gain in ppm per full-scale half-buffer error.
    kp_ppm: u32 = 600,
    /// Integral gain in ppm per step per full-scale half-buffer error.
    ki_ppm: u32 = 40,
};

/// Computes the nominal USB 2.0 HS 16.16 fixed-point feedback value (samples
/// per 125 us microframe << 16) for an audio frame rate in Hz.
pub fn nominalFeedbackQ16_16(frame_rate_hz: u32) u32 {
    const scaled: u64 = (@as(u64, frame_rate_hz) << 16) + (usb_hs_uframes_per_sec / 2);
    return @intCast(@min(scaled / usb_hs_uframes_per_sec, std.math.maxInt(u32)));
}

/// Encodes a 16.16 feedback value into the 4-byte little-endian UAC2 HS
/// explicit feedback endpoint packet format.
pub fn encodeFeedbackLe4(q16_16: u32) [4]u8 {
    return .{
        @truncate(q16_16),
        @truncate(q16_16 >> 8),
        @truncate(q16_16 >> 16),
        @truncate(q16_16 >> 24),
    };
}

/// Maps a UAC2 stream `(format, rate)` pair to its effective stereo frame
/// transfer rate in Hz for asynchronous feedback calculation:
/// - PCM: exact sample rate (`44.1..768 kHz`)
/// - DoP: 16 DSD bits per PCM frame (`DSD64=176.4k`, `DSD128=352.8k`, `DSD256=705.6k`)
/// - Native DSD: 32 DSD bits per 32-bit frame (`DSD64=88.2k` .. `DSD512=705.6k`)
pub fn effectiveFrameRateHz(format: xu.Uac2Format, rate: xu.Uac2Rate) u32 {
    return switch (rate) {
        .none => 0,
        .dsd64 => if (format == .dop) 176_400 else 88_200,
        .dsd128 => if (format == .dop) 352_800 else 176_400,
        .dsd256 => if (format == .dop) 705_600 else 352_800,
        .dsd512 => 705_600,
        else => rate.hz(),
    };
}

pub const FeedbackLoop = struct {
    cfg: FeedbackConfig = .{},
    nominal_q16_16: u32 = nominalFeedbackQ16_16(48_000),
    integral_ppm: i64 = 0,
    last_feedback_q16_16: u32 = nominalFeedbackQ16_16(48_000),
    last_delta_ppm: i32 = 0,

    pub fn setRateHz(self: *FeedbackLoop, frame_rate_hz: u32) void {
        self.nominal_q16_16 = nominalFeedbackQ16_16(frame_rate_hz);
        self.integral_ppm = 0;
        self.last_feedback_q16_16 = self.nominal_q16_16;
        self.last_delta_ppm = 0;
    }

    /// Computes an updated 16.16 asynchronous feedback value from the current
    /// DMA ring fill level (`dma_fill <= dma_cap`), targeting 50% fill.
    ///
    /// - When `dma_fill < dma_cap / 2` (buffer draining), returns a value
    ///   slightly ABOVE nominal so the host sends samples slightly faster.
    /// - When `dma_fill > dma_cap / 2` (buffer filling), returns a value
    ///   slightly BELOW nominal so the host slows down smoothly.
    pub fn update(self: *FeedbackLoop, dma_fill: u32, dma_cap: u32) Error!u32 {
        if (dma_cap < 2) return error.InvalidDmaCapacity;
        const clamped_fill: u32 = @min(dma_fill, dma_cap);
        const target: i64 = @as(i64, dma_cap / 2);
        const err_samples: i64 = target - @as(i64, clamped_fill); // + when draining

        const p_ppm: i64 = @divTrunc(err_samples * @as(i64, self.cfg.kp_ppm), target);
        const i_step: i64 = @divTrunc(err_samples * @as(i64, self.cfg.ki_ppm), target);

        const max_i: i64 = @min(@as(i64, self.cfg.max_ppm), std.math.maxInt(i32));
        self.integral_ppm = std.math.clamp(self.integral_ppm +| i_step, -max_i, max_i);

        const total_ppm: i64 = std.math.clamp(p_ppm +| self.integral_ppm, -max_i, max_i);
        const delta_q: i64 = @intCast(@divTrunc(@as(i128, self.nominal_q16_16) * total_ppm, 1_000_000));
        const adjusted: i64 = @as(i64, self.nominal_q16_16) +| delta_q;
        const out: u32 = @intCast(std.math.clamp(adjusted, 0, @as(i64, std.math.maxInt(u32))));

        self.last_delta_ppm = @intCast(total_ppm);
        self.last_feedback_q16_16 = out;
        return out;
    }
};

pub const DacFormatSpec = struct {
    mode: es.InputMode,
    rate: es.SampleRate,
    depth: es.BitDepth,
};

/// Translates an XU316 UAC2 `(format, rate)` pair into the corresponding
/// `ES9039Q2M` DAC mode, sample rate, and bit depth.
pub fn mapUac2ToDac(format: xu.Uac2Format, rate: xu.Uac2Rate) Error!DacFormatSpec {
    if (format == .none or rate == .none) return error.UnsupportedHostFormat;

    const es_rate: es.SampleRate = switch (rate) {
        .none => return error.UnsupportedHostFormat,
        .pcm_44k1 => .pcm_44k1,
        .pcm_48k => .pcm_48k,
        .pcm_88k2 => .pcm_88k2,
        .pcm_96k => .pcm_96k,
        .pcm_176k4 => .pcm_176k4,
        .pcm_192k => .pcm_192k,
        .pcm_352k8 => .pcm_352k8,
        .pcm_384k => .pcm_384k,
        .pcm_705k6 => .pcm_705k6,
        .pcm_768k => .pcm_768k,
        .dsd64 => .dsd64,
        .dsd128 => .dsd128,
        .dsd256 => .dsd256,
        .dsd512 => .dsd512,
    };

    const mode: es.InputMode = switch (format) {
        .none => return error.UnsupportedHostFormat,
        .pcm_16, .pcm_24, .pcm_32 => .i2s_pcm,
        .dop => .dop,
        .dsd_native => .dsd_native,
    };

    const depth: es.BitDepth = switch (format) {
        .pcm_16 => .bits_16,
        .pcm_24, .dop => .bits_24,
        .pcm_32, .dsd_native => .bits_32,
        .none => return error.UnsupportedHostFormat,
    };

    // Validate PCM vs DSD consistency before touching hardware.
    if (mode == .i2s_pcm and es_rate.isDsd()) return error.UnsupportedHostFormat;
    if ((mode == .dop or mode == .dsd_native) and !es_rate.isDsd()) return error.UnsupportedHostFormat;
    if (mode == .dop and es_rate == .dsd512) return error.UnsupportedHostFormat;

    return .{ .mode = mode, .rate = es_rate, .depth = depth };
}

pub const SyncStepResult = struct {
    status: xu.BridgeStatus,
    format_changed: bool,
    volume_synced: bool,
    mute_synced: bool,
    feedback_q16_16: u32,
    feedback_packet: [4]u8,
};

pub const Uac2BridgeController = struct {
    bridge: *xu.Xu316Usb,
    feedback: FeedbackLoop = .{},
    exclusive_owner: ?u32 = null,
    active_format: xu.Uac2Format = .none,
    active_rate: xu.Uac2Rate = .none,
    last_host_vol_half_db: ?u8 = null,
    last_host_muted: ?bool = null,

    pub fn init(bridge: *xu.Xu316Usb, fb_cfg: FeedbackConfig) Uac2BridgeController {
        return .{
            .bridge = bridge,
            .feedback = .{ .cfg = fb_cfg },
        };
    }

    pub fn isExclusiveLocked(self: *const Uac2BridgeController) bool {
        return self.exclusive_owner != null;
    }

    /// Acquires exclusive USB-DAC ownership and enters XU316 USB-DAC mode
    /// (with `USB2512B` hub reset handoff). Rejects competing owners with
    /// `error.ExclusiveLockHeld`.
    pub fn acquireExclusiveMode(self: *Uac2BridgeController, owner_id: u32) Error!void {
        if (self.exclusive_owner) |cur| {
            if (cur != owner_id) return error.ExclusiveLockHeld;
            return;
        }
        try self.bridge.enterUsbDacMode();
        self.exclusive_owner = owner_id;
        self.active_format = .none;
        self.active_rate = .none;
        self.last_host_vol_half_db = null;
        self.last_host_muted = null;
    }

    /// Releases exclusive USB-DAC ownership and cleanly exits XU316 USB-DAC mode.
    pub fn releaseExclusiveMode(self: *Uac2BridgeController, owner_id: u32) Error!void {
        const cur = self.exclusive_owner orelse return error.NotLockOwner;
        if (cur != owner_id) return error.NotLockOwner;
        try self.bridge.exitUsbDacMode();
        self.exclusive_owner = null;
        self.active_format = .none;
        self.active_rate = .none;
        self.last_host_vol_half_db = null;
        self.last_host_muted = null;
    }

    /// Polls XU316 UAC2 state, negotiates clock & ES9039Q2M format on host rate
    /// changes, synchronizes host volume/mute to ES9039Q2M (0.5 dB steps), and
    /// computes the next explicit 16.16 asynchronous feedback packet.
    pub fn pollAndSync(
        self: *Uac2BridgeController,
        owner_id: u32,
        dac: *es.Es9039q2m,
        dma_fill: u32,
        dma_cap: u32,
        cal: ?calibration.UnitCalibration,
        jack: amp_relays.OutputJack,
        switch_cfg: es_dsp.ModeSwitchConfig,
    ) Error!SyncStepResult {
        const cur = self.exclusive_owner orelse return error.NotLockOwner;
        if (cur != owner_id) return error.NotLockOwner;

        var st = try self.bridge.readStatus();
        var fmt_changed = false;

        if (st.format != .none and st.rate != .none and
            (st.format != self.active_format or st.rate != self.active_rate))
        {
            const spec = try mapUac2ToDac(st.format, st.rate);
            st = try self.bridge.negotiateClockAndFormat();
            var cfg = switch_cfg;
            cfg.unmute_after = !st.host_muted;
            _ = try es_dsp.switchAudioMode(dac, spec.mode, spec.rate, spec.depth, cfg);
            self.active_format = st.format;
            self.active_rate = st.rate;
            self.feedback.setRateHz(effectiveFrameRateHz(st.format, st.rate));
            fmt_changed = true;
        }

        var vol_synced = false;
        if (if (self.last_host_vol_half_db) |prev| prev != st.host_vol_half_db else true) {
            if (cal) |c| {
                _ = try c.applyVolumeToDac(dac, st.host_vol_half_db, jack);
            } else {
                try dac.setStereoVolumeHalfDb(st.host_vol_half_db);
            }
            self.last_host_vol_half_db = st.host_vol_half_db;
            vol_synced = true;
        }

        var mute_synced = false;
        if (if (self.last_host_muted) |prev| prev != st.host_muted else true) {
            if (st.host_muted) {
                try dac.mute();
            } else {
                try dac.unmute();
            }
            self.last_host_muted = st.host_muted;
            mute_synced = true;
        }

        const fb = try self.feedback.update(dma_fill, dma_cap);
        return .{
            .status = st,
            .format_changed = fmt_changed,
            .volume_synced = vol_synced,
            .mute_synced = mute_synced,
            .feedback_q16_16 = fb,
            .feedback_packet = encodeFeedbackLe4(fb),
        };
    }
};

fn simDacAndXu(i2c: *mock.MockI2cBus) struct { dac: *mock.MockI2cBus.Device, xu: *mock.MockI2cBus.Device } {
    const dac_dev = i2c.addDevice(es.default_i2c_addr).?;
    dac_dev.regs[es.reg.chip_id_read] = es.expected_chip_id;
    dac_dev.on_write = struct {
        fn cb(d: *mock.MockI2cBus.Device, r: u8, val: u8) void {
            if (r == es.reg.system_config and (val & es.reg.sys_soft_reset_bit) != 0) {
                d.regs[r] = val & ~es.reg.sys_soft_reset_bit;
            } else if (r == es.reg.data_path_config) {
                if (val == 0x02) {
                    d.regs[es.reg.status_read] = es.reg.status_locked_bit | es.reg.status_dsd_bit;
                } else if (val == 0x01) {
                    d.regs[es.reg.status_read] = es.reg.status_locked_bit | es.reg.status_dop_bit;
                } else {
                    d.regs[es.reg.status_read] = es.reg.status_locked_bit;
                }
            }
        }
    }.cb;

    const xu_dev = i2c.addDevice(xu.default_i2c_addr).?;
    xu_dev.regs[xu.reg.magic] = xu.expected_magic;
    xu_dev.regs[xu.reg.protocol_ver] = xu.expected_protocol_ver;
    xu_dev.regs[xu.reg.status] = xu.reg.status_ready_bit;
    xu_dev.on_write = struct {
        fn cb(d: *mock.MockI2cBus.Device, r: u8, val: u8) void {
            if (r == xu.reg.command and val == xu.reg.cmd_apply_clock) {
                d.regs[xu.reg.status] |= xu.reg.status_clock_locked_bit;
            }
        }
    }.cb;
    return .{ .dac = dac_dev, .xu = xu_dev };
}

test "UAC2 16.16 asynchronous feedback prevents DMA drift and clamps within ppm bounds" {
    try std.testing.expectEqual(@as(u32, 0x0006_0000), nominalFeedbackQ16_16(48_000));
    try std.testing.expectEqual(@as(u32, 0x0060_0000), nominalFeedbackQ16_16(768_000));
    const nom44 = nominalFeedbackQ16_16(44_100);
    try std.testing.expectEqual(@as(u32, 0x0005_8333), nom44);

    var fb = FeedbackLoop{};
    fb.setRateHz(48_000);

    try std.testing.expectError(error.InvalidDmaCapacity, fb.update(0, 1));
    // Exactly half-full (512 / 1024) stays at nominal.
    try std.testing.expectEqual(@as(u32, 0x0006_0000), try fb.update(512, 1_024));
    // Draining (256 / 1024) pulls feedback UP (> nominal).
    const fast = try fb.update(256, 1_024);
    try std.testing.expect(fast > 0x0006_0000);
    // Filling (900 / 1024) pulls feedback DOWN (< nominal) after integral settles.
    var slow: u32 = fast;
    for (0..10) |_| slow = try fb.update(900, 1_024);
    try std.testing.expect(slow < 0x0006_0000);

    // Extreme starvation clamps cleanly within +/- max_ppm (1000 ppm -> <= 0x0006_0189).
    var max_out: u32 = 0;
    for (0..50) |_| max_out = try fb.update(0, 1_024);
    try std.testing.expect(fb.last_delta_ppm <= 1_000);
    try std.testing.expect(max_out <= 0x0006_0190);
}

test "Uac2BridgeController enforces exclusive USB-DAC lock and syncs rate, volume, mute to ES9039Q2M" {
    var clk = mock.MockClock{};
    var i2c = mock.MockI2cBus{};
    const devs = simDacAndXu(&i2c);

    var dac = try es.Es9039q2m.init(i2c.i2cBus(), clk.clock(), .{});
    var core_en = mock.MockGpioPin{};
    var reset_n = mock.MockGpioPin{};
    var clk_sel = mock.MockGpioPin{};
    var hub_rst = mock.MockGpioPin{};
    var bridge = try xu.Xu316Usb.init(
        i2c.i2cBus(),
        clk.clock(),
        .{ .core_en = core_en.pin(), .reset_n = reset_n.pin(), .clk_sel = clk_sel.pin(), .hub_reset_n = hub_rst.pin() },
        .{},
    );

    var ctrl = Uac2BridgeController.init(&bridge, .{});
    try std.testing.expectError(
        error.NotLockOwner,
        ctrl.pollAndSync(1, &dac, 512, 1024, null, .bal_4_4mm, .{}),
    );

    try ctrl.acquireExclusiveMode(1);
    try std.testing.expectError(error.ExclusiveLockHeld, ctrl.acquireExclusiveMode(2));
    try std.testing.expectError(error.NotLockOwner, ctrl.releaseExclusiveMode(2));

    // Host selects native DSD512, attenuation 24 (-12.0 dB), unmuted.
    devs.xu.regs[xu.reg.audio_format] = @backingInt(xu.Uac2Format.dsd_native);
    devs.xu.regs[xu.reg.sample_rate] = @backingInt(xu.Uac2Rate.dsd512);
    devs.xu.regs[xu.reg.host_vol_atten] = 24;
    devs.xu.regs[xu.reg.status] = xu.reg.status_ready_bit | xu.reg.status_usb_enum_bit | xu.reg.status_stream_active_bit;

    const r1 = try ctrl.pollAndSync(1, &dac, 400, 1_024, null, .bal_4_4mm, .{});
    try std.testing.expect(r1.format_changed);
    try std.testing.expect(r1.volume_synced);
    try std.testing.expect(r1.mute_synced);
    try std.testing.expectEqual(es.SampleRate.dsd512, dac.sample_rate);
    try std.testing.expectEqual(@as(u8, 24), dac.vol_ch1_half_db);
    try std.testing.expect(!dac.isMuted());
    try std.testing.expect(!clk_sel.level); // 45.1584 MHz family

    // Host mutes and switches to PCM 768 kHz with calibrated balance.
    devs.xu.regs[xu.reg.audio_format] = @backingInt(xu.Uac2Format.pcm_32);
    devs.xu.regs[xu.reg.sample_rate] = @backingInt(xu.Uac2Rate.pcm_768k);
    devs.xu.regs[xu.reg.host_vol_atten] = 10;
    devs.xu.regs[xu.reg.status] = xu.reg.status_ready_bit | xu.reg.status_usb_enum_bit | xu.reg.status_host_muted_bit;

    const cal = calibration.UnitCalibration{ .balance_half_db = 2, .se_atten_floor_half_db = 16 };
    const r2 = try ctrl.pollAndSync(1, &dac, 512, 1_024, cal, .se_3_5mm, .{});
    try std.testing.expect(r2.format_changed);
    try std.testing.expect(dac.isMuted());
    try std.testing.expectEqual(@as(u8, 18), devs.dac.regs[es.reg.volume_ch1]); // floor 16 + balance 2
    try std.testing.expectEqual(@as(u8, 16), devs.dac.regs[es.reg.volume_ch2]);
    try std.testing.expect(clk_sel.level); // 49.152 MHz family

    try ctrl.releaseExclusiveMode(1);
    try std.testing.expect(!ctrl.isExclusiveLocked());
    try std.testing.expect(!core_en.level);
    try std.testing.expect(hub_rst.level);
}

test "nominalFeedbackQ16_16 and FeedbackLoop handle extreme rates and max_ppm without overflow" {
    try std.testing.expectEqual(std.math.maxInt(u32), nominalFeedbackQ16_16(std.math.maxInt(u32)));
    var fb = FeedbackLoop{ .cfg = .{ .max_ppm = std.math.maxInt(u32), .kp_ppm = 1_000_000, .ki_ppm = 1_000_000 } };
    fb.setRateHz(std.math.maxInt(u32));
    const out = try fb.update(0, 1024);
    try std.testing.expect(out <= std.math.maxInt(u32));
    try std.testing.expectError(error.InvalidDmaCapacity, fb.update(0, 1));
}
