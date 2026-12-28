//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the ra8_pdg driver (init, auto-tune, delay setters).

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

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
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
}

fn makeCfg() ht.Ra8PdgConfig {
    return .{
        .frange = soc.pdg.ra8_pdg_frange_80_160_mhz,
        .channel_mask = ra8_pdg_test_mask_all,
        .auto_tune = 0,
        .gptclk_hz = 0,
    };
}

test "pdg init happy" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_init(&cfg));

    const reg = soc.pdg.ra8_pdg();
    try std.testing.expect((reg.*.GTDLYCR & @as(u16, @intCast(soc.pdg.ra8_pdg_gtdlycr_mask_dllen))) != 0);
    try std.testing.expect((reg.*.GTDLYCR & @as(u16, @intCast(soc.pdg.ra8_pdg_gtdlycr_mask_dlyrst))) == 0);

    const expected_dlybs: u16 = @as(u16, ra8_pdg_test_mask_all) << @intCast(soc.pdg.ra8_pdg_gtdlycr2_shift_dlybs);
    try std.testing.expectEqual(
        expected_dlybs,
        reg.*.GTDLYCR2 & @as(u16, @intCast(soc.pdg.ra8_pdg_gtdlycr2_mask_dlybs)),
    );
}

test "pdg init null cfg" {
    prep();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_pdg_init(null));
}

test "pdg init bad frange" {
    prep();
    var cfg = makeCfg();
    cfg.frange = @as(soc.pdg.Ra8PdgFrange, 0x3);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_pdg_init(&cfg));
}

test "pdg init bad channel mask" {
    prep();
    var cfg = makeCfg();
    cfg.channel_mask = ra8_pdg_test_mask_bad;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_pdg_init(&cfg));
}

test "pdg init auto-tune low band" {
    prep();
    var cfg = makeCfg();
    cfg.auto_tune = 1;
    cfg.gptclk_hz = ra8_pdg_test_clk_low_band;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_init(&cfg));

    const reg = soc.pdg.ra8_pdg();
    const f: u16 = (reg.*.GTDLYCR & @as(u16, @intCast(soc.pdg.ra8_pdg_gtdlycr_mask_frange))) >>
        @intCast(soc.pdg.ra8_pdg_gtdlycr_shift_frange);
    try std.testing.expectEqual(@as(u16, @intCast(soc.pdg.ra8_pdg_frange_80_160_mhz)), f);
}

test "pdg init auto-tune high band" {
    prep();
    var cfg = makeCfg();
    cfg.auto_tune = 1;
    cfg.gptclk_hz = ra8_pdg_test_clk_high_band;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_init(&cfg));

    const reg = soc.pdg.ra8_pdg();
    const f: u16 = (reg.*.GTDLYCR & @as(u16, @intCast(soc.pdg.ra8_pdg_gtdlycr_mask_frange))) >>
        @intCast(soc.pdg.ra8_pdg_gtdlycr_shift_frange);
    try std.testing.expectEqual(@as(u16, @intCast(soc.pdg.ra8_pdg_frange_155_300_mhz)), f);
}

test "pdg init auto-tune zero hz" {
    prep();
    var cfg = makeCfg();
    cfg.auto_tune = 1;
    cfg.gptclk_hz = 0;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_pdg_init(&cfg));
}

test "pdg init auto-tune out of range" {
    prep();
    var cfg = makeCfg();
    cfg.auto_tune = 1;
    cfg.gptclk_hz = ra8_pdg_test_clk_too_low;
    try std.testing.expectEqual(fw_core.err.out_of_range, hal.direct.ra8_pdg_init(&cfg));

    cfg.gptclk_hz = ra8_pdg_test_clk_too_high;
    try std.testing.expectEqual(fw_core.err.out_of_range, hal.direct.ra8_pdg_init(&cfg));
}

test "pdg set_delay rising pin A" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_init(&cfg));

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_pdg_set_delay(ra8_pdg_test_ch_first, ht.ra8_pdg_pin_a, ht.ra8_pdg_edge_rising, ra8_pdg_test_code_lo),
    );

    const reg = soc.pdg.ra8_pdg();
    try std.testing.expectEqual(
        @as(u16, ra8_pdg_test_code_lo),
        reg.*.GTDLYR[ra8_pdg_test_ch_first].A & @as(u16, @intCast(soc.pdg.ra8_pdg_dly_mask)),
    );
}

test "pdg set_delay falling pin B" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_init(&cfg));

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_pdg_set_delay(ra8_pdg_test_ch_mid, ht.ra8_pdg_pin_b, ht.ra8_pdg_edge_falling, ra8_pdg_test_code_hi),
    );

    const reg = soc.pdg.ra8_pdg();
    try std.testing.expectEqual(
        @as(u16, ra8_pdg_test_code_hi),
        reg.*.GTDLYF[ra8_pdg_test_ch_mid].B & @as(u16, @intCast(soc.pdg.ra8_pdg_dly_mask)),
    );
}

test "pdg set_delay bad inputs" {
    prep();
    try std.testing.expectEqual(
        fw_core.err.not_initialized,
        hal.direct.ra8_pdg_set_delay(ra8_pdg_test_ch_first, ht.ra8_pdg_pin_a, ht.ra8_pdg_edge_rising, ra8_pdg_test_code_lo),
    );

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_init(&cfg));

    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_pdg_set_delay(ra8_pdg_test_ch_bad, ht.ra8_pdg_pin_a, ht.ra8_pdg_edge_rising, ra8_pdg_test_code_lo),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_pdg_set_delay(ra8_pdg_test_ch_way, ht.ra8_pdg_pin_a, ht.ra8_pdg_edge_rising, ra8_pdg_test_code_lo),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_pdg_set_delay(ra8_pdg_test_ch_first, @as(ht.Ra8PdgPin, 0xFF), ht.ra8_pdg_edge_rising, ra8_pdg_test_code_lo),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_pdg_set_delay(ra8_pdg_test_ch_first, ht.ra8_pdg_pin_a, @as(ht.Ra8PdgEdge, 0xFF), ra8_pdg_test_code_lo),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_pdg_set_delay(ra8_pdg_test_ch_first, ht.ra8_pdg_pin_a, ht.ra8_pdg_edge_rising, ra8_pdg_test_code_bad),
    );
}

test "pdg get_delay round-trip" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_init(&cfg));

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_pdg_set_delay(ra8_pdg_test_ch_last, ht.ra8_pdg_pin_b, ht.ra8_pdg_edge_rising, ra8_pdg_test_code_hi),
    );
    var got: u8 = 0;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_pdg_get_delay(ra8_pdg_test_ch_last, ht.ra8_pdg_pin_b, ht.ra8_pdg_edge_rising, &got),
    );
    try std.testing.expectEqual(ra8_pdg_test_code_hi, got);

    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_pdg_get_delay(ra8_pdg_test_ch_last, ht.ra8_pdg_pin_a, ht.ra8_pdg_edge_rising, null),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_pdg_get_delay(ra8_pdg_test_ch_bad, ht.ra8_pdg_pin_a, ht.ra8_pdg_edge_rising, &got),
    );
}

test "pdg set_delay batch happy" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_init(&cfg));

    const batch = [_]ht.Ra8PdgDelayEntry{
        .{
            .channel = ra8_pdg_test_ch_first,
            .pin = ht.ra8_pdg_pin_a,
            .edge = ht.ra8_pdg_edge_rising,
            .code = ra8_pdg_test_code_lo,
        },
        .{
            .channel = ra8_pdg_test_ch_first,
            .pin = ht.ra8_pdg_pin_b,
            .edge = ht.ra8_pdg_edge_falling,
            .code = ra8_pdg_test_code_hi,
        },
        .{
            .channel = ra8_pdg_test_ch_last,
            .pin = ht.ra8_pdg_pin_a,
            .edge = ht.ra8_pdg_edge_falling,
            .code = ra8_pdg_test_code_max,
        },
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_set_delay_batch(&batch, batch.len));

    const reg = soc.pdg.ra8_pdg();
    try std.testing.expectEqual(
        @as(u16, ra8_pdg_test_code_lo),
        reg.*.GTDLYR[ra8_pdg_test_ch_first].A & @as(u16, @intCast(soc.pdg.ra8_pdg_dly_mask)),
    );
    try std.testing.expectEqual(
        @as(u16, ra8_pdg_test_code_hi),
        reg.*.GTDLYF[ra8_pdg_test_ch_first].B & @as(u16, @intCast(soc.pdg.ra8_pdg_dly_mask)),
    );
    try std.testing.expectEqual(
        @as(u16, ra8_pdg_test_code_max),
        reg.*.GTDLYF[ra8_pdg_test_ch_last].A & @as(u16, @intCast(soc.pdg.ra8_pdg_dly_mask)),
    );
}

test "pdg set_delay batch bad inputs" {
    prep();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_pdg_set_delay_batch(null, 1));

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_pdg_init(&cfg));

    const one = [_]ht.Ra8PdgDelayEntry{.{
        .channel = ra8_pdg_test_ch_bad,
        .pin = ht.ra8_pdg_pin_a,
        .edge = ht.ra8_pdg_edge_rising,
        .code = ra8_pdg_test_code_lo,
    }};
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_pdg_set_delay_batch(&one, 1));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_pdg_set_delay_batch(&one, 0));
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_pdg_set_delay_batch(&one, @intCast(soc.pdg.ra8_pdg_slot_count + 1)),
    );
}

test "pdg set_delay before init" {
    prep();
    try std.testing.expectEqual(
        fw_core.err.not_initialized,
        hal.direct.ra8_pdg_set_delay(ra8_pdg_test_ch_first, ht.ra8_pdg_pin_a, ht.ra8_pdg_edge_rising, ra8_pdg_test_code_lo),
    );
    const one = [_]ht.Ra8PdgDelayEntry{.{
        .channel = ra8_pdg_test_ch_first,
        .pin = ht.ra8_pdg_pin_a,
        .edge = ht.ra8_pdg_edge_rising,
        .code = ra8_pdg_test_code_lo,
    }};
    try std.testing.expectEqual(fw_core.err.not_initialized, hal.direct.ra8_pdg_set_delay_batch(&one, 1));
}

test "pdg delay_ns_to_code low band" {
    prep();

    var code: u8 = 0;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_pdg_delay_ns_to_code(
            ra8_pdg_test_delay_long_ns,
            ra8_pdg_test_clk_low_band,
            soc.pdg.ra8_pdg_frange_80_160_mhz,
            &code,
        ),
    );
    try std.testing.expectEqual(ra8_pdg_test_code_max, code);

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_pdg_delay_ns_to_code(
            ra8_pdg_test_delay_short_ns,
            ra8_pdg_test_clk_low_band,
            soc.pdg.ra8_pdg_frange_80_160_mhz,
            &code,
        ),
    );
    try std.testing.expectEqual(@as(u8, 13), code);

    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_pdg_delay_ns_to_code(1, 1, soc.pdg.ra8_pdg_frange_80_160_mhz, null),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_pdg_delay_ns_to_code(1, 0, soc.pdg.ra8_pdg_frange_80_160_mhz, &code),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_pdg_delay_ns_to_code(1, 1, @as(soc.pdg.Ra8PdgFrange, 0xFF), &code),
    );
}
