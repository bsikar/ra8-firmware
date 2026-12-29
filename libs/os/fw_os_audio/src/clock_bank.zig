//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Dual-oscillator audio master-clock family switcher (`45.1584 MHz` vs
//! `49.152 MHz`, `XU_CLK_SEL`) with mandatory soft-mute before clock switch
//! and PLL/lock verification for `cpu1` (`AudioDaemon`).

const protocol = @import("protocol.zig");

/// Dual low-jitter audio oscillator banks matching the Rev 1.1 hardware clock tree.
pub const ClockFamily = enum(u8) {
    /// 45.1584 MHz oscillator (`1024 * 44.1 kHz`): 44.1..705.6 kHz PCM & DSD64..512.
    family_44k1 = 0,
    /// 49.152 MHz oscillator (`1024 * 48 kHz`): 48..768 kHz PCM.
    family_48k = 1,

    pub const mclk_44k1_hz: u32 = 45_158_400;
    pub const mclk_48k_hz: u32 = 49_152_000;

    /// Returns the oscillator master clock frequency in Hz.
    pub fn mclkHz(self: ClockFamily) u32 {
        return switch (self) {
            .family_44k1 => mclk_44k1_hz,
            .family_48k => mclk_48k_hz,
        };
    }

    /// Maps a sample rate (PCM or DoP carrier / DSD bit rate) to its exact clock family.
    pub fn fromSampleRateHz(rate_hz: u32) ?ClockFamily {
        return switch (rate_hz) {
            11_025, 22_050, 44_100, 88_200, 176_400, 352_800, 705_600 => .family_44k1,
            2_822_400, 5_644_800, 11_289_600, 22_579_200 => .family_44k1,
            8_000, 12_000, 16_000, 24_000, 32_000, 48_000, 96_000, 192_000, 384_000, 768_000 => .family_48k,
            else => null,
        };
    }

    /// Computes exact integer MCLK-to-LRCK divider (`mclk_hz / rate_hz`) for PCM rates.
    pub fn mclkDivider(self: ClockFamily, rate_hz: u32) ?u16 {
        if (rate_hz == 0) return null;
        const mclk = self.mclkHz();
        if (mclk % rate_hz != 0) return null;
        const div = mclk / rate_hz;
        if (div == 0 or div > 65_535) return null;
        return @intCast(div);
    }

    /// Returns the `XU_CLK_SEL` GPIO logic level (`false` = 45.1584 MHz, `true` = 49.152 MHz).
    pub fn xuClkSelHigh(self: ClockFamily) bool {
        return self == .family_48k;
    }
};

pub const ClockError = error{
    UnsupportedRate,
    SwitchBusy,
    ClockFault,
};

/// Pure-Zig hardware vtable driving `XU_CLK_SEL`, DAC/DSP soft-mute, and PLL lock readback.
pub const ClockHardware = struct {
    ptr: *anyopaque,
    setSoftMute: *const fn (ctx: *anyopaque, muted: bool) bool,
    isMuteSettled: *const fn (ctx: *anyopaque) bool,
    selectOscillator: *const fn (ctx: *anyopaque, family: ClockFamily) bool,
    configureRate: *const fn (ctx: *anyopaque, sample_rate_hz: u32, mclk_div: u16) bool,
    isClockLocked: *const fn (ctx: *anyopaque) bool,

    var noop_ctx: u8 = 0;

    fn noopMute(_: *anyopaque, _: bool) bool {
        return true;
    }
    fn noopSettled(_: *anyopaque) bool {
        return true;
    }
    fn noopSelect(_: *anyopaque, _: ClockFamily) bool {
        return true;
    }
    fn noopRate(_: *anyopaque, _: u32, _: u16) bool {
        return true;
    }
    fn noopLocked(_: *anyopaque) bool {
        return true;
    }

    pub fn noop() ClockHardware {
        return .{
            .ptr = @ptrCast(&noop_ctx),
            .setSoftMute = noopMute,
            .isMuteSettled = noopSettled,
            .selectOscillator = noopSelect,
            .configureRate = noopRate,
            .isClockLocked = noopLocked,
        };
    }
};

/// Timing policy for glitch-free oscillator bank switching.
pub const ClockPolicy = struct {
    mute_settle_ms: u32 = 10,
    osc_settle_ms: u32 = 5,
    lock_timeout_ms: u32 = 50,
    require_settled_mute: bool = true,
};

/// Sequential phases enforcing soft-mute before oscillator or divider change.
pub const ClockSwitchPhase = enum(u8) {
    idle = 0,
    muting = 1,
    switching_osc = 2,
    waiting_lock = 3,
    unmuting = 4,
    faulted = 5,
};

/// Glitch-free `45.1584 MHz` / `49.152 MHz` audio clock bank state machine.
///
/// Safety invariant: `selectOscillator` and `configureRate` are NEVER invoked
/// until soft-mute has been asserted and settled (`elapsed >= mute_settle_ms`
/// and `isMuteSettled()`), eliminating PLL unlock noise and I2S pops on rate
/// transitions (e.g. 44.1 kHz FLAC -> 96 kHz FLAC or DSD128).
pub const ClockBankController = struct {
    hw: ClockHardware,
    policy: ClockPolicy,

    active_family: ClockFamily = .family_48k,
    active_rate_hz: u32 = 48_000,
    active_mclk_div: u16 = 1024,
    locked: bool = false,

    target_family: ClockFamily = .family_48k,
    target_rate_hz: u32 = 48_000,
    target_mclk_div: u16 = 1024,

    phase: ClockSwitchPhase = .idle,
    phase_started_ms: u64 = 0,
    soft_muted: bool = true,
    user_muted: bool = false,

    switches_completed: u32 = 0,
    family_switches: u32 = 0,
    lock_failures: u32 = 0,
    fault_bits: u16 = protocol.FaultBits.none,

    pub fn init(hw: ClockHardware, policy: ClockPolicy, initial_rate_hz: u32) ClockBankController {
        const fam = ClockFamily.fromSampleRateHz(initial_rate_hz) orelse .family_48k;
        const rate = if (ClockFamily.fromSampleRateHz(initial_rate_hz) != null) initial_rate_hz else 48_000;
        const div = fam.mclkDivider(rate) orelse 1024;
        var ctrl: ClockBankController = .{
            .hw = hw,
            .policy = policy,
            .active_family = fam,
            .active_rate_hz = rate,
            .active_mclk_div = div,
            .target_family = fam,
            .target_rate_hz = rate,
            .target_mclk_div = div,
        };
        // Safe cold boot: mute first, select oscillator, configure dividers.
        _ = ctrl.hw.setSoftMute(ctrl.hw.ptr, true);
        _ = ctrl.hw.selectOscillator(ctrl.hw.ptr, fam);
        _ = ctrl.hw.configureRate(ctrl.hw.ptr, rate, div);
        ctrl.locked = ctrl.hw.isClockLocked(ctrl.hw.ptr);
        ctrl.soft_muted = true;
        return ctrl;
    }

    pub fn isSwitching(self: *const ClockBankController) bool {
        return self.phase != .idle and self.phase != .faulted;
    }

    pub fn hasFault(self: *const ClockBankController) bool {
        return self.phase == .faulted or self.fault_bits != protocol.FaultBits.none;
    }

    pub fn setUserMute(self: *ClockBankController, muted: bool) void {
        self.user_muted = muted;
        if (self.phase == .idle and !self.hasFault()) {
            if (self.hw.setSoftMute(self.hw.ptr, muted)) {
                self.soft_muted = muted;
            }
        }
    }

    /// Requests a sample-rate (and optional oscillator bank) transition.
    /// Returns `false` if already locked at `rate_hz`, `true` if a safe muted
    /// transition was initiated.
    pub fn requestSampleRate(self: *ClockBankController, rate_hz: u32, now_ms: u64) ClockError!bool {
        if (self.hasFault()) return error.ClockFault;
        if (self.isSwitching()) return error.SwitchBusy;

        const fam = ClockFamily.fromSampleRateHz(rate_hz) orelse return error.UnsupportedRate;
        const div = fam.mclkDivider(rate_hz) orelse return error.UnsupportedRate;

        if (self.locked and self.active_family == fam and self.active_rate_hz == rate_hz) {
            return false;
        }

        // Mandatory soft-mute BEFORE touching XU_CLK_SEL or I2S/DAC dividers!
        if (!self.hw.setSoftMute(self.hw.ptr, true)) {
            self.latchFault();
            return error.ClockFault;
        }
        self.soft_muted = true;
        self.target_family = fam;
        self.target_rate_hz = rate_hz;
        self.target_mclk_div = div;
        self.phase = .muting;
        self.phase_started_ms = now_ms;
        return true;
    }

    /// Advances the clock-switch state machine. Returns `true` on phase change.
    pub fn tick(self: *ClockBankController, now_ms: u64) bool {
        if (self.phase == .idle or self.phase == .faulted) return false;
        const elapsed = now_ms -| self.phase_started_ms;

        switch (self.phase) {
            .idle, .faulted => return false,
            .muting => {
                if (elapsed < self.policy.mute_settle_ms) return false;
                if (self.policy.require_settled_mute and !self.hw.isMuteSettled(self.hw.ptr)) {
                    return false;
                }
                if (!self.soft_muted) {
                    self.latchFault();
                    return true;
                }
                const family_changed = self.target_family != self.active_family;
                if (family_changed) {
                    if (!self.hw.selectOscillator(self.hw.ptr, self.target_family)) {
                        self.latchFault();
                        return true;
                    }
                    self.family_switches += 1;
                }
                if (!self.hw.configureRate(self.hw.ptr, self.target_rate_hz, self.target_mclk_div)) {
                    self.latchFault();
                    return true;
                }
                self.locked = false;
                self.phase = .switching_osc;
                self.phase_started_ms = now_ms;
                return true;
            },
            .switching_osc => {
                if (elapsed < self.policy.osc_settle_ms) return false;
                self.phase = .waiting_lock;
                self.phase_started_ms = now_ms;
                return true;
            },
            .waiting_lock => {
                if (self.hw.isClockLocked(self.hw.ptr)) {
                    self.active_family = self.target_family;
                    self.active_rate_hz = self.target_rate_hz;
                    self.active_mclk_div = self.target_mclk_div;
                    self.locked = true;
                    self.switches_completed += 1;
                    if (!self.hw.setSoftMute(self.hw.ptr, self.user_muted)) {
                        self.latchFault();
                        return true;
                    }
                    self.soft_muted = self.user_muted;
                    self.phase = .unmuting;
                    self.phase_started_ms = now_ms;
                    return true;
                }
                if (elapsed >= self.policy.lock_timeout_ms) {
                    self.lock_failures += 1;
                    self.latchFault();
                    return true;
                }
                return false;
            },
            .unmuting => {
                self.phase = .idle;
                return true;
            },
        }
    }

    /// Clears a latched clock fault while keeping soft-mute asserted until re-locked.
    pub fn clearFault(self: *ClockBankController) void {
        self.fault_bits = protocol.FaultBits.none;
        self.phase = .idle;
        self.locked = false;
    }

    fn latchFault(self: *ClockBankController) void {
        _ = self.hw.setSoftMute(self.hw.ptr, true);
        self.soft_muted = true;
        self.locked = false;
        self.fault_bits |= protocol.FaultBits.dac_fault;
        self.phase = .faulted;
    }
};

test "ClockBankController enforces soft-mute before 45.1584 / 49.152 MHz switch and PLL lock" {
    try std.testing.expectEqual(audio.ClockFamily.family_44k1, audio.ClockFamily.fromSampleRateHz(44_100).?);
    try std.testing.expectEqual(audio.ClockFamily.family_44k1, audio.ClockFamily.fromSampleRateHz(176_400).?);
    try std.testing.expectEqual(audio.ClockFamily.family_48k, audio.ClockFamily.fromSampleRateHz(96_000).?);
    try std.testing.expectEqual(audio.ClockFamily.family_48k, audio.ClockFamily.fromSampleRateHz(768_000).?);
    try std.testing.expect(audio.ClockFamily.fromSampleRateHz(12_345) == null);
    try std.testing.expectEqual(@as(u16, 1024), audio.ClockFamily.family_44k1.mclkDivider(44_100).?);
    try std.testing.expectEqual(@as(u16, 512), audio.ClockFamily.family_48k.mclkDivider(96_000).?);
    try std.testing.expect(!audio.ClockFamily.family_44k1.xuClkSelHigh());
    try std.testing.expect(audio.ClockFamily.family_48k.xuClkSelHigh());

    var hw: MockClockHw = .{};
    var ctrl = audio.ClockBankController.init(hw.iface(), .{}, 48_000);
    ctrl.setUserMute(false);
    try std.testing.expect(!hw.muted);

    // Same rate is a zero-glitch no-op
    try std.testing.expect(!(try ctrl.requestSampleRate(48_000, 10)));

    // Switch 48 kHz (49.152 MHz) -> 44.1 kHz (45.1584 MHz): must mute & settle first!
    hw.log_len = 0;
    hw.mute_settled = false;
    try std.testing.expect(try ctrl.requestSampleRate(44_100, 100));
    try std.testing.expect(hw.muted);

    // Even after mute_settle_ms, holds in .muting until isMuteSettled() is true!
    _ = ctrl.tick(120);
    try std.testing.expectEqual(audio.ClockSwitchPhase.muting, ctrl.phase);
    try std.testing.expectEqual(audio.ClockFamily.family_48k, hw.family);

    // Release settle gate -> switches oscillator & dividers while strictly muted
    hw.mute_settled = true;
    hw.locked = false;
    try std.testing.expect(ctrl.tick(125));
    try std.testing.expectEqual(audio.ClockSwitchPhase.switching_osc, ctrl.phase);
    try std.testing.expectEqual(audio.ClockFamily.family_44k1, hw.family);
    try std.testing.expectEqual(@as(u32, 44_100), hw.rate_hz);
    try std.testing.expectEqual(@as(u32, 0), hw.violations);

    // Osc settle -> waiting_lock -> stays muted until PLL locks
    try std.testing.expect(ctrl.tick(135));
    try std.testing.expectEqual(audio.ClockSwitchPhase.waiting_lock, ctrl.phase);
    try std.testing.expect(hw.muted);

    hw.locked = true;
    try std.testing.expect(ctrl.tick(140));
    try std.testing.expectEqual(audio.ClockSwitchPhase.unmuting, ctrl.phase);
    try std.testing.expect(!hw.muted);
    try std.testing.expect(ctrl.tick(145));
    try std.testing.expectEqual(audio.ClockSwitchPhase.idle, ctrl.phase);
    try std.testing.expectEqual(@as(u32, 1), ctrl.switches_completed);
    try std.testing.expectEqual(@as(u32, 1), ctrl.family_switches);
    try std.testing.expectEqual(@as(u32, 0), hw.violations);

    // Exact action order: mute(true) -> osc(44k1) -> rate(44100) -> mute(false)
    try std.testing.expectEqual(@as(usize, 4), hw.log_len);
    try std.testing.expectEqual(ClockAction{ .mute = true }, hw.log[0]);
    try std.testing.expectEqual(ClockAction{ .osc = .family_44k1 }, hw.log[1]);
    try std.testing.expectEqual(ClockAction{ .rate = 44_100 }, hw.log[2]);
    try std.testing.expectEqual(ClockAction{ .mute = false }, hw.log[3]);

    // PLL lock timeout latches fault and stays strictly muted!
    hw.locked = false;
    try std.testing.expect(try ctrl.requestSampleRate(96_000, 200));
    _ = ctrl.tick(215); // switching_osc
    _ = ctrl.tick(225); // waiting_lock
    try std.testing.expect(ctrl.tick(300)); // lock timeout
    try std.testing.expect(ctrl.hasFault());
    try std.testing.expect(hw.muted);
    try std.testing.expectEqual(@as(u32, 1), ctrl.lock_failures);
    try std.testing.expectError(error.ClockFault, ctrl.requestSampleRate(48_000, 310));
}

const std = @import("std");
const audio = @import("root.zig");

const ClockAction = union(enum) {
    mute: bool,
    osc: audio.ClockFamily,
    rate: u32,
};

const MockClockHw = struct {
    muted: bool = false,
    mute_settled: bool = true,
    family: audio.ClockFamily = .family_48k,
    rate_hz: u32 = 48_000,
    div: u16 = 1024,
    locked: bool = true,
    violations: u32 = 0,
    log: [32]ClockAction = undefined,
    log_len: usize = 0,

    fn record(self: *MockClockHw, act: ClockAction) void {
        if (self.log_len < self.log.len) {
            self.log[self.log_len] = act;
            self.log_len += 1;
        }
    }

    fn setSoftMute(ctx: *anyopaque, muted: bool) bool {
        const self: *MockClockHw = @ptrCast(@alignCast(ctx));
        self.muted = muted;
        self.record(.{ .mute = muted });
        return true;
    }

    fn isMuteSettled(ctx: *anyopaque) bool {
        const self: *MockClockHw = @ptrCast(@alignCast(ctx));
        return self.muted and self.mute_settled;
    }

    fn selectOscillator(ctx: *anyopaque, fam: audio.ClockFamily) bool {
        const self: *MockClockHw = @ptrCast(@alignCast(ctx));
        // Hardware invariant: XU_CLK_SEL must NEVER switch while unmuted!
        if (!self.muted or !self.mute_settled) self.violations += 1;
        self.family = fam;
        self.record(.{ .osc = fam });
        return true;
    }

    fn configureRate(ctx: *anyopaque, rate_hz: u32, div: u16) bool {
        const self: *MockClockHw = @ptrCast(@alignCast(ctx));
        if (!self.muted or !self.mute_settled) self.violations += 1;
        self.rate_hz = rate_hz;
        self.div = div;
        self.record(.{ .rate = rate_hz });
        return true;
    }

    fn isClockLocked(ctx: *anyopaque) bool {
        const self: *MockClockHw = @ptrCast(@alignCast(ctx));
        return self.locked;
    }

    fn iface(self: *MockClockHw) audio.ClockHardware {
        return .{
            .ptr = @ptrCast(self),
            .setSoftMute = setSoftMute,
            .isMuteSettled = isMuteSettled,
            .selectOscillator = selectOscillator,
            .configureRate = configureRate,
            .isClockLocked = isClockLocked,
        };
    }
};
