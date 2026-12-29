//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Complete 3-screen RA8D2 M85 1024x600 espresso dashboard state machine,
//! non-overlapping 6:30 AM touch/rotary layout, M33 IPC command emitter,
//! and framebuffer renderer (RA8FW-2085).

const std = @import("std");
const fb = @import("framebuffer.zig");
const gfx = @import("gfx2d.zig");
const ipc = @import("ipc.zig");
const profiles = @import("profiles.zig");
const input = @import("input.zig");
const chart = @import("chart.zig");

pub const Screen = enum(u8) {
    home = 0,
    live_shot = 1,
    settings = 2,
};

pub const ControlId = enum(u8) {
    nav_home = 0,
    nav_live = 1,
    nav_settings = 2,
    // Home screen controls
    profile_0 = 3,
    profile_1 = 4,
    profile_2 = 5,
    profile_3 = 6,
    toggle_power = 7,
    auto_backflush = 8,
    ble_tare = 9,
    // Live shot screen controls
    manual_stop = 10,
    live_tare = 11,
    // Schedule & Settings controls
    sched_day_prev = 12,
    sched_day_next = 13,
    sched_enable = 14,
    sched_hour_minus = 15,
    sched_hour_plus = 16,
    sched_min_minus = 17,
    sched_min_plus = 18,
    sched_save = 19,
    steam_minus = 20,
    steam_plus = 21,
    ble_pair_toggle = 22,
    ota_action = 23,
    fault_clear = 24,
};

pub const HitTarget = struct {
    id: ControlId,
    rect: fb.Rect,
};

/// Single source of truth for 1024x600 screen geometry (all touch targets >= 52px tall).
pub const layout = struct {
    pub const top_bar: fb.Rect = .{ .x = 0, .y = 0, .w = 1024, .h = 64 };
    pub const fault_banner: fb.Rect = .{ .x = 16, .y = 8, .w = 820, .h = 48 };
    pub const fault_clear_btn: fb.Rect = .{ .x = 852, .y = 8, .w = 156, .h = 48 };

    // Bottom navigation tabs (present on all screens, y=532..592)
    pub const nav_home: fb.Rect = .{ .x = 16, .y = 532, .w = 320, .h = 56 };
    pub const nav_live: fb.Rect = .{ .x = 352, .y = 532, .w = 320, .h = 56 };
    pub const nav_settings: fb.Rect = .{ .x = 688, .y = 532, .w = 320, .h = 56 };

    // Screen 0: Home / Ready (y=76..520)
    pub const home_temp_card: fb.Rect = .{ .x = 16, .y = 76, .w = 456, .h = 250 };
    pub const home_power_btn: fb.Rect = .{ .x = 16, .y = 342, .w = 220, .h = 84 };
    pub const home_backflush_btn: fb.Rect = .{ .x = 252, .y = 342, .w = 220, .h = 84 };
    pub const home_ble_card: fb.Rect = .{ .x = 16, .y = 440, .w = 310, .h = 76 };
    pub const home_ble_tare_btn: fb.Rect = .{ .x = 340, .y = 440, .w = 132, .h = 76 };

    pub const home_profile_cards = [4]fb.Rect{
        .{ .x = 492, .y = 76, .w = 516, .h = 100 },
        .{ .x = 492, .y = 188, .w = 516, .h = 100 },
        .{ .x = 492, .y = 300, .w = 516, .h = 100 },
        .{ .x = 492, .y = 412, .w = 516, .h = 104 },
    };

    // Screen 1: Live Shot View (y=76..520)
    pub const live_chart: fb.Rect = .{ .x = 16, .y = 76, .w = 720, .h = 440 };
    pub const live_timer_card: fb.Rect = .{ .x = 752, .y = 76, .w = 256, .h = 112 };
    pub const live_metrics_card: fb.Rect = .{ .x = 752, .y = 200, .w = 256, .h = 148 };
    pub const live_tare_btn: fb.Rect = .{ .x = 752, .y = 360, .w = 256, .h = 64 };
    pub const live_stop_btn: fb.Rect = .{ .x = 752, .y = 436, .w = 256, .h = 80 };

    // Screen 2: Schedule & Settings (y=76..520)
    pub const sched_card: fb.Rect = .{ .x = 16, .y = 76, .w = 560, .h = 440 };
    pub const sched_day_prev: fb.Rect = .{ .x = 32, .y = 136, .w = 76, .h = 56 };
    pub const sched_day_next: fb.Rect = .{ .x = 316, .y = 136, .w = 76, .h = 56 };
    pub const sched_enable: fb.Rect = .{ .x = 408, .y = 136, .w = 152, .h = 56 };
    pub const sched_hour_minus: fb.Rect = .{ .x = 32, .y = 228, .w = 96, .h = 64 };
    pub const sched_hour_plus: fb.Rect = .{ .x = 144, .y = 228, .w = 96, .h = 64 };
    pub const sched_min_minus: fb.Rect = .{ .x = 316, .y = 228, .w = 96, .h = 64 };
    pub const sched_min_plus: fb.Rect = .{ .x = 428, .y = 228, .w = 96, .h = 64 };
    pub const sched_save: fb.Rect = .{ .x = 32, .y = 424, .w = 528, .h = 72 };

    pub const steam_card: fb.Rect = .{ .x = 596, .y = 76, .w = 412, .h = 136 };
    pub const steam_minus: fb.Rect = .{ .x = 612, .y = 136, .w = 96, .h = 60 };
    pub const steam_plus: fb.Rect = .{ .x = 896, .y = 136, .w = 96, .h = 60 };

    pub const ble_settings_card: fb.Rect = .{ .x = 596, .y = 228, .w = 412, .h = 136 };
    pub const ble_pair_btn: fb.Rect = .{ .x = 612, .y = 288, .w = 380, .h = 60 };

    pub const ota_card: fb.Rect = .{ .x = 596, .y = 380, .w = 412, .h = 136 };
    pub const ota_btn: fb.Rect = .{ .x = 612, .y = 440, .w = 380, .h = 60 };

    pub const home_targets = [_]HitTarget{
        .{ .id = .profile_0, .rect = home_profile_cards[0] },
        .{ .id = .profile_1, .rect = home_profile_cards[1] },
        .{ .id = .profile_2, .rect = home_profile_cards[2] },
        .{ .id = .profile_3, .rect = home_profile_cards[3] },
        .{ .id = .toggle_power, .rect = home_power_btn },
        .{ .id = .auto_backflush, .rect = home_backflush_btn },
        .{ .id = .ble_tare, .rect = home_ble_tare_btn },
        .{ .id = .nav_home, .rect = nav_home },
        .{ .id = .nav_live, .rect = nav_live },
        .{ .id = .nav_settings, .rect = nav_settings },
    };

    pub const live_targets = [_]HitTarget{
        .{ .id = .manual_stop, .rect = live_stop_btn },
        .{ .id = .live_tare, .rect = live_tare_btn },
        .{ .id = .nav_home, .rect = nav_home },
        .{ .id = .nav_live, .rect = nav_live },
        .{ .id = .nav_settings, .rect = nav_settings },
    };

    pub const settings_targets = [_]HitTarget{
        .{ .id = .sched_day_prev, .rect = sched_day_prev },
        .{ .id = .sched_day_next, .rect = sched_day_next },
        .{ .id = .sched_enable, .rect = sched_enable },
        .{ .id = .sched_hour_minus, .rect = sched_hour_minus },
        .{ .id = .sched_hour_plus, .rect = sched_hour_plus },
        .{ .id = .sched_min_minus, .rect = sched_min_minus },
        .{ .id = .sched_min_plus, .rect = sched_min_plus },
        .{ .id = .sched_save, .rect = sched_save },
        .{ .id = .steam_minus, .rect = steam_minus },
        .{ .id = .steam_plus, .rect = steam_plus },
        .{ .id = .ble_pair_toggle, .rect = ble_pair_btn },
        .{ .id = .ota_action, .rect = ota_btn },
        .{ .id = .nav_home, .rect = nav_home },
        .{ .id = .nav_live, .rect = nav_live },
        .{ .id = .nav_settings, .rect = nav_settings },
    };
};

pub const UiAction = enum(u8) {
    none = 0,
    send_m33_command = 1,
    ble_tare = 2,
    ble_scan_toggle = 3,
    ota_check_or_reboot = 4,
};

pub const Dashboard = struct {
    screen: Screen = .home,
    focus_idx: usize = 0,
    selected_profile: profiles.ProfileId = .flat_9bar,
    profile_table: [profiles.profile_count]profiles.Profile = profiles.default_profiles,
    telemetry: ipc.Telemetry = .{},
    scale: ipc.BleScaleState = .{},
    ota: ipc.OtaUiStatus = .{},
    schedule: [7]ipc.ScheduleDay = defaultWeekSchedule(),
    edit_day: u8 = 1, // Monday
    steam_target_c_x100: i32 = 14800, // 148.0 C (145.0..150.0 C)
    auto_sleep_min: u8 = 45,
    backflush_active: bool = false,
    shot_chart: chart.SeriesRing = .{},
    next_cmd_id: u32 = 1,
    pending_cmd: ?ipc.Command = null,
    was_brewing: bool = false,
    needs_full_redraw: bool = true,

    pub fn init() Dashboard {
        return .{};
    }

    pub fn activeTargets(self: *const Dashboard) []const HitTarget {
        return switch (self.screen) {
            .home => &layout.home_targets,
            .live_shot => &layout.live_targets,
            .settings => &layout.settings_targets,
        };
    }

    /// Ingest 10-20 Hz telemetry snapshot from M33 shared-SRAM IPC.
    /// Auto-switches to Live Shot View when a brew starts and records curve samples.
    pub fn onTelemetry(self: *Dashboard, snap: ipc.Telemetry, scale_state: ipc.BleScaleState) void {
        self.telemetry = snap;
        self.scale = scale_state;
        const mode = ipc.MachineMode.fromRaw(snap.mode);
        self.backflush_active = mode == .backflush;

        if (mode == .brewing) {
            if (!self.was_brewing) {
                self.shot_chart.clear();
                self.screen = .live_shot;
                self.focus_idx = 0; // Focus Manual Stop immediately for 6:30 AM safety.
                self.needs_full_redraw = true;
            }
            self.was_brewing = true;
            self.shot_chart.push(.{
                .elapsed_ms = snap.shot_elapsed_ms,
                .pressure_bar_x100 = @intCast(@min(@as(u32, 1600), snap.pressure_bar_x1000 / 10)),
                .flow_ml_s_x100 = snap.flow_ml_s_x100,
                .weight_g_x10 = @intCast(@max(0, @min(1000, scale_state.weight_g_x10))),
                .temp_c_x10 = @intCast(@max(0, @min(1500, @divTrunc(snap.temp_c_x100, 10)))),
            });
        } else {
            self.was_brewing = false;
        }
    }

    /// Consume the next queued M85 -> M33 IPC command (if any) and flush to SharedBlock.
    pub fn flushPendingCommand(self: *Dashboard, block: *ipc.SharedBlock, now_ms: u32) bool {
        if (self.pending_cmd) |cmd| {
            var c = cmd;
            c.m85_heartbeat_ms = now_ms;
            ipc.writeCommandSeqlock(block, c);
            self.pending_cmd = null;
            return true;
        }
        return false;
    }

    /// Process a capacitive touch or side rotary encoder event.
    pub fn handleInput(self: *Dashboard, ev: input.InputEvent) UiAction {
        switch (ev) {
            .touch => |raw_t| {
                const t = raw_t.clamped();
                if (t.kind != .press) return .none;
                if (self.telemetry.fault_flags != 0 and layout.fault_clear_btn.contains(t.x, t.y)) {
                    return self.activateControl(.fault_clear);
                }
                const targets = self.activeTargets();
                for (targets, 0..) |ht, idx| {
                    if (ht.rect.contains(t.x, t.y)) {
                        self.focus_idx = idx;
                        return self.activateControl(ht.id);
                    }
                }
                return .none;
            },
            .rotary => |rot| switch (rot) {
                .rotate => |delta| {
                    const targets = self.activeTargets();
                    self.focus_idx = input.advanceFocus(self.focus_idx, delta, targets.len);
                    return .none;
                },
                .click => {
                    const targets = self.activeTargets();
                    if (targets.len == 0) return .none;
                    return self.activateControl(targets[self.focus_idx % targets.len].id);
                },
                .long_press => {
                    // Long-press on rotary knob immediately stops an active shot or toggles standby.
                    if (ipc.MachineMode.fromRaw(self.telemetry.mode) == .brewing) {
                        return self.activateControl(.manual_stop);
                    }
                    return self.activateControl(.toggle_power);
                },
            },
        }
    }

    pub fn activateControl(self: *Dashboard, cid: ControlId) UiAction {
        switch (cid) {
            .nav_home => {
                self.screen = .home;
                self.focus_idx = 0;
                self.needs_full_redraw = true;
                return .none;
            },
            .nav_live => {
                self.screen = .live_shot;
                self.focus_idx = 0;
                self.needs_full_redraw = true;
                return .none;
            },
            .nav_settings => {
                self.screen = .settings;
                self.focus_idx = 0;
                self.needs_full_redraw = true;
                return .none;
            },
            .profile_0, .profile_1, .profile_2, .profile_3 => {
                const idx: u8 = @backingInt(cid) - @backingInt(ControlId.profile_0);
                self.selected_profile = profiles.ProfileId.fromIndex(idx);
                const prof = self.profile_table[idx];
                self.queueCommand(.{
                    .cmd_type = @backingInt(ipc.CommandType.select_profile),
                    .profile_id = idx,
                    .target_brew_temp_c_x100 = prof.brew_temp_c_x100,
                    .target_pressure_bar_x1000 = prof.peak_pressure_mbar,
                    .target_steam_temp_c_x100 = self.steam_target_c_x100,
                    .auto_sleep_min = self.auto_sleep_min,
                });
                return .send_m33_command;
            },
            .toggle_power => {
                const cur = ipc.MachineMode.fromRaw(self.telemetry.mode);
                const next_mode: ipc.MachineMode = if (cur == .standby) .preheat else .standby;
                self.queueCommand(.{
                    .cmd_type = @backingInt(ipc.CommandType.set_mode),
                    .requested_mode = @backingInt(next_mode),
                    .target_steam_temp_c_x100 = self.steam_target_c_x100,
                    .auto_sleep_min = self.auto_sleep_min,
                });
                return .send_m33_command;
            },
            .auto_backflush => {
                self.backflush_active = true;
                self.queueCommand(.{
                    .cmd_type = @backingInt(ipc.CommandType.start_backflush),
                });
                return .send_m33_command;
            },
            .ble_tare, .live_tare => {
                self.scale.weight_g_x10 = 0;
                return .ble_tare;
            },
            .manual_stop => {
                self.queueCommand(.{
                    .cmd_type = @backingInt(ipc.CommandType.stop_shot),
                });
                return .send_m33_command;
            },
            .sched_day_prev => {
                self.edit_day = if (self.edit_day == 0) 6 else self.edit_day - 1;
                return .none;
            },
            .sched_day_next => {
                self.edit_day = (self.edit_day + 1) % 7;
                return .none;
            },
            .sched_enable => {
                self.schedule[self.edit_day].enabled ^= 1;
                return .none;
            },
            .sched_hour_minus => {
                const h = self.schedule[self.edit_day].hour;
                self.schedule[self.edit_day].hour = if (h == 0) 23 else h - 1;
                return .none;
            },
            .sched_hour_plus => {
                self.schedule[self.edit_day].hour = (self.schedule[self.edit_day].hour + 1) % 24;
                return .none;
            },
            .sched_min_minus => {
                const m = self.schedule[self.edit_day].minute;
                self.schedule[self.edit_day].minute = if (m < 5) 55 else m - 5;
                return .none;
            },
            .sched_min_plus => {
                self.schedule[self.edit_day].minute = (self.schedule[self.edit_day].minute + 5) % 60;
                return .none;
            },
            .sched_save => {
                self.queueCommand(.{
                    .cmd_type = @backingInt(ipc.CommandType.update_schedule),
                    .schedule_days = self.schedule,
                    .auto_sleep_min = self.auto_sleep_min,
                    .target_steam_temp_c_x100 = self.steam_target_c_x100,
                });
                return .send_m33_command;
            },
            .steam_minus => {
                self.steam_target_c_x100 = @max(profiles.min_steam_temp_c_x100, self.steam_target_c_x100 - 50);
                self.queueCommand(.{
                    .cmd_type = @backingInt(ipc.CommandType.set_targets),
                    .target_brew_temp_c_x100 = self.profile_table[@backingInt(self.selected_profile)].brew_temp_c_x100,
                    .target_steam_temp_c_x100 = self.steam_target_c_x100,
                    .target_pressure_bar_x1000 = self.profile_table[@backingInt(self.selected_profile)].peak_pressure_mbar,
                });
                return .send_m33_command;
            },
            .steam_plus => {
                self.steam_target_c_x100 = @min(profiles.max_steam_temp_c_x100, self.steam_target_c_x100 + 50);
                self.queueCommand(.{
                    .cmd_type = @backingInt(ipc.CommandType.set_targets),
                    .target_brew_temp_c_x100 = self.profile_table[@backingInt(self.selected_profile)].brew_temp_c_x100,
                    .target_steam_temp_c_x100 = self.steam_target_c_x100,
                    .target_pressure_bar_x1000 = self.profile_table[@backingInt(self.selected_profile)].peak_pressure_mbar,
                });
                return .send_m33_command;
            },
            .ble_pair_toggle => {
                self.scale.status = if (self.scale.status == .disconnected) .scanning else .disconnected;
                return .ble_scan_toggle;
            },
            .ota_action => return .ota_check_or_reboot,
            .fault_clear => {
                self.queueCommand(.{
                    .cmd_type = @backingInt(ipc.CommandType.clear_faults),
                });
                return .send_m33_command;
            },
        }
    }

    fn queueCommand(self: *Dashboard, partial: ipc.Command) void {
        var cmd = partial;
        cmd.cmd_id = self.next_cmd_id;
        self.next_cmd_id +%= 1;
        if (self.next_cmd_id == 0) self.next_cmd_id = 1;
        self.pending_cmd = cmd;
    }

    fn isFocused(self: *const Dashboard, cid: ControlId) bool {
        const targets = self.activeTargets();
        if (targets.len == 0) return false;
        return targets[self.focus_idx % targets.len].id == cid;
    }

    /// Render the active screen into the 1024x600 framebuffer.
    pub fn render(
        self: *Dashboard,
        comptime mode: fb.BufferMode,
        surf: *fb.Surface(mode),
        drw: ?gfx.DrwAccel,
    ) void {
        gfx.fillRect(mode, surf, .{ .x = 0, .y = 0, .w = fb.width, .h = fb.height }, .bg, drw);
        self.renderTopBar(mode, surf, drw);
        switch (self.screen) {
            .home => self.renderHome(mode, surf, drw),
            .live_shot => self.renderLiveShot(mode, surf, drw),
            .settings => self.renderSettings(mode, surf, drw),
        }
        self.renderNavBar(mode, surf, drw);
        self.needs_full_redraw = false;
    }

    fn renderTopBar(
        self: *const Dashboard,
        comptime mode: fb.BufferMode,
        surf: *fb.Surface(mode),
        drw: ?gfx.DrwAccel,
    ) void {
        if (self.telemetry.fault_flags != 0) {
            const is_fatal = ipc.FaultFlags.hasFatal(self.telemetry.fault_flags);
            gfx.fillRect(mode, surf, layout.top_bar, if (is_fatal) .fault_bg else .accent_crema_dim, drw);
            gfx.drawText(mode, surf, 24, 22, 3, if (is_fatal) .fault_red else .warn_amber, ipc.FaultFlags.primarySummary(self.telemetry.fault_flags));
            gfx.drawCard(mode, surf, layout.fault_clear_btn, .btn_danger, .fault_red, false, drw);
            gfx.drawText(mode, surf, layout.fault_clear_btn.x + 28, layout.fault_clear_btn.y + 16, 2, .white, "RESET");
            return;
        }

        gfx.fillRect(mode, surf, layout.top_bar, .panel, drw);
        gfx.fillRect(mode, surf, .{ .x = 0, .y = 62, .w = fb.width, .h = 2 }, .border, drw);

        const m = ipc.MachineMode.fromRaw(self.telemetry.mode);
        const mode_color: fb.ColorId = switch (m) {
            .ready => .ok_green,
            .preheat, .steaming, .backflush => .warn_amber,
            .brewing => .pressure_cyan,
            .fault => .fault_red,
            .standby => .text_muted,
        };
        gfx.drawText(mode, surf, 20, 20, 3, .accent_crema, "E24");
        gfx.drawText(mode, surf, 112, 20, 3, mode_color, m.label());

        var clk_buf: [16]u8 = undefined;
        const clk = formatClock(&clk_buf, self.telemetry.rtc_hour, self.telemetry.rtc_minute);
        gfx.drawText(mode, surf, 456, 20, 3, .text_primary, clk);
        gfx.drawText(mode, surf, 840, 24, 2, if (self.scale.status == .connected) .ble_blue else .text_muted, self.scale.status.label());
    }

    fn renderHome(
        self: *const Dashboard,
        comptime mode: fb.BufferMode,
        surf: *fb.Surface(mode),
        drw: ?gfx.DrwAccel,
    ) void {
        // Giant 6:30 AM boiler temperature card
        gfx.drawCard(mode, surf, layout.home_temp_card, .panel, .border, false, drw);
        gfx.drawText(mode, surf, 36, 94, 2, .text_muted, "BOILER TEMP");

        var tbuf: [16]u8 = undefined;
        const temp_str = formatTenths(&tbuf, @divTrunc(self.telemetry.temp_c_x100, 10), "C");
        gfx.drawText(mode, surf, 36, 138, 8, .text_primary, temp_str);

        var sbuf: [16]u8 = undefined;
        const tgt_str = formatTenths(&sbuf, @divTrunc(self.telemetry.target_temp_c_x100, 10), "C");
        gfx.drawText(mode, surf, 36, 266, 3, .accent_crema, "TARGET ");
        gfx.drawText(mode, surf, 174, 266, 3, .accent_crema, tgt_str);

        // Standby / Preheat toggle button
        const is_standby = ipc.MachineMode.fromRaw(self.telemetry.mode) == .standby;
        gfx.drawCard(
            mode,
            surf,
            layout.home_power_btn,
            if (is_standby) .btn_active else .accent_crema_dim,
            if (is_standby) .ok_green else .accent_crema,
            self.isFocused(.toggle_power),
            drw,
        );
        gfx.drawText(
            mode,
            surf,
            layout.home_power_btn.x + 28,
            layout.home_power_btn.y + 30,
            3,
            .white,
            if (is_standby) "PREHEAT" else "STANDBY",
        );

        // 1-click Auto-Backflush button
        gfx.drawCard(
            mode,
            surf,
            layout.home_backflush_btn,
            if (self.backflush_active) .warn_amber else .panel_alt,
            .border,
            self.isFocused(.auto_backflush),
            drw,
        );
        gfx.drawText(
            mode,
            surf,
            layout.home_backflush_btn.x + 20,
            layout.home_backflush_btn.y + 30,
            2,
            .white,
            if (self.backflush_active) "FLUSHING..." else "BACKFLUSH",
        );

        // BLE scale weight card + Tare button
        gfx.drawCard(mode, surf, layout.home_ble_card, .panel, .border, false, drw);
        gfx.drawText(mode, surf, 32, 452, 2, .ble_blue, "BLE SCALE");
        var wbuf: [16]u8 = undefined;
        const wstr = formatTenths(&wbuf, self.scale.weight_g_x10, "G");
        gfx.drawText(mode, surf, 32, 478, 3, .weight_gold, wstr);

        gfx.drawCard(mode, surf, layout.home_ble_tare_btn, .panel_alt, .border, self.isFocused(.ble_tare), drw);
        gfx.drawText(mode, surf, layout.home_ble_tare_btn.x + 26, layout.home_ble_tare_btn.y + 28, 3, .white, "TARE");

        // 4 curated v1 profile selector cards
        for (self.profile_table, 0..) |prof, idx| {
            const cid: ControlId = @fromBackingInt(@intCast(@backingInt(ControlId.profile_0) + idx));
            const selected = @backingInt(self.selected_profile) == idx;
            const r = layout.home_profile_cards[idx];
            gfx.drawCard(
                mode,
                surf,
                r,
                if (selected) .btn_active else .panel,
                if (selected) .accent_crema else .border,
                self.isFocused(cid),
                drw,
            );
            gfx.drawText(mode, surf, r.x + 20, r.y + 18, 3, if (selected) .accent_crema else .text_primary, prof.name);
            gfx.drawText(mode, surf, r.x + 20, r.y + 60, 2, .text_muted, prof.short_desc);
        }
    }

    fn renderLiveShot(
        self: *const Dashboard,
        comptime mode: fb.BufferMode,
        surf: *fb.Surface(mode),
        drw: ?gfx.DrwAccel,
    ) void {
        self.shot_chart.render(mode, surf, layout.live_chart, drw);

        // Shot timer + active phase card
        gfx.drawCard(mode, surf, layout.live_timer_card, .panel, .border, false, drw);
        const prof = self.profile_table[@backingInt(self.selected_profile)];
        const ev = prof.evaluateAt(self.telemetry.shot_elapsed_ms);
        gfx.drawText(mode, surf, layout.live_timer_card.x + 16, layout.live_timer_card.y + 14, 2, .accent_crema, ev.phase.label());

        var tm_buf: [16]u8 = undefined;
        const tm = formatShotTimer(&tm_buf, self.telemetry.shot_elapsed_ms);
        gfx.drawText(mode, surf, layout.live_timer_card.x + 16, layout.live_timer_card.y + 48, 5, .text_primary, tm);

        // Live numeric readouts
        gfx.drawCard(mode, surf, layout.live_metrics_card, .panel, .border, false, drw);
        var pbuf: [16]u8 = undefined;
        var fbuf: [16]u8 = undefined;
        var wbuf: [16]u8 = undefined;
        var tbuf: [16]u8 = undefined;
        gfx.drawText(mode, surf, layout.live_metrics_card.x + 16, layout.live_metrics_card.y + 16, 2, .pressure_cyan, formatTenths(&pbuf, @intCast(self.telemetry.pressure_bar_x1000 / 100), " BAR"));
        gfx.drawText(mode, surf, layout.live_metrics_card.x + 16, layout.live_metrics_card.y + 50, 2, .flow_emerald, formatTenths(&fbuf, @intCast(self.telemetry.flow_ml_s_x100 / 10), " ML/S"));
        gfx.drawText(mode, surf, layout.live_metrics_card.x + 16, layout.live_metrics_card.y + 84, 2, .weight_gold, formatTenths(&wbuf, self.scale.weight_g_x10, " G"));
        gfx.drawText(mode, surf, layout.live_metrics_card.x + 16, layout.live_metrics_card.y + 118, 2, .temp_coral, formatTenths(&tbuf, @divTrunc(self.telemetry.temp_c_x100, 10), " C"));

        // Tare button
        gfx.drawCard(mode, surf, layout.live_tare_btn, .panel_alt, .border, self.isFocused(.live_tare), drw);
        gfx.drawText(mode, surf, layout.live_tare_btn.x + 56, layout.live_tare_btn.y + 22, 3, .white, "TARE");

        // Large high-contrast Manual Stop button
        gfx.drawCard(mode, surf, layout.live_stop_btn, .btn_danger, .fault_red, self.isFocused(.manual_stop), drw);
        gfx.drawText(mode, surf, layout.live_stop_btn.x + 48, layout.live_stop_btn.y + 24, 4, .white, "STOP");
    }

    fn renderSettings(
        self: *const Dashboard,
        comptime mode: fb.BufferMode,
        surf: *fb.Surface(mode),
        drw: ?gfx.DrwAccel,
    ) void {
        const day_names = [7][]const u8{ "SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT" };
        const d = self.schedule[self.edit_day];

        // Wake schedule card
        gfx.drawCard(mode, surf, layout.sched_card, .panel, .border, false, drw);
        gfx.drawText(mode, surf, 32, 94, 3, .accent_crema, "WAKE SCHEDULE");

        gfx.drawCard(mode, surf, layout.sched_day_prev, .panel_alt, .border, self.isFocused(.sched_day_prev), drw);
        gfx.drawText(mode, surf, layout.sched_day_prev.x + 28, layout.sched_day_prev.y + 18, 3, .white, "<");
        gfx.drawText(mode, surf, 168, 150, 4, .text_primary, day_names[self.edit_day]);
        gfx.drawCard(mode, surf, layout.sched_day_next, .panel_alt, .border, self.isFocused(.sched_day_next), drw);
        gfx.drawText(mode, surf, layout.sched_day_next.x + 28, layout.sched_day_next.y + 18, 3, .white, ">");

        gfx.drawCard(
            mode,
            surf,
            layout.sched_enable,
            if (d.enabled != 0) .ok_green else .panel_alt,
            .border,
            self.isFocused(.sched_enable),
            drw,
        );
        gfx.drawText(mode, surf, layout.sched_enable.x + 44, layout.sched_enable.y + 18, 3, .white, if (d.enabled != 0) "ON" else "OFF");

        gfx.drawCard(mode, surf, layout.sched_hour_minus, .panel_alt, .border, self.isFocused(.sched_hour_minus), drw);
        gfx.drawText(mode, surf, layout.sched_hour_minus.x + 24, layout.sched_hour_minus.y + 20, 3, .white, "-H");
        gfx.drawCard(mode, surf, layout.sched_hour_plus, .panel_alt, .border, self.isFocused(.sched_hour_plus), drw);
        gfx.drawText(mode, surf, layout.sched_hour_plus.x + 24, layout.sched_hour_plus.y + 20, 3, .white, "+H");
        gfx.drawCard(mode, surf, layout.sched_min_minus, .panel_alt, .border, self.isFocused(.sched_min_minus), drw);
        gfx.drawText(mode, surf, layout.sched_min_minus.x + 24, layout.sched_min_minus.y + 20, 3, .white, "-M");
        gfx.drawCard(mode, surf, layout.sched_min_plus, .panel_alt, .border, self.isFocused(.sched_min_plus), drw);
        gfx.drawText(mode, surf, layout.sched_min_plus.x + 24, layout.sched_min_plus.y + 20, 3, .white, "+M");

        var cbuf: [16]u8 = undefined;
        gfx.drawText(mode, surf, 176, 330, 6, .text_primary, formatClock(&cbuf, d.hour, d.minute));

        gfx.drawCard(mode, surf, layout.sched_save, .btn_active, .accent_crema, self.isFocused(.sched_save), drw);
        gfx.drawText(mode, surf, layout.sched_save.x + 120, layout.sched_save.y + 24, 3, .white, "SAVE TO MRAM");

        // DreamSteam card (145.0..150.0 C)
        gfx.drawCard(mode, surf, layout.steam_card, .panel, .border, false, drw);
        gfx.drawText(mode, surf, 612, 92, 2, .accent_crema, "DREAMSTEAM TARGET");
        gfx.drawCard(mode, surf, layout.steam_minus, .panel_alt, .border, self.isFocused(.steam_minus), drw);
        gfx.drawText(mode, surf, layout.steam_minus.x + 36, layout.steam_minus.y + 18, 3, .white, "-");
        var stbuf: [16]u8 = undefined;
        gfx.drawText(mode, surf, 728, 152, 4, .text_primary, formatTenths(&stbuf, @divTrunc(self.steam_target_c_x100, 10), "C"));
        gfx.drawCard(mode, surf, layout.steam_plus, .panel_alt, .border, self.isFocused(.steam_plus), drw);
        gfx.drawText(mode, surf, layout.steam_plus.x + 36, layout.steam_plus.y + 18, 3, .white, "+");

        // BLE Scale Pairing card
        gfx.drawCard(mode, surf, layout.ble_settings_card, .panel, .border, false, drw);
        gfx.drawText(mode, surf, 612, 244, 2, .ble_blue, self.scale.status.label());
        gfx.drawCard(mode, surf, layout.ble_pair_btn, .panel_alt, .border, self.isFocused(.ble_pair_toggle), drw);
        gfx.drawText(
            mode,
            surf,
            layout.ble_pair_btn.x + 68,
            layout.ble_pair_btn.y + 20,
            3,
            .white,
            if (self.scale.status == .disconnected) "SCAN SCALE" else "DISCONNECT",
        );

        // OTA status card
        gfx.drawCard(mode, surf, layout.ota_card, .panel, .border, false, drw);
        gfx.drawText(mode, surf, 612, 396, 2, .ok_green, self.ota.phase.label());
        gfx.drawProgressBar(mode, surf, .{ .x = 812, .y = 396, .w = 180, .h = 20 }, self.ota.progress_pct, .ok_green, drw);
        gfx.drawCard(mode, surf, layout.ota_btn, .panel_alt, .border, self.isFocused(.ota_action), drw);
        gfx.drawText(mode, surf, layout.ota_btn.x + 92, layout.ota_btn.y + 20, 3, .white, "OTA CHECK");
    }

    fn renderNavBar(
        self: *const Dashboard,
        comptime mode: fb.BufferMode,
        surf: *fb.Surface(mode),
        drw: ?gfx.DrwAccel,
    ) void {
        const tabs = [_]struct { scr: Screen, cid: ControlId, rect: fb.Rect, label: []const u8 }{
            .{ .scr = .home, .cid = .nav_home, .rect = layout.nav_home, .label = "HOME" },
            .{ .scr = .live_shot, .cid = .nav_live, .rect = layout.nav_live, .label = "LIVE SHOT" },
            .{ .scr = .settings, .cid = .nav_settings, .rect = layout.nav_settings, .label = "SETTINGS" },
        };
        for (tabs) |tab| {
            const active = self.screen == tab.scr;
            gfx.drawCard(
                mode,
                surf,
                tab.rect,
                if (active) .btn_active else .panel,
                if (active) .accent_crema else .border,
                self.isFocused(tab.cid),
                drw,
            );
            gfx.drawText(mode, surf, tab.rect.x + 84, tab.rect.y + 18, 3, if (active) .accent_crema else .text_muted, tab.label);
        }
    }
};

fn defaultWeekSchedule() [7]ipc.ScheduleDay {
    var days: [7]ipc.ScheduleDay = @splat(.{ .enabled = 0, .hour = 6, .minute = 30, .reserved = 0 });
    // Mon-Fri enabled at 06:30 by default
    var i: usize = 1;
    while (i <= 5) : (i += 1) {
        days[i].enabled = 1;
    }
    return days;
}

fn formatClock(buf: *[16]u8, hour: u8, minute: u8) []const u8 {
    const h: u8 = @min(hour, 23);
    const m: u8 = @min(minute, 59);
    buf[0] = '0' + (h / 10);
    buf[1] = '0' + (h % 10);
    buf[2] = ':';
    buf[3] = '0' + (m / 10);
    buf[4] = '0' + (m % 10);
    return buf[0..5];
}

fn formatShotTimer(buf: *[16]u8, elapsed_ms: u32) []const u8 {
    const total_ds = elapsed_ms / 100;
    const secs = @min(@as(u32, 99), total_ds / 10);
    const ds = total_ds % 10;
    buf[0] = '0' + @as(u8, @intCast(secs / 10));
    buf[1] = '0' + @as(u8, @intCast(secs % 10));
    buf[2] = '.';
    buf[3] = '0' + @as(u8, @intCast(ds));
    buf[4] = 'S';
    return buf[0..5];
}

fn formatTenths(buf: *[16]u8, val_x10: i32, suffix: []const u8) []const u8 {
    var pos: usize = 0;
    var v = val_x10;
    if (v < 0) {
        buf[pos] = '-';
        pos += 1;
        v = -v;
    }
    const whole: u32 = @intCast(@divTrunc(v, 10));
    const frac: u8 = @intCast(@mod(v, 10));
    var tmp: [8]u8 = undefined;
    var n: usize = 0;
    var w = whole;
    if (w == 0) {
        tmp[0] = '0';
        n = 1;
    } else {
        while (w > 0 and n < tmp.len) {
            tmp[n] = @intCast('0' + (w % 10));
            w /= 10;
            n += 1;
        }
    }
    while (n > 0 and pos < buf.len) {
        n -= 1;
        buf[pos] = tmp[n];
        pos += 1;
    }
    if (pos + 2 <= buf.len) {
        buf[pos] = '.';
        buf[pos + 1] = '0' + frac;
        pos += 2;
    }
    const take = @min(suffix.len, buf.len - pos);
    @memcpy(buf[pos .. pos + take], suffix[0..take]);
    return buf[0 .. pos + take];
}

// ============================================================================
// Unit tests
// ============================================================================

test "every screen layout has zero overlapping hitboxes and >= 48px touch targets" {
    const sets = [_][]const HitTarget{
        &layout.home_targets,
        &layout.live_targets,
        &layout.settings_targets,
    };
    for (sets) |targets| {
        for (targets, 0..) |a, i| {
            try std.testing.expect(a.rect.w >= 48 and a.rect.h >= 48);
            try std.testing.expect(a.rect.right() <= fb.width);
            try std.testing.expect(a.rect.bottom() <= fb.height);
            for (targets[i + 1 ..]) |b| {
                try std.testing.expect(!a.rect.overlaps(b.rect));
            }
        }
    }
}

test "touch selecting Londinium profile emits M33 IPC command over seqlock" {
    var dash = Dashboard.init();
    var blk: ipc.SharedBlock = .{};

    const r = layout.home_profile_cards[2];
    const act = dash.handleInput(.{ .touch = .{
        .kind = .press,
        .x = r.x + 20,
        .y = r.y + 20,
    } });
    try std.testing.expectEqual(UiAction.send_m33_command, act);
    try std.testing.expectEqual(profiles.ProfileId.londinium, dash.selected_profile);
    try std.testing.expect(dash.flushPendingCommand(&blk, 5000));
    try std.testing.expectEqual(@as(u8, @backingInt(ipc.CommandType.select_profile)), blk.command.cmd_type);
    try std.testing.expectEqual(@as(u8, 2), blk.command.profile_id);
    try std.testing.expectEqual(@as(i32, 9250), blk.command.target_brew_temp_c_x100);
}

test "brewing telemetry auto-switches to live shot screen and plots curves" {
    var dash = Dashboard.init();
    var snap: ipc.Telemetry = .{};
    snap.mode = @backingInt(ipc.MachineMode.brewing);
    snap.temp_c_x100 = 9310;
    snap.pressure_bar_x1000 = 8950;
    snap.flow_ml_s_x100 = 215;

    var i: u32 = 0;
    while (i < 20) : (i += 1) {
        snap.shot_elapsed_ms = i * 100;
        dash.onTelemetry(snap, .{ .status = .connected, .weight_g_x10 = @intCast(i * 15) });
    }
    try std.testing.expectEqual(Screen.live_shot, dash.screen);
    try std.testing.expectEqual(@as(usize, 20), dash.shot_chart.len);

    // Rotary click on Live Shot focuses Manual Stop -> emits stop_shot command.
    const act = dash.handleInput(.{ .rotary = .click });
    try std.testing.expectEqual(UiAction.send_m33_command, act);
    try std.testing.expectEqual(@as(u8, @backingInt(ipc.CommandType.stop_shot)), dash.pending_cmd.?.cmd_type);
}

test "DreamSteam target clamps strictly to 145.0..150.0 C and schedule saves to MRAM" {
    var dash = Dashboard.init();
    _ = dash.activateControl(.nav_settings);

    var i: usize = 0;
    while (i < 20) : (i += 1) _ = dash.activateControl(.steam_plus);
    try std.testing.expectEqual(@as(i32, 15000), dash.steam_target_c_x100);

    i = 0;
    while (i < 30) : (i += 1) _ = dash.activateControl(.steam_minus);
    try std.testing.expectEqual(@as(i32, 14500), dash.steam_target_c_x100);

    _ = dash.activateControl(.sched_hour_plus);
    _ = dash.activateControl(.sched_min_plus);
    const act = dash.activateControl(.sched_save);
    try std.testing.expectEqual(UiAction.send_m33_command, act);
    try std.testing.expectEqual(@as(u8, 7), dash.pending_cmd.?.schedule_days[1].hour);
    try std.testing.expectEqual(@as(u8, 35), dash.pending_cmd.?.schedule_days[1].minute);
}

test "all 3 screens and fault banner render distinct deterministic framebuffers" {
    const S = fb.Surface(.clut8_double);
    const surf = try std.testing.allocator.create(S);
    defer std.testing.allocator.destroy(surf);
    surf.initInPlace();

    var dash = Dashboard.init();
    dash.render(.clut8_double, surf, null);
    _ = surf.commitOnVsync();
    const crc_home = surf.frontCrc32();

    dash.screen = .live_shot;
    dash.shot_chart.push(.{ .elapsed_ms = 0, .pressure_bar_x100 = 200, .flow_ml_s_x100 = 300, .weight_g_x10 = 0, .temp_c_x10 = 930 });
    dash.shot_chart.push(.{ .elapsed_ms = 10_000, .pressure_bar_x100 = 900, .flow_ml_s_x100 = 220, .weight_g_x10 = 180, .temp_c_x10 = 928 });
    dash.render(.clut8_double, surf, null);
    _ = surf.commitOnVsync();
    const crc_live = surf.frontCrc32();

    dash.screen = .settings;
    dash.render(.clut8_double, surf, null);
    _ = surf.commitOnVsync();
    const crc_settings = surf.frontCrc32();

    dash.telemetry.fault_flags = ipc.FaultFlags.dry_fire_dt_dt;
    dash.render(.clut8_double, surf, null);
    _ = surf.commitOnVsync();
    const crc_fault = surf.frontCrc32();

    try std.testing.expect(crc_home != crc_live);
    try std.testing.expect(crc_live != crc_settings);
    try std.testing.expect(crc_settings != crc_fault);
}
