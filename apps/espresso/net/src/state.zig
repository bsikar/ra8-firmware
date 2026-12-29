//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap shared machine/network state model, bounded command queue, and
//! profile/schedule validation for `espresso_net` (aligned with the M33 `ESP1`
//! IPC contract).

const std = @import("std");

pub const profile_count: usize = 4;
pub const max_profile_name: usize = 24;
pub const max_tz_len: usize = 48;
pub const max_cmd_queue: usize = 16;

pub const min_brew_temp_c_x100: i32 = 8500;
pub const max_brew_temp_c_x100: i32 = 9800;
pub const max_pressure_bar_x1000: u32 = 12000;

pub const MachineMode = enum(u8) {
    standby = 0,
    preheat = 1,
    ready = 2,
    brewing = 3,
    steaming = 4,
    backflush = 5,
    fault = 6,

    pub fn asStr(self: MachineMode) []const u8 {
        return switch (self) {
            .standby => "standby",
            .preheat => "preheat",
            .ready => "ready",
            .brewing => "brewing",
            .steaming => "steaming",
            .backflush => "backflush",
            .fault => "fault",
        };
    }

    pub fn isPoweredOn(self: MachineMode) bool {
        return self != .standby;
    }
};

pub const FaultFlags = struct {
    pub const rtd_open: u32 = 1 << 0;
    pub const rtd_short: u32 = 1 << 1;
    pub const rtd_oor: u32 = 1 << 2;
    pub const rtd_spi_fail: u32 = 1 << 3;
    pub const pressure_fault: u32 = 1 << 4;
    pub const zc_missing: u32 = 1 << 5;
    pub const zc_freq_oor: u32 = 1 << 6;
    pub const over_temp: u32 = 1 << 7;
    pub const dry_fire_dt_dt: u32 = 1 << 8;
    pub const heater_runaway: u32 = 1 << 9;
    pub const shot_timeout: u32 = 1 << 10;
    pub const power_on_brew_latched: u32 = 1 << 11;
    pub const bldc_stall: u32 = 1 << 12;
    pub const poeg_tripped: u32 = 1 << 13;
    pub const wdt_missed: u32 = 1 << 14;
    pub const m85_ui_timeout: u32 = 1 << 15;

    pub const fatal_mask: u32 = 0x7FFF;

    pub fn hasFatal(flags: u32) bool {
        return (flags & fatal_mask) != 0;
    }

    pub fn primaryCode(flags: u32) []const u8 {
        if ((flags & dry_fire_dt_dt) != 0) return "dry_fire";
        if ((flags & over_temp) != 0) return "over_temp";
        if ((flags & heater_runaway) != 0) return "heater_runaway";
        if ((flags & rtd_open) != 0) return "rtd_open";
        if ((flags & rtd_short) != 0) return "rtd_short";
        if ((flags & rtd_oor) != 0) return "rtd_oor";
        if ((flags & rtd_spi_fail) != 0) return "rtd_spi_fail";
        if ((flags & pressure_fault) != 0) return "pressure_fault";
        if ((flags & zc_missing) != 0) return "zc_missing";
        if ((flags & poeg_tripped) != 0) return "poeg_tripped";
        if ((flags & wdt_missed) != 0) return "wdt_missed";
        if ((flags & shot_timeout) != 0) return "shot_timeout";
        if ((flags & m85_ui_timeout) != 0) return "m85_ui_timeout";
        return "none";
    }
};

/// Matches `ESP1` IPC `ScheduleDay` byte-for-byte.
pub const ScheduleDay = extern struct {
    enabled: u8 = 0,
    hour: u8 = 6,
    minute: u8 = 30,
    reserved: u8 = 0,

    pub fn isValid(self: ScheduleDay) bool {
        return self.enabled <= 1 and self.hour <= 23 and self.minute <= 59;
    }
};

comptime {
    std.debug.assert(@sizeOf(ScheduleDay) == 4);
}

pub const ProfileSpec = struct {
    name_buf: [max_profile_name]u8 = @splat(0),
    name_len: u8 = 0,
    brew_temp_c_x100: i32 = 9300,
    peak_pressure_mbar: u32 = 9000,
    preinfuse_s: u16 = 4,
    target_yield_g_x10: u16 = 360,
    target_time_s: u16 = 28,

    pub fn init(
        name: []const u8,
        brew_temp_c_x100: i32,
        peak_pressure_mbar: u32,
        preinfuse_s: u16,
        target_yield_g_x10: u16,
        target_time_s: u16,
    ) ProfileSpec {
        var p: ProfileSpec = .{
            .brew_temp_c_x100 = brew_temp_c_x100,
            .peak_pressure_mbar = peak_pressure_mbar,
            .preinfuse_s = preinfuse_s,
            .target_yield_g_x10 = target_yield_g_x10,
            .target_time_s = target_time_s,
        };
        const n = @min(name.len, max_profile_name);
        @memcpy(p.name_buf[0..n], name[0..n]);
        p.name_len = @intCast(n);
        return p;
    }

    pub fn nameSlice(self: *const ProfileSpec) []const u8 {
        return self.name_buf[0..self.name_len];
    }

    pub fn isValid(self: *const ProfileSpec) bool {
        if (self.name_len == 0 or self.name_len > max_profile_name) return false;
        for (self.nameSlice()) |c| {
            if (c < 0x20 or c >= 0x7f or c == '"' or c == '\\') return false;
        }
        if (self.brew_temp_c_x100 < min_brew_temp_c_x100 or
            self.brew_temp_c_x100 > max_brew_temp_c_x100) return false;
        if (self.peak_pressure_mbar > max_pressure_bar_x1000) return false;
        if (self.preinfuse_s > 30) return false;
        if (self.target_yield_g_x10 < 100 or self.target_yield_g_x10 > 1200) return false;
        if (self.target_time_s < 5 or self.target_time_s > 60) return false;
        return true;
    }
};

pub const TelemetrySnapshot = struct {
    uptime_ms: u32 = 0,
    temp_c_x100: i32 = 2200,
    target_temp_c_x100: i32 = 9300,
    pressure_bar_x1000: u32 = 0,
    flow_ml_s_x100: u16 = 0,
    weight_g_x10: i32 = 0,
    shot_elapsed_ms: u32 = 0,
    mode: MachineMode = .standby,
    active_profile_id: u8 = 0,
    fault_flags: u32 = 0,
    rtc_epoch_utc: i64 = 1_767_225_600, // 2026-01-01T00:00:00Z
    wifi_rssi_dbm: i8 = -55,
};

pub const NetCommand = union(enum) {
    set_power: bool,
    set_vacation: bool,
    set_skip_next_wake: bool,
    set_target_temp_c_x100: i32,
    select_profile: u8,
    start_backflush,
    stop_shot,
    tare_scale,
    update_schedule,
    sync_rtc_utc: i64,
};

pub const CommandQueue = struct {
    items: [max_cmd_queue]NetCommand = undefined,
    head: usize = 0,
    len: usize = 0,
    dropped: u32 = 0,

    pub fn push(self: *CommandQueue, cmd: NetCommand) bool {
        if (self.len >= max_cmd_queue) {
            self.dropped +%= 1;
            return false;
        }
        const idx = (self.head + self.len) % max_cmd_queue;
        self.items[idx] = cmd;
        self.len += 1;
        return true;
    }

    pub fn pop(self: *CommandQueue) ?NetCommand {
        if (self.len == 0) return null;
        const item = self.items[self.head];
        self.head = (self.head + 1) % max_cmd_queue;
        self.len -= 1;
        return item;
    }
};

pub const EspressoNetState = struct {
    profiles: [profile_count]ProfileSpec = defaultProfiles(),
    schedule: [7]ScheduleDay = defaultSchedule(),
    vacation_mode: bool = false,
    skip_next_wake: bool = false,
    tz_buf: [max_tz_len]u8 = defaultTzBuf(),
    tz_len: u8 = 21, // "EST5EDT,M3.2.0,M11.1.0" = 22? computed in init()
    telemetry: TelemetrySnapshot = .{},
    cmd_queue: CommandQueue = .{},
    schedule_revision: u32 = 1,

    pub fn init() EspressoNetState {
        var s: EspressoNetState = .{};
        s.setTz("EST5EDT,M3.2.0,M11.1.0") catch unreachable;
        return s;
    }

    pub fn tzSlice(self: *const EspressoNetState) []const u8 {
        return self.tz_buf[0..self.tz_len];
    }

    pub fn setTz(self: *EspressoNetState, tz: []const u8) error{InvalidTz}!void {
        if (tz.len == 0 or tz.len > max_tz_len) return error.InvalidTz;
        for (tz) |c| {
            if (c < 0x20 or c >= 0x7f or c == '"' or c == '\\') return error.InvalidTz;
        }
        @memcpy(self.tz_buf[0..tz.len], tz);
        self.tz_len = @intCast(tz.len);
    }

    pub fn enqueueCommand(self: *EspressoNetState, cmd: NetCommand) bool {
        switch (cmd) {
            .set_vacation => |v| self.vacation_mode = v,
            .set_skip_next_wake => |v| self.skip_next_wake = v,
            .select_profile => |id| {
                if (id < profile_count) {
                    self.telemetry.active_profile_id = id;
                    self.telemetry.target_temp_c_x100 = self.profiles[id].brew_temp_c_x100;
                }
            },
            .set_target_temp_c_x100 => |t| {
                if (t >= min_brew_temp_c_x100 and t <= max_brew_temp_c_x100) {
                    self.telemetry.target_temp_c_x100 = t;
                }
            },
            .set_power => |on| {
                self.telemetry.mode = if (on) .preheat else .standby;
            },
            .sync_rtc_utc => |epoch| {
                self.telemetry.rtc_epoch_utc = epoch;
            },
            else => {},
        }
        return self.cmd_queue.push(cmd);
    }
};

fn defaultProfiles() [profile_count]ProfileSpec {
    return .{
        ProfileSpec.init("9-Bar Flat", 9300, 9000, 4, 360, 28),
        ProfileSpec.init("Blooming", 9400, 6000, 4, 450, 36),
        ProfileSpec.init("Londinium", 9250, 9000, 8, 380, 32),
        ProfileSpec.init("Turbo", 9150, 6000, 2, 500, 16),
    };
}

fn defaultSchedule() [7]ScheduleDay {
    var days: [7]ScheduleDay = @splat(.{ .enabled = 0, .hour = 6, .minute = 30, .reserved = 0 });
    var i: usize = 1;
    while (i <= 5) : (i += 1) days[i].enabled = 1;
    return days;
}

fn defaultTzBuf() [max_tz_len]u8 {
    return @splat(0);
}

// ============================================================================
// Unit tests
// ============================================================================

test "default profiles and schedule are valid and command queue stays bounded" {
    var st = EspressoNetState.init();
    for (st.profiles) |p| try std.testing.expect(p.isValid());
    for (st.schedule) |d| try std.testing.expect(d.isValid());
    try std.testing.expectEqualStrings("EST5EDT,M3.2.0,M11.1.0", st.tzSlice());

    var i: usize = 0;
    while (i < max_cmd_queue) : (i += 1) {
        try std.testing.expect(st.enqueueCommand(.tare_scale));
    }
    try std.testing.expect(!st.enqueueCommand(.tare_scale));
    try std.testing.expectEqual(@as(u32, 1), st.cmd_queue.dropped);
    try std.testing.expect(st.cmd_queue.pop() != null);
}
