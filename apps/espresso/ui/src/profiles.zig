//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Curated v1 espresso extraction profiles (`9-Bar Flat`, `Blooming`,
//! `Londinium`, `Turbo`) with multi-stage pressure/flow/temperature curves
//! and bounded validation rules.

const std = @import("std");

pub const profile_count: usize = 4;
pub const max_stages: usize = 4;

pub const min_brew_temp_c_x100: i32 = 8500;
pub const max_brew_temp_c_x100: i32 = 9800;
pub const min_steam_temp_c_x100: i32 = 14500;
pub const max_steam_temp_c_x100: i32 = 15000;
pub const max_pressure_bar_x1000: u32 = 12000;

pub const ProfileId = enum(u8) {
    flat_9bar = 0,
    blooming = 1,
    londinium = 2,
    turbo = 3,

    pub fn fromIndex(idx: u8) ProfileId {
        return switch (idx) {
            0 => .flat_9bar,
            1 => .blooming,
            2 => .londinium,
            else => .turbo,
        };
    }
};

pub const ShotPhase = enum(u8) {
    idle = 0,
    preinfuse = 1,
    bloom = 2,
    extract = 3,
    decline = 4,
    done = 5,

    pub fn label(self: ShotPhase) []const u8 {
        return switch (self) {
            .idle => "IDLE",
            .preinfuse => "PRE-INFUSE",
            .bloom => "BLOOM",
            .extract => "EXTRACT",
            .decline => "DECLINE",
            .done => "COMPLETE",
        };
    }
};

pub const Stage = struct {
    phase: ShotPhase,
    duration_s: u16,
    pressure_start_mbar: u32,
    pressure_end_mbar: u32,
    flow_limit_ml_s_x100: u16,
};

pub const Profile = struct {
    id: ProfileId,
    name: []const u8,
    short_desc: []const u8,
    brew_temp_c_x100: i32,
    peak_pressure_mbar: u32,
    dose_g_x10: u16,
    target_yield_g_x10: u16,
    target_time_s: u16,
    stage_count: u8,
    stages: [max_stages]Stage,

    pub fn stageSlice(self: *const Profile) []const Stage {
        return self.stages[0..self.stage_count];
    }

    /// Evaluate target pressure (mbar) and current phase at `elapsed_ms`.
    pub fn evaluateAt(self: *const Profile, elapsed_ms: u32) struct { phase: ShotPhase, target_mbar: u32 } {
        var cursor_ms: u32 = 0;
        for (self.stageSlice()) |st| {
            const dur_ms: u32 = @as(u32, st.duration_s) * 1000;
            if (dur_ms == 0) continue;
            if (elapsed_ms < cursor_ms + dur_ms) {
                const local_ms = elapsed_ms - cursor_ms;
                const p0: i64 = st.pressure_start_mbar;
                const p1: i64 = st.pressure_end_mbar;
                const interp = p0 + @divTrunc((p1 - p0) * @as(i64, local_ms), @as(i64, dur_ms));
                return .{
                    .phase = st.phase,
                    .target_mbar = @intCast(@max(0, interp)),
                };
            }
            cursor_ms += dur_ms;
        }
        return .{ .phase = .done, .target_mbar = 0 };
    }

    pub fn isValid(self: *const Profile) bool {
        if (self.brew_temp_c_x100 < min_brew_temp_c_x100 or
            self.brew_temp_c_x100 > max_brew_temp_c_x100) return false;
        if (self.peak_pressure_mbar > max_pressure_bar_x1000) return false;
        if (self.stage_count == 0 or self.stage_count > max_stages) return false;
        for (self.stageSlice()) |st| {
            if (st.pressure_start_mbar > max_pressure_bar_x1000 or
                st.pressure_end_mbar > max_pressure_bar_x1000) return false;
        }
        return true;
    }
};

pub const default_profiles: [profile_count]Profile = .{
    .{
        .id = .flat_9bar,
        .name = "9-BAR FLAT",
        .short_desc = "93.0C | 9.0 BAR | 1:2 CLASSIC",
        .brew_temp_c_x100 = 9300,
        .peak_pressure_mbar = 9000,
        .dose_g_x10 = 180,
        .target_yield_g_x10 = 360,
        .target_time_s = 28,
        .stage_count = 2,
        .stages = .{
            .{ .phase = .preinfuse, .duration_s = 4, .pressure_start_mbar = 2000, .pressure_end_mbar = 2500, .flow_limit_ml_s_x100 = 300 },
            .{ .phase = .extract, .duration_s = 26, .pressure_start_mbar = 9000, .pressure_end_mbar = 9000, .flow_limit_ml_s_x100 = 400 },
            .{ .phase = .idle, .duration_s = 0, .pressure_start_mbar = 0, .pressure_end_mbar = 0, .flow_limit_ml_s_x100 = 0 },
            .{ .phase = .idle, .duration_s = 0, .pressure_start_mbar = 0, .pressure_end_mbar = 0, .flow_limit_ml_s_x100 = 0 },
        },
    },
    .{
        .id = .blooming,
        .name = "BLOOMING",
        .short_desc = "94.0C | 12S BLOOM | LIGHT ROAST",
        .brew_temp_c_x100 = 9400,
        .peak_pressure_mbar = 6000,
        .dose_g_x10 = 180,
        .target_yield_g_x10 = 450,
        .target_time_s = 36,
        .stage_count = 3,
        .stages = .{
            .{ .phase = .preinfuse, .duration_s = 4, .pressure_start_mbar = 2000, .pressure_end_mbar = 3000, .flow_limit_ml_s_x100 = 400 },
            .{ .phase = .bloom, .duration_s = 12, .pressure_start_mbar = 1000, .pressure_end_mbar = 500, .flow_limit_ml_s_x100 = 0 },
            .{ .phase = .decline, .duration_s = 22, .pressure_start_mbar = 6000, .pressure_end_mbar = 3500, .flow_limit_ml_s_x100 = 250 },
            .{ .phase = .idle, .duration_s = 0, .pressure_start_mbar = 0, .pressure_end_mbar = 0, .flow_limit_ml_s_x100 = 0 },
        },
    },
    .{
        .id = .londinium,
        .name = "LONDINIUM",
        .short_desc = "92.5C | LEVER 9->4 BAR DECLINE",
        .brew_temp_c_x100 = 9250,
        .peak_pressure_mbar = 9000,
        .dose_g_x10 = 180,
        .target_yield_g_x10 = 380,
        .target_time_s = 32,
        .stage_count = 3,
        .stages = .{
            .{ .phase = .preinfuse, .duration_s = 8, .pressure_start_mbar = 3000, .pressure_end_mbar = 3000, .flow_limit_ml_s_x100 = 350 },
            .{ .phase = .extract, .duration_s = 4, .pressure_start_mbar = 9000, .pressure_end_mbar = 9000, .flow_limit_ml_s_x100 = 300 },
            .{ .phase = .decline, .duration_s = 22, .pressure_start_mbar = 9000, .pressure_end_mbar = 4000, .flow_limit_ml_s_x100 = 220 },
            .{ .phase = .idle, .duration_s = 0, .pressure_start_mbar = 0, .pressure_end_mbar = 0, .flow_limit_ml_s_x100 = 0 },
        },
    },
    .{
        .id = .turbo,
        .name = "TURBO",
        .short_desc = "91.5C | 6.0 BAR | 16S FAST",
        .brew_temp_c_x100 = 9150,
        .peak_pressure_mbar = 6000,
        .dose_g_x10 = 180,
        .target_yield_g_x10 = 500,
        .target_time_s = 16,
        .stage_count = 2,
        .stages = .{
            .{ .phase = .preinfuse, .duration_s = 2, .pressure_start_mbar = 2500, .pressure_end_mbar = 6000, .flow_limit_ml_s_x100 = 500 },
            .{ .phase = .extract, .duration_s = 16, .pressure_start_mbar = 6000, .pressure_end_mbar = 5500, .flow_limit_ml_s_x100 = 450 },
            .{ .phase = .idle, .duration_s = 0, .pressure_start_mbar = 0, .pressure_end_mbar = 0, .flow_limit_ml_s_x100 = 0 },
            .{ .phase = .idle, .duration_s = 0, .pressure_start_mbar = 0, .pressure_end_mbar = 0, .flow_limit_ml_s_x100 = 0 },
        },
    },
};

pub fn getDefault(id: ProfileId) Profile {
    return default_profiles[@backingInt(id)];
}

// ============================================================================
// Unit tests
// ============================================================================

test "all 4 curated v1 profiles are valid and match IDs" {
    for (default_profiles, 0..) |p, idx| {
        try std.testing.expect(p.isValid());
        try std.testing.expectEqual(@as(u8, @intCast(idx)), @backingInt(p.id));
    }
}

test "Londinium lever profile ramps down smoothly across decline stage" {
    const lon = getDefault(.londinium);
    const p_pre = lon.evaluateAt(2_000);
    try std.testing.expectEqual(ShotPhase.preinfuse, p_pre.phase);
    try std.testing.expectEqual(@as(u32, 3000), p_pre.target_mbar);

    const p_mid = lon.evaluateAt(23_000); // 11s into 22s decline (9000 -> 4000)
    try std.testing.expectEqual(ShotPhase.decline, p_mid.phase);
    try std.testing.expectEqual(@as(u32, 6500), p_mid.target_mbar);

    const p_done = lon.evaluateAt(40_000);
    try std.testing.expectEqual(ShotPhase.done, p_done.phase);
    try std.testing.expectEqual(@as(u32, 0), p_done.target_mbar);
}

test "Blooming profile enters bloom phase with low pressure" {
    const bloom = getDefault(.blooming);
    const ev = bloom.evaluateAt(10_000);
    try std.testing.expectEqual(ShotPhase.bloom, ev.phase);
    try std.testing.expect(ev.target_mbar <= 1000);
}
