//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! System screens wired to pluggable service traits: Settings, Wi-Fi/OPDS Sync,
//! OTA Firmware Update, and Passcode Lock keypad.

const std = @import("std");
const canvas_mod = @import("canvas.zig");
const input_mod = @import("input.zig");
const router_mod = @import("router.zig");
const services_mod = @import("services.zig");
const status_bar = @import("status_bar.zig");

const Canvas = canvas_mod.Canvas;
const Theme = canvas_mod.Theme;
const Rect = canvas_mod.Rect;
const InputEvent = input_mod.InputEvent;
const InputDispatcher = input_mod.InputDispatcher;
const ScreenOutcome = router_mod.ScreenOutcome;
const ServiceBundle = services_mod.ServiceBundle;

const body_top: i16 = @intCast(status_bar.bar_height);

// --- Settings Screen ---

pub const SettingsScreen = struct {
    pub const row_count: usize = 8;
    selected: usize = 0,

    pub fn handleEvent(
        self: *SettingsScreen,
        event: InputEvent,
        services: *const ServiceBundle,
        dispatcher: *const InputDispatcher,
    ) ScreenOutcome {
        switch (event) {
            .key => |k| switch (k) {
                .back => return ScreenOutcome.pop,
                .down => {
                    if (self.selected + 1 < row_count) self.selected += 1;
                    return ScreenOutcome.redraw;
                },
                .up => {
                    if (self.selected > 0) self.selected -= 1;
                    return ScreenOutcome.redraw;
                },
                .left => return self.adjustRow(-1, services),
                .right, .select => return self.adjustRow(1, services),
                else => return ScreenOutcome.ignored,
            },
            .touch => |t| {
                if (t.kind != .tap) return ScreenOutcome.ignored;
                if (dispatcher.hitTest(t.x, t.y)) |hit| {
                    if (hit.action_id == 600 and hit.param < row_count) {
                        self.selected = hit.param;
                        return self.adjustRow(1, services);
                    }
                }
                return ScreenOutcome.ignored;
            },
            else => return ScreenOutcome.ignored,
        }
    }

    fn adjustRow(self: *const SettingsScreen, dir: i8, services: *const ServiceBundle) ScreenOutcome {
        const sys = services.system;
        switch (self.selected) {
            0 => {
                if (sys) |s| {
                    const cur: i16 = s.getInfo().brightness_pct;
                    const next: i16 = std.math.clamp(cur + @as(i16, dir) * 10, 0, 100);
                    s.setBrightness(@intCast(next));
                }
                return ScreenOutcome.redraw;
            },
            1 => {
                if (sys) |s| s.setTheme(s.getInfo().theme.next());
                return ScreenOutcome.redraw;
            },
            2 => {
                if (sys) |s| s.setRefreshMode(s.getInfo().refresh_mode.next());
                return ScreenOutcome.redraw;
            },
            3 => {
                if (sys) |s| s.setSleepTimeout(s.getInfo().sleep_timeout.next());
                return ScreenOutcome.redraw;
            },
            4 => {
                if (sys) |s| s.setPasscodeEnabled(!s.getInfo().passcode_enabled);
                return ScreenOutcome.redraw;
            },
            5 => return ScreenOutcome.navigate(.sync),
            6 => return ScreenOutcome.navigate(.ota),
            7 => return ScreenOutcome.lock_req,
            else => return ScreenOutcome.ignored,
        }
    }

    pub fn render(
        self: *const SettingsScreen,
        canvas: *Canvas,
        theme: Theme,
        services: *const ServiceBundle,
        dispatcher: *InputDispatcher,
    ) void {
        const w = canvas.width;
        const info = if (services.system) |s| s.getInfo() else services_mod.SystemInfo{};

        var bright_buf: [12]u8 = undefined;
        const bright_str = std.fmt.bufPrint(&bright_buf, "{d}%", .{info.brightness_pct}) catch "";

        const labels = [row_count][]const u8{
            "Frontlight",
            "Theme",
            "E-Ink Refresh",
            "Auto-Sleep",
            "Passcode Lock",
            "Wi-Fi & OPDS Sync",
            "OTA Firmware Update",
            "Lock Screen Now",
        };
        const values = [row_count][]const u8{
            bright_str,
            info.theme.label(),
            info.refresh_mode.label(),
            info.sleep_timeout.label(),
            if (info.passcode_enabled) "ON" else "OFF",
            "Open >",
            info.firmware_version,
            "Lock >",
        };

        var i: usize = 0;
        while (i < row_count) : (i += 1) {
            const ry: i16 = body_top + 6 + @as(i16, @intCast(i * 26));
            const r = Rect{ .x = 8, .y = ry, .w = w -| 16, .h = 23 };
            const sel = (i == self.selected);
            canvas.fillRect(r, if (sel) theme.accent_soft else theme.card);
            canvas.strokeRect(r, if (sel) 2 else 1, if (sel) theme.accent else theme.border);
            dispatcher.registerHit(r, 600, @intCast(i));

            canvas.drawTextInRect(.{ .x = r.x + 8, .y = r.y + 4, .w = 150, .h = 15 }, labels[i], .left, theme.text_primary, 1);
            if (i == 0) {
                canvas.drawProgressBar(.{ .x = r.x + @as(i16, @intCast(r.w)) - 96, .y = r.y + 7, .w = 56, .h = 8 }, info.brightness_pct, theme.surface, theme.accent, theme.border);
            }
            canvas.drawTextInRect(.{ .x = r.x + @as(i16, @intCast(r.w)) - 96, .y = r.y + 4, .w = 88, .h = 15 }, values[i], .right, if (sel) theme.accent else theme.text_secondary, 1);
        }
    }
};

// --- Wi-Fi & OPDS Sync Screen ---

pub const SyncTab = enum(u8) {
    wifi = 0,
    opds = 1,
};

pub const SyncScreen = struct {
    tab: SyncTab = .wifi,
    wifi_selected: usize = 0,
    opds_selected: usize = 0,

    pub fn handleEvent(
        self: *SyncScreen,
        event: InputEvent,
        services: *const ServiceBundle,
        dispatcher: *const InputDispatcher,
    ) ScreenOutcome {
        const sync = services.sync orelse {
            return switch (event) {
                .key => |k| if (k == .back) ScreenOutcome.pop else ScreenOutcome.ignored,
                else => ScreenOutcome.ignored,
            };
        };

        switch (event) {
            .touch => |t| {
                if (t.kind != .tap) return ScreenOutcome.ignored;
                if (dispatcher.hitTest(t.x, t.y)) |hit| {
                    if (hit.action_id == 700) {
                        self.tab = if (hit.param == 0) .wifi else .opds;
                        return ScreenOutcome.redraw;
                    }
                    if (hit.action_id == 701) {
                        if (self.tab == .wifi) {
                            self.wifi_selected = hit.param;
                            _ = sync.connectWifi(hit.param);
                        } else {
                            self.opds_selected = hit.param;
                            _ = sync.downloadOpds(hit.param);
                        }
                        return ScreenOutcome.redraw;
                    }
                }
                return ScreenOutcome.ignored;
            },
            .key => |k| switch (k) {
                .back => return ScreenOutcome.pop,
                .tab_next, .tab_prev, .left, .right => {
                    self.tab = if (self.tab == .wifi) .opds else .wifi;
                    return ScreenOutcome.redraw;
                },
                .menu => {
                    if (self.tab == .wifi) sync.scanWifi() else sync.refreshOpds();
                    return ScreenOutcome.redraw;
                },
                .down => {
                    if (self.tab == .wifi) {
                        if (self.wifi_selected + 1 < sync.wifiCount()) self.wifi_selected += 1;
                    } else {
                        if (self.opds_selected + 1 < sync.opdsCount()) self.opds_selected += 1;
                    }
                    return ScreenOutcome.redraw;
                },
                .up => {
                    if (self.tab == .wifi) {
                        if (self.wifi_selected > 0) self.wifi_selected -= 1;
                    } else {
                        if (self.opds_selected > 0) self.opds_selected -= 1;
                    }
                    return ScreenOutcome.redraw;
                },
                .select => {
                    if (self.tab == .wifi) {
                        if (sync.getWifi(self.wifi_selected)) |net| {
                            if (net.connected) {
                                sync.disconnectWifi();
                            } else {
                                _ = sync.connectWifi(self.wifi_selected);
                            }
                        }
                    } else {
                        _ = sync.downloadOpds(self.opds_selected);
                    }
                    return ScreenOutcome.redraw;
                },
                else => return ScreenOutcome.ignored,
            },
            else => return ScreenOutcome.ignored,
        }
    }

    pub fn render(
        self: *const SyncScreen,
        canvas: *Canvas,
        theme: Theme,
        services: *const ServiceBundle,
        dispatcher: *InputDispatcher,
    ) void {
        const w = canvas.width;
        const sync = services.sync orelse {
            canvas.drawTextInRect(.{ .x = 12, .y = body_top + 60, .w = w -| 24, .h = 20 }, "Sync service unavailable", .center, theme.text_secondary, 1);
            return;
        };

        // Tabs.
        canvas.fillRect(.{ .x = 0, .y = body_top, .w = w, .h = 20 }, theme.surface);
        canvas.drawHLine(0, body_top + 19, w, theme.border);
        const half_w: u16 = (w -| 16) / 2;
        const t0 = Rect{ .x = 6, .y = body_top + 3, .w = half_w, .h = 14 };
        const t1 = Rect{ .x = 10 + @as(i16, @intCast(half_w)), .y = body_top + 3, .w = half_w, .h = 14 };
        canvas.fillRect(t0, if (self.tab == .wifi) theme.accent else theme.card);
        canvas.fillRect(t1, if (self.tab == .opds) theme.accent else theme.card);
        canvas.drawTextInRect(t0, "Wi-Fi Networks", .center, if (self.tab == .wifi) theme.accent_fg else theme.text_primary, 1);
        canvas.drawTextInRect(t1, "OPDS Catalog", .center, if (self.tab == .opds) theme.accent_fg else theme.text_primary, 1);
        dispatcher.registerHit(t0, 700, 0);
        dispatcher.registerHit(t1, 700, 1);

        // Status banner.
        const st = sync.status();
        const banner = Rect{ .x = 8, .y = body_top + 24, .w = w -| 16, .h = 34 };
        canvas.fillRect(banner, theme.card);
        canvas.strokeRect(banner, 1, theme.border);
        var sbuf: [64]u8 = undefined;
        const sline = std.fmt.bufPrint(&sbuf, "SSID: {s}  IP: {s}", .{ st.connected_ssid, st.wifi_ip }) catch st.connected_ssid;
        canvas.drawTextInRect(.{ .x = banner.x + 6, .y = banner.y + 4, .w = banner.w -| 12, .h = 11 }, sline, .left, theme.text_primary, 1);
        canvas.drawTextInRect(.{ .x = banner.x + 6, .y = banner.y + 18, .w = banner.w -| 80, .h = 10 }, st.last_message, .left, theme.text_secondary, 1);
        canvas.drawProgressBar(.{ .x = banner.x + @as(i16, @intCast(banner.w)) - 68, .y = banner.y + 19, .w = 60, .h = 8 }, st.sync_progress_pct, theme.surface, theme.ok, theme.border);

        if (self.tab == .wifi) {
            const count = @min(sync.wifiCount(), 5);
            var i: usize = 0;
            while (i < count) : (i += 1) {
                const net = sync.getWifi(i) orelse continue;
                const r = Rect{ .x = 8, .y = body_top + 64 + @as(i16, @intCast(i * 28)), .w = w -| 16, .h = 25 };
                const sel = (i == self.wifi_selected);
                canvas.fillRect(r, if (sel) theme.accent_soft else theme.card);
                canvas.strokeRect(r, if (sel) 2 else 1, if (net.connected) theme.ok else theme.border);
                dispatcher.registerHit(r, 701, @intCast(i));

                canvas.drawWifiIcon(r.x + 6, r.y + 7, net.rssi_bars, theme.accent, theme.border);
                canvas.drawTextInRect(.{ .x = r.x + 24, .y = r.y + 6, .w = r.w -| 110, .h = 13 }, net.ssid, .left, theme.text_primary, 1);
                if (net.secured) canvas.drawLockIcon(r.x + @as(i16, @intCast(r.w)) - 74, r.y + 7, theme.text_secondary);
                if (net.connected) {
                    _ = canvas.drawBadge(r.x + @as(i16, @intCast(r.w)) - 56, r.y + 6, "CONNECTED", theme.ok, .pure_white);
                }
            }
        } else {
            const count = @min(sync.opdsCount(), 5);
            var i: usize = 0;
            while (i < count) : (i += 1) {
                const bk = sync.getOpds(i) orelse continue;
                const r = Rect{ .x = 8, .y = body_top + 64 + @as(i16, @intCast(i * 28)), .w = w -| 16, .h = 25 };
                const sel = (i == self.opds_selected);
                canvas.fillRect(r, if (sel) theme.accent_soft else theme.card);
                canvas.strokeRect(r, if (sel) 2 else 1, if (sel) theme.accent else theme.border);
                dispatcher.registerHit(r, 701, @intCast(i));

                _ = canvas.drawBadge(r.x + 4, r.y + 6, bk.format.badge(), bk.format.color(), .pure_white);
                canvas.drawTextInRect(.{ .x = r.x + 40, .y = r.y + 4, .w = r.w -| 104, .h = 10 }, bk.title, .left, theme.text_primary, 1);
                canvas.drawTextInRect(.{ .x = r.x + 40, .y = r.y + 14, .w = r.w -| 104, .h = 9 }, bk.author, .left, theme.text_secondary, 1);
                const status_tag = if (bk.downloaded) "LOCAL" else "GET";
                const tag_bg = if (bk.downloaded) theme.ok else theme.accent;
                _ = canvas.drawBadge(r.x + @as(i16, @intCast(r.w)) - 44, r.y + 6, status_tag, tag_bg, .pure_white);
            }
        }
    }
};

// --- OTA Update Screen ---

pub const OtaScreen = struct {
    applied_reboot_requested: bool = false,

    pub fn handleEvent(
        self: *OtaScreen,
        event: InputEvent,
        services: *const ServiceBundle,
        dispatcher: *const InputDispatcher,
    ) ScreenOutcome {
        const ota = services.ota orelse {
            return switch (event) {
                .key => |k| if (k == .back) ScreenOutcome.pop else ScreenOutcome.ignored,
                else => ScreenOutcome.ignored,
            };
        };

        switch (event) {
            .touch => |t| {
                if (t.kind != .tap) return ScreenOutcome.ignored;
                if (dispatcher.hitTest(t.x, t.y)) |hit| {
                    if (hit.action_id == 800) {
                        ota.toggleChannel();
                        return ScreenOutcome.redraw;
                    }
                    if (hit.action_id == 801) return self.advanceOta(ota);
                }
                return ScreenOutcome.ignored;
            },
            .key => |k| switch (k) {
                .back => return ScreenOutcome.pop,
                .left, .right, .tab_next => {
                    ota.toggleChannel();
                    return ScreenOutcome.redraw;
                },
                .select => return self.advanceOta(ota),
                else => return ScreenOutcome.ignored,
            },
            else => return ScreenOutcome.ignored,
        }
    }

    fn advanceOta(self: *OtaScreen, ota: services_mod.OtaService) ScreenOutcome {
        const st = ota.status();
        switch (st.state) {
            .idle, .up_to_date, .failed => ota.checkUpdate(),
            .checking => ota.checkUpdate(),
            .available => ota.startDownload(),
            .downloading => ota.verifyPackage(),
            .verifying => ota.verifyPackage(),
            .ready_to_reboot => {
                if (ota.applyUpdate()) self.applied_reboot_requested = true;
            },
        }
        return ScreenOutcome.redraw;
    }

    pub fn render(
        self: *const OtaScreen,
        canvas: *Canvas,
        theme: Theme,
        services: *const ServiceBundle,
        dispatcher: *InputDispatcher,
    ) void {
        const w = canvas.width;
        const ota = services.ota orelse {
            canvas.drawTextInRect(.{ .x = 12, .y = body_top + 60, .w = w -| 24, .h = 20 }, "OTA service unavailable", .center, theme.text_secondary, 1);
            return;
        };
        const st = ota.status();

        // Firmware summary card.
        const top_card = Rect{ .x = 10, .y = body_top + 8, .w = w -| 20, .h = 44 };
        canvas.fillRect(top_card, theme.card);
        canvas.strokeRect(top_card, 1, theme.border);
        var vbuf: [32]u8 = undefined;
        const vstr = std.fmt.bufPrint(&vbuf, "Installed: v{s}", .{st.current_version}) catch st.current_version;
        canvas.drawText(top_card.x + 8, top_card.y + 8, vstr, theme.text_primary, 1);
        _ = canvas.drawBadge(top_card.x + @as(i16, @intCast(top_card.w)) - 96, top_card.y + 6, st.state.label(), theme.accent, theme.accent_fg);

        const ch_rect = Rect{ .x = top_card.x + 8, .y = top_card.y + 24, .w = 120, .h = 14 };
        canvas.fillRect(ch_rect, theme.surface);
        canvas.strokeRect(ch_rect, 1, theme.border);
        var cbuf: [24]u8 = undefined;
        const cstr = std.fmt.bufPrint(&cbuf, "Channel: {s}", .{st.channel.label()}) catch "";
        canvas.drawTextInRect(ch_rect, cstr, .center, theme.text_primary, 1);
        dispatcher.registerHit(ch_rect, 800, 0);

        // Manifest card.
        const man = Rect{ .x = 10, .y = body_top + 60, .w = w -| 20, .h = 98 };
        canvas.fillRect(man, theme.card);
        canvas.strokeRect(man, 1, theme.border);
        var mbuf: [48]u8 = undefined;
        const mhdr = std.fmt.bufPrint(&mbuf, "Release v{s} ({d} KB)", .{ st.available_version, st.size_kb }) catch st.available_version;
        canvas.drawText(man.x + 8, man.y + 8, mhdr, theme.accent, 1);
        var sha_buf: [40]u8 = undefined;
        const sha_str = std.fmt.bufPrint(&sha_buf, "SHA256: {s}", .{st.sha256_prefix}) catch st.sha256_prefix;
        canvas.drawText(man.x + 8, man.y + 20, sha_str, theme.text_secondary, 1);
        _ = canvas.drawWrappedText(.{ .x = man.x + 8, .y = man.y + 34, .w = man.w -| 16, .h = 44 }, st.release_notes, theme.text_primary, 1, 2);
        canvas.drawProgressBar(.{ .x = man.x + 8, .y = man.y + 82, .w = man.w -| 16, .h = 10 }, st.progress_pct, theme.surface, theme.ok, theme.border);

        // Action button.
        const btn = Rect{ .x = 50, .y = body_top + 170, .w = w -| 100, .h = 28 };
        const btn_label: []const u8 = if (self.applied_reboot_requested)
            "Reboot Scheduled"
        else switch (st.state) {
            .idle, .up_to_date, .failed => "Check for Updates",
            .checking => "Checking...",
            .available => "Download Update",
            .downloading => "Verify Signature",
            .verifying => "Verifying...",
            .ready_to_reboot => "Apply & Reboot",
        };
        canvas.fillRect(btn, if (st.state == .ready_to_reboot) theme.ok else theme.accent);
        canvas.strokeRect(btn, 2, theme.border);
        canvas.drawTextInRect(btn, btn_label, .center, .pure_white, 1);
        dispatcher.registerHit(btn, 801, 0);
    }
};

// --- Passcode Lock Screen ---

pub const PasscodeLockScreen = struct {
    pub const pin_length: usize = 4;

    entered: [pin_length]u8 = @splat(0),
    len: usize = 0,
    cursor: usize = 0, // 0..11 on 3x4 keypad
    failed_attempts: u16 = 0,
    last_error: bool = false,

    const keypad_labels = [12][]const u8{
        "1",   "2", "3",
        "4",   "5", "6",
        "7",   "8", "9",
        "CLR", "0", "OK",
    };

    pub fn resetEntry(self: *PasscodeLockScreen) void {
        self.len = 0;
        self.last_error = false;
    }

    pub fn handleEvent(
        self: *PasscodeLockScreen,
        event: InputEvent,
        services: *const ServiceBundle,
        dispatcher: *const InputDispatcher,
    ) ScreenOutcome {
        switch (event) {
            .touch => |t| {
                if (t.kind != .tap) return ScreenOutcome.ignored;
                if (dispatcher.hitTest(t.x, t.y)) |hit| {
                    if (hit.action_id == 900 and hit.param < 12) {
                        self.cursor = hit.param;
                        return self.pressCell(hit.param, services);
                    }
                }
                return ScreenOutcome.ignored;
            },
            .text_char => |ch| {
                if (ch >= '0' and ch <= '9') return self.appendDigit(ch, services);
                return ScreenOutcome.ignored;
            },
            .key => |k| {
                if (k.toDigit()) |d| return self.appendDigit(d, services);
                return switch (k) {
                    .backspace => {
                        if (self.len > 0) self.len -= 1;
                        return ScreenOutcome.redraw;
                    },
                    .left => {
                        if (self.cursor > 0) self.cursor -= 1;
                        return ScreenOutcome.redraw;
                    },
                    .right => {
                        if (self.cursor + 1 < 12) self.cursor += 1;
                        return ScreenOutcome.redraw;
                    },
                    .up => {
                        if (self.cursor >= 3) self.cursor -= 3;
                        return ScreenOutcome.redraw;
                    },
                    .down => {
                        if (self.cursor + 3 < 12) self.cursor += 3;
                        return ScreenOutcome.redraw;
                    },
                    .select => self.pressCell(self.cursor, services),
                    else => ScreenOutcome.ignored,
                };
            },
            else => return ScreenOutcome.ignored,
        }
    }

    fn pressCell(self: *PasscodeLockScreen, idx: usize, services: *const ServiceBundle) ScreenOutcome {
        return switch (idx) {
            0...8 => self.appendDigit(@intCast('1' + idx), services),
            9 => {
                self.len = 0;
                self.last_error = false;
                return ScreenOutcome.redraw;
            },
            10 => self.appendDigit('0', services),
            11 => self.submitPin(services),
            else => ScreenOutcome.ignored,
        };
    }

    fn appendDigit(self: *PasscodeLockScreen, digit: u8, services: *const ServiceBundle) ScreenOutcome {
        self.last_error = false;
        if (self.len < pin_length) {
            self.entered[self.len] = digit;
            self.len += 1;
        }
        if (self.len == pin_length) {
            return self.submitPin(services);
        }
        return ScreenOutcome.redraw;
    }

    fn submitPin(self: *PasscodeLockScreen, services: *const ServiceBundle) ScreenOutcome {
        const pin = self.entered[0..self.len];
        const ok = if (services.system) |sys| sys.verifyPasscode(pin) else std.mem.eql(u8, pin, "0000");
        self.len = 0;
        if (ok) {
            self.failed_attempts = 0;
            self.last_error = false;
            if (services.system) |sys| sys.setLocked(false);
            return ScreenOutcome.unlocked;
        }
        self.failed_attempts += 1;
        self.last_error = true;
        return ScreenOutcome.redraw;
    }

    pub fn render(
        self: *const PasscodeLockScreen,
        canvas: *Canvas,
        theme: Theme,
        dispatcher: *InputDispatcher,
    ) void {
        const w = canvas.width;
        const cx: i16 = @intCast(w / 2);

        canvas.drawLockIcon(cx - 5, body_top + 10, theme.accent);
        canvas.drawTextInRect(.{ .x = 12, .y = body_top + 25, .w = w -| 24, .h = 12 }, "ENTER 4-DIGIT PASSCODE", .center, theme.text_primary, 1);

        // 4 PIN boxes.
        const box_w: u16 = 24;
        const gap: u16 = 8;
        const total_w: u16 = box_w * 4 + gap * 3;
        const start_x: i16 = cx - @as(i16, @intCast(total_w / 2));
        var d: usize = 0;
        while (d < pin_length) : (d += 1) {
            const bx: i16 = start_x + @as(i16, @intCast(d * (box_w + gap)));
            const r = Rect{ .x = bx, .y = body_top + 42, .w = box_w, .h = 24 };
            canvas.fillRect(r, theme.card);
            canvas.strokeRect(r, 2, if (self.last_error) theme.err else if (d < self.len) theme.accent else theme.border);
            if (d < self.len) {
                canvas.fillCircle(bx + 12, r.y + 12, 4, theme.text_primary);
            }
        }

        if (self.last_error) {
            var ebuf: [32]u8 = undefined;
            const estr = std.fmt.bufPrint(&ebuf, "Incorrect PIN (attempts: {d})", .{self.failed_attempts}) catch "Incorrect PIN";
            canvas.drawTextInRect(.{ .x = 12, .y = body_top + 70, .w = w -| 24, .h = 12 }, estr, .center, theme.err, 1);
        }

        // 3x4 keypad grid.
        const kw: u16 = 62;
        const kh: u16 = 26;
        const kgap: u16 = 6;
        const grid_w: u16 = kw * 3 + kgap * 2;
        const gx0: i16 = cx - @as(i16, @intCast(grid_w / 2));
        const gy0: i16 = body_top + 86;

        var idx: usize = 0;
        while (idx < 12) : (idx += 1) {
            const col: u16 = @intCast(idx % 3);
            const row: u16 = @intCast(idx / 3);
            const r = Rect{
                .x = gx0 + @as(i16, @intCast(col * (kw + kgap))),
                .y = gy0 + @as(i16, @intCast(row * (kh + kgap))),
                .w = kw,
                .h = kh,
            };
            const sel = (idx == self.cursor);
            canvas.fillRect(r, if (sel) theme.accent else theme.card);
            canvas.strokeRect(r, if (sel) 2 else 1, if (sel) theme.accent else theme.border);
            canvas.drawTextInRect(r, keypad_labels[idx], .center, if (sel) theme.accent_fg else theme.text_primary, 1);
            dispatcher.registerHit(r, 900, @intCast(idx));
        }
    }
};

// --- tests ---

test "passcode lock tracks digits and rejects wrong pin without system service" {
    var lock_screen = PasscodeLockScreen{};
    const empty_services = ServiceBundle{};
    const disp = InputDispatcher{};
    _ = lock_screen.handleEvent(.{ .key = .digit_1 }, &empty_services, &disp);
    _ = lock_screen.handleEvent(.{ .key = .digit_2 }, &empty_services, &disp);
    _ = lock_screen.handleEvent(.{ .key = .digit_3 }, &empty_services, &disp);
    const res = lock_screen.handleEvent(.{ .key = .digit_4 }, &empty_services, &disp);
    try std.testing.expectEqual(input_mod.ActionKind.redraw, res.kind);
    try std.testing.expect(lock_screen.last_error);
    try std.testing.expectEqual(@as(u16, 1), lock_screen.failed_attempts);
}
