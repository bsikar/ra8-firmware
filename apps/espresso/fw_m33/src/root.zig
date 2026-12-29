//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public module root and integrated zero-heap RA8D2 Cortex-M33 espresso safety
//! and real-time control core (RA8FW-2083).
//!
//! Physically isolated from Cortex-M85 UI/network core:
//!   - Owns all 120 V / 60 Hz mains actuators (H11AA1 zero-cross ISR, full-cycle
//!     Bresenham boiler SSR & ULKA PSM, 3-way solenoid, optional 24 V BLDC PWM)
//!   - Owns MAX31865 PT1000 RTD + ADC_B ratiometric 0-16 bar pressure sensors
//!   - Enforces IEC 60335-1 OFF->ON edge-arming dry-contact switches, 60 s hard
//!     shot timeout, thermal-slope dT/dt dry-fire & runaway fault latches, and
//!     UI-independent House Default (93 C / 9 bar) fallback when M85 hangs
//!   - Drives POEG + IWDT + fw_wdt_supervisor feeding external TPS3823 HV_EN
//!   - Runs local VBATT Hardware RTC wake-on-schedule (MRAM) and 45-60 min
//!     auto-sleep opening the 16 A mechanical safety relay in Standby (<0.5 W)

const std = @import("std");

pub const ac_zero_cross = @import("ac_zero_cross.zig");
pub const sensors = @import("sensors.zig");
pub const switches = @import("switches.zig");
pub const pid = @import("pid.zig");
pub const safety = @import("safety.zig");
pub const rtc_schedule = @import("rtc_schedule.zig");
pub const ipc = @import("ipc.zig");
pub const ra8d2_hw = @import("ra8d2_hw.zig");

pub const ControllerConfig = struct {
    ac_cfg: ac_zero_cross.AcConfig = .{},
    rtd_cfg: sensors.Max31865Config = .{},
    pressure_cfg: sensors.PressureConfig = .{},
    boiler_pid_cfg: pid.BoilerPidConfig = .{},
    safety_cfg: safety.SafetyConfig = .{},
    switch_debounce_ticks: u8 = 2,
    /// Control loop tick period in milliseconds (default 10 ms = 100 Hz).
    control_tick_ms: u32 = 10,
    /// Enable fw_wdt_supervisor integration (disable only if caller owns global supervisor).
    use_wdt_supervisor: bool = true,
    wdt_zc_deadline_ms: u32 = 80,
    wdt_ctrl_deadline_ms: u32 = 100,
    wdt_sensor_deadline_ms: u32 = 200,
    /// Backflush cycle parameters (5 cycles x 10 s pressurize / 5 s vent).
    backflush_cycles: u8 = 5,
    backflush_on_ms: u32 = 10_000,
    backflush_off_ms: u32 = 5_000,
};

/// Complete zero-heap RA8D2 Cortex-M33 espresso safety & control core.
pub const EspressoM33Controller = struct {
    cfg: ControllerConfig = .{},
    ac: ac_zero_cross.AcActuatorEngine = .{},
    rtd: sensors.Max31865Decoder = .{},
    pressure: sensors.PressureFilter = .{},
    sw: switches.SwitchManager = .{},
    boiler_pid: pid.BoilerPid = .{},
    pressure_pid: pid.PressurePid = .{},
    slope_mon: safety.ThermalSlopeMonitor = .{},
    m85_hb: safety.M85HeartbeatMonitor = .{},
    wake: rtc_schedule.WakeScheduleController = .{},

    mode: ipc.MachineMode = .standby,
    faults: safety.FaultFlags = .{},
    active_profile: pid.ProfileId = .flat_9bar,
    brew_temp_override_c: ?f32 = null,
    steam_temp_c: f32 = pid.default_steam_temp_c,
    pressure_override_bar: ?f32 = null,

    last_temp_c: f32 = 25.0,
    last_pressure_bar: f32 = 0.0,
    last_target_temp_c: f32 = pid.house_default_temp_c,
    last_target_pressure_bar: f32 = pid.house_default_pressure_bar,
    last_heater_duty: u16 = 0,
    last_pump_duty: u16 = 0,
    last_switches: switches.SwitchState = .{},
    last_rtc: rtc_schedule.RtcDatetime = .{},

    shot_start_ms: u32 = 0,
    shot_elapsed_ms: u32 = 0,
    shot_stop_requested: bool = false,
    backflush_start_ms: u32 = 0,
    last_telemetry_ms: u32 = 0,
    last_cmd_id: u32 = 0,
    boot_count: u32 = 1,
    wdt_handles: safety.WdtTaskHandles = .{},
    wdt_active: bool = false,

    pub fn init(
        cfg: ControllerConfig,
        mram_record: rtc_schedule.MramScheduleRecord,
        now_ms: u32,
        boot_count: u32,
    ) EspressoM33Controller {
        var self = EspressoM33Controller{
            .cfg = cfg,
            .ac = ac_zero_cross.AcActuatorEngine.init(cfg.ac_cfg),
            .rtd = sensors.Max31865Decoder.init(cfg.rtd_cfg),
            .pressure = sensors.PressureFilter.init(cfg.pressure_cfg),
            .sw = switches.SwitchManager.init(cfg.switch_debounce_ticks),
            .boiler_pid = pid.BoilerPid.init(cfg.boiler_pid_cfg),
            .slope_mon = safety.ThermalSlopeMonitor.init(cfg.safety_cfg),
            .m85_hb = safety.M85HeartbeatMonitor.init(cfg.safety_cfg.m85_heartbeat_timeout_ms),
            .wake = rtc_schedule.WakeScheduleController.loadFromMram(mram_record, now_ms),
            .boot_count = boot_count,
            .last_telemetry_ms = now_ms,
        };
        if (cfg.use_wdt_supervisor) {
            if (safety.BareMetalWdtBridge.installAndInit(
                now_ms,
                cfg.wdt_zc_deadline_ms,
                cfg.wdt_ctrl_deadline_ms,
                cfg.wdt_sensor_deadline_ms,
            )) |handles| {
                self.wdt_handles = handles;
                self.wdt_active = true;
            } else |_| {
                self.wdt_active = false;
            }
        }
        return self;
    }

    pub fn deinit(self: *EspressoM33Controller) void {
        if (self.wdt_active) {
            safety.BareMetalWdtBridge.deinit();
            self.wdt_active = false;
        }
    }

    /// Initialize shared-SRAM mailbox and arm initial RTC wake alarm.
    pub fn start(self: *EspressoM33Controller, hw: ra8d2_hw.HardwareOps, mb: *ipc.SharedMailbox) void {
        mb.initM33(self.boot_count);
        self.last_rtc = hw.read_rtc(hw.ctx);
        hw.program_rtc_alarm(hw.ctx, self.wake.nextAlarmAfter(self.last_rtc));
        hw.apply_actuators(hw.ctx, self.ac.forceSafeState());
    }

    /// H11AA1 120 Hz zero-cross ISR entry point (O(1), zero heap).
    pub fn onZeroCrossIsr(
        self: *EspressoM33Controller,
        now_us: u32,
        now_ms: u32,
        hw: ra8d2_hw.HardwareOps,
    ) ac_zero_cross.ActuatorOutputs {
        if (self.wdt_active) {
            safety.BareMetalWdtBridge.checkin(self.wdt_handles.zc_isr, now_ms);
        }
        const allow = !self.faults.hasCriticalFault() and self.mode != .standby and self.mode != .fault;
        const out = self.ac.onZeroCrossIsr(now_us, allow);
        hw.apply_actuators(hw.ctx, out);
        return out;
    }

    /// Optional BLDC tachometer pulse capture ISR (O(1), zero heap).
    pub fn onTachPulseIsr(self: *EspressoM33Controller, now_us: u32) void {
        self.ac.bldc.onTachPulseIsr(now_us, self.cfg.ac_cfg);
    }

    /// Force Standby (<0.5 W, 16 A safety relay OPEN) and arm next RTC wake alarm.
    pub fn enterStandby(self: *EspressoM33Controller, hw: ra8d2_hw.HardwareOps) void {
        self.mode = .standby;
        self.shot_elapsed_ms = 0;
        self.shot_stop_requested = false;
        self.last_heater_duty = 0;
        self.last_pump_duty = 0;
        self.boiler_pid.reset();
        self.pressure_pid.reset();
        self.slope_mon.reset();
        hw.apply_actuators(hw.ctx, self.ac.forceSafeState());
        hw.program_rtc_alarm(hw.ctx, self.wake.nextAlarmAfter(self.last_rtc));
    }

    /// Transition Standby -> Preheat while enforcing IEC 60335-1 switch re-arming.
    pub fn wakeFromStandby(self: *EspressoM33Controller, now_ms: u32) void {
        if (self.faults.hasCriticalFault()) {
            self.mode = .fault;
            return;
        }
        self.sw.requireEdgeRearm();
        self.wake.noteActivity(now_ms);
        self.slope_mon.reset();
        self.boiler_pid.reset();
        self.pressure_pid.reset();
        self.mode = .preheat;
    }

    /// Deterministic control-loop tick (e.g., 100 Hz / 10 ms).
    pub fn stepControlTick(
        self: *EspressoM33Controller,
        now_ms: u32,
        now_us: u32,
        hw: ra8d2_hw.HardwareOps,
        mb: *ipc.SharedMailbox,
    ) ac_zero_cross.ActuatorOutputs {
        // 1. Sample RTC, MAX31865 PT1000 RTD, ADC_B pressure, and dry-contact switches.
        self.last_rtc = hw.read_rtc(hw.ctx);
        const rtd_raw = hw.read_max31865(hw.ctx);
        const rtd_sample = if (rtd_raw.spi_ok)
            self.rtd.decode(rtd_raw.rtd_msb, rtd_raw.rtd_lsb, rtd_raw.fault_reg)
        else
            self.rtd.recordSpiError();

        const press_sample = self.pressure.update(hw.read_pressure_adc(hw.ctx));
        const sw_state = self.sw.sample(hw.read_switches(hw.ctx));
        self.last_switches = sw_state;

        if (self.wdt_active) {
            safety.BareMetalWdtBridge.checkin(self.wdt_handles.sensor_poll, now_ms);
        }

        // 2. Process M85 IPC commands & heartbeat (non-fatal House Default fallback if stale).
        self.processIpc(now_ms, hw, mb);

        // 3. Latch sensor, switch, AC zero-cross, and BLDC faults.
        switch (rtd_sample.fault) {
            .none => self.last_temp_c = rtd_sample.temp_c,
            .open => self.faults.rtd_open = true,
            .short => self.faults.rtd_short = true,
            .out_of_range => self.faults.rtd_oor = true,
            .spi_fail => self.faults.rtd_spi_fail = true,
        }
        self.faults.pressure_fault = press_sample.fault;
        if (!press_sample.fault) {
            self.last_pressure_bar = press_sample.filtered_bar;
        }
        self.faults.power_on_brew_latched = sw_state.power_on_brew_latched;

        // Check AC zero-cross health whenever active (relay closed or attempting to heat).
        if (self.mode != .standby) {
            const zc = self.ac.pollHealth(now_us);
            if (zc.missing) self.faults.zero_cross_missing = true;
            if (zc.freq_oor) self.faults.zero_cross_freq_oor = true;
            if (self.cfg.ac_cfg.pump_mode == .bldc_pwm and self.ac.bldc.stalled) {
                self.faults.bldc_stall = true;
            }
        }

        // Check over-temperature ceilings and thermal-slope dT/dt dry-fire / stuck TRIAC.
        const max_allowed_c = if (self.mode == .steaming)
            self.cfg.safety_cfg.max_steam_boiler_c
        else
            self.cfg.safety_cfg.max_brew_boiler_c;
        if (self.last_temp_c >= self.cfg.safety_cfg.abs_max_boiler_c or
            (self.mode != .standby and self.last_temp_c >= max_allowed_c))
        {
            self.faults.over_temp = true;
        }
        if (self.mode != .standby and rtd_sample.fault == .none) {
            const slope = self.slope_mon.update(now_ms, self.last_temp_c, self.last_heater_duty);
            if (slope.dry_fire) self.faults.dry_fire_dt_dt = true;
            if (slope.heater_runaway) self.faults.heater_runaway = true;
        }

        // Clear shot timeout once physical Brew switch is turned OFF.
        if (!sw_state.brew_raw_on) {
            self.faults.shot_timeout = false;
            self.shot_stop_requested = false;
        }

        // 4. Activity tracking & Standby / Wake-on-Schedule state transitions.
        if (sw_state.any_activity or sw_state.brew_active or sw_state.steam_active) {
            self.wake.noteActivity(now_ms);
        }

        if (self.faults.hasCriticalFault()) {
            self.mode = .fault;
        } else if (self.mode == .standby) {
            // Wake on local VBATT RTC schedule (offline-capable) or physical Power switch ON.
            if (self.wake.checkWakeMatch(self.last_rtc) or sw_state.power_on) {
                self.wakeFromStandby(now_ms);
                self.faults.power_on_brew_latched = self.sw.power_on_brew_latched;
                self.last_switches.brew_armed = self.sw.brew_armed;
                self.last_switches.steam_armed = self.sw.steam_armed;
                self.last_switches.brew_active = self.sw.brew_db.stable and self.sw.brew_armed;
                self.last_switches.steam_active = self.sw.steam_db.stable and self.sw.steam_armed;
                self.last_switches.power_on_brew_latched = self.sw.power_on_brew_latched;
                self.last_switches.power_on_steam_latched = self.sw.power_on_steam_latched;
            }
        } else {
            // Auto-sleep opens 16 A safety relay after 45-60 min of inactivity.
            if (self.wake.isAutoSleepExpired(now_ms)) {
                self.enterStandby(hw);
            }
        }

        // 5. Run control state machine and compute actuator duties.
        const out = self.runControlState(now_ms, now_us, self.last_switches);
        hw.apply_actuators(hw.ctx, out);

        // 6. Watchdog rail: check in control loop and evaluate POEG + IWDT + TPS3823.
        if (self.wdt_active) {
            safety.BareMetalWdtBridge.checkin(self.wdt_handles.control_loop, now_ms);
            const rail = safety.BareMetalWdtBridge.evaluateRail(now_ms, self.faults.hasCriticalFault());
            if (!rail.supervisor_healthy) {
                self.faults.wdt_missed = true;
                self.mode = .fault;
                hw.apply_actuators(hw.ctx, self.ac.forceSafeState());
            }
            if (rail.assert_poeg_shutoff) {
                self.faults.poeg_tripped = true;
                hw.set_poeg_shutoff(hw.ctx, true);
            } else {
                hw.set_poeg_shutoff(hw.ctx, false);
            }
            if (rail.feed_iwdt) hw.refresh_iwdt(hw.ctx);
            if (rail.strobe_tps3823_wdi) hw.strobe_tps3823_wdi(hw.ctx);
        } else if (self.faults.hasCriticalFault()) {
            self.faults.poeg_tripped = true;
            hw.set_poeg_shutoff(hw.ctx, true);
        } else {
            hw.set_poeg_shutoff(hw.ctx, false);
            hw.refresh_iwdt(hw.ctx);
            hw.strobe_tps3823_wdi(hw.ctx);
        }

        // 7. Publish 20 Hz telemetry snapshot to shared-SRAM mailbox.
        if ((now_ms -% self.last_telemetry_ms) >= ipc.telemetry_period_ms or self.mode == .fault) {
            self.last_telemetry_ms = now_ms;
            self.publishTelemetry(now_ms, mb);
        }

        return self.ac.outputs;
    }

    fn effectiveProfile(self: *const EspressoM33Controller) pid.EspressoProfile {
        // UI-independent House Default fallback (93 C / 9 bar flat) if M85 UI stalled.
        if (self.m85_hb.fallback_active) {
            return pid.curated_profiles[@backingInt(pid.ProfileId.flat_9bar)];
        }
        var prof = pid.curated_profiles[@backingInt(self.active_profile)];
        if (self.brew_temp_override_c) |t| prof.brew_temp_c = t;
        if (self.pressure_override_bar) |p| {
            prof.peak_bar = p;
            prof.end_bar = p;
            if (prof.preinfusion_ms == 0) prof.preinfusion_bar = p;
        }
        return prof;
    }

    fn runControlState(
        self: *EspressoM33Controller,
        now_ms: u32,
        now_us: u32,
        sw_state: switches.SwitchState,
    ) ac_zero_cross.ActuatorOutputs {
        if (self.faults.hasCriticalFault() or self.mode == .fault) {
            self.mode = .fault;
            self.last_heater_duty = 0;
            self.last_pump_duty = 0;
            return self.ac.forceSafeState();
        }
        if (self.mode == .standby) {
            self.last_heater_duty = 0;
            self.last_pump_duty = 0;
            return self.ac.forceSafeState();
        }

        const dt_s: f32 = @as(f32, @floatFromInt(self.cfg.control_tick_ms)) / 1000.0;
        const prof = self.effectiveProfile();

        // Physical Brew / Steam switch priority (works identically even if M85 crashed).
        if (sw_state.brew_active and !self.faults.blocksBrew() and !self.shot_stop_requested) {
            if (self.mode != .brewing) {
                self.mode = .brewing;
                self.shot_start_ms = now_ms;
                self.shot_elapsed_ms = 0;
                self.pressure_pid.reset();
            } else {
                self.shot_elapsed_ms = now_ms -% self.shot_start_ms;
            }

            if (self.shot_elapsed_ms >= self.cfg.safety_cfg.max_shot_ms) {
                // Hard 60 s shot timeout: stop pump and vent 3-way solenoid immediately.
                self.faults.shot_timeout = true;
                self.mode = .ready;
                self.last_pump_duty = 0;
                const h_duty = self.boiler_pid.step(prof.brew_temp_c, self.last_temp_c, dt_s, 0);
                self.last_heater_duty = h_duty;
                return self.ac.setCommands(now_us, true, true, h_duty, 0, false);
            }

            const target_bar = pid.profileTargetPressure(prof, self.shot_elapsed_ms);
            self.last_target_temp_c = prof.brew_temp_c;
            self.last_target_pressure_bar = target_bar;

            const pump_duty = if (self.faults.pressure_fault)
                // Open-loop safe fallback if pressure transducer wire breaks mid-shot
                @as(u16, 0)
            else
                self.pressure_pid.step(target_bar, self.last_pressure_bar, dt_s);

            const heater_duty = self.boiler_pid.step(prof.brew_temp_c, self.last_temp_c, dt_s, pump_duty);
            self.last_pump_duty = pump_duty;
            self.last_heater_duty = heater_duty;
            return self.ac.setCommands(now_us, true, true, heater_duty, pump_duty, true);
        }

        // Handle active Auto-Backflush cycle (only if not interrupted by physical switches).
        if (self.mode == .backflush) {
            const bf_elapsed = now_ms -% self.backflush_start_ms;
            const cycle_ms = self.cfg.backflush_on_ms + self.cfg.backflush_off_ms;
            const total_ms = cycle_ms * @as(u32, self.cfg.backflush_cycles);
            if (bf_elapsed >= total_ms or self.shot_stop_requested or sw_state.steam_active) {
                self.mode = .ready;
                self.last_pump_duty = 0;
            } else {
                const in_cycle = bf_elapsed % cycle_ms;
                const pressurize = in_cycle < self.cfg.backflush_on_ms;
                const pump_duty: u16 = if (pressurize) 1000 else 0;
                const heater_duty = self.boiler_pid.step(prof.brew_temp_c, self.last_temp_c, dt_s, 0);
                self.last_pump_duty = pump_duty;
                self.last_heater_duty = heater_duty;
                self.shot_elapsed_ms = bf_elapsed;
                return self.ac.setCommands(now_us, true, true, heater_duty, pump_duty, pressurize);
            }
        }

        // Steam / DreamSteam mode when physical Steam switch is active.
        if (sw_state.steam_active) {
            self.mode = .steaming;
            self.shot_elapsed_ms = 0;
            self.last_target_temp_c = self.steam_temp_c;
            self.last_target_pressure_bar = 0.0;
            const heater_duty = self.boiler_pid.step(self.steam_temp_c, self.last_temp_c, dt_s, 0);
            self.last_heater_duty = heater_duty;
            self.last_pump_duty = 0;
            return self.ac.setCommands(now_us, true, true, heater_duty, 0, false);
        }

        // Preheat / Ready thermal hold.
        self.shot_elapsed_ms = 0;
        self.last_target_temp_c = prof.brew_temp_c;
        self.last_target_pressure_bar = prof.peak_bar;
        if (@abs(prof.brew_temp_c - self.last_temp_c) <= 1.5) {
            self.mode = .ready;
        } else {
            self.mode = .preheat;
        }
        const heater_duty = self.boiler_pid.step(prof.brew_temp_c, self.last_temp_c, dt_s, 0);
        self.last_heater_duty = heater_duty;
        self.last_pump_duty = 0;
        return self.ac.setCommands(now_us, true, true, heater_duty, 0, false);
    }

    fn processIpc(self: *EspressoM33Controller, now_ms: u32, hw: ra8d2_hw.HardwareOps, mb: *ipc.SharedMailbox) void {
        const cmd = mb.readCommand() orelse return;
        const stale = self.m85_hb.update(now_ms, cmd.m85_heartbeat_ms);
        self.faults.m85_ui_timeout = stale;

        if (cmd.cmd_id == 0 or cmd.cmd_id == self.last_cmd_id) return;
        self.last_cmd_id = cmd.cmd_id;
        self.wake.noteActivity(now_ms);

        const ctype = std.enums.fromInt(ipc.CommandType, cmd.cmd_type) orelse {
            mb.writeAck(cmd.cmd_id, .unknown_cmd);
            return;
        };

        switch (ctype) {
            .none => mb.writeAck(cmd.cmd_id, .ok),
            .select_profile => {
                const pid_enum = std.enums.fromInt(pid.ProfileId, cmd.profile_id) orelse {
                    mb.writeAck(cmd.cmd_id, .rejected_range);
                    return;
                };
                self.active_profile = pid_enum;
                self.brew_temp_override_c = null;
                self.pressure_override_bar = null;
                mb.writeAck(cmd.cmd_id, .ok);
            },
            .set_mode => {
                if (cmd.requested_mode == @backingInt(ipc.MachineMode.standby)) {
                    self.enterStandby(hw);
                    mb.writeAck(cmd.cmd_id, .ok);
                } else if (cmd.requested_mode == @backingInt(ipc.MachineMode.preheat)) {
                    if (self.faults.hasCriticalFault()) {
                        mb.writeAck(cmd.cmd_id, .rejected_fault);
                    } else {
                        if (self.mode == .standby) self.wakeFromStandby(now_ms);
                        mb.writeAck(cmd.cmd_id, .ok);
                    }
                } else {
                    mb.writeAck(cmd.cmd_id, .rejected_range);
                }
            },
            .set_targets => {
                if (cmd.target_brew_temp_c_x100 != 0) {
                    const t = @as(f32, @floatFromInt(cmd.target_brew_temp_c_x100)) / 100.0;
                    if (t < pid.min_brew_temp_c or t > pid.max_brew_temp_c) {
                        mb.writeAck(cmd.cmd_id, .rejected_range);
                        return;
                    }
                    self.brew_temp_override_c = t;
                }
                if (cmd.target_steam_temp_c_x100 != 0) {
                    const st = @as(f32, @floatFromInt(cmd.target_steam_temp_c_x100)) / 100.0;
                    if (st < pid.min_steam_temp_c or st > pid.max_steam_temp_c) {
                        mb.writeAck(cmd.cmd_id, .rejected_range);
                        return;
                    }
                    self.steam_temp_c = st;
                }
                if (cmd.target_pressure_bar_x1000 != 0) {
                    const p = @as(f32, @floatFromInt(cmd.target_pressure_bar_x1000)) / 1000.0;
                    if (p < pid.min_pressure_bar or p > pid.max_pressure_bar) {
                        mb.writeAck(cmd.cmd_id, .rejected_range);
                        return;
                    }
                    self.pressure_override_bar = p;
                }
                mb.writeAck(cmd.cmd_id, .ok);
            },
            .update_schedule => {
                if (!self.wake.updateSchedule(cmd.schedule_days, cmd.auto_sleep_min)) {
                    mb.writeAck(cmd.cmd_id, .rejected_range);
                    return;
                }
                hw.save_mram_schedule(hw.ctx, self.wake.record);
                hw.program_rtc_alarm(hw.ctx, self.wake.nextAlarmAfter(self.last_rtc));
                mb.writeAck(cmd.cmd_id, .ok);
            },
            .sync_rtc => {
                const dt = rtc_schedule.RtcDatetime{
                    .year = cmd.rtc_year,
                    .month = cmd.rtc_month,
                    .day = cmd.rtc_day,
                    .weekday = cmd.rtc_weekday,
                    .hour = cmd.rtc_hour,
                    .minute = cmd.rtc_minute,
                    .second = cmd.rtc_second,
                };
                if (!dt.isValid()) {
                    mb.writeAck(cmd.cmd_id, .rejected_range);
                    return;
                }
                hw.write_rtc(hw.ctx, dt);
                self.last_rtc = dt;
                hw.program_rtc_alarm(hw.ctx, self.wake.nextAlarmAfter(dt));
                mb.writeAck(cmd.cmd_id, .ok);
            },
            .clear_faults => {
                if (self.faults.hasHardLatchFault()) {
                    // Dry-fire, heater runaway, and over-temp require power cycle.
                    mb.writeAck(cmd.cmd_id, .rejected_interlock);
                    return;
                }
                const keep_ui = self.faults.m85_ui_timeout;
                const keep_sw = self.faults.power_on_brew_latched;
                self.faults = .{};
                self.faults.m85_ui_timeout = keep_ui;
                self.faults.power_on_brew_latched = keep_sw;
                if (self.mode == .fault) self.mode = .standby;
                mb.writeAck(cmd.cmd_id, .ok);
            },
            .start_backflush => {
                if (self.faults.blocksBrew() or self.mode == .standby or self.mode == .brewing) {
                    mb.writeAck(cmd.cmd_id, .rejected_interlock);
                    return;
                }
                self.mode = .backflush;
                self.backflush_start_ms = now_ms;
                self.shot_stop_requested = false;
                mb.writeAck(cmd.cmd_id, .ok);
            },
            .stop_shot => {
                self.shot_stop_requested = true;
                if (self.mode == .brewing or self.mode == .backflush) {
                    self.mode = .ready;
                }
                mb.writeAck(cmd.cmd_id, .ok);
            },
        }
    }

    pub fn publishTelemetry(self: *const EspressoM33Controller, now_ms: u32, mb: *ipc.SharedMailbox) void {
        mb.writeTelemetry(.{
            .uptime_ms = now_ms,
            .temp_c_x100 = @intFromFloat(@round(self.last_temp_c * 100.0)),
            .target_temp_c_x100 = @intFromFloat(@round(self.last_target_temp_c * 100.0)),
            .pressure_bar_x1000 = @intFromFloat(@round(@max(self.last_pressure_bar, 0.0) * 1000.0)),
            .target_pressure_bar_x1000 = @intFromFloat(@round(@max(self.last_target_pressure_bar, 0.0) * 1000.0)),
            .flow_ml_s_x100 = 0,
            .heater_duty_permille = self.last_heater_duty,
            .pump_duty_permille = self.last_pump_duty,
            .shot_elapsed_ms = self.shot_elapsed_ms,
            .fault_flags = self.faults.toU32(),
            .bldc_rpm = self.ac.bldc.rpm,
            .ac_freq_hz_x10 = self.ac.freq_hz_x10,
            .auto_sleep_remaining_s = self.wake.autoSleepRemainingSec(now_ms),
            .rtc_year = self.last_rtc.year,
            .mode = @backingInt(self.mode),
            .active_profile_id = if (self.m85_hb.fallback_active) 0 else @backingInt(self.active_profile),
            .relay_closed = if (self.ac.outputs.safety_relay_closed) 1 else 0,
            .solenoid_open = if (self.ac.outputs.solenoid_open) 1 else 0,
            .switches_raw = self.last_switches.rawBits(),
            .switches_armed = self.last_switches.armedBits(),
            .ui_fallback_active = if (self.m85_hb.fallback_active) 1 else 0,
            .pump_mode = @backingInt(self.cfg.ac_cfg.pump_mode),
            .rtc_month = self.last_rtc.month,
            .rtc_day = self.last_rtc.day,
            .rtc_weekday = self.last_rtc.weekday,
            .rtc_hour = self.last_rtc.hour,
            .rtc_minute = self.last_rtc.minute,
            .rtc_second = self.last_rtc.second,
        });
    }
};

test {
    _ = ac_zero_cross;
    _ = sensors;
    _ = switches;
    _ = pid;
    _ = safety;
    _ = rtc_schedule;
    _ = ipc;
    _ = ra8d2_hw;
}

const FakeRig = struct {
    temp_c: f32 = 93.0,
    rtd_open: bool = false,
    rtd_short: bool = false,
    pressure_adc: u16 = 2253, // 9.0 bar
    sw: switches.RawSwitchLevels = .{ .power = true, .brew = false, .steam = false },
    rtc_now: rtc_schedule.RtcDatetime = .{ .year = 2026, .month = 12, .day = 29, .weekday = 2, .hour = 6, .minute = 14, .second = 0 },
    last_out: ac_zero_cross.ActuatorOutputs = .{},
    iwdt_feeds: u32 = 0,
    tps_strobes: u32 = 0,
    poeg_shutoff: bool = false,
    mram_saves: u32 = 0,
    last_alarm: ?rtc_schedule.NextAlarm = null,

    fn ops(self: *FakeRig) ra8d2_hw.HardwareOps {
        return .{
            .ctx = self,
            .read_max31865 = &readMax,
            .read_pressure_adc = &readPress,
            .read_switches = &readSw,
            .apply_actuators = &applyAct,
            .refresh_iwdt = &refreshIwdt,
            .strobe_tps3823_wdi = &strobeTps,
            .set_poeg_shutoff = &setPoeg,
            .read_rtc = &readRtc,
            .write_rtc = &writeRtc,
            .program_rtc_alarm = &progAlarm,
            .save_mram_schedule = &saveMram,
        };
    }

    fn readMax(ctx: *anyopaque) ra8d2_hw.Max31865Raw {
        const self: *FakeRig = @ptrCast(@alignCast(ctx));
        if (self.rtd_open) return .{ .rtd_msb = 0xFF, .rtd_lsb = 0xFE, .fault_reg = sensors.Max31865FaultBits.rtd_high_thresh };
        if (self.rtd_short) return .{ .rtd_msb = 0x00, .rtd_lsb = 0x00, .fault_reg = 0x00 };
        const r = sensors.celsiusToRtdOhm(self.temp_c, 1000.0);
        const adc15: u16 = @intFromFloat(@round((r / 4300.0) * 32768.0));
        const word: u16 = adc15 << 1;
        return .{ .rtd_msb = @intCast(word >> 8), .rtd_lsb = @intCast(word & 0xFF), .fault_reg = 0 };
    }
    fn readPress(ctx: *anyopaque) u16 {
        const self: *FakeRig = @ptrCast(@alignCast(ctx));
        return self.pressure_adc;
    }
    fn readSw(ctx: *anyopaque) switches.RawSwitchLevels {
        const self: *FakeRig = @ptrCast(@alignCast(ctx));
        return self.sw;
    }
    fn applyAct(ctx: *anyopaque, out: ac_zero_cross.ActuatorOutputs) void {
        const self: *FakeRig = @ptrCast(@alignCast(ctx));
        self.last_out = out;
    }
    fn refreshIwdt(ctx: *anyopaque) void {
        const self: *FakeRig = @ptrCast(@alignCast(ctx));
        self.iwdt_feeds += 1;
    }
    fn strobeTps(ctx: *anyopaque) void {
        const self: *FakeRig = @ptrCast(@alignCast(ctx));
        self.tps_strobes += 1;
    }
    fn setPoeg(ctx: *anyopaque, shutoff: bool) void {
        const self: *FakeRig = @ptrCast(@alignCast(ctx));
        self.poeg_shutoff = shutoff;
    }
    fn readRtc(ctx: *anyopaque) rtc_schedule.RtcDatetime {
        const self: *FakeRig = @ptrCast(@alignCast(ctx));
        return self.rtc_now;
    }
    fn writeRtc(ctx: *anyopaque, dt: rtc_schedule.RtcDatetime) void {
        const self: *FakeRig = @ptrCast(@alignCast(ctx));
        self.rtc_now = dt;
    }
    fn progAlarm(ctx: *anyopaque, alarm: ?rtc_schedule.NextAlarm) void {
        const self: *FakeRig = @ptrCast(@alignCast(ctx));
        self.last_alarm = alarm;
    }
    fn saveMram(ctx: *anyopaque, _: rtc_schedule.MramScheduleRecord) void {
        const self: *FakeRig = @ptrCast(@alignCast(ctx));
        self.mram_saves += 1;
    }
};

fn pumpZeroCross(ctrl: *EspressoM33Controller, rig: *FakeRig, start_us: u32, now_ms: u32, edges: u32) u32 {
    var t = start_us;
    var i: u32 = 0;
    while (i < edges) : (i += 1) {
        _ = ctrl.onZeroCrossIsr(t, now_ms, rig.ops());
        t += 8333;
    }
    return t;
}

/// Deterministic real-time clock helper advancing both 120 Hz zero-cross ISR
/// edges (every 8333 us) and 100 Hz control ticks (every 10 ms) continuously.
const SimClock = struct {
    now_ms: u32 = 0,
    now_us: u32 = 0,
    next_zc_us: u32 = 0,

    fn stepMs(
        self: *SimClock,
        ctrl: *EspressoM33Controller,
        rig: *FakeRig,
        mb: *ipc.SharedMailbox,
        duration_ms: u32,
        feed_zc: bool,
    ) void {
        const ticks = duration_ms / 10;
        var i: u32 = 0;
        while (i < ticks) : (i += 1) {
            self.now_ms += 10;
            self.now_us += 10_000;
            if (feed_zc) {
                while (self.next_zc_us <= self.now_us) {
                    _ = ctrl.onZeroCrossIsr(self.next_zc_us, self.now_ms, rig.ops());
                    self.next_zc_us += 8333;
                }
            }
            _ = ctrl.stepControlTick(self.now_ms, self.now_us, rig.ops(), mb);
        }
    }
};

test "E2E: PT1000 open mid-shot forces safe state, trips POEG, withholds TPS3823" {
    var rig = FakeRig{};
    var mb = ipc.SharedMailbox{};
    var ctrl = EspressoM33Controller.init(.{ .switch_debounce_ticks = 1 }, .{}, 0, 1);
    defer ctrl.deinit();
    ctrl.start(rig.ops(), &mb);

    var clk = SimClock{};
    clk.stepMs(&ctrl, &rig, &mb, 40, true);
    try std.testing.expectEqual(ipc.MachineMode.ready, ctrl.mode);

    // Flip Brew ON -> active shot with relay closed and solenoid open.
    rig.sw.brew = true;
    clk.stepMs(&ctrl, &rig, &mb, 20, true);
    try std.testing.expectEqual(ipc.MachineMode.brewing, ctrl.mode);
    try std.testing.expect(rig.last_out.safety_relay_closed);
    try std.testing.expect(rig.last_out.solenoid_open);

    // Inject open PT1000 mid-shot!
    rig.rtd_open = true;
    const prev_tps = rig.tps_strobes;
    clk.stepMs(&ctrl, &rig, &mb, 10, true);

    try std.testing.expectEqual(ipc.MachineMode.fault, ctrl.mode);
    try std.testing.expect(ctrl.faults.rtd_open);
    try std.testing.expect(!rig.last_out.safety_relay_closed);
    try std.testing.expect(!rig.last_out.boiler_ssr_on);
    try std.testing.expect(!rig.last_out.ulka_triac_on);
    try std.testing.expect(!rig.last_out.solenoid_open);
    try std.testing.expect(rig.poeg_shutoff);
    try std.testing.expectEqual(prev_tps, rig.tps_strobes);
}

test "E2E: PT1000 short mid-shot forces safe state immediately" {
    var rig = FakeRig{};
    var mb = ipc.SharedMailbox{};
    var ctrl = EspressoM33Controller.init(.{ .switch_debounce_ticks = 1, .use_wdt_supervisor = false }, .{}, 0, 1);
    defer ctrl.deinit();
    ctrl.start(rig.ops(), &mb);

    var clk = SimClock{};
    clk.stepMs(&ctrl, &rig, &mb, 40, true);
    rig.sw.brew = true;
    clk.stepMs(&ctrl, &rig, &mb, 20, true);
    try std.testing.expectEqual(ipc.MachineMode.brewing, ctrl.mode);

    rig.rtd_short = true;
    clk.stepMs(&ctrl, &rig, &mb, 10, true);
    try std.testing.expectEqual(ipc.MachineMode.fault, ctrl.mode);
    try std.testing.expect(ctrl.faults.rtd_short);
    try std.testing.expect(!rig.last_out.safety_relay_closed);
    try std.testing.expect(!rig.last_out.solenoid_open);
}

test "E2E: 6:15 AM scheduled RTC wake with latched Brew switch rejects brew (IEC 60335-1)" {
    var rec = rtc_schedule.MramScheduleRecord{};
    rec.days[2] = .{ .enabled = 1, .hour = 6, .minute = 15 };
    rec.seal();

    var rig = FakeRig{
        .sw = .{ .power = false, .brew = true, .steam = false },
        .rtc_now = .{ .year = 2026, .month = 12, .day = 29, .weekday = 2, .hour = 6, .minute = 14, .second = 59 },
    };
    var mb = ipc.SharedMailbox{};
    var ctrl = EspressoM33Controller.init(.{ .switch_debounce_ticks = 1 }, rec, 0, 1);
    defer ctrl.deinit();
    ctrl.start(rig.ops(), &mb);

    var clk = SimClock{};
    // Standby before 6:15 AM: 16 A safety relay is OPEN.
    clk.stepMs(&ctrl, &rig, &mb, 20, true);
    try std.testing.expectEqual(ipc.MachineMode.standby, ctrl.mode);
    try std.testing.expect(!rig.last_out.safety_relay_closed);

    // Clock hits 6:15:00 AM -> wakes to Ready/Preheat, Brew switch left ON is REJECTED!
    rig.rtc_now.minute = 15;
    rig.rtc_now.second = 0;
    clk.stepMs(&ctrl, &rig, &mb, 40, true);
    try std.testing.expect(ctrl.faults.power_on_brew_latched);
    try std.testing.expect(ctrl.mode != .brewing);
    try std.testing.expect(!rig.last_out.solenoid_open);
    try std.testing.expectEqual(@as(u16, 0), ctrl.last_pump_duty);

    // Turning Brew OFF clears latch and arms switch; subsequent OFF->ON starts shot.
    rig.sw.brew = false;
    clk.stepMs(&ctrl, &rig, &mb, 20, true);
    try std.testing.expect(!ctrl.faults.power_on_brew_latched);
    rig.sw.brew = true;
    clk.stepMs(&ctrl, &rig, &mb, 20, true);
    try std.testing.expectEqual(ipc.MachineMode.brewing, ctrl.mode);
}

test "E2E: M85 UI crash activates House Default 93 C / 9 bar physical-switch fallback shot" {
    var rig = FakeRig{ .temp_c = 93.0, .pressure_adc = 1600 }; // ~4.6 bar -> pump drives toward 9 bar
    var mb = ipc.SharedMailbox{};
    var ctrl = EspressoM33Controller.init(.{
        .switch_debounce_ticks = 1,
        .safety_cfg = .{ .m85_heartbeat_timeout_ms = 500 },
        .use_wdt_supervisor = false,
    }, .{}, 0, 1);
    defer ctrl.deinit();
    ctrl.start(rig.ops(), &mb);

    var clk = SimClock{};
    // M85 selects Turbo profile (91.5 C / 6 bar) while alive.
    mb.writeCommand(.{
        .cmd_id = 1,
        .m85_heartbeat_ms = 100,
        .cmd_type = @backingInt(ipc.CommandType.select_profile),
        .profile_id = @backingInt(pid.ProfileId.turbo),
    });
    clk.stepMs(&ctrl, &rig, &mb, 100, true);
    try std.testing.expect(!ctrl.m85_hb.fallback_active);
    try std.testing.expectApproxEqAbs(@as(f32, 91.5), ctrl.last_target_temp_c, 0.05);

    // M85 hangs (heartbeat frozen at 100 ms past 500 ms timeout) -> House Default 93 C / 9 bar!
    clk.stepMs(&ctrl, &rig, &mb, 600, true);
    rig.sw.brew = true;
    clk.stepMs(&ctrl, &rig, &mb, 20, true);
    try std.testing.expect(ctrl.m85_hb.fallback_active);
    try std.testing.expect(ctrl.faults.m85_ui_timeout);
    try std.testing.expect(!ctrl.faults.hasCriticalFault());
    try std.testing.expectEqual(ipc.MachineMode.brewing, ctrl.mode);
    try std.testing.expectApproxEqAbs(@as(f32, 93.0), ctrl.last_target_temp_c, 0.05);
    try std.testing.expectApproxEqAbs(@as(f32, 9.0), ctrl.last_target_pressure_bar, 0.05);
    try std.testing.expect(rig.last_out.safety_relay_closed);
    try std.testing.expect(rig.last_out.solenoid_open);
    try std.testing.expect(ctrl.last_pump_duty > 0);
}

test "E2E: 60 s hard shot timeout stops pump and closes 3-way solenoid" {
    var rig = FakeRig{ .temp_c = 93.0, .pressure_adc = 2253 };
    var mb = ipc.SharedMailbox{};
    var ctrl = EspressoM33Controller.init(.{
        .switch_debounce_ticks = 1,
        .use_wdt_supervisor = false,
    }, .{}, 0, 1);
    defer ctrl.deinit();
    ctrl.start(rig.ops(), &mb);

    var clk = SimClock{};
    clk.stepMs(&ctrl, &rig, &mb, 40, true);
    rig.sw.brew = true;
    clk.stepMs(&ctrl, &rig, &mb, 20, true);
    try std.testing.expectEqual(ipc.MachineMode.brewing, ctrl.mode);

    // Run continuous 60 s shot with live 120 Hz zero-cross -> hard 60 s timeout!
    clk.stepMs(&ctrl, &rig, &mb, 60_000, true);
    try std.testing.expect(ctrl.faults.shot_timeout);
    try std.testing.expectEqual(ipc.MachineMode.ready, ctrl.mode);
    try std.testing.expect(!rig.last_out.solenoid_open);
    try std.testing.expectEqual(@as(u16, 0), ctrl.last_pump_duty);
}

test "E2E: Dry-fire dT/dt during unattended 6:15 AM wake trips hard fault latch" {
    var rec = rtc_schedule.MramScheduleRecord{};
    rec.days[2] = .{ .enabled = 1, .hour = 6, .minute = 15 };
    rec.seal();

    var rig = FakeRig{
        .temp_c = 25.0,
        .sw = .{ .power = false, .brew = false, .steam = false },
        .rtc_now = .{ .year = 2026, .month = 12, .day = 29, .weekday = 2, .hour = 6, .minute = 15, .second = 0 },
    };
    var mb = ipc.SharedMailbox{};
    var ctrl = EspressoM33Controller.init(.{
        .switch_debounce_ticks = 1,
        .use_wdt_supervisor = false,
    }, rec, 0, 1);
    defer ctrl.deinit();
    ctrl.start(rig.ops(), &mb);

    var clk = SimClock{};
    // Wakes to Preheat at 100% heater duty.
    clk.stepMs(&ctrl, &rig, &mb, 50, true);
    try std.testing.expectEqual(ipc.MachineMode.preheat, ctrl.mode);
    try std.testing.expectEqual(@as(u16, 1000), ctrl.last_heater_duty);

    // Simulate dry empty boiler rising +6.0 C/s across 2.2 s -> dry-fire hard fault latch!
    var step: u32 = 0;
    while (step < 22) : (step += 1) {
        rig.temp_c += 0.6; // +6.0 C/s over 100 ms steps
        clk.stepMs(&ctrl, &rig, &mb, 100, true);
    }
    try std.testing.expect(ctrl.faults.dry_fire_dt_dt);
    try std.testing.expectEqual(ipc.MachineMode.fault, ctrl.mode);
    try std.testing.expect(!rig.last_out.safety_relay_closed);
    try std.testing.expect(rig.poeg_shutoff);

    // Remote M85 clear_faults MUST reject hard-latched dry-fire fault.
    mb.writeCommand(.{
        .cmd_id = 9,
        .m85_heartbeat_ms = clk.now_ms,
        .cmd_type = @backingInt(ipc.CommandType.clear_faults),
    });
    clk.stepMs(&ctrl, &rig, &mb, 20, true);
    try std.testing.expectEqual(@as(u8, @backingInt(ipc.AckStatus.rejected_interlock)), mb.ack.last_status);
    try std.testing.expectEqual(ipc.MachineMode.fault, ctrl.mode);
}

test "E2E: Stuck-ON TRIAC thermal runaway while heater commanded OFF latches hard fault" {
    var rig = FakeRig{ .temp_c = 95.0 }; // Above 93 C target -> PID commands 0% heater duty
    var mb = ipc.SharedMailbox{};
    var ctrl = EspressoM33Controller.init(.{
        .switch_debounce_ticks = 1,
        .use_wdt_supervisor = false,
    }, .{}, 0, 1);
    defer ctrl.deinit();
    ctrl.start(rig.ops(), &mb);

    var clk = SimClock{};
    clk.stepMs(&ctrl, &rig, &mb, 50, true);
    try std.testing.expectEqual(@as(u16, 0), ctrl.last_heater_duty);

    // Stuck-ON SSR keeps heating boiler +1.0 C/s for 3.2 s while commanded duty == 0.
    var step: u32 = 0;
    while (step < 32) : (step += 1) {
        rig.temp_c += 0.1;
        clk.stepMs(&ctrl, &rig, &mb, 100, true);
    }
    try std.testing.expect(ctrl.faults.heater_runaway);
    try std.testing.expectEqual(ipc.MachineMode.fault, ctrl.mode);
    try std.testing.expect(!rig.last_out.safety_relay_closed);
}

test "E2E: Missing 60 Hz zero-cross and 45 min auto-sleep both open 16 A safety relay" {
    var rig = FakeRig{ .temp_c = 93.0 };
    var mb = ipc.SharedMailbox{};
    var ctrl = EspressoM33Controller.init(.{
        .switch_debounce_ticks = 1,
        .use_wdt_supervisor = false,
    }, .{}, 0, 1);
    defer ctrl.deinit();
    ctrl.start(rig.ops(), &mb);

    var clk = SimClock{};
    clk.stepMs(&ctrl, &rig, &mb, 40, true);
    try std.testing.expect(rig.last_out.safety_relay_closed);

    // Lose AC zero-cross for 50 ms (>35 ms timeout) -> zero_cross_missing opens relay!
    clk.stepMs(&ctrl, &rig, &mb, 50, false);
    try std.testing.expect(ctrl.faults.zero_cross_missing);
    try std.testing.expectEqual(ipc.MachineMode.fault, ctrl.mode);
    try std.testing.expect(!rig.last_out.safety_relay_closed);

    // Fresh controller tests 45 min auto-sleep opening the 16 A safety relay cleanly.
    var ctrl2 = EspressoM33Controller.init(.{
        .switch_debounce_ticks = 1,
        .use_wdt_supervisor = false,
    }, .{}, 0, 1);
    defer ctrl2.deinit();
    ctrl2.start(rig.ops(), &mb);
    _ = pumpZeroCross(&ctrl2, &rig, 0, 10, 4);
    _ = ctrl2.stepControlTick(10, 30_000, rig.ops(), &mb);
    try std.testing.expect(rig.last_out.safety_relay_closed);

    // Advance inactivity timestamp to 45 min -> Standby with 16 A relay OPEN.
    const t_sleep_ms: u32 = 45 * 60_000 + 20;
    const t_sleep_us: u32 = 33_332; // exact +8333 us after 24999 us last edge
    _ = ctrl2.onZeroCrossIsr(t_sleep_us, t_sleep_ms, rig.ops());
    _ = ctrl2.stepControlTick(t_sleep_ms, t_sleep_us + 2_000, rig.ops(), &mb);
    try std.testing.expectEqual(ipc.MachineMode.standby, ctrl2.mode);
    try std.testing.expect(!rig.last_out.safety_relay_closed);
}

test "E2E: M33 watchdog task hang stops feeding IWDT and TPS3823 and trips POEG" {
    var rig = FakeRig{ .temp_c = 93.0 };
    var mb = ipc.SharedMailbox{};
    var ctrl = EspressoM33Controller.init(.{
        .switch_debounce_ticks = 1,
        .wdt_zc_deadline_ms = 40,
        .wdt_ctrl_deadline_ms = 100,
        .wdt_sensor_deadline_ms = 100,
    }, .{}, 0, 1);
    defer ctrl.deinit();
    ctrl.start(rig.ops(), &mb);

    var clk = SimClock{};
    clk.stepMs(&ctrl, &rig, &mb, 30, true);
    try std.testing.expect(rig.iwdt_feeds > 0);
    try std.testing.expect(rig.tps_strobes > 0);

    // Stop zero-cross ISR checkins for 60 ms -> zc_isr deadline (40 ms) expires!
    const iwdt_before = rig.iwdt_feeds;
    const tps_before = rig.tps_strobes;
    clk.stepMs(&ctrl, &rig, &mb, 60, false);
    try std.testing.expect(ctrl.faults.wdt_missed);
    try std.testing.expect(rig.poeg_shutoff);
    try std.testing.expect(!rig.last_out.safety_relay_closed);
    // Once overdue, TPS3823 WDI stops strobing and IWDT stops feeding.
    try std.testing.expect(rig.tps_strobes < tps_before + 6);
    try std.testing.expect(rig.iwdt_feeds < iwdt_before + 6);
}

test "E2E: DreamSteam 148 C mode and auto-backflush cycle via IPC" {
    var rig = FakeRig{ .temp_c = 93.0 };
    var mb = ipc.SharedMailbox{};
    var ctrl = EspressoM33Controller.init(.{
        .switch_debounce_ticks = 1,
        .use_wdt_supervisor = false,
        .backflush_cycles = 2,
        .backflush_on_ms = 100,
        .backflush_off_ms = 50,
    }, .{}, 0, 1);
    defer ctrl.deinit();
    ctrl.start(rig.ops(), &mb);

    var clk = SimClock{};
    clk.stepMs(&ctrl, &rig, &mb, 40, true);

    // Physical Steam switch enters steaming mode targeting 148 C with solenoid CLOSED.
    rig.sw.steam = true;
    clk.stepMs(&ctrl, &rig, &mb, 20, true);
    try std.testing.expectEqual(ipc.MachineMode.steaming, ctrl.mode);
    try std.testing.expectApproxEqAbs(@as(f32, 148.0), ctrl.last_target_temp_c, 0.05);
    try std.testing.expect(!rig.last_out.solenoid_open);
    try std.testing.expectEqual(@as(u16, 1000), ctrl.last_heater_duty);

    // Exit steam and trigger 1-click Auto-Backflush over IPC.
    rig.sw.steam = false;
    clk.stepMs(&ctrl, &rig, &mb, 20, true);
    mb.writeCommand(.{
        .cmd_id = 1,
        .m85_heartbeat_ms = clk.now_ms,
        .cmd_type = @backingInt(ipc.CommandType.start_backflush),
    });
    clk.stepMs(&ctrl, &rig, &mb, 20, true);
    try std.testing.expectEqual(ipc.MachineMode.backflush, ctrl.mode);
    try std.testing.expect(rig.last_out.solenoid_open);
    try std.testing.expectEqual(@as(u16, 1000), ctrl.last_pump_duty);

    // Advance into vent phase (110 ms into 100/50 cycle) -> solenoid vents, pump OFF.
    clk.stepMs(&ctrl, &rig, &mb, 100, true);
    try std.testing.expect(!rig.last_out.solenoid_open);
    try std.testing.expectEqual(@as(u16, 0), ctrl.last_pump_duty);

    // Complete remaining cycles -> returns cleanly to ready.
    clk.stepMs(&ctrl, &rig, &mb, 250, true);
    try std.testing.expectEqual(ipc.MachineMode.ready, ctrl.mode);
}

test "E2E: IPC commands validate targets, update MRAM schedule, sync RTC, and reject invalid input" {
    var rig = FakeRig{ .temp_c = 93.0 };
    var mb = ipc.SharedMailbox{};
    var ctrl = EspressoM33Controller.init(.{
        .switch_debounce_ticks = 1,
        .use_wdt_supervisor = false,
    }, .{}, 0, 1);
    defer ctrl.deinit();
    ctrl.start(rig.ops(), &mb);

    var clk = SimClock{};
    clk.stepMs(&ctrl, &rig, &mb, 30, true);

    // Out-of-range brew target (120 C) rejected cleanly.
    mb.writeCommand(.{
        .cmd_id = 1,
        .m85_heartbeat_ms = clk.now_ms,
        .cmd_type = @backingInt(ipc.CommandType.set_targets),
        .target_brew_temp_c_x100 = 12000,
    });
    clk.stepMs(&ctrl, &rig, &mb, 20, true);
    try std.testing.expectEqual(@as(u8, @backingInt(ipc.AckStatus.rejected_range)), mb.ack.last_status);

    // Valid target update accepted.
    mb.writeCommand(.{
        .cmd_id = 2,
        .m85_heartbeat_ms = clk.now_ms,
        .cmd_type = @backingInt(ipc.CommandType.set_targets),
        .target_brew_temp_c_x100 = 9450,
        .target_steam_temp_c_x100 = 15000,
        .target_pressure_bar_x1000 = 8500,
    });
    clk.stepMs(&ctrl, &rig, &mb, 20, true);
    try std.testing.expectEqual(@as(u8, @backingInt(ipc.AckStatus.ok)), mb.ack.last_status);
    try std.testing.expectApproxEqAbs(@as(f32, 94.5), ctrl.last_target_temp_c, 0.05);

    // Update 7-day wake schedule -> persists to MRAM and programs RTC alarm.
    var days: [7]rtc_schedule.DayWakeEntry = @splat(.{});
    days[3] = .{ .enabled = 1, .hour = 6, .minute = 30 };
    mb.writeCommand(.{
        .cmd_id = 3,
        .m85_heartbeat_ms = clk.now_ms,
        .cmd_type = @backingInt(ipc.CommandType.update_schedule),
        .auto_sleep_min = 55,
        .schedule_days = days,
    });
    clk.stepMs(&ctrl, &rig, &mb, 20, true);
    try std.testing.expectEqual(@as(u8, @backingInt(ipc.AckStatus.ok)), mb.ack.last_status);
    try std.testing.expectEqual(@as(u32, 1), rig.mram_saves);
    try std.testing.expectEqual(@as(u8, 3), rig.last_alarm.?.weekday);

    // Sync RTC over IPC from NTP/M85.
    mb.writeCommand(.{
        .cmd_id = 4,
        .m85_heartbeat_ms = clk.now_ms,
        .cmd_type = @backingInt(ipc.CommandType.sync_rtc),
        .rtc_year = 2026,
        .rtc_month = 12,
        .rtc_day = 30,
        .rtc_weekday = 3,
        .rtc_hour = 6,
        .rtc_minute = 0,
        .rtc_second = 0,
    });
    clk.stepMs(&ctrl, &rig, &mb, 20, true);
    try std.testing.expectEqual(@as(u8, @backingInt(ipc.AckStatus.ok)), mb.ack.last_status);
    try std.testing.expectEqual(@as(u8, 30), rig.rtc_now.day);

    // Unknown command returns unknown_cmd status without faulting M33.
    mb.writeCommand(.{
        .cmd_id = 5,
        .m85_heartbeat_ms = clk.now_ms,
        .cmd_type = 250,
    });
    clk.stepMs(&ctrl, &rig, &mb, 20, true);
    try std.testing.expectEqual(@as(u8, @backingInt(ipc.AckStatus.unknown_cmd)), mb.ack.last_status);
    try std.testing.expect(!ctrl.faults.hasCriticalFault());
}

test "E2E: BLDC pump mode detects tachometer stall mid-shot and halts brew" {
    var rig = FakeRig{ .temp_c = 93.0, .pressure_adc = 1400 };
    var mb = ipc.SharedMailbox{};
    var ctrl = EspressoM33Controller.init(.{
        .switch_debounce_ticks = 1,
        .use_wdt_supervisor = false,
        .ac_cfg = .{
            .pump_mode = .bldc_pwm,
            .bldc_tach_ppr = 2,
            .bldc_stall_duty_min = 150,
            .bldc_stall_timeout_us = 100_000,
        },
    }, .{}, 0, 1);
    defer ctrl.deinit();
    ctrl.start(rig.ops(), &mb);

    var clk = SimClock{};
    clk.stepMs(&ctrl, &rig, &mb, 40, true);
    rig.sw.brew = true;
    clk.stepMs(&ctrl, &rig, &mb, 20, true);
    try std.testing.expectEqual(ipc.MachineMode.brewing, ctrl.mode);
    try std.testing.expect(rig.last_out.bldc_pwm_permille >= 150);

    // With zero tach pulses for >100 ms, bldc_stall latches and stops brewing.
    clk.stepMs(&ctrl, &rig, &mb, 150, true);
    try std.testing.expect(ctrl.faults.bldc_stall);
    try std.testing.expect(ctrl.mode != .brewing);
    try std.testing.expectEqual(@as(u16, 0), ctrl.last_pump_duty);
}
