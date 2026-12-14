// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_bkup_tamper.c`.

const std = @import("std");
const c = @import("c");
const soc = @import("soc_ra8");

const k_bkup_field_invalid: u8 = 0xFF;

const k_ra8_bkup_test_word_first: u8 = 0;
const k_ra8_bkup_test_word_mid: u8 = 7;
const k_ra8_bkup_test_word_last: u8 = 31;
const k_ra8_bkup_test_word_bad: u8 = 32;
const k_ra8_bkup_test_word_huge: u8 = 200;
const k_ra8_bkup_test_byte_first: u16 = 0;
const k_ra8_bkup_test_byte_mid: u16 = 64;
const k_ra8_bkup_test_byte_last: u16 = 127;
const k_ra8_bkup_test_byte_bad: u16 = 128;
const k_ra8_bkup_test_byte_huge: u16 = 999;
const k_ra8_bkup_test_chan_bad: u32 = 3;
const k_ra8_bkup_test_nc_width_bad: u32 = 8;
const k_ra8_bkup_test_saba_aligned: u16 = 0x40;
const k_ra8_bkup_test_saba_unalign: u16 = 0x41;
const k_ra8_bkup_test_saba_max_ok: u16 = 0xFFE0;

const k_ra8_bkup_test_pattern_a: u32 = 0xDEADBEEF;
const k_ra8_bkup_test_pattern_b: u32 = 0x12345678;
const k_ra8_bkup_test_bbfsar_value: u32 = 0x53;
const k_ra8_bkup_test_bbfsar_bad: u32 = 0x80;

const k_ra8_bkup_test_byte_pat_a: u8 = 0x5A;
const k_ra8_bkup_test_byte_pat_b: u8 = 0xA5;

var s_bkup_cb_count: u32 = 0;
var s_bkup_cb_last_flags: u8 = 0;
var s_bkup_cb_last_ctx: ?*anyopaque = null;

fn stubBkupCb(ctx: ?*anyopaque, tamper_flags: u8) callconv(.c) void {
    s_bkup_cb_count += 1;
    s_bkup_cb_last_flags = tamper_flags;
    s_bkup_cb_last_ctx = ctx;
}

fn makeCfg() c.ra8_bkup_config_t {
    return .{
        .vdet_level = c.k_ra8_bkup_vdet_2p10v,
        .enable_switch = true,
        .enable_backup = true,
    };
}

fn makeChanCfg(ien: bool, ie: bool, ce: bool, ze: bool, edge: c.ra8_bkup_edge_t) c.ra8_bkup_tamper_chan_cfg_t {
    return .{
        .input_enable = ien,
        .noise_canceller_en = true,
        .edge = edge,
        .irq_enable = ie,
        .clear_backup = ce,
        .zeroize_huk = ze,
        .capture_src = c.k_ra8_bkup_capture_src_vbtadf,
    };
}

fn makeTamperCfg() c.ra8_bkup_tamper_config_t {
    return .{
        .nc_width = c.k_ra8_bkup_nc_width_64hz,
        .channels = .{
            makeChanCfg(true, true, true, false, c.k_ra8_bkup_edge_falling),
            makeChanCfg(true, true, false, true, c.k_ra8_bkup_edge_rising),
            makeChanCfg(false, false, true, true, c.k_ra8_bkup_edge_falling),
        },
    };
}

fn prep() void {
    c.ra8_fake_mmap_reset();
    s_bkup_cb_count = 0;
    s_bkup_cb_last_flags = 0;
    s_bkup_cb_last_ctx = null;
    _ = c.ra8_bkup_attach_handler(null, null);
}

test "bkup word read/write roundtrip" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_init(&cfg));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_write_word(k_ra8_bkup_test_word_first, k_ra8_bkup_test_pattern_a));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_write_word(k_ra8_bkup_test_word_mid, k_ra8_bkup_test_pattern_b));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_write_word(k_ra8_bkup_test_word_last, k_ra8_bkup_test_pattern_a));

    var v: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_read_word(k_ra8_bkup_test_word_first, &v));
    try std.testing.expectEqual(k_ra8_bkup_test_pattern_a, v);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_read_word(k_ra8_bkup_test_word_mid, &v));
    try std.testing.expectEqual(k_ra8_bkup_test_pattern_b, v);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_read_word(k_ra8_bkup_test_word_last, &v));
    try std.testing.expectEqual(k_ra8_bkup_test_pattern_a, v);
}

test "bkup word bad args" {
    prep();
    var v: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_bkup_read_word(k_ra8_bkup_test_word_bad, &v));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_bkup_read_word(k_ra8_bkup_test_word_huge, &v));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_bkup_read_word(k_ra8_bkup_test_word_first, null));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_bkup_write_word(k_ra8_bkup_test_word_bad, k_ra8_bkup_test_pattern_a),
    );
}

test "bkup RA8FW-254: init arms VBTBER.VBAE for VBTBKRn access" {
    prep();
    var cfg = makeCfg();
    cfg.enable_backup = true;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_init(&cfg));
    try std.testing.expect((soc.bkup.ra8_bkup_vbtber().* & @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtber_mask_vbae))) != 0);

    var v: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_write_word(k_ra8_bkup_test_word_mid, k_ra8_bkup_test_pattern_a));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_read_word(k_ra8_bkup_test_word_mid, &v));
    try std.testing.expectEqual(k_ra8_bkup_test_pattern_a, v);

    cfg.enable_backup = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_init(&cfg));
    try std.testing.expect((soc.bkup.ra8_bkup_vbtber().* & @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtber_mask_vbae))) == 0);
}

test "bkup byte read/write roundtrip" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_init(&cfg));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_write_byte(k_ra8_bkup_test_byte_first, k_ra8_bkup_test_byte_pat_a));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_write_byte(k_ra8_bkup_test_byte_mid, k_ra8_bkup_test_byte_pat_b));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_write_byte(k_ra8_bkup_test_byte_last, k_ra8_bkup_test_byte_pat_a));

    var b: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_read_byte(k_ra8_bkup_test_byte_first, &b));
    try std.testing.expectEqual(k_ra8_bkup_test_byte_pat_a, b);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_read_byte(k_ra8_bkup_test_byte_mid, &b));
    try std.testing.expectEqual(k_ra8_bkup_test_byte_pat_b, b);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_read_byte(k_ra8_bkup_test_byte_last, &b));
    try std.testing.expectEqual(k_ra8_bkup_test_byte_pat_a, b);
}

test "bkup byte bad args" {
    prep();
    var b: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_bkup_read_byte(k_ra8_bkup_test_byte_bad, &b));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_bkup_read_byte(k_ra8_bkup_test_byte_huge, &b));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_bkup_read_byte(k_ra8_bkup_test_byte_first, null));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_bkup_write_byte(k_ra8_bkup_test_byte_bad, k_ra8_bkup_test_byte_pat_a),
    );
}

test "bkup zero_all" {
    prep();
    for (0..soc.bkup.k_ra8_bkup_reg_count) |i| {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_write_byte(@intCast(i), k_ra8_bkup_test_byte_pat_a));
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_zero_all());
    for (0..soc.bkup.k_ra8_bkup_reg_count) |i| {
        var b: u8 = k_bkup_field_invalid;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_read_byte(@intCast(i), &b));
        try std.testing.expectEqual(@as(u8, 0), b);
    }
}

test "bkup tamper_init happy" {
    prep();
    soc.bkup.ra8_bkup_vbtadsr().* = @intCast(soc.bkup.k_ra8_bkup_vbtadsr_mask_all);

    const cfg = makeTamperCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_tamper_init(&cfg));

    const expected_ictlr: u8 =
        @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtictlr_mask_vch0inen)) |
        @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtictlr_mask_vch1inen));
    try std.testing.expectEqual(expected_ictlr, soc.bkup.ra8_bkup_vbtictlr().*);

    const expected_ictlr2: u8 =
        @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtictlr2_mask_nce_all)) |
        @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtictlr2_mask_vch1eg));
    try std.testing.expectEqual(expected_ictlr2, soc.bkup.ra8_bkup_vbtictlr2().*);

    try std.testing.expectEqual(@as(u8, @intCast(c.k_ra8_bkup_nc_width_64hz)), soc.bkup.ra8_bkup_vbtncwcr().*);

    const expected_adcr1: u8 =
        @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtadcr1_mask_vbtadie0)) |
        @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtadcr1_mask_vbtadie1)) |
        @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtadcr1_mask_vbtadce0)) |
        @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtadcr1_mask_vbtadce2));
    try std.testing.expectEqual(expected_adcr1, soc.bkup.ra8_bkup_vbtadcr1().*);

    try std.testing.expectEqual(@as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtadcr2_mask_all)), soc.bkup.ra8_bkup_vbtadcr2().*);

    const expected_adcr3: u8 =
        @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtadcr3_mask_vbtadze1)) |
        @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtadcr3_mask_vbtadze2));
    try std.testing.expectEqual(expected_adcr3, soc.bkup.ra8_bkup_vbtadcr3().*);

    try std.testing.expectEqual(@as(u8, 0), soc.bkup.ra8_bkup_vbtadsr().*);
}

test "bkup tamper_init bad args" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_bkup_tamper_init(null));

    var cfg = makeTamperCfg();
    cfg.nc_width = @intCast(k_ra8_bkup_test_nc_width_bad);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_bkup_tamper_init(&cfg));

    cfg = makeTamperCfg();
    cfg.channels[1].edge = @intCast(k_bkup_field_invalid);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_bkup_tamper_init(&cfg));

    cfg = makeTamperCfg();
    cfg.channels[2].capture_src = @intCast(k_bkup_field_invalid);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_bkup_tamper_init(&cfg));
}

test "bkup tamper_disable" {
    prep();
    soc.bkup.ra8_bkup_vbtictlr().* = @intCast(soc.bkup.k_ra8_bkup_vbtictlr_mask_all);
    soc.bkup.ra8_bkup_vbtictlr2().* = k_bkup_field_invalid;
    soc.bkup.ra8_bkup_vbtadsr().* = @intCast(soc.bkup.k_ra8_bkup_vbtadsr_mask_all);
    soc.bkup.ra8_bkup_vbtadcr1().* = k_bkup_field_invalid;
    soc.bkup.ra8_bkup_vbtadcr2().* = @intCast(soc.bkup.k_ra8_bkup_vbtadcr2_mask_all);
    soc.bkup.ra8_bkup_vbtadcr3().* = @intCast(soc.bkup.k_ra8_bkup_vbtadcr3_mask_all);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_tamper_disable());

    try std.testing.expectEqual(@as(u8, 0), soc.bkup.ra8_bkup_vbtictlr().*);
    try std.testing.expectEqual(@as(u8, 0), soc.bkup.ra8_bkup_vbtictlr2().*);
    try std.testing.expectEqual(@as(u8, 0), soc.bkup.ra8_bkup_vbtadsr().*);
    try std.testing.expectEqual(@as(u8, 0), soc.bkup.ra8_bkup_vbtadcr1().*);
    try std.testing.expectEqual(@as(u8, 0), soc.bkup.ra8_bkup_vbtadcr2().*);
    try std.testing.expectEqual(@as(u8, 0), soc.bkup.ra8_bkup_vbtadcr3().*);
}

test "bkup read_input" {
    prep();
    soc.bkup.ra8_bkup_vbtimonr().* =
        @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtimonr_mask_vch0mon)) |
        @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtimonr_mask_vch2mon));

    var high: bool = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_read_input(c.k_ra8_bkup_chan_rtcic0, &high));
    try std.testing.expect(high);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_read_input(c.k_ra8_bkup_chan_rtcic1, &high));
    try std.testing.expect(!high);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_read_input(c.k_ra8_bkup_chan_rtcic2, &high));
    try std.testing.expect(high);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_bkup_read_input(c.k_ra8_bkup_chan_rtcic0, null));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_bkup_read_input(@intCast(k_ra8_bkup_test_chan_bad), &high),
    );
}

test "bkup set_input_enable" {
    prep();
    soc.bkup.ra8_bkup_vbtictlr().* = 0;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_set_input_enable(c.k_ra8_bkup_chan_rtcic1, true));
    try std.testing.expect((soc.bkup.ra8_bkup_vbtictlr().* & @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtictlr_mask_vch1inen))) != 0);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_set_input_enable(c.k_ra8_bkup_chan_rtcic1, false));
    try std.testing.expectEqual(@as(u8, 0), soc.bkup.ra8_bkup_vbtictlr().*);

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_bkup_set_input_enable(@intCast(k_ra8_bkup_test_chan_bad), true),
    );
}

test "bkup voltage_monitor" {
    prep();
    var en: bool = true;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_get_voltage_monitor_enabled(&en));
    try std.testing.expect(!en);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_set_voltage_monitor(true));
    try std.testing.expectEqual(@as(u8, @intCast(soc.bkup.k_ra8_bkup_vbattmnselr_mask_vbtmnsel)), soc.bkup.ra8_bkup_vbattmnselr().*);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_get_voltage_monitor_enabled(&en));
    try std.testing.expect(en);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_set_voltage_monitor(false));
    try std.testing.expectEqual(@as(u8, 0), soc.bkup.ra8_bkup_vbattmnselr().*);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_bkup_get_voltage_monitor_enabled(null));
}

test "bkup security apply/get" {
    prep();
    const in: c.ra8_bkup_security_config_t = .{
        .bbfsar = k_ra8_bkup_test_bbfsar_value,
        .saba = k_ra8_bkup_test_saba_aligned,
        .pabas = 0,
        .pabans = k_ra8_bkup_test_saba_max_ok,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_security_apply(&in));

    try std.testing.expectEqual(k_ra8_bkup_test_bbfsar_value, soc.bkup.ra8_bkup_bbfsar().*);
    try std.testing.expectEqual(k_ra8_bkup_test_saba_aligned, soc.bkup.ra8_bkup_vbrsabar().*);
    try std.testing.expectEqual(@as(u16, 0), soc.bkup.ra8_bkup_vbrpabars().*);
    try std.testing.expectEqual(k_ra8_bkup_test_saba_max_ok, soc.bkup.ra8_bkup_vbrpabarns().*);

    var out = std.mem.zeroes(c.ra8_bkup_security_config_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_security_get(&out));
    try std.testing.expectEqual(in.bbfsar, out.bbfsar);
    try std.testing.expectEqual(in.saba, out.saba);
    try std.testing.expectEqual(in.pabas, out.pabas);
    try std.testing.expectEqual(in.pabans, out.pabans);
}

test "bkup security bad args" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_bkup_security_apply(null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_bkup_security_get(null));

    var cfg: c.ra8_bkup_security_config_t = .{
        .bbfsar = k_ra8_bkup_test_bbfsar_bad,
        .saba = k_ra8_bkup_test_saba_aligned,
        .pabas = 0,
        .pabans = 0,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_bkup_security_apply(&cfg));

    cfg.bbfsar = 0;
    cfg.saba = k_ra8_bkup_test_saba_unalign;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_bkup_security_apply(&cfg));

    cfg.saba = 0;
    cfg.pabas = k_ra8_bkup_test_saba_unalign;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_bkup_security_apply(&cfg));

    cfg.pabas = 0;
    cfg.pabans = k_ra8_bkup_test_saba_unalign;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_bkup_security_apply(&cfg));
}

test "bkup attach + dispatch" {
    prep();
    const cookie: ?*anyopaque = @ptrFromInt(0xCAFE);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_attach_handler(stubBkupCb, cookie));

    c.ra8_bkup_dispatch(@intCast(soc.bkup.k_ra8_bkup_vbtadsr_mask_vbtadf2));
    try std.testing.expectEqual(@as(u32, 1), s_bkup_cb_count);
    try std.testing.expectEqual(@as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtadsr_mask_vbtadf2)), s_bkup_cb_last_flags);
    try std.testing.expect(s_bkup_cb_last_ctx == cookie);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_attach_handler(null, null));
    c.ra8_bkup_dispatch(@intCast(soc.bkup.k_ra8_bkup_vbtadsr_mask_vbtadf0));
    try std.testing.expectEqual(@as(u32, 1), s_bkup_cb_count);
}

test "bkup isr_handle armed+fired" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_init(&cfg));

    soc.bkup.ra8_bkup_vbtadcr1().* =
        @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtadcr1_mask_vbtadie0)) |
        @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtadcr1_mask_vbtadie2));
    soc.bkup.ra8_bkup_vbtadsr().* =
        @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtadsr_mask_vbtadf0)) |
        @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtadsr_mask_vbtadf1));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_attach_handler(stubBkupCb, @ptrFromInt(1)));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_isr_handle());
    try std.testing.expectEqual(@as(u32, 1), s_bkup_cb_count);
    try std.testing.expectEqual(@as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtadsr_mask_vbtadf0)), s_bkup_cb_last_flags);
    try std.testing.expect((soc.bkup.ra8_bkup_vbtadsr().* & @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtadsr_mask_vbtadf0))) == 0);
    try std.testing.expect((soc.bkup.ra8_bkup_vbtadsr().* & @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtadsr_mask_vbtadf1))) != 0);
}

test "bkup isr_handle no fire" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_init(&cfg));

    soc.bkup.ra8_bkup_vbtadcr1().* = 0;
    soc.bkup.ra8_bkup_vbtadsr().* = @intCast(soc.bkup.k_ra8_bkup_vbtadsr_mask_vbtadf2);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_attach_handler(stubBkupCb, null));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_isr_handle());
    try std.testing.expectEqual(@as(u32, 0), s_bkup_cb_count);
    try std.testing.expect((soc.bkup.ra8_bkup_vbtadsr().* & @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtadsr_mask_vbtadf2))) != 0);
}

test "bkup isr_handle not initialized" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_deinit());
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_bkup_isr_handle());
}

test "bkup all vdet levels accepted" {
    prep();
    const levels = [_]c.ra8_bkup_vdet_level_t{
        c.k_ra8_bkup_vdet_2p80v,
        c.k_ra8_bkup_vdet_2p53v,
        c.k_ra8_bkup_vdet_2p10v,
        c.k_ra8_bkup_vdet_1p95v,
        c.k_ra8_bkup_vdet_1p85v,
        c.k_ra8_bkup_vdet_1p75v,
    };
    for (levels) |lvl| {
        var cfg = makeCfg();
        cfg.vdet_level = lvl;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_init(&cfg));
        try std.testing.expectEqual(
            @as(u8, @intCast(lvl)),
            soc.bkup.ra8_bkup_vbtbpcr2().* & @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtbpcr2_mask_lvl)),
        );
    }
}

test "bkup all nc widths accepted" {
    prep();
    var i: u8 = 0;
    while (i <= @as(u8, @intCast(c.k_ra8_bkup_nc_width_1hz))) : (i += 1) {
        var cfg = makeTamperCfg();
        cfg.nc_width = i;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_tamper_init(&cfg));
        try std.testing.expectEqual(i, soc.bkup.ra8_bkup_vbtncwcr().*);
    }
}

test "bkup MC/DC: validate_chan edge + capture_src decisions" {
    prep();
    var cfg = makeTamperCfg();
    cfg.channels[0].edge = c.k_ra8_bkup_edge_falling;
    cfg.channels[1].edge = c.k_ra8_bkup_edge_rising;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_tamper_init(&cfg));

    cfg = makeTamperCfg();
    cfg.channels[0].edge = k_bkup_field_invalid;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_bkup_tamper_init(&cfg));

    cfg = makeTamperCfg();
    cfg.channels[0].capture_src = c.k_ra8_bkup_capture_src_pin;
    cfg.channels[1].capture_src = c.k_ra8_bkup_capture_src_vbtadf;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bkup_tamper_init(&cfg));

    cfg = makeTamperCfg();
    cfg.channels[2].capture_src = k_bkup_field_invalid;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_bkup_tamper_init(&cfg));
}
