//! Native Zig unit tests for `apps/board/stand_alone/ereader` C-ABI logic.
//!
//! Copyright (c) 2026 Brighton Sikarskie
//! SPDX-License-Identifier: MIT

const std = @import("std");
const t = @import("er_types");
const zl = @import("zig_layout");

extern fn er_lowpower_init(ctx: ?*t.er_lp_ctx_t, cfg: ?*const t.er_lp_config_t) callconv(.c) t.ra8_err_t;
extern fn er_lowpower_set_enabled(ctx: ?*t.er_lp_ctx_t, enabled: bool) callconv(.c) t.ra8_err_t;
extern fn er_lowpower_toggle(ctx: ?*t.er_lp_ctx_t, out_enabled: ?*bool) callconv(.c) t.ra8_err_t;
extern fn er_lowpower_request_handoff(ctx: ?*t.er_lp_ctx_t) callconv(.c) t.ra8_err_t;
extern fn er_lowpower_tick_inputs(
    ctx: ?*t.er_lp_ctx_t,
    sw1_down: bool,
    sw2_down: bool,
    dt_ms: u32,
    user_activity: bool,
    out_action: ?*t.er_lp_input_action_t,
) callconv(.c) t.ra8_err_t;
extern fn er_lowpower_enter_hold(
    ctx: ?*t.er_lp_ctx_t,
    held_page: u32,
    fb_base: u32,
    fb_crc: u32,
    out_wake: ?*t.er_lp_wake_reason_t,
) callconv(.c) t.ra8_err_t;
extern fn er_lowpower_is_enabled(ctx: ?*const t.er_lp_ctx_t) callconv(.c) bool;
extern fn er_lowpower_state(ctx: ?*const t.er_lp_ctx_t) callconv(.c) t.er_lp_state_t;
extern fn er_lowpower_handoff_count(ctx: ?*const t.er_lp_ctx_t) callconv(.c) u32;

extern fn er_panel_next_refresh_mode(current: t.er_refresh_mode_t) callconv(.c) t.er_refresh_mode_t;
extern fn er_panel_refresh_mode_label(mode: t.er_refresh_mode_t) callconv(.c) [*:0]const u8;
extern fn er_panel_init(
    state: ?*t.er_panel_state_t,
    cfg: ?*const t.display_cfg_t,
    initial_mode: t.er_refresh_mode_t,
    clean_every: u16,
) callconv(.c) t.ra8_err_t;

extern fn er_render_accel_init(state: ?*t.er_render_accel_t, cfg: ?*const t.er_render_accel_cfg_t) callconv(.c) t.ra8_err_t;
extern fn er_render_accel_deinit(state: ?*t.er_render_accel_t) callconv(.c) t.ra8_err_t;

// Minimal host test stubs required to link `er_panel.o` and `er_render_accel.o` inside the standalone test binary.
pub export const ra8_gfx_font_8x16: u32 = 0;
export fn display_init(_: *const t.display_cfg_t, _: *?*t.display_handle_t) callconv(.c) t.ra8_err_t {
    return t.k_ra8_err_not_supported;
}
export fn display_pal_bind_glcdc(_: *?*t.display_handle_t, _: *const t.display_fb_cfg_t, _: *const t.ra8_glcdc_timing_t) callconv(.c) t.ra8_err_t {
    return t.k_ra8_err_not_supported;
}
export fn display_deinit(_: ?*const t.display_handle_t) callconv(.c) t.ra8_err_t {
    return t.k_ra8_ok;
}
export fn display_get_framebuffer(_: ?*const t.display_handle_t, _: *t.display_fb_t) callconv(.c) t.ra8_err_t {
    return t.k_ra8_err_not_supported;
}
export fn display_flush(_: ?*const t.display_handle_t, _: t.display_rect_t, _: t.display_refresh_hint_t) callconv(.c) t.ra8_err_t {
    return t.k_ra8_err_not_supported;
}
export fn display_get_caps(_: ?*const t.display_handle_t, _: *t.display_caps_t) callconv(.c) t.ra8_err_t {
    return t.k_ra8_err_not_supported;
}
export fn display_policy_init(_: *t.display_policy_t, _: t.display_policy_kind_t, _: u16) callconv(.c) t.ra8_err_t {
    return t.k_ra8_ok;
}
export fn display_policy_decide(_: *t.display_policy_t, _: t.display_turn_event_t, _: *t.display_policy_decision_t) callconv(.c) t.ra8_err_t {
    return t.k_ra8_err_not_supported;
}
export fn ra8_gfx_init_surface(_: *const anyopaque) callconv(.c) t.ra8_err_t {
    return t.k_ra8_err_not_supported;
}
export fn ra8_gfx_deinit() callconv(.c) t.ra8_err_t {
    return t.k_ra8_ok;
}
export fn ra8_gfx_clear(_: u32) callconv(.c) t.ra8_err_t {
    return t.k_ra8_err_not_supported;
}
export fn ra8_gfx_rect(_: i32, _: i32, _: i32, _: i32, _: u32, _: bool) callconv(.c) t.ra8_err_t {
    return t.k_ra8_err_not_supported;
}
export fn ra8_gfx_line(_: i32, _: i32, _: i32, _: i32, _: u32) callconv(.c) t.ra8_err_t {
    return t.k_ra8_err_not_supported;
}
export fn ra8_gfx_text_out(_: i32, _: i32, _: [*:0]const u8, _: *const anyopaque, _: u32, _: u32) callconv(.c) t.ra8_err_t {
    return t.k_ra8_err_not_supported;
}
export fn ra8_drw_mve_is_hardware_enabled() callconv(.c) bool {
    return false;
}
export fn ra8_drw_mve_convert_rect_to_rgb565(_: *const t.ra8_drw_mve_rect_conv_t) callconv(.c) t.ra8_err_t {
    return t.k_ra8_err_not_supported;
}
export fn ra8_gfx_set_accel(_: ?*const t.ra8_gfx_accel_t) callconv(.c) t.ra8_err_t {
    return t.k_ra8_ok;
}

const FakeLp = struct {
    var starts: u32 = 0;
    var parks: u32 = 0;
    var notifies: u32 = 0;
    var next_woken: u32 = 1;
    var wake_reason: t.er_lp_wake_reason_t = .next_page;
    var mbox: ?*t.er_lp_mailbox_t = null;

    fn reset(m: *t.er_lp_mailbox_t) void {
        starts = 0;
        parks = 0;
        notifies = 0;
        next_woken = 1;
        wake_reason = .next_page;
        m.* = .{};
        mbox = m;
    }

    fn startM33(_: usize, _: usize) callconv(.c) t.ra8_err_t {
        starts += 1;
        if (mbox) |m| {
            m.m33_sig = t.k_er_lp_m33_ready_sig;
        }
        return t.k_ra8_ok;
    }

    fn parkM85(_: u32, out_woken: *u32) callconv(.c) t.ra8_err_t {
        parks += 1;
        if (mbox) |m| {
            if (next_woken != 0) {
                m.turn_req +%= 1;
                m.wake_reason = @backingInt(wake_reason);
            }
        }
        out_woken.* = next_woken;
        return t.k_ra8_ok;
    }

    fn notifyCpu1() callconv(.c) t.ra8_err_t {
        notifies += 1;
        return t.k_ra8_ok;
    }
};

fn dummyDrwInit(_: *const t.ra8_drw_config_t, _: u16) callconv(.c) t.ra8_err_t {
    return t.k_ra8_ok;
}
fn dummyDrwFillRect(_: *const t.ra8_drw_rect_t) callconv(.c) t.ra8_err_t {
    return t.k_ra8_ok;
}
fn dummyDrwDeinit() callconv(.c) t.ra8_err_t {
    return t.k_ra8_ok;
}

test "er_types ABI struct sizes and offsets match C headers" {
    try std.testing.expectEqual(@as(usize, 48), @sizeOf(t.er_lp_mailbox_t));
    try std.testing.expectEqual(@as(usize, 44), @offsetOf(t.er_lp_mailbox_t, "auto_turn_polls"));
    try std.testing.expectEqual(@as(usize, 8), @offsetOf(t.er_lp_mailbox_t, "status"));
    try std.testing.expectEqual(@as(usize, 24), @offsetOf(t.er_lp_mailbox_t, "turn_req"));
    try std.testing.expect(@sizeOf(t.er_panel_state_t) > 0);
    try std.testing.expect(@sizeOf(t.er_lp_ctx_t) > 0);
    try std.testing.expect(@sizeOf(t.er_render_accel_t) > 0);
}

test "er_lowpower lifecycle, SW2 short/hold, and M33 handoff" {
    var mbox: t.er_lp_mailbox_t = .{};
    FakeLp.reset(&mbox);

    const cfg = t.er_lp_config_t{
        .mailbox = &mbox,
        .ops = .{
            .start_m33 = FakeLp.startM33,
            .park_m85 = FakeLp.parkM85,
            .notify_cpu1 = FakeLp.notifyCpu1,
        },
        .initial_fb_base = 0x6000_0000,
        .idle_threshold_ms = 100,
        .sw2_toggle_hold_ms = 500,
        .max_park_iters = 64,
        .auto_turn_polls = 0,
        .start_enabled = true,
    };

    var ctx: t.er_lp_ctx_t = .{};
    try std.testing.expectEqual(t.k_ra8_ok, er_lowpower_init(&ctx, &cfg));
    try std.testing.expectEqual(t.k_er_lp_mailbox_magic, mbox.magic);
    try std.testing.expectEqual(@as(u32, 1), FakeLp.starts);
    try std.testing.expect(er_lowpower_is_enabled(&ctx));
    try std.testing.expectEqual(t.er_lp_state_t.active, er_lowpower_state(&ctx));

    var action: t.er_lp_input_action_t = .none;
    try std.testing.expectEqual(t.k_ra8_ok, er_lowpower_tick_inputs(&ctx, false, false, 100, false, &action));
    try std.testing.expectEqual(t.er_lp_input_action_t.enter_hold, action);

    var wake: t.er_lp_wake_reason_t = .none;
    try std.testing.expectEqual(t.k_ra8_ok, er_lowpower_enter_hold(&ctx, 7, 0x6000_0000, 0xABCD_1234, &wake));
    try std.testing.expectEqual(t.er_lp_wake_reason_t.next_page, wake);
    try std.testing.expectEqual(@as(u32, 1), er_lowpower_handoff_count(&ctx));
    try std.testing.expectEqual(@as(u32, 7), mbox.held_page);

    try std.testing.expectEqual(t.k_ra8_ok, er_lowpower_tick_inputs(&ctx, false, true, 50, false, &action));
    try std.testing.expectEqual(t.er_lp_input_action_t.none, action);
    try std.testing.expectEqual(t.k_ra8_ok, er_lowpower_tick_inputs(&ctx, false, false, 16, false, &action));
    try std.testing.expectEqual(t.er_lp_input_action_t.sw2_short, action);

    var enabled_after: bool = true;
    try std.testing.expectEqual(t.k_ra8_ok, er_lowpower_toggle(&ctx, &enabled_after));
    try std.testing.expect(!enabled_after);
    try std.testing.expectEqual(t.er_lp_state_t.disabled, er_lowpower_state(&ctx));
    try std.testing.expectEqual(t.k_ra8_ok, er_lowpower_set_enabled(&ctx, true));
    try std.testing.expectEqual(t.k_ra8_ok, er_lowpower_request_handoff(&ctx));
}

test "er_lowpower validation guards" {
    var ctx: t.er_lp_ctx_t = .{};
    try std.testing.expectEqual(t.k_ra8_err_null_ptr, er_lowpower_init(null, null));
    try std.testing.expectEqual(t.k_ra8_err_not_initialized, er_lowpower_set_enabled(&ctx, true));
    try std.testing.expectEqual(t.k_ra8_err_not_initialized, er_lowpower_request_handoff(&ctx));
}

test "er_panel refresh mode transitions, labels, and guards" {
    try std.testing.expectEqual(t.er_refresh_mode_t.full, er_panel_next_refresh_mode(.fast));
    try std.testing.expectEqual(t.er_refresh_mode_t.fast_clean, er_panel_next_refresh_mode(.full));
    try std.testing.expectEqual(t.er_refresh_mode_t.fast, er_panel_next_refresh_mode(.fast_clean));
    try std.testing.expectEqualStrings("MODE: FAST", std.mem.span(er_panel_refresh_mode_label(.fast)));
    try std.testing.expectEqualStrings("MODE: FULL", std.mem.span(er_panel_refresh_mode_label(.full)));
    try std.testing.expectEqualStrings("MODE: FAST+CLEAN", std.mem.span(er_panel_refresh_mode_label(.fast_clean)));
    try std.testing.expectEqual(t.k_ra8_err_null_ptr, er_panel_init(null, null, .fast, 8));
}

test "er_render_accel validation guards" {
    var accel: t.er_render_accel_t = .{};
    var pixels: [64]u16 align(4) = @splat(0);
    const ops = t.er_render_drw_ops_t{
        .init = dummyDrwInit,
        .fill_rect = dummyDrwFillRect,
        .deinit = dummyDrwDeinit,
    };
    const bad_cfg = t.er_render_accel_cfg_t{
        .fb_pixels = &pixels,
        .fb_width_px = 0,
        .fb_height_px = 4,
        .fb_pitch_px = 4,
        .ops = &ops,
    };
    try std.testing.expectEqual(t.k_ra8_err_null_ptr, er_render_accel_init(null, null));
    try std.testing.expectEqual(t.k_ra8_err_invalid_arg, er_render_accel_init(&accel, &bad_cfg));
    try std.testing.expectEqual(t.k_ra8_err_not_initialized, er_render_accel_deinit(&accel));
}

test "ereader chapter zig_layout deterministic golden digest and pagination" {
    var arena_buf: [256 * 1024]u8 align(16) = undefined;
    const ch0 =
        "<html><head><style>" ++
        "h1 { text-align: center; } p { text-align: justify; }" ++
        "</style></head><body>" ++
        "<h1>Chapter I: Down the Rabbit-Hole</h1>" ++
        "<p>Alice was beginning to get very tired of sitting by her sister on the bank, " ++
        "and of having nothing to do: once or twice she had peeped into the book her sister " ++
        "was reading, but it had no pictures or conversations in it.</p>" ++
        "<p><a href=\"ch2.xhtml#pool\">Chapter II</a></p>" ++
        "</body></html>";

    const r1 = try zl.renderXhtml(&arena_buf, ch0, .{
        .layout = .{
            .viewport_w = 896,
            .viewport_h = 432,
            .defaults = .{ .font_px = 22 },
        },
    });
    const d1 = r1.display_list.digest64();
    try std.testing.expect(d1 != 0);
    try std.testing.expect(r1.display_list.pages.items.len >= 1);

    const r2 = try zl.renderXhtml(&arena_buf, ch0, .{
        .layout = .{
            .viewport_w = 896,
            .viewport_h = 432,
            .defaults = .{ .font_px = 22 },
        },
    });
    try std.testing.expectEqual(d1, r2.display_list.digest64());
}
