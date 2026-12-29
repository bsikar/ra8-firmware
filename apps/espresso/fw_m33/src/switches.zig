//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap dry-contact rocker switch debouncer with IEC 60335-1 power-on and
//! Standby-wake OFF->ON edge-arming interlock.
//!
//! Safety requirement (IEC 60335-1):
//!   If the physical Brew (or Steam) rocker switch is already closed (ON) when
//!   power is applied OR when the machine wakes from Standby via the 6 AM RTC
//!   schedule, brewing MUST be rejected until the switch is physically turned
//!   OFF (arming it) and then intentionally turned ON (OFF->ON edge).

const std = @import("std");

/// Raw physical dry-contact switch levels (true = closed / active).
pub const RawSwitchLevels = struct {
    power: bool = false,
    brew: bool = false,
    steam: bool = false,
};

/// Debounced switch state plus IEC 60335-1 arming & edge outputs.
pub const SwitchState = struct {
    power_on: bool = false,
    brew_raw_on: bool = false,
    steam_raw_on: bool = false,

    brew_armed: bool = false,
    steam_armed: bool = false,

    /// True ONLY when Brew is physically ON AND passed OFF->ON arming.
    brew_active: bool = false,
    /// True ONLY when Steam is physically ON AND passed OFF->ON arming.
    steam_active: bool = false,

    /// True if Brew was found already ON at boot or wake-from-Standby.
    power_on_brew_latched: bool = false,
    /// True if Steam was found already ON at boot or wake-from-Standby.
    power_on_steam_latched: bool = false,

    /// Rising edge detected on armed Brew switch during this tick.
    brew_rising_edge: bool = false,
    /// Falling edge detected on Brew switch during this tick.
    brew_falling_edge: bool = false,
    /// Any switch changed state (used to reset auto-sleep inactivity timer).
    any_activity: bool = false,

    pub fn rawBits(self: SwitchState) u8 {
        var b: u8 = 0;
        if (self.power_on) b |= 1 << 0;
        if (self.brew_raw_on) b |= 1 << 1;
        if (self.steam_raw_on) b |= 1 << 2;
        return b;
    }

    pub fn armedBits(self: SwitchState) u8 {
        var b: u8 = 0;
        if (self.power_on) b |= 1 << 0;
        if (self.brew_armed) b |= 1 << 1;
        if (self.steam_armed) b |= 1 << 2;
        return b;
    }
};

const Debouncer = struct {
    stable: bool = false,
    pending: bool = false,
    streak: u8 = 0,
    initialized: bool = false,

    fn update(self: *Debouncer, raw: bool, required_ticks: u8) bool {
        if (!self.initialized) {
            self.initialized = true;
            self.stable = raw;
            self.pending = raw;
            self.streak = required_ticks;
            return false;
        }
        if (raw == self.stable) {
            self.pending = raw;
            self.streak = 0;
            return false;
        }
        if (raw == self.pending) {
            if (self.streak < 255) self.streak += 1;
        } else {
            self.pending = raw;
            self.streak = 1;
        }
        if (self.streak >= required_ticks) {
            self.stable = raw;
            self.streak = 0;
            return true;
        }
        return false;
    }
};

/// IEC 60335-1 edge-arming dry-contact switch manager.
pub const SwitchManager = struct {
    debounce_ticks: u8 = 3,
    power_db: Debouncer = .{},
    brew_db: Debouncer = .{},
    steam_db: Debouncer = .{},

    brew_armed: bool = false,
    steam_armed: bool = false,
    power_on_brew_latched: bool = false,
    power_on_steam_latched: bool = false,
    need_rearm_check: bool = true,

    pub fn init(debounce_ticks: u8) SwitchManager {
        return .{ .debounce_ticks = @max(debounce_ticks, 1) };
    }

    /// Call on cold boot AND on every Standby -> Active transition (e.g., 6 AM
    /// scheduled RTC wake) so switches left ON overnight cannot trigger a shot.
    /// If switch inputs have already been sampled, evaluates the current debounced
    /// level immediately so a switch that is OFF at wake stays armed on the next tick.
    pub fn requireEdgeRearm(self: *SwitchManager) void {
        if (self.brew_db.initialized and self.steam_db.initialized) {
            self.need_rearm_check = false;
            if (self.brew_db.stable) {
                self.brew_armed = false;
                self.power_on_brew_latched = true;
            } else {
                self.brew_armed = true;
                self.power_on_brew_latched = false;
            }
            if (self.steam_db.stable) {
                self.steam_armed = false;
                self.power_on_steam_latched = true;
            } else {
                self.steam_armed = true;
                self.power_on_steam_latched = false;
            }
        } else {
            self.brew_armed = false;
            self.steam_armed = false;
            self.need_rearm_check = true;
        }
    }

    /// Sample physical switches once per control tick (e.g., 100 Hz -> 3 ticks = 30 ms).
    pub fn sample(self: *SwitchManager, raw: RawSwitchLevels) SwitchState {
        const prev_brew = self.brew_db.stable;
        const p_chg = self.power_db.update(raw.power, self.debounce_ticks);
        const b_chg = self.brew_db.update(raw.brew, self.debounce_ticks);
        const s_chg = self.steam_db.update(raw.steam, self.debounce_ticks);

        const brew_now = self.brew_db.stable;
        const steam_now = self.steam_db.stable;

        if (self.need_rearm_check) {
            self.need_rearm_check = false;
            if (brew_now) {
                self.brew_armed = false;
                self.power_on_brew_latched = true;
            } else {
                self.brew_armed = true;
                self.power_on_brew_latched = false;
            }
            if (steam_now) {
                self.steam_armed = false;
                self.power_on_steam_latched = true;
            } else {
                self.steam_armed = true;
                self.power_on_steam_latched = false;
            }
        } else {
            // Once physically turned OFF, arm the switch and clear the latch.
            if (!brew_now) {
                self.brew_armed = true;
                self.power_on_brew_latched = false;
            }
            if (!steam_now) {
                self.steam_armed = true;
                self.power_on_steam_latched = false;
            }
        }

        const brew_active = brew_now and self.brew_armed;
        const steam_active = steam_now and self.steam_armed;
        const brew_rising = b_chg and brew_active and !prev_brew;
        const brew_falling = b_chg and !brew_now and prev_brew;

        return .{
            .power_on = self.power_db.stable,
            .brew_raw_on = brew_now,
            .steam_raw_on = steam_now,
            .brew_armed = self.brew_armed,
            .steam_armed = self.steam_armed,
            .brew_active = brew_active,
            .steam_active = steam_active,
            .power_on_brew_latched = self.power_on_brew_latched,
            .power_on_steam_latched = self.power_on_steam_latched,
            .brew_rising_edge = brew_rising,
            .brew_falling_edge = brew_falling,
            .any_activity = p_chg or b_chg or s_chg,
        };
    }
};

test "IEC 60335-1 rejects Brew switch left ON at boot until OFF->ON cycle" {
    var sw = SwitchManager.init(2);

    // Boot with Brew switch already closed (ON).
    const s0 = sw.sample(.{ .power = true, .brew = true, .steam = false });
    try std.testing.expect(s0.brew_raw_on);
    try std.testing.expect(!s0.brew_armed);
    try std.testing.expect(!s0.brew_active);
    try std.testing.expect(s0.power_on_brew_latched);

    // Holding Brew ON continues to reject brewing.
    const s1 = sw.sample(.{ .power = true, .brew = true, .steam = false });
    try std.testing.expect(!s1.brew_active);
    try std.testing.expect(s1.power_on_brew_latched);

    // Flip Brew OFF for 2 debounce ticks -> arms and clears latch.
    _ = sw.sample(.{ .power = true, .brew = false, .steam = false });
    const s_off = sw.sample(.{ .power = true, .brew = false, .steam = false });
    try std.testing.expect(s_off.brew_armed);
    try std.testing.expect(!s_off.power_on_brew_latched);
    try std.testing.expect(!s_off.brew_active);

    // Deliberate OFF->ON edge activates brewing.
    _ = sw.sample(.{ .power = true, .brew = true, .steam = false });
    const s_on = sw.sample(.{ .power = true, .brew = true, .steam = false });
    try std.testing.expect(s_on.brew_active);
    try std.testing.expect(s_on.brew_rising_edge);
}

test "Standby wake re-enforces IEC 60335-1 edge arming for 6 AM RTC wake" {
    var sw = SwitchManager.init(1);

    // Normal boot with Brew OFF -> armed.
    const s0 = sw.sample(.{ .power = true, .brew = false, .steam = false });
    try std.testing.expect(s0.brew_armed);

    // User flips Brew ON while machine is asleep in Standby; machine wakes at 6 AM.
    _ = sw.sample(.{ .power = true, .brew = true, .steam = false });
    sw.requireEdgeRearm();
    const wake = sw.sample(.{ .power = true, .brew = true, .steam = false });
    try std.testing.expect(!wake.brew_active);
    try std.testing.expect(wake.power_on_brew_latched);
}

test "SwitchManager debounce rejects single-tick contact bounce glitches" {
    var sw = SwitchManager.init(3);
    _ = sw.sample(.{ .power = true, .brew = false, .steam = false });
    // Two ticks of noise followed by return to false must never activate Brew.
    try std.testing.expect(!sw.sample(.{ .power = true, .brew = true, .steam = false }).brew_active);
    try std.testing.expect(!sw.sample(.{ .power = true, .brew = true, .steam = false }).brew_active);
    try std.testing.expect(!sw.sample(.{ .power = true, .brew = false, .steam = false }).brew_active);

    // Three consecutive closed ticks cleanly latch Brew ON.
    try std.testing.expect(!sw.sample(.{ .power = true, .brew = true, .steam = false }).brew_active);
    try std.testing.expect(!sw.sample(.{ .power = true, .brew = true, .steam = false }).brew_active);
    const active = sw.sample(.{ .power = true, .brew = true, .steam = false });
    try std.testing.expect(active.brew_active);
    try std.testing.expect(active.brew_rising_edge);
    try std.testing.expectEqual(@as(u8, 0b011), active.rawBits());
    try std.testing.expectEqual(@as(u8, 0b111), active.armedBits());
}
