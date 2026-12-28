//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Runtime-control tests for the ra8_pdg driver.

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const t_out_unset: u8 = 0xFF;
const ra8_pdg_test_ch_first: u8 = 0;
const ra8_pdg_test_ch_bad: u8 = 4;
const ra8_pdg_test_code_lo: u8 = 0x05;
const ra8_pdg_test_code_hi: u8 = 0x42;
const ra8_pdg_test_mask_all: u8 = 0x0F;
const ra8_pdg_test_mask_one: u8 = 0x01;

const ra8_pdg_test_clk_low_band: u32 = 100_000_000;
const ra8_pdg_test_clk_high_band: u32 = 250_000_000;
const ra8_pdg_test_clk_overlap: u32 = 158_000_000;
const ra8_pdg_test_clk_too_low: u32 = 50_000_000;
const ra8_pdg_test_clk_too_high: u32 = 400_000_000;
const ra8_pdg_test_clk_pclka: u32 = 200_000_000;

var pdg_cb_count: u32 = 0;
var pdg_cb_last_ctx: ?*anyopaque = null;

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    pdg_cb_count = 0;
    pdg_cb_last_ctx = null;
}

fn makeCfg() ht.Ra8PdgConfig {
    return .{
        .frange = soc.pdg.ra8_pdg_frange_80_160_mhz,
        .channel_mask = ra8_pdg_test_mask_all,
        .auto_tune = 0,
        .gptclk_hz = 0,
    };
}

fn stubPdgCb(ctx: ?*anyopaque) callconv(.c) void {
    pdg_cb_count += 1;
    pdg_cb_last_ctx = ctx;
}

test "pdg power transition" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_init(&cfg));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_enter_stop(ra8_pdg_test_ch_first));
    const reg = soc.pdg.ra8_pdg();
    const shift: u4 = @intCast(soc.pdg.ra8_pdg_gtdlycr2_shift_dlyen + ra8_pdg_test_ch_first);
    const bit: u16 = @as(u16, 1) << shift;
    try std.testing.expect((reg.*.GTDLYCR2 & bit) != 0);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_exit_stop(ra8_pdg_test_ch_first));
    try std.testing.expect((reg.*.GTDLYCR2 & bit) == 0);

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_pdg_enter_stop(ra8_pdg_test_ch_bad));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_pdg_exit_stop(ra8_pdg_test_ch_bad));
}

test "pdg channel_bypass_set" {
    prep();
    try std.testing.expectEqual(fw_core.err.not_initialized, hal.direct.ra8_pdg_channel_bypass_set(ra8_pdg_test_ch_first, 1));

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_init(&cfg));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_channel_bypass_set(ra8_pdg_test_ch_first, 0));
    const reg = soc.pdg.ra8_pdg();
    const shift: u4 = @intCast(soc.pdg.ra8_pdg_gtdlycr2_shift_dlybs + ra8_pdg_test_ch_first);
    const bs_bit: u16 = @as(u16, 1) << shift;
    try std.testing.expect((reg.*.GTDLYCR2 & bs_bit) == 0);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_channel_bypass_set(ra8_pdg_test_ch_first, 1));
    try std.testing.expect((reg.*.GTDLYCR2 & bs_bit) != 0);

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_pdg_channel_bypass_set(ra8_pdg_test_ch_bad, 1));
}

test "pdg pin_disable" {
    prep();
    try std.testing.expectEqual(fw_core.err.not_initialized, hal.direct.ra8_pdg_pin_disable(ra8_pdg_test_ch_first, ht.ra8_pdg_pin_a));

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_init(&cfg));

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_pdg_set_delay(ra8_pdg_test_ch_first, ht.ra8_pdg_pin_a, ht.ra8_pdg_edge_rising, ra8_pdg_test_code_lo),
    );
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_pdg_set_delay(ra8_pdg_test_ch_first, ht.ra8_pdg_pin_a, ht.ra8_pdg_edge_falling, ra8_pdg_test_code_hi),
    );
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_pin_disable(ra8_pdg_test_ch_first, ht.ra8_pdg_pin_a));

    var got: u8 = t_out_unset;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_pdg_get_delay(ra8_pdg_test_ch_first, ht.ra8_pdg_pin_a, ht.ra8_pdg_edge_rising, &got),
    );
    try std.testing.expectEqual(@as(u8, 0), got);

    got = t_out_unset;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_pdg_get_delay(ra8_pdg_test_ch_first, ht.ra8_pdg_pin_a, ht.ra8_pdg_edge_falling, &got),
    );
    try std.testing.expectEqual(@as(u8, 0), got);

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_pdg_pin_disable(ra8_pdg_test_ch_bad, ht.ra8_pdg_pin_a));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_pdg_pin_disable(ra8_pdg_test_ch_first, @as(ht.Ra8PdgPin, 0xFF)));
}

test "pdg status read + clear" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_init(&cfg));

    var st: u16 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_get_status(&st));
    try std.testing.expect((st & @as(u16, @intCast(ht.ra8_pdg_status_dll_locked))) != 0);

    const reg = soc.pdg.ra8_pdg();
    reg.*.GTDLYCR |= @as(u16, @intCast(soc.pdg.ra8_pdg_gtdlycr_mask_dlyrst));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_clear_status(@intCast(ht.ra8_pdg_status_in_reset)));
    try std.testing.expect((reg.*.GTDLYCR & @as(u16, @intCast(soc.pdg.ra8_pdg_gtdlycr_mask_dlyrst))) == 0);

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_pdg_get_status(null));
}

test "pdg status_full snapshot" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_init(&cfg));

    const ch_one: u8 = 1;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_enter_stop(ch_one));

    var st: ht.Ra8PdgStatusFull = .{};
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_get_status_full(&st));
    try std.testing.expectEqual(@as(u8, 1), st.dll_enabled);
    try std.testing.expectEqual(@as(u8, 0), st.in_reset);
    try std.testing.expectEqual(soc.pdg.ra8_pdg_frange_80_160_mhz, st.frange);
    try std.testing.expectEqual(@as(u8, 1), st.per_channel_bypass_off[ra8_pdg_test_ch_first]);
    try std.testing.expectEqual(@as(u8, 1), st.per_channel_powered[ra8_pdg_test_ch_first]);
    try std.testing.expectEqual(@as(u8, 0), st.per_channel_powered[ch_one]);

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_pdg_get_status_full(null));
}

test "pdg pick_frange" {
    prep();

    var f: soc.pdg.Ra8PdgFrange = @as(soc.pdg.Ra8PdgFrange, t_out_unset);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_pick_frange(ra8_pdg_test_clk_low_band, &f));
    try std.testing.expectEqual(soc.pdg.ra8_pdg_frange_80_160_mhz, f);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_pick_frange(ra8_pdg_test_clk_high_band, &f));
    try std.testing.expectEqual(soc.pdg.ra8_pdg_frange_155_300_mhz, f);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_pick_frange(ra8_pdg_test_clk_overlap, &f));
    try std.testing.expectEqual(soc.pdg.ra8_pdg_frange_80_160_mhz, f);

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_pdg_pick_frange(1, null));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_pdg_pick_frange(0, &f));
    try std.testing.expectEqual(fw_core.err.out_of_range, hal.direct.ra8_pdg_pick_frange(ra8_pdg_test_clk_too_low, &f));
    try std.testing.expectEqual(fw_core.err.out_of_range, hal.direct.ra8_pdg_pick_frange(ra8_pdg_test_clk_too_high, &f));
}

test "pdg set_frange runtime switch" {
    prep();
    try std.testing.expectEqual(fw_core.err.not_initialized, hal.direct.ra8_pdg_set_frange(soc.pdg.ra8_pdg_frange_155_300_mhz));

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_init(&cfg));

    const reg = soc.pdg.ra8_pdg();
    const expect2: u16 = reg.*.GTDLYCR2;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_set_frange(soc.pdg.ra8_pdg_frange_155_300_mhz));

    const f: u16 = (reg.*.GTDLYCR & @as(u16, @intCast(soc.pdg.ra8_pdg_gtdlycr_mask_frange))) >>
        @intCast(soc.pdg.ra8_pdg_gtdlycr_shift_frange);
    try std.testing.expectEqual(@as(u16, @intCast(soc.pdg.ra8_pdg_frange_155_300_mhz)), f);
    try std.testing.expect((reg.*.GTDLYCR & @as(u16, @intCast(soc.pdg.ra8_pdg_gtdlycr_mask_dllen))) != 0);
    try std.testing.expect((reg.*.GTDLYCR & @as(u16, @intCast(soc.pdg.ra8_pdg_gtdlycr_mask_dlyrst))) == 0);
    try std.testing.expectEqual(expect2, reg.*.GTDLYCR2);

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_pdg_set_frange(@as(soc.pdg.Ra8PdgFrange, 0xFF)));
}

test "pdg bind / unbind gpt channel" {
    prep();
    try std.testing.expectEqual(fw_core.err.not_initialized, hal.direct.ra8_pdg_bind_gpt_channel(ra8_pdg_test_ch_first));

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_init(&cfg));

    const gpt = soc.gpt.ra8_gpt(ra8_pdg_test_ch_first);
    try std.testing.expect(gpt != null);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_bind_gpt_channel(ra8_pdg_test_ch_first));
    try std.testing.expectEqual(@as(u32, 0xA500), gpt.?.*.GTWP);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_unbind_gpt_channel(ra8_pdg_test_ch_first));
    try std.testing.expectEqual(@as(u32, 0xA501), gpt.?.*.GTWP);

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_pdg_bind_gpt_channel(ra8_pdg_test_ch_bad));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_pdg_unbind_gpt_channel(ra8_pdg_test_ch_bad));
}

test "pdg check_constraints (HUM Ch 23.4.2)" {
    prep();

    const gtpr: u32 = 100;
    try std.testing.expectEqual(
        fw_core.err.invalid_state,
        hal.direct.ra8_pdg_check_constraints(ht.ra8_pdg_wave_saw, ht.ra8_pdg_dir_up, 99, gtpr),
    );
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_pdg_check_constraints(ht.ra8_pdg_wave_saw, ht.ra8_pdg_dir_up, 50, gtpr),
    );

    try std.testing.expectEqual(
        fw_core.err.invalid_state,
        hal.direct.ra8_pdg_check_constraints(ht.ra8_pdg_wave_saw, ht.ra8_pdg_dir_down, 1, gtpr),
    );
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_pdg_check_constraints(ht.ra8_pdg_wave_saw, ht.ra8_pdg_dir_down, 50, gtpr),
    );

    try std.testing.expectEqual(
        fw_core.err.invalid_state,
        hal.direct.ra8_pdg_check_constraints(ht.ra8_pdg_wave_triangle, ht.ra8_pdg_dir_down, 2, gtpr),
    );
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_pdg_check_constraints(ht.ra8_pdg_wave_triangle, ht.ra8_pdg_dir_up, 1, gtpr),
    );

    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_pdg_check_constraints(@as(ht.Ra8PdgWaveMode, 0xFF), ht.ra8_pdg_dir_up, 1, gtpr),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_pdg_check_constraints(ht.ra8_pdg_wave_saw, @as(ht.Ra8PdgCountDir, 0xFF), 1, gtpr),
    );
}

test "pdg required_write_ns (HUM Ch 23.4.3)" {
    prep();
    var ns: u32 = 0;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_pdg_required_write_ns(ra8_pdg_test_clk_pclka, ra8_pdg_test_clk_low_band, &ns),
    );
    try std.testing.expectEqual(@as(u32, 70), ns);

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_pdg_required_write_ns(1, 1, null));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_pdg_required_write_ns(0, 1, &ns));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_pdg_required_write_ns(1, 0, &ns));
}

test "pdg attach + dispatch" {
    prep();

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_attach_handler(stubPdgCb, @ptrFromInt(0xCAFE)));
    hal.direct.ra8_pdg_dispatch();
    try std.testing.expectEqual(@as(u32, 1), pdg_cb_count);
    try std.testing.expectEqual(@as(usize, 0xCAFE), @intFromPtr(pdg_cb_last_ctx));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_attach_handler(null, null));
    hal.direct.ra8_pdg_dispatch();
    try std.testing.expectEqual(@as(u32, 1), pdg_cb_count);
}

test "pdg capture_start happy" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_init(&cfg));
    pdg_cb_count = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_attach_handler(stubPdgCb, @ptrFromInt(0xBEEF)));

    const entries = [_]ht.Ra8PdgDelayEntry{.{
        .channel = ra8_pdg_test_ch_first,
        .pin = ht.ra8_pdg_pin_a,
        .edge = ht.ra8_pdg_edge_rising,
        .code = ra8_pdg_test_code_hi,
    }};
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_capture_start(&entries, 1));
    try std.testing.expectEqual(@as(u32, 1), pdg_cb_count);
    try std.testing.expectEqual(@as(u16, ra8_pdg_test_code_hi), soc.pdg.ra8_pdg().*.GTDLYR[ra8_pdg_test_ch_first].A);
}

test "pdg capture_start NULL buf" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_init(&cfg));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_pdg_capture_start(null, 1));
}

test "pdg capture_start zero len" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_init(&cfg));
    const entries = [_]ht.Ra8PdgDelayEntry{.{
        .channel = 0,
        .pin = ht.ra8_pdg_pin_a,
        .edge = ht.ra8_pdg_edge_rising,
        .code = 0,
    }};
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_pdg_capture_start(&entries, 0));
}

test "pdg capture_start bad entry" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_init(&cfg));
    const bad = [_]ht.Ra8PdgDelayEntry{.{
        .channel = ra8_pdg_test_ch_bad,
        .pin = ht.ra8_pdg_pin_a,
        .edge = ht.ra8_pdg_edge_rising,
        .code = 0,
    }};
    try std.testing.expect(hal.direct.ra8_pdg_capture_start(&bad, 1) != fw_core.err.ok);
}

test "pdg capture_stop" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_init(&cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_capture_stop());
}

test "pdg capture_start without handler" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_init(&cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_attach_handler(null, null));
    pdg_cb_count = 0;

    const entries = [_]ht.Ra8PdgDelayEntry{.{
        .channel = ra8_pdg_test_ch_first,
        .pin = ht.ra8_pdg_pin_b,
        .edge = ht.ra8_pdg_edge_falling,
        .code = 0x10,
    }};
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_capture_start(&entries, 1));
    try std.testing.expectEqual(@as(u32, 0), pdg_cb_count);
}

test "pdg deinit" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_init(&cfg));

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_pdg_set_delay(ra8_pdg_test_ch_first, ht.ra8_pdg_pin_a, ht.ra8_pdg_edge_rising, ra8_pdg_test_code_hi),
    );
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_deinit());

    const reg = soc.pdg.ra8_pdg();
    try std.testing.expect((reg.*.GTDLYCR & @as(u16, @intCast(soc.pdg.ra8_pdg_gtdlycr_mask_dllen))) == 0);
    try std.testing.expect((reg.*.GTDLYCR & @as(u16, @intCast(soc.pdg.ra8_pdg_gtdlycr_mask_dlyrst))) != 0);
    try std.testing.expectEqual(@as(u16, 0), reg.*.GTDLYCR2);
    try std.testing.expectEqual(@as(u16, 0), reg.*.GTDLYR[ra8_pdg_test_ch_first].A);
}

test "pdg MC/DC: check_constraints mode + dir 2-cond rejects" {
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_pdg_check_constraints(ht.ra8_pdg_wave_saw, ht.ra8_pdg_dir_down, 100, 200),
    );
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_pdg_check_constraints(ht.ra8_pdg_wave_triangle, ht.ra8_pdg_dir_up, 100, 200),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_pdg_check_constraints(@as(ht.Ra8PdgWaveMode, 0xFF), ht.ra8_pdg_dir_up, 100, 200),
    );

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_pdg_check_constraints(ht.ra8_pdg_wave_saw, ht.ra8_pdg_dir_up, 100, 200),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_pdg_check_constraints(ht.ra8_pdg_wave_saw, @as(ht.Ra8PdgCountDir, 0xFF), 100, 200),
    );
}

test "pdg MC/DC: set_delay_batch count == 0 || count > slot_count" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_init(&cfg));

    const one = [_]ht.Ra8PdgDelayEntry{.{
        .channel = ra8_pdg_test_ch_first,
        .pin = ht.ra8_pdg_pin_a,
        .edge = ht.ra8_pdg_edge_rising,
        .code = ra8_pdg_test_code_lo,
    }};
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_set_delay_batch(&one, 1));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_pdg_set_delay_batch(&one, 0));
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_pdg_set_delay_batch(&one, @intCast(soc.pdg.ra8_pdg_slot_count + 1)),
    );
}

test "pdg MC/DC: pin_disable pin != A && pin != B" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_init(&cfg));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_pin_disable(ra8_pdg_test_ch_first, ht.ra8_pdg_pin_a));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_pin_disable(ra8_pdg_test_ch_first, ht.ra8_pdg_pin_b));
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_pdg_pin_disable(ra8_pdg_test_ch_first, @as(ht.Ra8PdgPin, 0xFE)),
    );
}

test "pdg MC/DC: validate_cfg auto-tune gptclk band" {
    prep();
    var cfg: ht.Ra8PdgConfig = .{
        .frange = soc.pdg.ra8_pdg_frange_80_160_mhz,
        .channel_mask = ra8_pdg_test_mask_one,
        .auto_tune = 1,
        .gptclk_hz = ra8_pdg_test_clk_low_band,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_init(&cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_deinit());

    cfg.gptclk_hz = ra8_pdg_test_clk_too_low;
    try std.testing.expectEqual(fw_core.err.out_of_range, hal.direct.ra8_pdg_init(&cfg));

    cfg.gptclk_hz = ra8_pdg_test_clk_too_high;
    try std.testing.expectEqual(fw_core.err.out_of_range, hal.direct.ra8_pdg_init(&cfg));
}
