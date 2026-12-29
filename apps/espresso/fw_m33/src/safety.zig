//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap deterministic safety supervisor and watchdog rail for RA8D2 M33:
//!   - Latched critical FaultFlags forcing safe state (relay OPEN, heater OFF,
//!     pump OFF, solenoid CLOSED, POEG shutoff, TPS3823 WDI withheld)
//!   - Hard 60 s shot timeout
//!   - Thermal-slope dT/dt dry-fire detection (empty boiler heating too fast)
//!     and stuck-ON SSR/TRIAC thermal runaway detection (heating at 0% duty)
//!   - Non-fatal M85 UI heartbeat timeout activating House Default 93 C / 9 bar
//!   - POEG + IWDT + fw_wdt_supervisor feeding external TPS3823 HV_EN rail

const std = @import("std");
const wdt_sup = @import("fw_wdt_supervisor");

/// Bit-exact fault bitmask shared with M85 over ESP1 IPC (`Telemetry.fault_flags`).
pub const FaultFlags = packed struct(u32) {
    rtd_open: bool = false, // bit 0
    rtd_short: bool = false, // bit 1
    rtd_oor: bool = false, // bit 2
    rtd_spi_fail: bool = false, // bit 3
    pressure_fault: bool = false, // bit 4
    zero_cross_missing: bool = false, // bit 5
    zero_cross_freq_oor: bool = false, // bit 6
    over_temp: bool = false, // bit 7
    dry_fire_dt_dt: bool = false, // bit 8
    heater_runaway: bool = false, // bit 9
    shot_timeout: bool = false, // bit 10
    power_on_brew_latched: bool = false, // bit 11
    bldc_stall: bool = false, // bit 12
    poeg_tripped: bool = false, // bit 13
    wdt_missed: bool = false, // bit 14
    m85_ui_timeout: bool = false, // bit 15 (non-fatal degraded fallback only)
    _reserved: u16 = 0,

    pub fn toU32(self: FaultFlags) u32 {
        return @bitCast(self);
    }

    pub fn fromU32(bits: u32) FaultFlags {
        return @bitCast(bits);
    }

    /// Critical faults that MUST immediately open the 16 A safety relay and
    /// kill heater, pump, and solenoid outputs.
    pub fn hasCriticalFault(self: FaultFlags) bool {
        return self.rtd_open or
            self.rtd_short or
            self.rtd_oor or
            self.rtd_spi_fail or
            self.zero_cross_missing or
            self.zero_cross_freq_oor or
            self.over_temp or
            self.dry_fire_dt_dt or
            self.heater_runaway or
            self.poeg_tripped or
            self.wdt_missed;
    }

    /// Hardware-severe faults requiring power-cycle / manual service rather
    /// than a remote M85 clear command.
    pub fn hasHardLatchFault(self: FaultFlags) bool {
        return self.dry_fire_dt_dt or self.heater_runaway or self.over_temp;
    }

    /// Faults that block starting or continuing an espresso extraction.
    pub fn blocksBrew(self: FaultFlags) bool {
        return self.hasCriticalFault() or
            self.shot_timeout or
            self.power_on_brew_latched or
            self.bldc_stall;
    }
};

pub const SafetyConfig = struct {
    /// Hard shot timeout in milliseconds (60 s per RA8FW-2083).
    max_shot_ms: u32 = 60_000,
    /// Boiler over-temp limits in Celsius.
    max_brew_boiler_c: f32 = 118.0,
    max_steam_boiler_c: f32 = 165.0,
    abs_max_boiler_c: f32 = 175.0,
    /// Dry-fire dT/dt threshold in C/s while heater is active.
    /// Full 108 mL E24 brass boiler heats at ~1.5-2.6 C/s at 1350 W; empty dry
    /// boiler exceeds ~4.5 C/s.
    dry_fire_rate_c_per_s: f32 = 4.2,
    /// Consecutive 1 s windows above dry_fire_rate_c_per_s to latch dry-fire.
    dry_fire_windows: u8 = 2,
    /// Minimum heater duty permille during dry-fire check.
    dry_fire_min_duty: u16 = 250,
    /// Stuck-ON SSR/TRIAC thermal runaway: temp rising faster than +0.6 C/s
    /// for consecutive windows while commanded heater duty is zero.
    runaway_rate_c_per_s: f32 = 0.6,
    runaway_windows: u8 = 3,
    /// M85 UI heartbeat staleness timeout in ms before activating House Default fallback.
    m85_heartbeat_timeout_ms: u32 = 3_000,
    /// Window period in ms for computing thermal slope dT/dt.
    slope_window_ms: u32 = 1_000,
};

/// Thermal-slope dT/dt dry-fire and stuck-TRIAC thermal runaway monitor.
pub const ThermalSlopeMonitor = struct {
    cfg: SafetyConfig = .{},
    window_start_ms: u32 = 0,
    window_start_temp_c: f32 = 0.0,
    initialized: bool = false,
    dry_fire_streak: u8 = 0,
    runaway_streak: u8 = 0,
    last_rate_c_per_s: f32 = 0.0,

    pub fn init(cfg: SafetyConfig) ThermalSlopeMonitor {
        return .{ .cfg = cfg };
    }

    pub fn reset(self: *ThermalSlopeMonitor) void {
        self.initialized = false;
        self.dry_fire_streak = 0;
        self.runaway_streak = 0;
        self.last_rate_c_per_s = 0.0;
    }

    pub const SlopeVerdict = struct {
        dry_fire: bool = false,
        heater_runaway: bool = false,
        rate_c_per_s: f32 = 0.0,
    };

    /// Update monitor on control tick with current boiler temperature and commanded heater duty.
    pub fn update(
        self: *ThermalSlopeMonitor,
        now_ms: u32,
        temp_c: f32,
        heater_duty_permille: u16,
    ) SlopeVerdict {
        if (!self.initialized) {
            self.initialized = true;
            self.window_start_ms = now_ms;
            self.window_start_temp_c = temp_c;
            return .{};
        }

        const dt_ms = now_ms -% self.window_start_ms;
        if (dt_ms < self.cfg.slope_window_ms) {
            return .{ .rate_c_per_s = self.last_rate_c_per_s };
        }

        const dt_s = @as(f32, @floatFromInt(dt_ms)) / 1000.0;
        const rate = (temp_c - self.window_start_temp_c) / dt_s;
        self.last_rate_c_per_s = rate;
        self.window_start_ms = now_ms;
        self.window_start_temp_c = temp_c;

        if (heater_duty_permille >= self.cfg.dry_fire_min_duty and rate >= self.cfg.dry_fire_rate_c_per_s) {
            if (self.dry_fire_streak < 255) self.dry_fire_streak += 1;
        } else {
            self.dry_fire_streak = 0;
        }

        if (heater_duty_permille == 0 and rate >= self.cfg.runaway_rate_c_per_s) {
            if (self.runaway_streak < 255) self.runaway_streak += 1;
        } else {
            self.runaway_streak = 0;
        }

        return .{
            .dry_fire = self.dry_fire_streak >= self.cfg.dry_fire_windows,
            .heater_runaway = self.runaway_streak >= self.cfg.runaway_windows,
            .rate_c_per_s = rate,
        };
    }
};

/// M85 heartbeat monitor implementing UI-independent House Default fallback.
/// When M85 stops updating `m85_heartbeat_ms` (hang, crash, or OTA reboot),
/// `fallback_active` turns true so M33 continues running 93 C / 9 bar via
/// physical Brew/Steam switches without tripping the safety relay.
pub const M85HeartbeatMonitor = struct {
    timeout_ms: u32 = 3_000,
    last_seen_hb: u32 = 0,
    last_change_local_ms: u32 = 0,
    ever_seen: bool = false,
    fallback_active: bool = true,

    pub fn init(timeout_ms: u32) M85HeartbeatMonitor {
        return .{ .timeout_ms = @max(timeout_ms, 100) };
    }

    pub fn update(self: *M85HeartbeatMonitor, local_now_ms: u32, remote_hb_ms: u32) bool {
        if (!self.ever_seen) {
            if (remote_hb_ms != 0) {
                self.ever_seen = true;
                self.last_seen_hb = remote_hb_ms;
                self.last_change_local_ms = local_now_ms;
                self.fallback_active = false;
            } else {
                // Until M85 sends its first heartbeat, M33 operates autonomously in House Default.
                self.fallback_active = true;
            }
            return self.fallback_active;
        }

        if (remote_hb_ms != self.last_seen_hb) {
            self.last_seen_hb = remote_hb_ms;
            self.last_change_local_ms = local_now_ms;
            self.fallback_active = false;
            return false;
        }

        const stale = (local_now_ms -% self.last_change_local_ms) > self.timeout_ms;
        self.fallback_active = stale;
        return stale;
    }
};

/// Watchdog supervisor task handles registered with `fw_wdt_supervisor`.
pub const WdtTaskHandles = struct {
    zc_isr: u8 = wdt_sup.handle_invalid,
    control_loop: u8 = wdt_sup.handle_invalid,
    sensor_poll: u8 = wdt_sup.handle_invalid,
};

/// Outcome of one watchdog rail tick (`POEG` + `IWDT` + `fw_wdt_supervisor` -> `TPS3823`).
pub const WatchdogTickAction = struct {
    feed_iwdt: bool = false,
    strobe_tps3823_wdi: bool = false,
    assert_poeg_shutoff: bool = false,
    supervisor_healthy: bool = false,
};

/// Deterministic bare-metal M33 `RtosHooks` shim for `fw_wdt_supervisor`.
/// Zero heap, zero blocking RTOS dependency; allows `fw_wdt_supervisor` to
/// govern the M33 deadline registry identically on bare-metal RA8D2 and host tests.
pub const BareMetalWdtBridge = struct {
    var current_ms: u32 = 0;
    var refresh_strobes: u32 = 0;
    var stack_storage: [wdt_sup.min_stack_bytes]u8 align(8) = @splat(0);

    fn noopMutexInit(_: *anyopaque, _: bool) u16 {
        return 0;
    }
    fn noopMutexDeinit(_: *anyopaque) u16 {
        return 0;
    }
    fn noopMutexLock(_: *anyopaque, _: u32) u16 {
        return 0;
    }
    fn noopMutexUnlock(_: *anyopaque) u16 {
        return 0;
    }
    fn noopThreadCreate(_: *anyopaque, _: *const fn () void, _: []u8, _: u32) u16 {
        return 0;
    }
    fn noopThreadDelete(_: *anyopaque) u16 {
        return 0;
    }
    fn noopSleep(_: u32) void {}
    fn uptime() u32 {
        return current_ms;
    }
    fn onRefresh() void {
        refresh_strobes +%= 1;
    }

    pub const hooks = wdt_sup.RtosHooks{
        .mutex_init = &noopMutexInit,
        .mutex_deinit = &noopMutexDeinit,
        .mutex_lock = &noopMutexLock,
        .mutex_unlock = &noopMutexUnlock,
        .thread_create = &noopThreadCreate,
        .thread_delete = &noopThreadDelete,
        .thread_sleep_ms = &noopSleep,
        .uptime_ms = &uptime,
    };

    pub fn installAndInit(
        now_ms: u32,
        zc_deadline_ms: u32,
        ctrl_deadline_ms: u32,
        sensor_deadline_ms: u32,
    ) wdt_sup.Error!WdtTaskHandles {
        wdt_sup.deinit();
        current_ms = now_ms;
        refresh_strobes = 0;
        wdt_sup.setRtosHooks(hooks);
        try wdt_sup.init(.{
            .stack = &stack_storage,
            .priority = 1,
            .refresh_period_ms = 50,
            .refresh = &onRefresh,
        });
        wdt_sup.setNowHook(&uptime);
        return .{
            .zc_isr = try wdt_sup.registerThread("zc_isr", zc_deadline_ms),
            .control_loop = try wdt_sup.registerThread("ctrl_loop", ctrl_deadline_ms),
            .sensor_poll = try wdt_sup.registerThread("sensor_poll", sensor_deadline_ms),
        };
    }

    pub fn setNow(now_ms: u32) void {
        current_ms = now_ms;
    }

    pub fn checkin(handle: u8, now_ms: u32) void {
        current_ms = now_ms;
        wdt_sup.checkin(handle) catch {};
    }

    /// Evaluate `fw_wdt_supervisor` + critical fault state to decide whether to
    /// refresh RA8D2 IWDT, strobe external TPS3823 WDI (holding HV_EN high),
    /// or assert POEG hardware output shutoff.
    pub fn evaluateRail(now_ms: u32, critical_fault: bool) WatchdogTickAction {
        current_ms = now_ms;
        const sup_ok = wdt_sup.tick() catch false;
        if (!sup_ok) {
            // M33 task hung: stop feeding BOTH IWDT and TPS3823, and trip POEG.
            return .{
                .feed_iwdt = false,
                .strobe_tps3823_wdi = false,
                .assert_poeg_shutoff = true,
                .supervisor_healthy = false,
            };
        }
        if (critical_fault) {
            // M33 CPU is still alive and reporting faults to M85, so keep IWDT
            // alive for diagnostics, assert POEG shutoff, and WITHHOLD TPS3823
            // WDI so hardware HV_EN rail drops out unconditionally.
            return .{
                .feed_iwdt = true,
                .strobe_tps3823_wdi = false,
                .assert_poeg_shutoff = true,
                .supervisor_healthy = true,
            };
        }
        return .{
            .feed_iwdt = true,
            .strobe_tps3823_wdi = true,
            .assert_poeg_shutoff = false,
            .supervisor_healthy = true,
        };
    }

    pub fn deinit() void {
        wdt_sup.deinit();
        wdt_sup.setRtosHooks(null);
    }
};

test "FaultFlags treats m85_ui_timeout as non-fatal and critical faults as fatal" {
    var f = FaultFlags{};
    try std.testing.expect(!f.hasCriticalFault());
    try std.testing.expect(!f.blocksBrew());

    // M85 UI crash/timeout MUST NOT trigger critical shutdown or block physical brew.
    f.m85_ui_timeout = true;
    try std.testing.expect(!f.hasCriticalFault());
    try std.testing.expect(!f.blocksBrew());

    // Any sensor or thermal fault trips critical shutdown.
    f.rtd_open = true;
    try std.testing.expect(f.hasCriticalFault());
    try std.testing.expect(f.blocksBrew());
    try std.testing.expectEqual(@as(u32, (1 << 0) | (1 << 15)), f.toU32());
}

test "ThermalSlopeMonitor catches dry-fire empty boiler and stuck-ON TRIAC runaway" {
    var mon = ThermalSlopeMonitor.init(.{});
    _ = mon.update(0, 25.0, 1000);
    // Dry boiler heats +6 C in 1 s (window 1 -> streak 1).
    const w1 = mon.update(1_000, 31.0, 1000);
    try std.testing.expect(!w1.dry_fire);
    // Window 2 -> +6 C/s sustained -> dry-fire latched!
    const w2 = mon.update(2_000, 37.0, 1000);
    try std.testing.expect(w2.dry_fire);

    // Stuck-ON TRIAC: commanded duty == 0, temp keeps climbing +1.0 C/s for 3 windows.
    mon.reset();
    _ = mon.update(10_000, 93.0, 0);
    try std.testing.expect(!mon.update(11_000, 94.0, 0).heater_runaway);
    try std.testing.expect(!mon.update(12_000, 95.0, 0).heater_runaway);
    try std.testing.expect(mon.update(13_000, 96.0, 0).heater_runaway);
}

test "M85HeartbeatMonitor activates House Default fallback on stall and recovers" {
    var hb = M85HeartbeatMonitor.init(3_000);
    // Before M85 boots, fallback is active.
    try std.testing.expect(hb.update(100, 0));
    // M85 starts sending heartbeats -> normal UI mode.
    try std.testing.expect(!hb.update(200, 10));
    try std.testing.expect(!hb.update(1_000, 20));
    // M85 freezes at heartbeat=20 for >3000 ms -> House Default fallback activates.
    try std.testing.expect(!hb.update(3_900, 20));
    try std.testing.expect(hb.update(4_001, 20));
    // M85 reboots and increments heartbeat -> normal UI mode resumes.
    try std.testing.expect(!hb.update(4_500, 21));
}

test "BareMetalWdtBridge integrates fw_wdt_supervisor with IWDT, POEG, and TPS3823" {
    defer BareMetalWdtBridge.deinit();
    const h = try BareMetalWdtBridge.installAndInit(100, 50, 100, 200);

    // All tasks alive -> IWDT refreshed, TPS3823 WDI strobed, POEG clear.
    const ok = BareMetalWdtBridge.evaluateRail(140, false);
    try std.testing.expect(ok.supervisor_healthy);
    try std.testing.expect(ok.feed_iwdt);
    try std.testing.expect(ok.strobe_tps3823_wdi);
    try std.testing.expect(!ok.assert_poeg_shutoff);

    // Critical fault with live CPU -> POEG asserted, TPS3823 WDI withheld.
    const faulted = BareMetalWdtBridge.evaluateRail(145, true);
    try std.testing.expect(faulted.supervisor_healthy);
    try std.testing.expect(!faulted.strobe_tps3823_wdi);
    try std.testing.expect(faulted.assert_poeg_shutoff);

    // Overdue zc_isr task (deadline 50 ms expired at 151 ms) -> IWDT & TPS3823 both withheld!
    BareMetalWdtBridge.checkin(h.control_loop, 150);
    BareMetalWdtBridge.checkin(h.sensor_poll, 150);
    const hung = BareMetalWdtBridge.evaluateRail(160, false);
    try std.testing.expect(!hung.supervisor_healthy);
    try std.testing.expect(!hung.feed_iwdt);
    try std.testing.expect(!hung.strobe_tps3823_wdi);
    try std.testing.expect(hung.assert_poeg_shutoff);
}
