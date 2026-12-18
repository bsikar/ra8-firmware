// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_drw.c`.

const std = @import("std");
const c = @import("misc_part1_test_compat");
const soc = @import("soc_ra8");

const k_drw_probe_irqctl: u16 = 0xABCD;
const k_drw_probe_perfcount2: u32 = 0xCAFEBABE;
const k_drw_probe_perfcount1: u32 = 0xDEADBEEF;

const k_ra8_drw_test_fb_addr_lo: u32 = c.k_ra8_board_sdram_base;
const k_ra8_drw_test_pitch_px: u16 = 1024;
const k_ra8_drw_test_rect_color: u32 = 0xFFAA5500;
const k_ra8_drw_test_color2: u32 = 0x80112233;
const k_ra8_drw_test_status_seed: u32 = 0x000000FF;
const k_ra8_drw_test_cb_ctx_val: u32 = 0xCAFE;
const k_ra8_drw_test_color_key: u32 = 0x0000FF00;
const k_ra8_drw_test_pattern: u8 = 0xA5;
const k_ra8_drw_test_perf_budget: u32 = 256;
const k_ra8_drw_test_global_alpha: u8 = 0x80;

fn reg32(off: soc.drw.ra8_drw_off_t) *volatile u32 {
    return @ptrCast(soc.drw.ra8_drw_reg32(off));
}

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
}

fn makeCfg() c.ra8_drw_config_t {
    return .{
        .framebuffer_addr = k_ra8_drw_test_fb_addr_lo,
        .pitch_px = k_ra8_drw_test_pitch_px,
        .format = soc.drw.k_ra8_drw_writefmt_argb8888,
        .enable_caches = true,
        .enable_buffered_writes = true,
    };
}

test "drw init happy" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_init(&cfg));

    try std.testing.expectEqual(@as(u32, 0), reg32(soc.drw.k_ra8_drw_off_origin).*);
    try std.testing.expectEqual(@as(u32, cfg.pitch_px), reg32(soc.drw.k_ra8_drw_off_pitch).*);

    const ctl2 = reg32(soc.drw.k_ra8_drw_off_control2).*;
    const expected_ctl2: u32 = (@as(u32, soc.drw.k_ra8_drw_writefmt_argb8888) << soc.drw.k_ra8_drw_control2_writeformat_pos) |
        (@as(u32, soc.drw.k_ra8_drw_writealpha_pixel_cov) << soc.drw.k_ra8_drw_control2_writealpha_pos) |
        @as(u32, soc.drw.k_ra8_drw_control2_bdi);
    try std.testing.expectEqual(expected_ctl2, ctl2);
    try std.testing.expectEqual(
        @as(u32, soc.drw.k_ra8_drw_cachectl_cenablefx | soc.drw.k_ra8_drw_cachectl_cenabletx),
        reg32(soc.drw.k_ra8_drw_off_cachectl).*,
    );
    try std.testing.expectEqual(@as(u32, soc.drw.k_ra8_drw_dbwer_bwe), reg32(soc.drw.k_ra8_drw_off_dbwer).*);
}

test "drw init null cfg" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_drw_init(null));
}

test "drw init caches off, DBWER off" {
    prep();
    var cfg = makeCfg();
    cfg.enable_caches = false;
    cfg.enable_buffered_writes = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_init(&cfg));
    try std.testing.expectEqual(@as(u32, 0), reg32(soc.drw.k_ra8_drw_off_cachectl).*);
    try std.testing.expectEqual(@as(u32, 0), reg32(soc.drw.k_ra8_drw_off_dbwer).*);
}

test "drw deinit clears IRQs + callback" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_init(&cfg));
    reg32(soc.drw.k_ra8_drw_off_irqctl).* = k_drw_probe_irqctl;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_deinit());
    try std.testing.expectEqual(@as(u32, soc.drw.k_ra8_drw_irqctl_all_clr), reg32(soc.drw.k_ra8_drw_off_irqctl).*);
    try std.testing.expectEqual(@as(u32, 0), reg32(soc.drw.k_ra8_drw_off_cachectl).*);
    try std.testing.expectEqual(@as(u32, 0), reg32(soc.drw.k_ra8_drw_off_dbwer).*);
}

test "drw get_status reads seed" {
    prep();
    reg32(soc.drw.k_ra8_drw_off_status).* = k_ra8_drw_test_status_seed;

    var status: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_get_status(&status));
    try std.testing.expectEqual(k_ra8_drw_test_status_seed, status);
}

test "drw get_status null out" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_drw_get_status(null));
}

test "drw get_hwrevision" {
    prep();
    reg32(soc.drw.k_ra8_drw_off_hwrevision).* = soc.drw.k_ra8_drw_hwrev_reset_value;
    var rev: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_get_hwrevision(&rev));
    try std.testing.expectEqual(@as(u32, soc.drw.k_ra8_drw_hwrev_reset_value), rev);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_drw_get_hwrevision(null));
}

test "drw clear_status writes IRQCTL" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_clear_status(soc.drw.k_ra8_drw_irqctl_dlistirqclr));
    try std.testing.expectEqual(@as(u32, soc.drw.k_ra8_drw_irqctl_dlistirqclr), reg32(soc.drw.k_ra8_drw_off_irqctl).*);
}

test "drw set_irq_enables ORs W1C" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_set_irq_enables(soc.drw.k_ra8_drw_irqctl_all_en));
    const expected: u32 = @as(u32, soc.drw.k_ra8_drw_irqctl_all_en) | @as(u32, soc.drw.k_ra8_drw_irqctl_all_clr);
    try std.testing.expectEqual(expected, reg32(soc.drw.k_ra8_drw_off_irqctl).*);
}

var s_drw_cb_count: u32 = 0;
var s_drw_cb_last_status: u32 = 0;
var s_drw_cb_last_ctx: ?*anyopaque = null;

fn stubDrwCb(ctx: ?*anyopaque, status: u32) callconv(.c) void {
    s_drw_cb_count += 1;
    s_drw_cb_last_status = status;
    s_drw_cb_last_ctx = ctx;
}

test "drw attach + dispatch" {
    prep();
    s_drw_cb_count = 0;
    s_drw_cb_last_status = 0;
    s_drw_cb_last_ctx = null;

    const ctx: ?*anyopaque = @ptrFromInt(k_ra8_drw_test_cb_ctx_val);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_attach_handler(stubDrwCb, ctx));

    reg32(soc.drw.k_ra8_drw_off_status).* = soc.drw.k_ra8_drw_status_dlistirq;

    c.ra8_drw_dispatch();
    try std.testing.expectEqual(@as(u32, 1), s_drw_cb_count);
    try std.testing.expectEqual(@as(u32, soc.drw.k_ra8_drw_status_dlistirq), s_drw_cb_last_status);
    try std.testing.expectEqual(ctx, s_drw_cb_last_ctx);
    try std.testing.expectEqual(@as(u32, soc.drw.k_ra8_drw_irqctl_all_clr), reg32(soc.drw.k_ra8_drw_off_irqctl).*);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_attach_handler(null, null));
    c.ra8_drw_dispatch();
    try std.testing.expectEqual(@as(u32, 1), s_drw_cb_count);
}

test "drw wait_idle happy + timeout + zero budget" {
    prep();
    reg32(soc.drw.k_ra8_drw_off_status).* = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_wait_idle(k_ra8_drw_test_perf_budget));

    reg32(soc.drw.k_ra8_drw_off_status).* = soc.drw.k_ra8_drw_status_busyenum;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_drw_wait_idle(2));

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_drw_wait_idle(0));
}

test "drw power transition" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_enter_stop());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_exit_stop());
}

test "drw reset clears perf counters" {
    prep();
    reg32(soc.drw.k_ra8_drw_off_perfcount1).* = k_drw_probe_perfcount1;
    reg32(soc.drw.k_ra8_drw_off_perfcount2).* = k_drw_probe_perfcount2;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_reset());
    try std.testing.expectEqual(@as(u32, 0), reg32(soc.drw.k_ra8_drw_off_perfcount1).*);
    try std.testing.expectEqual(@as(u32, 0), reg32(soc.drw.k_ra8_drw_off_perfcount2).*);
}

test "drw cache_flush sets bits" {
    prep();
    reg32(soc.drw.k_ra8_drw_off_cachectl).* = soc.drw.k_ra8_drw_cachectl_all_en;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_cache_flush(true, true));
    const expected: u32 = @as(u32, soc.drw.k_ra8_drw_cachectl_all_en) | @as(u32, soc.drw.k_ra8_drw_cachectl_all_flush);
    try std.testing.expectEqual(expected, reg32(soc.drw.k_ra8_drw_off_cachectl).*);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_cache_flush(false, false));
}

test "drw set_gradient writes COLOR1+COLOR2" {
    prep();
    const g: c.ra8_drw_gradient_t = .{
        .color1_argb8888 = k_ra8_drw_test_rect_color,
        .color2_argb8888 = k_ra8_drw_test_color2,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_set_gradient(&g));
    try std.testing.expectEqual(k_ra8_drw_test_rect_color, reg32(soc.drw.k_ra8_drw_off_color1).*);
    try std.testing.expectEqual(k_ra8_drw_test_color2, reg32(soc.drw.k_ra8_drw_off_color2).*);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_drw_set_gradient(null));
}

test "drw set_pattern + enable bits" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_set_pattern(k_ra8_drw_test_pattern));
    try std.testing.expectEqual(@as(u32, k_ra8_drw_test_pattern), reg32(soc.drw.k_ra8_drw_off_pattern).*);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_set_pattern_enable(true, true));
    const ctl2 = reg32(soc.drw.k_ra8_drw_off_control2).*;
    try std.testing.expect((ctl2 & @as(u32, soc.drw.k_ra8_drw_control2_patternenable)) != 0);
    try std.testing.expect((ctl2 & @as(u32, soc.drw.k_ra8_drw_control2_patternsourcel5)) != 0);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_set_pattern_enable(false, false));
    const ctl2b = reg32(soc.drw.k_ra8_drw_off_control2).*;
    try std.testing.expect((ctl2b & @as(u32, soc.drw.k_ra8_drw_control2_patternenable)) == 0);
    try std.testing.expect((ctl2b & @as(u32, soc.drw.k_ra8_drw_control2_patternsourcel5)) == 0);
}

test "drw set_blend full source-over" {
    prep();
    const pre: c.ra8_drw_gradient_t = .{
        .color1_argb8888 = 0x00112233,
        .color2_argb8888 = 0,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_set_gradient(&pre));
    const b: c.ra8_drw_blend_t = .{
        .use_alpha_channel = true,
        .src_factor = true,
        .dst_factor = true,
        .src_invert = false,
        .dst_invert = false,
        .src_factor_alpha = true,
        .dst_factor_alpha = true,
        .src_invert_alpha = false,
        .dst_invert_alpha = true,
        .use_color2_dst = true,
        .global_alpha = k_ra8_drw_test_global_alpha,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_set_blend(&b));
    const ctl2 = reg32(soc.drw.k_ra8_drw_off_control2).*;
    try std.testing.expect((ctl2 & @as(u32, soc.drw.k_ra8_drw_control2_useacb)) != 0);
    try std.testing.expect((ctl2 & @as(u32, soc.drw.k_ra8_drw_control2_bsf)) != 0);
    try std.testing.expect((ctl2 & @as(u32, soc.drw.k_ra8_drw_control2_bdf)) != 0);
    try std.testing.expect((ctl2 & @as(u32, soc.drw.k_ra8_drw_control2_bdia)) != 0);
    try std.testing.expect((ctl2 & @as(u32, soc.drw.k_ra8_drw_control2_bc2)) != 0);

    const color1 = reg32(soc.drw.k_ra8_drw_off_color1).*;
    const expected: u32 = (@as(u32, k_ra8_drw_test_global_alpha) << 24) | 0x00112233;
    try std.testing.expectEqual(expected, color1);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_drw_set_blend(null));
}

test "drw set_color_key writes COLKEY + bit" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_set_color_key(k_ra8_drw_test_color_key, true));
    try std.testing.expectEqual(k_ra8_drw_test_color_key, reg32(soc.drw.k_ra8_drw_off_colkey).*);
    const ctl2 = reg32(soc.drw.k_ra8_drw_off_control2).*;
    try std.testing.expect((ctl2 & @as(u32, soc.drw.k_ra8_drw_control2_colkeyenable)) != 0);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_set_color_key(0, false));
    const ctl2b = reg32(soc.drw.k_ra8_drw_off_control2).*;
    try std.testing.expect((ctl2b & @as(u32, soc.drw.k_ra8_drw_control2_colkeyenable)) == 0);
}
