//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the ra8_pdg driver (init, auto-tune, delay setters).

const std = @import("std");
const hal = @import("ra8_hal");
const c = @import("hal_part2_api");

const ra8_pdg_test_ch_first: u8 = 0;
const ra8_pdg_test_ch_mid: u8 = 2;
const ra8_pdg_test_ch_last: u8 = 3;
const ra8_pdg_test_ch_bad: u8 = 4;
const ra8_pdg_test_ch_way: u8 = 200;
const ra8_pdg_test_code_lo: u8 = 0x05;
const ra8_pdg_test_code_hi: u8 = 0x42;
const ra8_pdg_test_code_max: u8 = 0x7F;
const ra8_pdg_test_code_bad: u8 = 0x80;
const ra8_pdg_test_mask_all: u8 = 0x0F;
const ra8_pdg_test_mask_bad: u8 = 0x10;

const ra8_pdg_test_clk_low_band: u32 = 100_000_000;
const ra8_pdg_test_clk_high_band: u32 = 250_000_000;
const ra8_pdg_test_clk_too_low: u32 = 50_000_000;
const ra8_pdg_test_clk_too_high: u32 = 400_000_000;
const ra8_pdg_test_delay_short_ns: u32 = 1;
const ra8_pdg_test_delay_long_ns: u32 = 100;

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
}

fn makeCfg() c.Ra8PdgConfig {
    return .{
        .frange = c.k_ra8_pdg_frange_80_160_mhz,
        .channel_mask = ra8_pdg_test_mask_all,
        .auto_tune = 0,
        .gptclk_hz = 0,
    };
}

test "pdg init happy" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_pdg_init(&cfg));

    const reg = c.ra8_pdg();
    try std.testing.expect((reg.*.GTDLYCR & @as(u16, @intCast(c.k_ra8_pdg_gtdlycr_mask_dllen))) != 0);
    try std.testing.expect((reg.*.GTDLYCR & @as(u16, @intCast(c.k_ra8_pdg_gtdlycr_mask_dlyrst))) == 0);

    const expected_dlybs: u16 = @as(u16, ra8_pdg_test_mask_all) << @intCast(c.k_ra8_pdg_gtdlycr2_shift_dlybs);
    try std.testing.expectEqual(
        expected_dlybs,
        reg.*.GTDLYCR2 & @as(u16, @intCast(c.k_ra8_pdg_gtdlycr2_mask_dlybs)),
    );
}

test "pdg init null cfg" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_pdg_init(null));
}

test "pdg init bad frange" {
    prep();
    var cfg = makeCfg();
    cfg.frange = @as(c.Ra8PdgFrange, 0x3);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_pdg_init(&cfg));
}

test "pdg init bad channel mask" {
    prep();
    var cfg = makeCfg();
    cfg.channel_mask = ra8_pdg_test_mask_bad;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_pdg_init(&cfg));
}

test "pdg init auto-tune low band" {
    prep();
    var cfg = makeCfg();
    cfg.auto_tune = 1;
    cfg.gptclk_hz = ra8_pdg_test_clk_low_band;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_pdg_init(&cfg));

    const reg = c.ra8_pdg();
    const f: u16 = (reg.*.GTDLYCR & @as(u16, @intCast(c.k_ra8_pdg_gtdlycr_mask_frange))) >>
        @intCast(c.k_ra8_pdg_gtdlycr_shift_frange);
    try std.testing.expectEqual(@as(u16, @intCast(c.k_ra8_pdg_frange_80_160_mhz)), f);
}

test "pdg init auto-tune high band" {
    prep();
    var cfg = makeCfg();
    cfg.auto_tune = 1;
    cfg.gptclk_hz = ra8_pdg_test_clk_high_band;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_pdg_init(&cfg));

    const reg = c.ra8_pdg();
    const f: u16 = (reg.*.GTDLYCR & @as(u16, @intCast(c.k_ra8_pdg_gtdlycr_mask_frange))) >>
        @intCast(c.k_ra8_pdg_gtdlycr_shift_frange);
    try std.testing.expectEqual(@as(u16, @intCast(c.k_ra8_pdg_frange_155_300_mhz)), f);
}

test "pdg init auto-tune zero hz" {
    prep();
    var cfg = makeCfg();
    cfg.auto_tune = 1;
    cfg.gptclk_hz = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_pdg_init(&cfg));
}

test "pdg init auto-tune out of range" {
    prep();
    var cfg = makeCfg();
    cfg.auto_tune = 1;
    cfg.gptclk_hz = ra8_pdg_test_clk_too_low;
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, hal.direct.ra8_pdg_init(&cfg));

    cfg.gptclk_hz = ra8_pdg_test_clk_too_high;
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, hal.direct.ra8_pdg_init(&cfg));
}

test "pdg set_delay rising pin A" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_pdg_init(&cfg));

    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.direct.ra8_pdg_set_delay(ra8_pdg_test_ch_first, c.k_ra8_pdg_pin_a, c.k_ra8_pdg_edge_rising, ra8_pdg_test_code_lo),
    );

    const reg = c.ra8_pdg();
    try std.testing.expectEqual(
        @as(u16, ra8_pdg_test_code_lo),
        reg.*.GTDLYR[ra8_pdg_test_ch_first].A & @as(u16, @intCast(c.k_ra8_pdg_dly_mask)),
    );
}

test "pdg set_delay falling pin B" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_pdg_init(&cfg));

    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.direct.ra8_pdg_set_delay(ra8_pdg_test_ch_mid, c.k_ra8_pdg_pin_b, c.k_ra8_pdg_edge_falling, ra8_pdg_test_code_hi),
    );

    const reg = c.ra8_pdg();
    try std.testing.expectEqual(
        @as(u16, ra8_pdg_test_code_hi),
        reg.*.GTDLYF[ra8_pdg_test_ch_mid].B & @as(u16, @intCast(c.k_ra8_pdg_dly_mask)),
    );
}

test "pdg set_delay bad inputs" {
    prep();
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        hal.direct.ra8_pdg_set_delay(ra8_pdg_test_ch_first, c.k_ra8_pdg_pin_a, c.k_ra8_pdg_edge_rising, ra8_pdg_test_code_lo),
    );

    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_pdg_init(&cfg));

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.direct.ra8_pdg_set_delay(ra8_pdg_test_ch_bad, c.k_ra8_pdg_pin_a, c.k_ra8_pdg_edge_rising, ra8_pdg_test_code_lo),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.direct.ra8_pdg_set_delay(ra8_pdg_test_ch_way, c.k_ra8_pdg_pin_a, c.k_ra8_pdg_edge_rising, ra8_pdg_test_code_lo),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.direct.ra8_pdg_set_delay(ra8_pdg_test_ch_first, @as(c.Ra8PdgPin, 0xFF), c.k_ra8_pdg_edge_rising, ra8_pdg_test_code_lo),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.direct.ra8_pdg_set_delay(ra8_pdg_test_ch_first, c.k_ra8_pdg_pin_a, @as(c.Ra8PdgEdge, 0xFF), ra8_pdg_test_code_lo),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.direct.ra8_pdg_set_delay(ra8_pdg_test_ch_first, c.k_ra8_pdg_pin_a, c.k_ra8_pdg_edge_rising, ra8_pdg_test_code_bad),
    );
}

test "pdg get_delay round-trip" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_pdg_init(&cfg));

    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.direct.ra8_pdg_set_delay(ra8_pdg_test_ch_last, c.k_ra8_pdg_pin_b, c.k_ra8_pdg_edge_rising, ra8_pdg_test_code_hi),
    );
    var got: u8 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.direct.ra8_pdg_get_delay(ra8_pdg_test_ch_last, c.k_ra8_pdg_pin_b, c.k_ra8_pdg_edge_rising, &got),
    );
    try std.testing.expectEqual(ra8_pdg_test_code_hi, got);

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        hal.direct.ra8_pdg_get_delay(ra8_pdg_test_ch_last, c.k_ra8_pdg_pin_a, c.k_ra8_pdg_edge_rising, null),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.direct.ra8_pdg_get_delay(ra8_pdg_test_ch_bad, c.k_ra8_pdg_pin_a, c.k_ra8_pdg_edge_rising, &got),
    );
}

test "pdg set_delay batch happy" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_pdg_init(&cfg));

    const batch = [_]c.Ra8PdgDelayEntry{
        .{
            .channel = ra8_pdg_test_ch_first,
            .pin = c.k_ra8_pdg_pin_a,
            .edge = c.k_ra8_pdg_edge_rising,
            .code = ra8_pdg_test_code_lo,
        },
        .{
            .channel = ra8_pdg_test_ch_first,
            .pin = c.k_ra8_pdg_pin_b,
            .edge = c.k_ra8_pdg_edge_falling,
            .code = ra8_pdg_test_code_hi,
        },
        .{
            .channel = ra8_pdg_test_ch_last,
            .pin = c.k_ra8_pdg_pin_a,
            .edge = c.k_ra8_pdg_edge_falling,
            .code = ra8_pdg_test_code_max,
        },
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_pdg_set_delay_batch(&batch, batch.len));

    const reg = c.ra8_pdg();
    try std.testing.expectEqual(
        @as(u16, ra8_pdg_test_code_lo),
        reg.*.GTDLYR[ra8_pdg_test_ch_first].A & @as(u16, @intCast(c.k_ra8_pdg_dly_mask)),
    );
    try std.testing.expectEqual(
        @as(u16, ra8_pdg_test_code_hi),
        reg.*.GTDLYF[ra8_pdg_test_ch_first].B & @as(u16, @intCast(c.k_ra8_pdg_dly_mask)),
    );
    try std.testing.expectEqual(
        @as(u16, ra8_pdg_test_code_max),
        reg.*.GTDLYF[ra8_pdg_test_ch_last].A & @as(u16, @intCast(c.k_ra8_pdg_dly_mask)),
    );
}

test "pdg set_delay batch bad inputs" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_pdg_set_delay_batch(null, 1));

    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_pdg_init(&cfg));

    const one = [_]c.Ra8PdgDelayEntry{.{
        .channel = ra8_pdg_test_ch_bad,
        .pin = c.k_ra8_pdg_pin_a,
        .edge = c.k_ra8_pdg_edge_rising,
        .code = ra8_pdg_test_code_lo,
    }};
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_pdg_set_delay_batch(&one, 1));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_pdg_set_delay_batch(&one, 0));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.direct.ra8_pdg_set_delay_batch(&one, @intCast(c.k_ra8_pdg_slot_count + 1)),
    );
}

test "pdg set_delay before init" {
    prep();
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        hal.direct.ra8_pdg_set_delay(ra8_pdg_test_ch_first, c.k_ra8_pdg_pin_a, c.k_ra8_pdg_edge_rising, ra8_pdg_test_code_lo),
    );
    const one = [_]c.Ra8PdgDelayEntry{.{
        .channel = ra8_pdg_test_ch_first,
        .pin = c.k_ra8_pdg_pin_a,
        .edge = c.k_ra8_pdg_edge_rising,
        .code = ra8_pdg_test_code_lo,
    }};
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, hal.direct.ra8_pdg_set_delay_batch(&one, 1));
}

test "pdg delay_ns_to_code low band" {
    prep();

    var code: u8 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.direct.ra8_pdg_delay_ns_to_code(
            ra8_pdg_test_delay_long_ns,
            ra8_pdg_test_clk_low_band,
            c.k_ra8_pdg_frange_80_160_mhz,
            &code,
        ),
    );
    try std.testing.expectEqual(ra8_pdg_test_code_max, code);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.direct.ra8_pdg_delay_ns_to_code(
            ra8_pdg_test_delay_short_ns,
            ra8_pdg_test_clk_low_band,
            c.k_ra8_pdg_frange_80_160_mhz,
            &code,
        ),
    );
    try std.testing.expectEqual(@as(u8, 13), code);

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        hal.direct.ra8_pdg_delay_ns_to_code(1, 1, c.k_ra8_pdg_frange_80_160_mhz, null),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.direct.ra8_pdg_delay_ns_to_code(1, 0, c.k_ra8_pdg_frange_80_160_mhz, &code),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.direct.ra8_pdg_delay_ns_to_code(1, 1, @as(c.Ra8PdgFrange, 0xFF), &code),
    );
}
