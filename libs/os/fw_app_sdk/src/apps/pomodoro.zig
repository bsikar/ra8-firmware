//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Sample `.fwapp` #3: Pomodoro Timer (`RA8FW-1807`).
//! Freestanding, zero-heap focus/break timer using monotonic `ticks()`
//! (u32 wrap-safe), board LED phase alert (`Cap.led`), touch controls,
//! progress bar, and sandboxed completed-session counter persistence.

const std = @import("std");
const manifest_mod = @import("../manifest.zig");
const sys = @import("../syscall.zig");
const gfx = @import("../gfx.zig");
const input = @import("../input.zig");
const storage = @import("../storage.zig");

pub const manifest: manifest_mod.AppManifest = .{
    .app_id = "com.ra8.sdk.pomodoro",
    .display_name = "Pomodoro",
    .version_major = 1,
    .version_minor = 0,
    .version_patch = 0,
    .capabilities = manifest_mod.Cap.display | manifest_mod.Cap.led | manifest_mod.Cap.fs,
    .stack_size = 4096,
    .ram_cap_bytes = 16 * 1024,
    .flash_cap_bytes = 32 * 1024,
};

comptime {
    manifest.validateComptime();
}

const stats_magic: u32 = 0x504F_4D4F;
const stats_file = "pomo.bin";

const StatsRecord = extern struct {
    completed_sessions: u32 = 0,
};

pub const Phase = enum(u8) {
    work,
    short_break,
    long_break,
};

pub const Durations = struct {
    work_ms: u32 = 25 * 60 * 1000,
    short_break_ms: u32 = 5 * 60 * 1000,
    long_break_ms: u32 = 15 * 60 * 1000,
    cycles_before_long: u8 = 4,
};

/// Pure freestanding Pomodoro timer app.
pub const Pomodoro = struct {
    durations: Durations = .{},
    phase: Phase = .work,
    running: bool = false,
    remaining_ms: u32 = 25 * 60 * 1000,
    last_tick_ms: u32 = 0,
    completed_work_cycles: u32 = 0,
    led_alert: bool = false,
    gestures: input.GestureDetector = .{},
    dirty: bool = true,

    pub fn init(durations: Durations) Pomodoro {
        return .{
            .durations = durations,
            .remaining_ms = durations.work_ms,
        };
    }

    pub fn loadStats(self: *Pomodoro, comptime Host: type) void {
        if (storage.Store(Host).loadRecord(StatsRecord, stats_file, stats_magic)) |rec| {
            self.completed_work_cycles = rec.completed_sessions;
        }
    }

    pub fn saveStats(self: *const Pomodoro, comptime Host: type) void {
        storage.Store(Host).saveRecord(StatsRecord, stats_file, stats_magic, .{
            .completed_sessions = self.completed_work_cycles,
        }) catch {};
    }

    pub fn phaseDurationMs(self: *const Pomodoro) u32 {
        return switch (self.phase) {
            .work => self.durations.work_ms,
            .short_break => self.durations.short_break_ms,
            .long_break => self.durations.long_break_ms,
        };
    }

    pub fn toggleStartPause(self: *Pomodoro, now_ms: u32) void {
        self.running = !self.running;
        self.last_tick_ms = now_ms;
        self.dirty = true;
    }

    pub fn resetPhase(self: *Pomodoro, now_ms: u32) void {
        self.running = false;
        self.remaining_ms = self.phaseDurationMs();
        self.last_tick_ms = now_ms;
        self.led_alert = false;
        self.dirty = true;
    }

    pub fn advancePhase(self: *Pomodoro, now_ms: u32) bool {
        var finished_work = false;
        switch (self.phase) {
            .work => {
                self.completed_work_cycles +|= 1;
                finished_work = true;
                if (self.durations.cycles_before_long > 0 and
                    (self.completed_work_cycles % self.durations.cycles_before_long) == 0)
                {
                    self.phase = .long_break;
                } else {
                    self.phase = .short_break;
                }
                self.led_alert = true;
            },
            .short_break, .long_break => {
                self.phase = .work;
                self.led_alert = false;
            },
        }
        self.remaining_ms = self.phaseDurationMs();
        self.last_tick_ms = now_ms;
        self.dirty = true;
        return finished_work;
    }

    /// Advance countdown using wrapping u32 millisecond delta.
    pub fn updateTime(self: *Pomodoro, now_ms: u32) bool {
        if (!self.running) {
            self.last_tick_ms = now_ms;
            return false;
        }
        const delta: u32 = now_ms -% self.last_tick_ms;
        self.last_tick_ms = now_ms;
        if (delta == 0) return false;

        self.dirty = true;
        if (delta >= self.remaining_ms) {
            return self.advancePhase(now_ms);
        }
        self.remaining_ms -= delta;
        return false;
    }

    fn btnStartRect(w: u16, h: u16) sys.Rect {
        const bw = @max(1, (w -| 16) / 3);
        return .{ .x = 4, .y = h -| 44, .w = bw, .h = 36 };
    }

    fn btnResetRect(w: u16, h: u16) sys.Rect {
        const bw = @max(1, (w -| 16) / 3);
        return .{ .x = 8 + bw, .y = h -| 44, .w = bw, .h = 36 };
    }

    fn btnSkipRect(w: u16, h: u16) sys.Rect {
        const bw = @max(1, (w -| 16) / 3);
        return .{ .x = 12 + bw * 2, .y = h -| 44, .w = bw, .h = 36 };
    }

    pub fn render(self: *Pomodoro, comptime Host: type) sys.Error!void {
        const canvas = try gfx.Canvas(Host).query();
        try canvas.clear(gfx.Color.bg_dark);

        const title = switch (self.phase) {
            .work => "WORK",
            .short_break => "BREAK",
            .long_break => "LONG BREAK",
        };
        const accent = switch (self.phase) {
            .work => gfx.Color.danger,
            .short_break => gfx.Color.success,
            .long_break => gfx.Color.accent,
        };
        try canvas.drawText(12, 10, title, 2, accent);

        const total_sec = (self.remaining_ms + 999) / 1000;
        const mins = total_sec / 60;
        const secs = total_sec % 60;
        var tbuf: [16]u8 = undefined;
        const clock = std.fmt.bufPrint(&tbuf, "{d:0>2}:{d:0>2}", .{ mins, secs }) catch "00:00";
        try canvas.drawText(12, 40, clock, 3, gfx.Color.white);

        const total_ms = self.phaseDurationMs();
        const elapsed = total_ms -| self.remaining_ms;
        try canvas.drawProgressBar(
            .{ .x = 12, .y = 80, .w = canvas.width -| 24, .h = 16 },
            elapsed,
            total_ms,
            gfx.Color.panel,
            accent,
        );

        try canvas.drawButton(btnStartRect(canvas.width, canvas.height), if (self.running) "PAUSE" else "START", accent, gfx.Color.white, 1);
        try canvas.drawButton(btnResetRect(canvas.width, canvas.height), "RESET", gfx.Color.panel, gfx.Color.white, 1);
        try canvas.drawButton(btnSkipRect(canvas.width, canvas.height), "SKIP", gfx.Color.panel, gfx.Color.white, 1);
        self.dirty = false;
    }

    pub fn step(self: *Pomodoro, comptime Host: type) sys.Error!void {
        const now = try Host.ticks();
        const info = try Host.screenInfo();
        var completed = self.updateTime(now);

        while (try Host.touchEvent()) |ev| {
            if (self.gestures.feed(ev)) |g| {
                switch (g) {
                    .tap => |pt| {
                        if (input.hitTest(btnStartRect(info.width, info.height), pt.x, pt.y)) {
                            self.toggleStartPause(now);
                        } else if (input.hitTest(btnResetRect(info.width, info.height), pt.x, pt.y)) {
                            self.resetPhase(now);
                        } else if (input.hitTest(btnSkipRect(info.width, info.height), pt.x, pt.y)) {
                            if (self.advancePhase(now)) completed = true;
                        }
                    },
                    else => {},
                }
            }
        }

        if (completed) self.saveStats(Host);
        try Host.ledSet(0, self.led_alert);
        if (self.dirty) try self.render(Host);
    }
};

test "Pomodoro tracks countdown, pause, and work-to-long-break cycle transitions" {
    var p = Pomodoro.init(.{
        .work_ms = 1_000,
        .short_break_ms = 500,
        .long_break_ms = 2_000,
        .cycles_before_long = 2,
    });
    try std.testing.expectEqual(Phase.work, p.phase);
    try std.testing.expect(!p.updateTime(500));

    p.toggleStartPause(0);
    try std.testing.expect(!p.updateTime(400));
    try std.testing.expectEqual(@as(u32, 600), p.remaining_ms);
    try std.testing.expect(p.updateTime(1_000));
    try std.testing.expectEqual(Phase.short_break, p.phase);
    try std.testing.expectEqual(@as(u32, 1), p.completed_work_cycles);

    try std.testing.expect(!p.updateTime(1_500));
    try std.testing.expectEqual(Phase.work, p.phase);
    try std.testing.expect(p.updateTime(2_500));
    try std.testing.expectEqual(Phase.long_break, p.phase);
    try std.testing.expectEqual(@as(u32, 2), p.completed_work_cycles);
    try std.testing.expectEqual(@as(u32, 2_000), p.remaining_ms);
}
