//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CTIA 4-conductor TRRS inline 3/4-button resistor-ladder impedance detector
//! and Rev 1.1 passive wet-jack moisture guard (`JACK35_MOIST_ADC` /
//! `JACK44_MOIST_ADC`) protecting `TLV320ADC5120` MICBIAS and headphone outputs.
//!
//! Hardware voltage contract (`ra8p1_pinmux.json` / `ereader_rev1_spec.md`):
//! - `DET35_FILT` / `DET44_FILT` via 10k / 100n / clamp:
//!   - `>= 2900 mV` (`~3.3V`): dry empty jack
//!   - `450..2850 mV`: wet / liquid contamination
//!   - `<= 350 mV` (`~0V`): dry plug inserted
//! - CTIA inline button resistance ladder (Android Wired Audio Headset Spec):
//!   - `<= 70 Ohm`: Play/Pause (Function / Hook)
//!   - `110..180 Ohm` (nom 135 Ohm): Voice Assist
//!   - `210..290 Ohm` (nom 240 Ohm): Volume Up
//!   - `360..680 Ohm` (nom 470 Ohm): Volume Down
//!   - `>= 800 Ohm`: Idle electret microphone capsule

const std = @import("std");
const adc_mod = @import("tlv320adc5120.zig");
const mock = @import("mock.zig");

pub const GuardError = adc_mod.Error || error{
    WetJackLockout,
    InvalidDividerParams,
};

pub const MoistureBand = enum(u8) {
    dry_plug,
    wet_contaminated,
    dry_empty,
    ambiguous,
};

pub const WetJackConfig = struct {
    /// Max millivolts considered a dry inserted plug (`~0 V`).
    dry_plug_max_mv: u16 = 350,
    /// Inclusive window `[wet_min_mv, wet_max_mv]` indicating liquid leakage.
    wet_min_mv: u16 = 450,
    wet_max_mv: u16 = 2_850,
    /// Min millivolts considered a dry empty jack (`~3.3 V`).
    dry_empty_min_mv: u16 = 2_900,
    /// Consecutive wet samples required to latch wet-jack lockout.
    wet_trip_samples: u8 = 2,
    /// Consecutive dry samples required to clear a latched wet-jack lockout.
    dry_clear_samples: u8 = 4,
};

pub const WetJackGuard = struct {
    cfg: WetJackConfig = .{},
    wet_latched: bool = false,
    wet_streak: u8 = 0,
    dry_streak: u8 = 0,
    last_band: MoistureBand = .dry_empty,
    last_mv: u16 = 3_300,

    pub fn classifyMillivolts(self: *const WetJackGuard, mv: u16) MoistureBand {
        if (mv <= self.cfg.dry_plug_max_mv) return .dry_plug;
        if (mv >= self.cfg.wet_min_mv and mv <= self.cfg.wet_max_mv) return .wet_contaminated;
        if (mv >= self.cfg.dry_empty_min_mv) return .dry_empty;
        return .ambiguous;
    }

    /// Feeds a fresh ADC millivolt reading and returns whether the jack is
    /// currently locked out due to moisture contamination.
    pub fn sample(self: *WetJackGuard, mv: u16) bool {
        self.last_mv = mv;
        const band = self.classifyMillivolts(mv);
        self.last_band = band;

        switch (band) {
            .wet_contaminated => {
                self.dry_streak = 0;
                if (self.wet_streak < 255) self.wet_streak += 1;
                if (self.wet_streak >= @max(self.cfg.wet_trip_samples, 1)) {
                    self.wet_latched = true;
                }
            },
            .dry_empty, .dry_plug => {
                self.wet_streak = 0;
                if (self.dry_streak < 255) self.dry_streak += 1;
                if (self.wet_latched and self.dry_streak >= @max(self.cfg.dry_clear_samples, 1)) {
                    self.wet_latched = false;
                }
            },
            .ambiguous => {
                // Ambiguous guard band never clears a wet latch and resets dry recovery streak.
                self.dry_streak = 0;
            },
        }
        return self.wet_latched;
    }

    pub fn isLockedOut(self: *const WetJackGuard) bool {
        return self.wet_latched;
    }
};

pub const HeadsetPlugType = enum(u8) {
    unplugged,
    /// 3-pole TRS headphones only (sleeve shorted continuously to GND).
    trs_headphones_only,
    /// 4-pole CTIA TRRS headset with electret microphone capsule.
    ctia_headset_mic,
    /// Jack blocked by wet-port moisture lockout.
    wet_lockout,
};

pub const CtiaButton = enum(u8) {
    none,
    play_pause,
    voice_assist,
    volume_up,
    volume_down,
};

pub const ButtonEvent = union(enum) {
    none,
    short_press: CtiaButton,
    long_press: CtiaButton,
    double_press: CtiaButton,
};

pub const CtiaConfig = struct {
    /// MICBIAS excitation voltage in millivolts (2750 mV default for TLV320ADC5120 VREF).
    micbias_mv: u16 = 2_750,
    /// Series MICBIAS pull-up resistor in Ohms (standard 2.2 kOhm CTIA bias network).
    bias_resistor_ohm: u32 = 2_200,
    /// Debounce confirmation window in ms before a button press registers.
    debounce_ms: u32 = 30,
    /// Hold duration in ms that upgrades a press to `.long_press`.
    long_press_ms: u32 = 600,
    /// Max inter-click window in ms for `.double_press` on Play/Pause.
    double_press_window_ms: u32 = 320,
};

/// Computes sleeve load impedance in Ohms from `sleeve_mv` across a divider
/// fed by `micbias_mv` through `bias_resistor_ohm`:
/// `R_load = R_bias * V_sleeve / (V_bias - V_sleeve)`.
pub fn sleeveImpedanceOhm(sleeve_mv: u16, micbias_mv: u16, bias_resistor_ohm: u32) GuardError!u32 {
    if (micbias_mv == 0 or bias_resistor_ohm == 0) return error.InvalidDividerParams;
    if (sleeve_mv >= micbias_mv) return 100_000;
    const denom: u64 = @as(u64, micbias_mv) - @as(u64, sleeve_mv);
    const num: u64 = @as(u64, bias_resistor_ohm) * @as(u64, sleeve_mv);
    const ohms = num / denom;
    return @intCast(@min(ohms, 100_000));
}

/// Classifies a measured CTIA sleeve resistance (Ohms) per the Android Wired
/// Audio Headset Specification.
pub fn classifyButtonOhm(ohm: u32) CtiaButton {
    if (ohm <= 70) return .play_pause;
    if (ohm >= 110 and ohm <= 180) return .voice_assist;
    if (ohm >= 210 and ohm <= 290) return .volume_up;
    if (ohm >= 360 and ohm <= 680) return .volume_down;
    return .none;
}

/// Classifies a newly inserted 3.5 mm plug from its steady-state sleeve
/// impedance (`>= 800 Ohm` = CTIA electret mic, `<= 15 Ohm` = TRS sleeve-to-GND).
pub fn classifyPlugOhm(ohm: u32) HeadsetPlugType {
    if (ohm <= 15) return .trs_headphones_only;
    if (ohm >= 800) return .ctia_headset_mic;
    return .trs_headphones_only;
}

pub const CtiaButtonDetector = struct {
    cfg: CtiaConfig = .{},
    plug_type: HeadsetPlugType = .unplugged,
    candidate_btn: CtiaButton = .none,
    candidate_since_ms: u64 = 0,
    active_btn: CtiaButton = .none,
    active_since_ms: u64 = 0,
    long_emitted: bool = false,
    pending_single_btn: CtiaButton = .none,
    pending_release_ms: u64 = 0,

    pub fn reset(self: *CtiaButtonDetector) void {
        self.plug_type = .unplugged;
        self.candidate_btn = .none;
        self.active_btn = .none;
        self.long_emitted = false;
        self.pending_single_btn = .none;
        self.pending_release_ms = 0;
    }

    pub fn onPlugState(self: *CtiaButtonDetector, inserted: bool, wet: bool, initial_sleeve_ohm: u32) HeadsetPlugType {
        if (wet) {
            self.reset();
            self.plug_type = .wet_lockout;
            return self.plug_type;
        }
        if (!inserted) {
            self.reset();
            return .unplugged;
        }
        if (self.plug_type == .unplugged or self.plug_type == .wet_lockout) {
            self.plug_type = classifyPlugOhm(initial_sleeve_ohm);
        }
        return self.plug_type;
    }

    /// Updates button state from a live sleeve resistance reading at `now_ms`.
    pub fn updateOhm(self: *CtiaButtonDetector, ohm: u32, now_ms: u64) ButtonEvent {
        if (self.plug_type != .ctia_headset_mic) return .none;

        // Flush a pending single press once double-press window expires.
        if (self.pending_single_btn != .none and
            self.active_btn == .none and
            (now_ms -% self.pending_release_ms) >= self.cfg.double_press_window_ms)
        {
            const emitted = self.pending_single_btn;
            self.pending_single_btn = .none;
            return .{ .short_press = emitted };
        }

        const raw_btn = classifyButtonOhm(ohm);

        if (raw_btn != self.candidate_btn) {
            self.candidate_btn = raw_btn;
            self.candidate_since_ms = now_ms;
            return .none;
        }

        // Wait for debounce settling.
        if ((now_ms -% self.candidate_since_ms) < self.cfg.debounce_ms) {
            return .none;
        }

        // Handle stable button press transition.
        if (raw_btn != .none and self.active_btn == .none) {
            self.active_btn = raw_btn;
            self.active_since_ms = now_ms;
            self.long_emitted = false;
            return .none;
        }

        // Handle long-press promotion while held.
        if (self.active_btn != .none and raw_btn == self.active_btn) {
            if (!self.long_emitted and (now_ms -% self.active_since_ms) >= self.cfg.long_press_ms) {
                self.long_emitted = true;
                self.pending_single_btn = .none;
                return .{ .long_press = self.active_btn };
            }
            return .none;
        }

        // Handle release transition.
        if (raw_btn == .none and self.active_btn != .none) {
            const released = self.active_btn;
            const was_long = self.long_emitted;
            self.active_btn = .none;
            self.long_emitted = false;
            if (was_long) return .none;

            if (released == .play_pause) {
                if (self.pending_single_btn == .play_pause and
                    (now_ms -% self.pending_release_ms) < self.cfg.double_press_window_ms)
                {
                    self.pending_single_btn = .none;
                    return .{ .double_press = .play_pause };
                }
                self.pending_single_btn = .play_pause;
                self.pending_release_ms = now_ms;
                return .none;
            }
            return .{ .short_press = released };
        }

        return .none;
    }

    pub fn updateMillivolts(self: *CtiaButtonDetector, sleeve_mv: u16, now_ms: u64) GuardError!ButtonEvent {
        const ohm = try sleeveImpedanceOhm(sleeve_mv, self.cfg.micbias_mv, self.cfg.bias_resistor_ohm);
        return self.updateOhm(ohm, now_ms);
    }
};

pub const GuardedHeadsetPoll = struct {
    wet_locked_out: bool,
    plug_type: HeadsetPlugType,
    button_event: ButtonEvent,
    sleeve_ohm: u32,
};

/// Coordinates `WetJackGuard`, `CtiaButtonDetector`, and `Tlv320adc5120`:
/// immediately kills MICBIAS and refuses headset mic activation whenever wet
/// contamination is detected on the 3.5 mm TRRS jack.
pub fn pollGuardedHeadset(
    adc: *adc_mod.Tlv320adc5120,
    wet_guard: *WetJackGuard,
    detector: *CtiaButtonDetector,
    moist_adc_mv: u16,
    sleeve_adc_mv: u16,
    now_ms: u64,
) GuardError!GuardedHeadsetPoll {
    const wet = wet_guard.sample(moist_adc_mv);
    if (wet) {
        if (adc.mic_bias != .off) try adc.setMicBias(.off);
        if (adc.source == .headset_mic or adc.source == .dual) {
            try adc.selectInput(.none);
        }
        _ = detector.onPlugState(false, true, 0);
        return .{
            .wet_locked_out = true,
            .plug_type = .wet_lockout,
            .button_event = .none,
            .sleeve_ohm = 0,
        };
    }

    const hw_st = try adc.detectHeadset();
    const ohm = try sleeveImpedanceOhm(sleeve_adc_mv, detector.cfg.micbias_mv, detector.cfg.bias_resistor_ohm);
    const plug = detector.onPlugState(hw_st.jack_inserted, false, ohm);
    if (plug != .ctia_headset_mic) {
        if (adc.mic_bias != .off) try adc.setMicBias(.off);
        return .{
            .wet_locked_out = false,
            .plug_type = plug,
            .button_event = .none,
            .sleeve_ohm = ohm,
        };
    }

    const ev = detector.updateOhm(ohm, now_ms);
    return .{
        .wet_locked_out = false,
        .plug_type = plug,
        .button_event = ev,
        .sleeve_ohm = ohm,
    };
}

/// Safely enables the 3.5 mm CTIA headset microphone on `Tlv320adc5120` only
/// when `WetJackGuard` confirms the jack is dry.
pub fn enableHeadsetMicGuarded(adc: *adc_mod.Tlv320adc5120, wet_guard: *const WetJackGuard) GuardError!void {
    if (wet_guard.isLockedOut()) return error.WetJackLockout;
    try adc.selectInput(.headset_mic);
}

fn simAdcWake(dev: *mock.MockI2cBus.Device, r: u8, val: u8) void {
    if (r == adc_mod.reg.sleep_cfg) {
        dev.regs[adc_mod.reg.dev_sts1] = if ((val & adc_mod.reg.sleep_enz_bit) != 0)
            adc_mod.reg.dev_sts1_active_val
        else
            0x00;
    }
}

test "WetJackGuard classifies dry/wet bands with trip and recovery hysteresis" {
    var guard = WetJackGuard{};
    try std.testing.expectEqual(MoistureBand.dry_empty, guard.classifyMillivolts(3_280));
    try std.testing.expectEqual(MoistureBand.wet_contaminated, guard.classifyMillivolts(1_400));
    try std.testing.expectEqual(MoistureBand.dry_plug, guard.classifyMillivolts(40));
    try std.testing.expectEqual(MoistureBand.ambiguous, guard.classifyMillivolts(400));

    // Single transient wet glitch does not latch; 2 consecutive wet samples latch.
    try std.testing.expect(!guard.sample(1_500));
    try std.testing.expect(guard.sample(1_450));
    try std.testing.expect(guard.isLockedOut());

    // Ambiguous sample resets dry recovery counter; 4 consecutive dry samples clear.
    try std.testing.expect(guard.sample(3_250));
    try std.testing.expect(guard.sample(400)); // ambiguous resets streak
    try std.testing.expect(guard.sample(3_250));
    try std.testing.expect(guard.sample(3_260));
    try std.testing.expect(guard.sample(3_270));
    try std.testing.expect(!guard.sample(3_280));
    try std.testing.expect(!guard.isLockedOut());
}

test "CTIA impedance calculator and 3/4-button short, long, and double-press state machine" {
    try std.testing.expectError(error.InvalidDividerParams, sleeveImpedanceOhm(100, 0, 2200));
    // 240 Ohm button with 2200 Ohm bias at 2750 mV -> ~270 mV.
    const ohm_vol_up = try sleeveImpedanceOhm(270, 2_750, 2_200);
    try std.testing.expectEqual(CtiaButton.volume_up, classifyButtonOhm(ohm_vol_up));
    // 470 Ohm button -> ~484 mV.
    const ohm_vol_dn = try sleeveImpedanceOhm(484, 2_750, 2_200);
    try std.testing.expectEqual(CtiaButton.volume_down, classifyButtonOhm(ohm_vol_dn));
    // 135 Ohm voice assist -> ~159 mV.
    const ohm_voice = try sleeveImpedanceOhm(159, 2_750, 2_200);
    try std.testing.expectEqual(CtiaButton.voice_assist, classifyButtonOhm(ohm_voice));
    // 20 Ohm play/pause -> ~25 mV.
    const ohm_play = try sleeveImpedanceOhm(25, 2_750, 2_200);
    try std.testing.expectEqual(CtiaButton.play_pause, classifyButtonOhm(ohm_play));

    var det = CtiaButtonDetector{};
    try std.testing.expectEqual(HeadsetPlugType.trs_headphones_only, det.onPlugState(true, false, 5));
    det.reset();
    try std.testing.expectEqual(HeadsetPlugType.ctia_headset_mic, det.onPlugState(true, false, 2_000));

    // Short press Volume Up (240 Ohm).
    try std.testing.expectEqual(ButtonEvent.none, det.updateOhm(240, 100));
    try std.testing.expectEqual(ButtonEvent.none, det.updateOhm(240, 140)); // active
    try std.testing.expectEqual(ButtonEvent.none, det.updateOhm(2_000, 180)); // release start
    try std.testing.expectEqual(ButtonEvent{ .short_press = .volume_up }, det.updateOhm(2_000, 220));

    // Long press Volume Down (470 Ohm held >= 600 ms).
    try std.testing.expectEqual(ButtonEvent.none, det.updateOhm(470, 300));
    try std.testing.expectEqual(ButtonEvent.none, det.updateOhm(470, 340));
    try std.testing.expectEqual(ButtonEvent{ .long_press = .volume_down }, det.updateOhm(470, 950));
    // Release after long press does not emit spurious short press.
    try std.testing.expectEqual(ButtonEvent.none, det.updateOhm(2_000, 1_000));
    try std.testing.expectEqual(ButtonEvent.none, det.updateOhm(2_000, 1_050));

    // Double press Play/Pause (20 Ohm twice within 320 ms).
    try std.testing.expectEqual(ButtonEvent.none, det.updateOhm(20, 2_000));
    try std.testing.expectEqual(ButtonEvent.none, det.updateOhm(20, 2_035));
    try std.testing.expectEqual(ButtonEvent.none, det.updateOhm(2_000, 2_070));
    try std.testing.expectEqual(ButtonEvent.none, det.updateOhm(2_000, 2_105)); // pending single
    try std.testing.expectEqual(ButtonEvent.none, det.updateOhm(20, 2_150));
    try std.testing.expectEqual(ButtonEvent.none, det.updateOhm(20, 2_185));
    try std.testing.expectEqual(ButtonEvent.none, det.updateOhm(2_000, 2_210));
    try std.testing.expectEqual(ButtonEvent{ .double_press = .play_pause }, det.updateOhm(2_000, 2_245));
}

test "pollGuardedHeadset locks out TLV320ADC5120 MICBIAS on wet jack contamination" {
    var i2c = mock.MockI2cBus{};
    var clk = mock.MockClock{};
    const dev = i2c.addDevice(adc_mod.default_i2c_addr).?;
    dev.on_write = simAdcWake;

    var jack35 = mock.MockGpioPin{ .level = false }; // plugged in
    var adc = try adc_mod.Tlv320adc5120.init(
        i2c.i2cBus(),
        clk.clock(),
        .{ .jack_det_35_n = jack35.pin() },
        .{},
    );
    var guard = WetJackGuard{};
    var det = CtiaButtonDetector{};

    // Dry plug inserted -> headset mic enabled cleanly.
    const dry_poll = try pollGuardedHeadset(&adc, &guard, &det, 50, 1_300, 100);
    try std.testing.expect(!dry_poll.wet_locked_out);
    try std.testing.expectEqual(HeadsetPlugType.ctia_headset_mic, dry_poll.plug_type);
    try enableHeadsetMicGuarded(&adc, &guard);
    try std.testing.expect((dev.regs[adc_mod.reg.pwr_cfg] & adc_mod.reg.pwr_micbias_pdz_bit) != 0);

    // Liquid enters 3.5 mm jack (2 samples @ 1600 mV) -> MICBIAS killed immediately & re-enable blocked!
    _ = try pollGuardedHeadset(&adc, &guard, &det, 1_600, 900, 200);
    const wet_poll = try pollGuardedHeadset(&adc, &guard, &det, 1_600, 900, 250);
    try std.testing.expect(wet_poll.wet_locked_out);
    try std.testing.expectEqual(HeadsetPlugType.wet_lockout, wet_poll.plug_type);
    try std.testing.expectEqual(adc_mod.MicBiasLevel.off, adc.mic_bias);
    try std.testing.expectEqual(adc_mod.InputSource.none, adc.source);
    try std.testing.expectEqual(@as(u8, 0), dev.regs[adc_mod.reg.pwr_cfg] & adc_mod.reg.pwr_micbias_pdz_bit);
    try std.testing.expectError(error.WetJackLockout, enableHeadsetMicGuarded(&adc, &guard));
}
