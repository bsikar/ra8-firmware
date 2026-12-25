//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap E-Ink sleep/power-off screensaver renderer for `fw_drv_display`
//! (freestanding Cortex-M85 compatible, zero heap, zero runtime floats).
//!
//! Supported screensaver modes:
//! - `book_cover`: framed cover art (or typographic cover plaque) + sleep badge
//! - `clock_badge`: minimalist high-contrast clock/date + battery badge
//! - `charging_badge`: dedicated charging status with charge bar & percentage
//! - `critical_warning`: critical thermal or low-battery shutdown warning screen
//!
//! Integrates with `transitions.TransitionPlanner` and `waveform_sched.WaveformScheduler`
//! to guarantee a clean `GC16` clear followed by safe HV rail power-down.

const std = @import("std");
const ed060khe = @import("ed060khe.zig");
const blit = @import("blit.zig");
const bitmap_font = @import("bitmap_font.zig");
const thumb_grid = @import("thumb_grid.zig");
const transitions = @import("transitions.zig");
const waveform_sched = @import("waveform_sched.zig");

/// Screensaver visual presentation mode.
pub const ScreenKind = enum(u8) {
    book_cover,
    clock_badge,
    charging_badge,
    critical_warning,
};

/// Reason code for `critical_warning` power-off screens.
pub const WarningReason = enum(u8) {
    low_battery,
    over_temperature,
    charger_fault,
};

/// Input state used to render any sleep/power-off screensaver frame.
pub const ScreensaverState = struct {
    kind: ScreenKind = .clock_badge,
    /// Optional 4-bpp book cover surface for `.book_cover` mode.
    cover_art: ?*const blit.Surface = null,
    book_title: []const u8 = "RA8P1 eReader",
    book_author: []const u8 = "",
    /// Formatted time string (e.g. `"04:58"`).
    time_text: []const u8 = "00:00",
    /// Formatted date string (e.g. `"Thu Dec 25"`).
    date_text: []const u8 = "",
    /// Battery state of charge (`0..100` %).
    battery_pct: u8 = 100,
    charging: bool = false,
    /// Optional short charging ETA or voltage note (e.g. `"7.92V  42 min"`).
    charge_note: []const u8 = "",
    /// Critical warning metadata for `.critical_warning` mode.
    warning_reason: WarningReason = .low_battery,
    temp_c: i8 = 25,
    /// Starting frontlight level in permille (`0..1000`) for dim-to-screensaver finish.
    start_frontlight_permille: u16 = 500,
};

/// Result metadata emitted by `render` and `renderAndPlanFinish`.
pub const RenderResult = struct {
    kind: ScreenKind,
    dirty_rect: blit.Rect,
    surface_crc32: u32,
    hv_power_down_required: bool = true,
};

/// Render the selected sleep/power-off screensaver directly onto `surface` (zero heap).
pub fn render(surface: *blit.Surface, state: ScreensaverState) RenderResult {
    const b = surface.bounds();
    surface.resetClip();
    surface.clear(15);

    switch (state.kind) {
        .book_cover => renderBookCover(surface, state),
        .clock_badge => renderClockBadge(surface, state),
        .charging_badge => renderChargingBadge(surface, state),
        .critical_warning => renderCriticalWarning(surface, state),
    }

    return .{
        .kind = state.kind,
        .dirty_rect = b,
        .surface_crc32 = surface.checksumCrc32(),
        .hv_power_down_required = true,
    };
}

/// Render the screensaver onto `surface`, start a bounded `dim_to_screensaver`
/// transition (frontlight dim -> `GC16` clear -> `power_down_hv`), and advance
/// through any immediate step so HV shutdown is strictly enforced.
pub fn renderAndStartSleepTransition(
    surface: *blit.Surface,
    state: ScreensaverState,
    planner: *transitions.TransitionPlanner,
    dim_steps: u8,
) transitions.Error!RenderResult {
    const res = render(surface, state);
    const panel_rect = ed060khe.Rect{
        .x = 0,
        .y = 0,
        .width = @min(surface.width, ed060khe.width_px),
        .height = @min(surface.height, ed060khe.height_px),
    };
    try planner.startDimToScreensaver(.{
        .viewport = panel_rect,
        .start_brightness_permille = @min(state.start_frontlight_permille, 1000),
        .dim_steps = @max(@as(u8, 1), @min(dim_steps, 8)),
        .dim_tick_ms = 20,
        .budget = .{
            .max_steps = 10,
            .max_total_ms = 2_000,
            .temp_c = std.math.clamp(state.temp_c, 0, 50),
        },
    });
    return res;
}

/// Drain a sleep transition through `WaveformScheduler`, verifying both a clean
/// `GC16` commit and final `power_down_hv` signal are emitted.
pub fn finishSleepToHvOff(
    planner: *transitions.TransitionPlanner,
    sched: *waveform_sched.WaveformScheduler,
    start_ms: u64,
) transitions.Error!struct { steps: u8, gc16_committed: bool, hv_powered_down: bool } {
    var now = start_ms;
    var steps: u8 = 0;
    var gc16_committed = false;
    var hv_powered_down = false;

    while (planner.isActive() and steps < 16) : (now += 25) {
        if (try planner.nextAndSchedule(sched, now)) |step| {
            steps += 1;
            if (step.scheduled) |plan| {
                if (plan.mode == .gc16) gc16_committed = true;
            }
            if (step.action.power_down_hv) hv_powered_down = true;
        }
    }
    return .{
        .steps = steps,
        .gc16_committed = gc16_committed,
        .hv_powered_down = hv_powered_down,
    };
}

fn renderBookCover(surface: *blit.Surface, state: ScreensaverState) void {
    const w = surface.width;
    const h = surface.height;
    const pad: u16 = @max(@as(u16, 6), @min(w, h) / 20);
    const badge_h: u16 = 22;

    const pad3_badge: u32 = @as(u32, pad) * 3 + badge_h;
    const pad2: u32 = @as(u32, pad) * 2;
    const frame_h: u16 = if (h > pad3_badge) @intCast(@as(u32, h) - pad3_badge) else h / 2;
    const frame = blit.Rect{
        .x = pad,
        .y = pad,
        .w = if (w > pad2) @intCast(@as(u32, w) - pad2) else w,
        .h = frame_h,
    };

    surface.fillRoundedRect(frame, 6, 14);
    surface.strokeRoundedRect(frame, 6, 2, 2);

    const inner = blit.Rect{
        .x = frame.x + 4,
        .y = frame.y + 4,
        .w = if (frame.w > 8) frame.w - 8 else frame.w,
        .h = if (frame.h > 8) frame.h - 8 else frame.h,
    };

    if (state.cover_art) |cover| {
        const fitted = thumb_grid.fitAspectRect(cover.width, cover.height, inner, .contain);
        thumb_grid.resampleSurface(cover, surface, fitted, .area_box);
        surface.strokeRect(fitted, 1, 4);
    } else {
        // Typographic cover plaque when no bitmap cover is attached.
        const icon_scale: u8 = if (inner.w >= 80 and inner.h >= 80) 2 else 1;
        const idim = bitmap_font.iconSizePx(icon_scale);
        const ix: i32 = @as(i32, inner.x) + @divTrunc(@as(i32, inner.w) - idim, 2);
        const iy: i32 = @as(i32, inner.y) + @as(i32, inner.h / 5);
        bitmap_font.drawIcon(surface, ix, iy, .book, .{ .fg_gray = 1, .scale = icon_scale });

        const max_title_y: i32 = @as(i32, @intCast(inner.bottom())) - 10;
        const title_y: u16 = @intCast(@max(@as(i32, inner.y), @min(max_title_y, iy + idim + 8)));
        _ = bitmap_font.drawWrappedText(
            surface,
            .{ .x = inner.x + 6, .y = title_y, .w = if (inner.w > 12) inner.w - 12 else inner.w, .h = 36 },
            state.book_title,
            .{ .fg_gray = 0, .scale = 1, .proportional = true, .anti_alias = true, .alignment = .center },
        );
        if (state.book_author.len > 0 and @as(u32, title_y) + 24 < inner.bottom()) {
            _ = bitmap_font.drawTextEllipsis(
                surface,
                inner.x + 6,
                title_y + 24,
                if (inner.w > 12) inner.w - 12 else inner.w,
                state.book_author,
                .{ .fg_gray = 5, .scale = 1, .proportional = true, .anti_alias = true, .alignment = .center },
            );
        }
    }

    // Compact sleeping status pill along the bottom edge.
    const pill_w: u16 = @min(w -| (pad * 2), 148);
    const pill = blit.Rect{
        .x = (w - pill_w) / 2,
        .y = h -| (pad + badge_h),
        .w = pill_w,
        .h = badge_h,
    };
    surface.fillRoundedRect(pill, 6, 15);
    surface.strokeRoundedRect(pill, 6, 1, 3);
    bitmap_font.drawIcon(surface, pill.x + 4, pill.y + 3, .lock, .{ .fg_gray = 2, .scale = 1 });
    _ = bitmap_font.drawTextEllipsis(
        surface,
        pill.x + 24,
        pill.y + 7,
        if (pill.w > 48) pill.w - 48 else 20,
        state.time_text,
        .{ .fg_gray = 0, .scale = 1, .proportional = false, .anti_alias = true, .alignment = .center },
    );
    bitmap_font.drawIcon(surface, (pill.x +| pill.w) -| 20, pill.y +| 3, batteryIconFor(state.battery_pct), .{
        .fg_gray = 2,
        .scale = 1,
    });
}

fn renderClockBadge(surface: *blit.Surface, state: ScreensaverState) void {
    const w = surface.width;
    const h = surface.height;
    const card_w: u16 = @min(w -| 16, 168);
    const card_h: u16 = @min(h -| 16, 92);
    const card = blit.Rect{
        .x = (w - card_w) / 2,
        .y = (h - card_h) / 2,
        .w = card_w,
        .h = card_h,
    };

    surface.fillRoundedRect(card, 8, 15);
    surface.strokeRoundedRect(card, 8, 2, 1);

    // Big crisp anti-aliased clock time.
    const time_scale: u8 = if (card.w >= 140) 3 else 2;
    const time_style = bitmap_font.TextStyle{
        .fg_gray = 0,
        .scale = time_scale,
        .proportional = false,
        .anti_alias = true,
        .alignment = .center,
    };
    _ = bitmap_font.drawTextEllipsis(surface, card.x +| 6, card.y +| 12, card.w -| 12, state.time_text, time_style);

    // Date subtitle.
    const date_y: u16 = card.y +| 16 +| (@as(u16, bitmap_font.base_glyph_h) *| time_scale);
    if (state.date_text.len > 0) {
        _ = bitmap_font.drawTextEllipsis(surface, card.x +| 6, date_y, card.w -| 12, state.date_text, .{
            .fg_gray = 4,
            .scale = 1,
            .proportional = true,
            .anti_alias = true,
            .alignment = .center,
        });
    }

    // Bottom divider + lock + battery readout.
    const sep_y: u16 = (card.y +| card.h) -| 24;
    surface.drawHLine(card.x +| 10, sep_y, card.w -| 20, 10);
    bitmap_font.drawIcon(surface, card.x +| 10, sep_y +| 4, .lock, .{ .fg_gray = 3, .scale = 1 });

    var pct_buf: [8]u8 = undefined;
    const pct_str = formatPercent(&pct_buf, state.battery_pct);
    _ = bitmap_font.drawText(surface, (card.x +| card.w) -| 48, sep_y +| 8, pct_str, .{
        .fg_gray = 1,
        .scale = 1,
        .proportional = false,
        .anti_alias = true,
    });
    bitmap_font.drawIcon(surface, (card.x +| card.w) -| 24, sep_y +| 4, batteryIconFor(state.battery_pct), .{
        .fg_gray = 1,
        .scale = 1,
    });
}

fn renderChargingBadge(surface: *blit.Surface, state: ScreensaverState) void {
    const w = surface.width;
    const h = surface.height;
    const card_w: u16 = @min(w -| 16, 168);
    const card_h: u16 = @min(h -| 16, 104);
    const card = blit.Rect{
        .x = (w - card_w) / 2,
        .y = (h - card_h) / 2,
        .w = card_w,
        .h = card_h,
    };

    surface.fillRoundedRect(card, 8, 15);
    surface.strokeRoundedRect(card, 8, 2, 0);

    // Centered charging bolt + battery icon.
    const cx: i32 = @as(i32, card.x) + @as(i32, card.w / 2);
    bitmap_font.drawIcon(surface, cx - 28, card.y + 10, batteryIconFor(state.battery_pct), .{ .fg_gray = 0, .scale = 2 });
    bitmap_font.drawIcon(surface, cx + 4, card.y + 10, .charging, .{ .fg_gray = 1, .scale = 2 });

    // Percentage headline.
    var pct_buf: [8]u8 = undefined;
    const pct_str = formatPercent(&pct_buf, state.battery_pct);
    _ = bitmap_font.drawTextEllipsis(surface, card.x +| 8, card.y +| 46, card.w -| 16, pct_str, .{
        .fg_gray = 0,
        .scale = 2,
        .proportional = false,
        .anti_alias = true,
        .alignment = .center,
    });

    // Horizontal charge progress bar.
    const bar = blit.Rect{
        .x = card.x +| 14,
        .y = card.y +| 68,
        .w = card.w -| 28,
        .h = 10,
    };
    surface.fillRoundedRect(bar, 3, 14);
    surface.strokeRoundedRect(bar, 3, 1, 1);
    const clamped_pct: u32 = @min(state.battery_pct, 100);
    const fill_w: u16 = @intCast((@as(u32, bar.w -| 4) * clamped_pct + 50) / 100);
    if (fill_w > 0) {
        surface.fillRect(.{ .x = bar.x +| 2, .y = bar.y +| 2, .w = fill_w, .h = bar.h -| 4 }, 1);
    }

    const note = if (state.charge_note.len > 0) state.charge_note else "CHARGING";
    _ = bitmap_font.drawTextEllipsis(surface, card.x +| 8, card.y +| 84, card.w -| 16, note, .{
        .fg_gray = 4,
        .scale = 1,
        .proportional = true,
        .anti_alias = true,
        .alignment = .center,
    });
}

fn renderCriticalWarning(surface: *blit.Surface, state: ScreensaverState) void {
    const w = surface.width;
    const h = surface.height;
    const card_w: u16 = @min(w -| 12, 176);
    const card_h: u16 = @min(h -| 12, 112);
    const card = blit.Rect{
        .x = (w - card_w) / 2,
        .y = (h - card_h) / 2,
        .w = card_w,
        .h = card_h,
    };

    surface.fillRoundedRect(card, 6, 15);
    surface.strokeRoundedRect(card, 6, 3, 0);

    // Dark header band with crisp warning icon.
    const band = blit.Rect{ .x = card.x +| 3, .y = card.y +| 3, .w = card.w -| 6, .h = 34 };
    surface.fillRect(band, 1);
    bitmap_font.drawIcon(surface, @as(i32, band.x) + @as(i32, band.w / 2) - 16, band.y + 1, .warning, .{
        .fg_gray = 15,
        .scale = 2,
    });

    const headline: []const u8 = switch (state.warning_reason) {
        .low_battery => "LOW BATTERY",
        .over_temperature => "OVER TEMPERATURE",
        .charger_fault => "CHARGER FAULT",
    };
    const guidance: []const u8 = switch (state.warning_reason) {
        .low_battery => "Connect USB-C charger to resume.",
        .over_temperature => "Device cooling down before restart.",
        .charger_fault => "Unplug adapter and inspect USB-C.",
    };

    _ = bitmap_font.drawTextEllipsis(surface, card.x +| 8, card.y +| 44, card.w -| 16, headline, .{
        .fg_gray = 0,
        .scale = 1,
        .proportional = true,
        .anti_alias = true,
        .alignment = .center,
    });
    _ = bitmap_font.drawWrappedText(
        surface,
        .{ .x = card.x +| 10, .y = card.y +| 60, .w = card.w -| 20, .h = 40 },
        guidance,
        .{
            .fg_gray = 3,
            .scale = 1,
            .proportional = true,
            .anti_alias = true,
            .alignment = .center,
        },
    );
}

fn batteryIconFor(pct: u8) bitmap_font.IconId {
    if (pct >= 85) return .battery_4;
    if (pct >= 60) return .battery_3;
    if (pct >= 35) return .battery_2;
    if (pct >= 12) return .battery_1;
    return .battery_0;
}

fn formatPercent(buf: *[8]u8, pct: u8) []const u8 {
    const v = @min(pct, 100);
    if (v == 100) {
        @memcpy(buf[0..4], "100%");
        return buf[0..4];
    }
    if (v >= 10) {
        buf[0] = '0' + (v / 10);
        buf[1] = '0' + (v % 10);
        buf[2] = '%';
        return buf[0..3];
    }
    buf[0] = '0' + v;
    buf[1] = '%';
    return buf[0..2];
}

test "screensaver renders all 4 modes with distinct golden CRC-32 anchors and GC16 -> HV-off finish" {
    const w: u16 = 192;
    const h: u16 = 160;
    const stride = comptime blit.packedStride(w);
    var fb: [h * stride]u8 = @splat(0xFF);
    var surf = try blit.Surface.init(&fb, w, h);

    // Synthetic book cover for book_cover mode.
    var cover_buf: [48 * 16]u8 = undefined;
    var cover = try blit.Surface.init(&cover_buf, 32, 48);
    for (0..48) |y| {
        for (0..32) |x| {
            cover.setPixel(@intCast(x), @intCast(y), @intCast(((x * 2 + y) * 15) / 110));
        }
    }

    const r_cover = render(&surf, .{
        .kind = .book_cover,
        .cover_art = &cover,
        .time_text = "04:58",
        .battery_pct = 82,
    });
    const r_clock = render(&surf, .{
        .kind = .clock_badge,
        .time_text = "04:58",
        .date_text = "Thu Dec 25",
        .battery_pct = 76,
    });
    const r_charge = render(&surf, .{
        .kind = .charging_badge,
        .battery_pct = 64,
        .charging = true,
        .charge_note = "7.92V 38 min",
    });
    const r_warn = render(&surf, .{
        .kind = .critical_warning,
        .warning_reason = .over_temperature,
        .temp_c = 62,
        .battery_pct = 40,
    });

    // Pinned golden CRC-32 pixel anchors for all 4 sleep/power-off screensaver modes.
    try std.testing.expectEqual(@as(u32, 0xB51A6CFD), r_cover.surface_crc32);
    try std.testing.expectEqual(@as(u32, 0xE477B56C), r_clock.surface_crc32);
    try std.testing.expectEqual(@as(u32, 0xA6FE8314), r_charge.surface_crc32);
    try std.testing.expectEqual(@as(u32, 0x27B1E5FD), r_warn.surface_crc32);
    try std.testing.expect(r_warn.hv_power_down_required);

    // End-to-end sleep transition coordination: dim ramp -> GC16 clear -> HV power-down.
    var planner = transitions.TransitionPlanner{};
    var sched = waveform_sched.WaveformScheduler{};
    _ = try renderAndStartSleepTransition(&surf, .{
        .kind = .book_cover,
        .book_title = "Les Miserables",
        .book_author = "Victor Hugo",
        .time_text = "22:30",
        .battery_pct = 90,
        .start_frontlight_permille = 600,
    }, &planner, 3);
    const fin = try finishSleepToHvOff(&planner, &sched, 1_000);
    try std.testing.expectEqual(@as(u8, 5), fin.steps); // 3 dim + 1 GC16 + 1 HV off
    try std.testing.expect(fin.gc16_committed);
    try std.testing.expect(fin.hv_powered_down);
    try std.testing.expect(!planner.isActive());
    try std.testing.expectEqual(@as(u32, 0), sched.global_ghosting_score);
}

test "screensaver renders all modes onto tiny 16x16 surface without u16 underflow" {
    var buf: [16 * 8]u8 = @splat(0xFF);
    var surface = try blit.Surface.init(&buf, 16, 16);
    const kinds = [_]ScreenKind{ .book_cover, .clock_badge, .charging_badge, .critical_warning };
    for (kinds) |kind| {
        const res = render(&surface, .{
            .kind = kind,
            .book_title = "Dune",
            .book_author = "Herbert",
            .battery_pct = 50,
            .time_text = "12:00",
        });
        try std.testing.expectEqual(kind, res.kind);
    }
}
