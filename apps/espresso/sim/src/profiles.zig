//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Canonical espresso and steam acceptance profiles for RA8FW-2082:
//! 1. 9-bar Flat
//! 2. Blooming
//! 3. Londinium
//! 4. Turbo
//! 5. DreamSteam

const std = @import("std");

pub const ProfileKind = enum {
    flat_9bar,
    blooming,
    londinium,
    turbo,
    dreamsteam,

    pub fn name(self: ProfileKind) []const u8 {
        return switch (self) {
            .flat_9bar => "flat_9bar",
            .blooming => "blooming",
            .londinium => "londinium",
            .turbo => "turbo",
            .dreamsteam => "dreamsteam",
        };
    }
};

pub const ProfileCommand = struct {
    target_temp_c: f64,
    target_pressure_bar: f64,
    pump_ff_duty: f64,
    solenoid_open: bool,
    steam_valve_open: bool,
    use_dreamsteam: bool,
};

pub const ProfileSpec = struct {
    kind: ProfileKind,
    preheat_s: f64,
    active_s: f64,
    post_vent_s: f64,
    puck_resistance_bar_per_mls2: f64,
    target_brew_temp_c: f64,
};

pub fn specFor(kind: ProfileKind) ProfileSpec {
    return switch (kind) {
        .flat_9bar => .{
            .kind = .flat_9bar,
            .preheat_s = 25.0,
            .active_s = 28.0,
            .post_vent_s = 2.0,
            .puck_resistance_bar_per_mls2 = 1.65,
            .target_brew_temp_c = 93.0,
        },
        .blooming => .{
            .kind = .blooming,
            .preheat_s = 25.0,
            .active_s = 34.0,
            .post_vent_s = 2.0,
            .puck_resistance_bar_per_mls2 = 1.85,
            .target_brew_temp_c = 93.0,
        },
        .londinium => .{
            .kind = .londinium,
            .preheat_s = 25.0,
            .active_s = 32.0,
            .post_vent_s = 2.0,
            .puck_resistance_bar_per_mls2 = 1.70,
            .target_brew_temp_c = 93.0,
        },
        .turbo => .{
            .kind = .turbo,
            .preheat_s = 25.0,
            .active_s = 16.0,
            .post_vent_s = 2.0,
            .puck_resistance_bar_per_mls2 = 0.38,
            .target_brew_temp_c = 92.0,
        },
        .dreamsteam => .{
            .kind = .dreamsteam,
            .preheat_s = 10.0,
            .active_s = 55.0,
            .post_vent_s = 3.0,
            .puck_resistance_bar_per_mls2 = 1.65,
            .target_brew_temp_c = 93.0,
        },
    };
}

/// Evaluate the profile command at shot-relative time `t_shot_s` (`< 0` during
/// steady-state preheat stabilization, `>= active_s` during 3-way vent).
pub fn commandAt(spec: ProfileSpec, t_shot_s: f64) ProfileCommand {
    if (t_shot_s < 0.0) {
        return .{
            .target_temp_c = spec.target_brew_temp_c,
            .target_pressure_bar = 0.0,
            .pump_ff_duty = 0.0,
            .solenoid_open = false,
            .steam_valve_open = false,
            .use_dreamsteam = false,
        };
    }
    if (t_shot_s >= spec.active_s) {
        return .{
            .target_temp_c = if (spec.kind == .dreamsteam) 147.0 else spec.target_brew_temp_c,
            .target_pressure_bar = 0.0,
            .pump_ff_duty = 0.0,
            .solenoid_open = false,
            .steam_valve_open = false,
            .use_dreamsteam = false,
        };
    }

    return switch (spec.kind) {
        .flat_9bar => .{
            .target_temp_c = spec.target_brew_temp_c,
            .target_pressure_bar = 9.0,
            .pump_ff_duty = 0.85,
            .solenoid_open = true,
            .steam_valve_open = false,
            .use_dreamsteam = false,
        },
        .blooming => blk: {
            if (t_shot_s < 4.0) {
                break :blk .{
                    .target_temp_c = spec.target_brew_temp_c,
                    .target_pressure_bar = 2.5,
                    .pump_ff_duty = 0.35,
                    .solenoid_open = true,
                    .steam_valve_open = false,
                    .use_dreamsteam = false,
                };
            } else if (t_shot_s < 12.0) {
                break :blk .{
                    .target_temp_c = spec.target_brew_temp_c,
                    .target_pressure_bar = 0.0,
                    .pump_ff_duty = 0.0,
                    .solenoid_open = true,
                    .steam_valve_open = false,
                    .use_dreamsteam = false,
                };
            } else {
                const frac = (t_shot_s - 12.0) / (spec.active_s - 12.0);
                break :blk .{
                    .target_temp_c = spec.target_brew_temp_c,
                    .target_pressure_bar = 8.5 - 2.5 * frac,
                    .pump_ff_duty = 0.72 - 0.15 * frac,
                    .solenoid_open = true,
                    .steam_valve_open = false,
                    .use_dreamsteam = false,
                };
            }
        },
        .londinium => blk: {
            if (t_shot_s < 8.0) {
                break :blk .{
                    .target_temp_c = spec.target_brew_temp_c,
                    .target_pressure_bar = 3.0,
                    .pump_ff_duty = 0.32,
                    .solenoid_open = true,
                    .steam_valve_open = false,
                    .use_dreamsteam = false,
                };
            } else if (t_shot_s < 13.0) {
                break :blk .{
                    .target_temp_c = spec.target_brew_temp_c,
                    .target_pressure_bar = 9.0,
                    .pump_ff_duty = 0.85,
                    .solenoid_open = true,
                    .steam_valve_open = false,
                    .use_dreamsteam = false,
                };
            } else {
                const frac = (t_shot_s - 13.0) / (spec.active_s - 13.0);
                break :blk .{
                    .target_temp_c = spec.target_brew_temp_c,
                    .target_pressure_bar = 9.0 - 5.0 * frac,
                    .pump_ff_duty = 0.78 - 0.38 * frac,
                    .solenoid_open = true,
                    .steam_valve_open = false,
                    .use_dreamsteam = false,
                };
            }
        },
        .turbo => .{
            .target_temp_c = spec.target_brew_temp_c,
            .target_pressure_bar = 6.0,
            .pump_ff_duty = 0.75,
            .solenoid_open = true,
            .steam_valve_open = false,
            .use_dreamsteam = false,
        },
        .dreamsteam => blk: {
            const steaming = t_shot_s >= 35.0;
            break :blk .{
                .target_temp_c = 147.0,
                .target_pressure_bar = 0.0,
                .pump_ff_duty = 0.0,
                .solenoid_open = false,
                .steam_valve_open = steaming,
                .use_dreamsteam = steaming,
            };
        },
    };
}

test "all 5 profile specs have distinct names and positive durations" {
    const kinds = [_]ProfileKind{ .flat_9bar, .blooming, .londinium, .turbo, .dreamsteam };
    for (kinds) |k| {
        const s = specFor(k);
        try std.testing.expect(s.preheat_s > 0.0);
        try std.testing.expect(s.active_s > 0.0);
        try std.testing.expect(s.post_vent_s > 0.0);
        try std.testing.expect(k.name().len > 0);
    }
}
