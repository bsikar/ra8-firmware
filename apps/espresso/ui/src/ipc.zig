//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared-SRAM IPC wire contract (`ESP1`, version 1, base `0x2210_0000`)
//! matching `apps/espresso/fw_m33/src/ipc.zig` byte-for-byte, plus M85-local
//! BLE scale and OTA display status structures.

const std = @import("std");

pub const shared_sram_base: usize = 0x2210_0000;
pub const magic_esp1: u32 = 0x4553_5031; // "ESP1"
pub const protocol_version: u16 = 1;

pub const MachineMode = enum(u8) {
    standby = 0,
    preheat = 1,
    ready = 2,
    brewing = 3,
    steaming = 4,
    backflush = 5,
    fault = 6,

    pub fn fromRaw(raw: u8) MachineMode {
        return switch (raw) {
            0 => .standby,
            1 => .preheat,
            2 => .ready,
            3 => .brewing,
            4 => .steaming,
            5 => .backflush,
            else => .fault,
        };
    }

    pub fn label(self: MachineMode) []const u8 {
        return switch (self) {
            .standby => "STANDBY",
            .preheat => "PREHEAT",
            .ready => "READY",
            .brewing => "BREWING",
            .steaming => "STEAMING",
            .backflush => "BACKFLUSH",
            .fault => "FAULT",
        };
    }
};

pub const CommandType = enum(u8) {
    none = 0,
    select_profile = 1,
    set_mode = 2,
    set_targets = 3,
    update_schedule = 4,
    sync_rtc = 5,
    clear_faults = 6,
    start_backflush = 7,
    stop_shot = 8,
};

pub const AckStatus = enum(u8) {
    ok = 0,
    rejected_fault = 1,
    rejected_range = 2,
    rejected_interlock = 3,
    unknown_cmd = 4,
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

    pub fn primarySummary(flags: u32) []const u8 {
        if ((flags & dry_fire_dt_dt) != 0) return "FAULT: DRY-FIRE THERMAL SLOPE";
        if ((flags & over_temp) != 0) return "FAULT: BOILER OVER-TEMP";
        if ((flags & heater_runaway) != 0) return "FAULT: HEATER RUNAWAY";
        if ((flags & rtd_open) != 0) return "FAULT: RTD SENSOR OPEN";
        if ((flags & rtd_short) != 0) return "FAULT: RTD SENSOR SHORT";
        if ((flags & rtd_oor) != 0) return "FAULT: RTD OUT OF RANGE";
        if ((flags & rtd_spi_fail) != 0) return "FAULT: RTD SPI FAILURE";
        if ((flags & pressure_fault) != 0) return "FAULT: PRESSURE SENSOR FAULT";
        if ((flags & zc_missing) != 0) return "FAULT: AC ZERO-CROSS MISSING";
        if ((flags & zc_freq_oor) != 0) return "FAULT: AC FREQ OUT OF RANGE";
        if ((flags & poeg_tripped) != 0) return "FAULT: POEG SAFETY INTERLOCK";
        if ((flags & wdt_missed) != 0) return "FAULT: WATCHDOG TRIPPED";
        if ((flags & shot_timeout) != 0) return "FAULT: 60S SHOT TIMEOUT";
        if ((flags & power_on_brew_latched) != 0) return "INTERLOCK: TURN BREW SWITCH OFF";
        if ((flags & bldc_stall) != 0) return "FAULT: PUMP STALL";
        if ((flags & m85_ui_timeout) != 0) return "DEGRADED: M33 FALLBACK ACTIVE";
        return "OK";
    }
};

pub const ScheduleDay = extern struct {
    enabled: u8 = 0,
    hour: u8 = 6,
    minute: u8 = 30,
    reserved: u8 = 0,
};

pub const Header = extern struct {
    magic: u32 = magic_esp1,
    version: u16 = protocol_version,
    size_bytes: u16 = @sizeOf(SharedBlock),
    m33_boot_count: u32 = 0,
    reserved: u32 = 0,
};

pub const Telemetry = extern struct {
    seq: u32 = 0,
    uptime_ms: u32 = 0,
    temp_c_x100: i32 = 2200,
    target_temp_c_x100: i32 = 9300,
    pressure_bar_x1000: u32 = 0,
    target_pressure_bar_x1000: u32 = 9000,
    shot_elapsed_ms: u32 = 0,
    fault_flags: u32 = 0,
    flow_ml_s_x100: u16 = 0,
    heater_duty_permille: u16 = 0,
    pump_duty_permille: u16 = 0,
    bldc_rpm: u16 = 0,
    ac_freq_hz_x10: u16 = 600,
    auto_sleep_remaining_s: u16 = 2700,
    rtc_year: u16 = 2026,
    mode: u8 = 0,
    active_profile_id: u8 = 0,
    relay_closed: u8 = 0,
    solenoid_open: u8 = 0,
    switches_raw: u8 = 0,
    switches_armed: u8 = 0,
    ui_fallback_active: u8 = 0,
    pump_mode: u8 = 0,
    rtc_month: u8 = 1,
    rtc_day: u8 = 1,
    rtc_weekday: u8 = 4,
    rtc_hour: u8 = 6,
    rtc_minute: u8 = 30,
    rtc_second: u8 = 0,
    reserved: [4]u8 = .{ 0, 0, 0, 0 },
};

pub const Command = extern struct {
    seq: u32 = 0,
    cmd_id: u32 = 0,
    m85_heartbeat_ms: u32 = 0,
    target_brew_temp_c_x100: i32 = 9300,
    target_steam_temp_c_x100: i32 = 14800,
    target_pressure_bar_x1000: u32 = 9000,
    rtc_year: u16 = 2026,
    cmd_type: u8 = 0,
    profile_id: u8 = 0,
    requested_mode: u8 = 0,
    auto_sleep_min: u8 = 45,
    rtc_month: u8 = 1,
    rtc_day: u8 = 1,
    rtc_weekday: u8 = 4,
    rtc_hour: u8 = 6,
    rtc_minute: u8 = 30,
    rtc_second: u8 = 0,
    schedule_days: [7]ScheduleDay = @splat(.{}),
};

pub const Ack = extern struct {
    last_cmd_id: u32 = 0,
    last_status: u8 = 0,
    reserved: [3]u8 = .{ 0, 0, 0 },
};

pub const SharedBlock = extern struct {
    header: Header = .{},
    telemetry: Telemetry = .{},
    command: Command = .{},
    ack: Ack = .{},
};

comptime {
    std.debug.assert(@sizeOf(ScheduleDay) == 4);
    std.debug.assert(@sizeOf(Header) == 16);
    std.debug.assert(@sizeOf(Telemetry) == 64);
    std.debug.assert(@sizeOf(Command) == 64);
    std.debug.assert(@sizeOf(Ack) == 8);
    std.debug.assert(@sizeOf(SharedBlock) == 152);
    std.debug.assert(@offsetOf(Telemetry, "mode") == 46);
    std.debug.assert(@offsetOf(Telemetry, "reserved") == 60);
    std.debug.assert(@offsetOf(Command, "cmd_type") == 26);
    std.debug.assert(@offsetOf(Command, "schedule_days") == 36);
}

/// Lock-free seqlock reader for M33 -> M85 `Telemetry`.
/// Returns `null` if M33 is actively mutating the block after `max_retries`.
pub fn readTelemetryStable(block: *const SharedBlock, max_retries: u32) ?Telemetry {
    if (block.header.magic != magic_esp1 or block.header.version != protocol_version) {
        return null;
    }
    var attempt: u32 = 0;
    while (attempt < max_retries) : (attempt += 1) {
        const s1 = @atomicLoad(u32, &block.telemetry.seq, .acquire);
        if ((s1 & 1) != 0) continue;
        const snap = block.telemetry;
        const s2 = @atomicLoad(u32, &block.telemetry.seq, .acquire);
        if (s1 == s2) return snap;
    }
    return null;
}

/// Lock-free seqlock writer for M85 -> M33 `Command`.
pub fn writeCommandSeqlock(block: *SharedBlock, next_cmd: Command) void {
    const cur = @atomicLoad(u32, &block.command.seq, .monotonic);
    const odd = (cur & ~@as(u32, 1)) +% 1;
    @atomicStore(u32, &block.command.seq, odd, .release);
    var copy = next_cmd;
    copy.seq = odd;
    block.command = copy;
    @atomicStore(u32, &block.command.seq, odd +% 1, .release);
}

pub const BleScaleStatus = enum(u8) {
    disconnected = 0,
    scanning = 1,
    connecting = 2,
    connected = 3,

    pub fn label(self: BleScaleStatus) []const u8 {
        return switch (self) {
            .disconnected => "BLE: OFF",
            .scanning => "BLE: SCAN",
            .connecting => "BLE: PAIR",
            .connected => "BLE: OK",
        };
    }
};

pub const BleScaleState = struct {
    status: BleScaleStatus = .disconnected,
    weight_g_x10: i32 = 0,
    flow_g_s_x10: i16 = 0,
    battery_pct: u8 = 0,
    auto_tare: bool = true,
};

pub const OtaUiPhase = enum(u8) {
    idle = 0,
    checking = 1,
    downloading = 2,
    verifying = 3,
    ready_reboot = 4,
    pending_confirm = 5,
    failed = 6,

    pub fn label(self: OtaUiPhase) []const u8 {
        return switch (self) {
            .idle => "UP TO DATE",
            .checking => "CHECKING",
            .downloading => "DOWNLOADING",
            .verifying => "VERIFYING",
            .ready_reboot => "REBOOT READY",
            .pending_confirm => "SELF-TEST",
            .failed => "OTA FAILED",
        };
    }
};

pub const OtaUiStatus = struct {
    phase: OtaUiPhase = .idle,
    progress_pct: u8 = 0,
    active_bank: u8 = 0,
    version_major: u8 = 1,
    version_minor: u8 = 0,
    version_patch: u8 = 0,
    c6_online: bool = true,
};

// ============================================================================
// Unit tests
// ============================================================================

test "ESP1 SharedBlock matches M33 wire sizes and seqlock round-trip" {
    var blk: SharedBlock = .{};
    blk.telemetry.seq = 4;
    blk.telemetry.temp_c_x100 = 9315;
    blk.telemetry.pressure_bar_x1000 = 9000;
    blk.telemetry.mode = @backingInt(MachineMode.ready);

    const snap = readTelemetryStable(&blk, 4).?;
    try std.testing.expectEqual(@as(i32, 9315), snap.temp_c_x100);
    try std.testing.expectEqual(@as(u32, 9000), snap.pressure_bar_x1000);

    // Odd sequence number indicates active writer -> must return null.
    blk.telemetry.seq = 5;
    try std.testing.expect(readTelemetryStable(&blk, 3) == null);

    // Command write advances seqlock to next even number.
    var cmd: Command = .{};
    cmd.cmd_id = 7;
    cmd.cmd_type = @backingInt(CommandType.select_profile);
    cmd.profile_id = 2;
    writeCommandSeqlock(&blk, cmd);
    try std.testing.expectEqual(@as(u32, 2), blk.command.seq);
    try std.testing.expectEqual(@as(u32, 7), blk.command.cmd_id);
    try std.testing.expectEqual(@as(u8, 2), blk.command.profile_id);
}

test "FaultFlags prioritizes fatal dry-fire and RTD faults over degraded fallback" {
    try std.testing.expect(!FaultFlags.hasFatal(FaultFlags.m85_ui_timeout));
    try std.testing.expect(FaultFlags.hasFatal(FaultFlags.dry_fire_dt_dt));
    try std.testing.expectEqualStrings(
        "FAULT: DRY-FIRE THERMAL SLOPE",
        FaultFlags.primarySummary(FaultFlags.dry_fire_dt_dt | FaultFlags.m85_ui_timeout),
    );
    try std.testing.expectEqualStrings(
        "DEGRADED: M33 FALLBACK ACTIVE",
        FaultFlags.primarySummary(FaultFlags.m85_ui_timeout),
    );
}
