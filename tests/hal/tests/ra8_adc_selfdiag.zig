//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the ADC_B self-diagnosis + die-temperature path.

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const adc_selfdiag_code_a: u16 = 0xAAAA;
const adc_selfdiag_code_max: u16 = 0xFFFF;

const test_diag_vchan: u8 = 23;
const test_adexdr_selfdiag0: u8 = 0;
const test_adexdr_temp: u8 = 4;
const test_adexdr_vref: u8 = 5;

const test_exd_mode1_ideal: u32 = 0x00000000;
const test_exd_mode2_ideal: u32 = 0x00008000;
const test_exd_mode3_ideal: u32 = 0x00007FFF;
const test_exd_out_band_hi: u32 = 0x00004000;
const test_exd_out_band_lo: u32 = 0x0000C000;

const test_temp_raw: u16 = 0x0960;
const test_vref_raw: u16 = 0x0555;
const test_cal_hi_125: u32 = 2400;
const test_cal_lo_n40: u32 = 1500;

fn injectCalWords(hi_code: u32, lo_code: u32) void {
    const cal: *volatile soc.tsn.RTsnCalRegs = @ptrFromInt(@as(usize, @intCast(soc.tsn.ra8_tsn_cal_base_addr)));
    cal.TSCDR = hi_code;
    cal.TSCDR2 = lo_code;
}

fn makeTsnCfg() ht.Ra8TsnConfig {
    return .{
        .high_ref_degc = ht.ra8_tsn_cal_temp_high_125,
        .low_ref_degc = ht.ra8_tsn_cal_temp_low_n40,
        .stab_us = 30,
    };
}

test "self_diagnose rejects null + bad mode" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_init());

    var code: u16 = 0;
    var pass: bool = true;
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_adc_self_diagnose(ht.ra8_adc_selfdiag_mode_1, null, &pass),
    );
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_adc_self_diagnose(ht.ra8_adc_selfdiag_mode_1, &code, null),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_adc_self_diagnose(@as(ht.Ra8AdcSelfdiagMode, 0), &code, &pass),
    );
}

test "self_diagnose mode 1 ideal -> pass" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_init());

    soc.adc_b.ra8_adc_b_adexdr(test_adexdr_selfdiag0).?.* = test_exd_mode1_ideal;

    var code: u16 = adc_selfdiag_code_max;
    var pass: bool = false;
    const err = hal.direct.ra8_adc_self_diagnose(ht.ra8_adc_selfdiag_mode_1, &code, &pass);

    try std.testing.expectEqual(fw_core.err.ok, err);
    try std.testing.expectEqual(@as(u16, 0x0000), code);
    try std.testing.expect(pass);

    const diagval = soc.adc_b.ra8_adc_b_adsgdcr(soc.adc_b.ra8_adc_b_scan_groups - 1).?.* & soc.adc_b.ra8_adsgdcr_mask_diagval;
    try std.testing.expectEqual(@as(u32, 0), diagval);

    const chcr = soc.adc_b.ra8_adc_b_adchcr(test_diag_vchan).?.*;
    const sgsel = (chcr & soc.adc_b.ra8_adchcr_mask_sgsel) >> @intCast(soc.adc_b.ra8_adchcr_bit_sgsel);
    const cnvcs = (chcr & soc.adc_b.ra8_adchcr_mask_cnvcs) >> @intCast(soc.adc_b.ra8_adchcr_bit_cnvcs);
    try std.testing.expectEqual(@as(u32, soc.adc_b.ra8_adc_b_scan_groups), sgsel);
    try std.testing.expectEqual(@as(u32, soc.adc_b.ra8_adc_b_chan_selfdiag_adc0), cnvcs);
    try std.testing.expect((chcr & soc.adc_b.ra8_adchcr_mask_ainmd) != 0);

    const opcrc = soc.adc_b.ra8_adc_b_addopcrc(test_diag_vchan).?.*;
    const adprc = (opcrc & soc.adc_b.ra8_addopcrc_mask_adprc) >> @intCast(soc.adc_b.ra8_addopcrc_bit_adprc);
    const signsl = (opcrc & soc.adc_b.ra8_addopcrc_mask_signsel) >> @intCast(soc.adc_b.ra8_addopcrc_bit_signsel);
    try std.testing.expectEqual(@as(u32, soc.adc_b.ra8_addopcrc_adprc_16bit), adprc);
    try std.testing.expectEqual(@as(u32, soc.adc_b.ra8_addopcrc_signsel_signed), signsl);
}

test "self_diagnose mode 2/3 ideal -> pass" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_init());

    soc.adc_b.ra8_adc_b_adexdr(test_adexdr_selfdiag0).?.* = test_exd_mode2_ideal;
    var code: u16 = 0;
    var pass: bool = false;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_adc_self_diagnose(ht.ra8_adc_selfdiag_mode_2, &code, &pass),
    );
    try std.testing.expectEqual(@as(u16, 0x8000), code);
    try std.testing.expect(pass);

    soc.adc_b.ra8_adc_b_adexdr(test_adexdr_selfdiag0).?.* = test_exd_mode3_ideal;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_adc_self_diagnose(ht.ra8_adc_selfdiag_mode_3, &code, &pass),
    );
    try std.testing.expectEqual(@as(u16, 0x7FFF), code);
    try std.testing.expect(pass);
}

test "self_diagnose ERR flag -> fail" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_init());

    soc.adc_b.ra8_adc_b_adexdr(test_adexdr_selfdiag0).?.* = test_exd_mode1_ideal | soc.adc_b.ra8_adexdr_mask_err;
    var code: u16 = 0;
    var pass: bool = true;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_adc_self_diagnose(ht.ra8_adc_selfdiag_mode_1, &code, &pass),
    );
    try std.testing.expect(!pass);
}

test "self_diagnose timeout" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_init());

    soc.adc_b.ra8_adc_b_adsr().* = soc.adc_b.ra8_adsr_mask_adact0;
    var code: u16 = adc_selfdiag_code_a;
    var pass: bool = true;
    try std.testing.expectEqual(
        fw_core.err.hw_timeout,
        hal.direct.ra8_adc_self_diagnose(ht.ra8_adc_selfdiag_mode_1, &code, &pass),
    );
    try std.testing.expectEqual(@as(u16, 0), code);
    try std.testing.expect(!pass);
}

test "read_internal null out" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_init());
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_adc_read_internal_channel(ht.ra8_adc_chan_temperature, null),
    );
}

test "read_internal temp + vref happy" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_init());

    soc.adc_b.ra8_adc_b_adexdr(test_adexdr_temp).?.* = test_temp_raw;
    var raw: u16 = 0;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_adc_read_internal_channel(ht.ra8_adc_chan_temperature, &raw),
    );
    try std.testing.expectEqual(test_temp_raw, raw);

    const chcr = soc.adc_b.ra8_adc_b_adchcr(test_diag_vchan).?.*;
    const cnvcs = (chcr & soc.adc_b.ra8_adchcr_mask_cnvcs) >> @intCast(soc.adc_b.ra8_adchcr_bit_cnvcs);
    try std.testing.expectEqual(@as(u32, ht.ra8_adc_chan_temperature), cnvcs);
    try std.testing.expect((chcr & soc.adc_b.ra8_adchcr_mask_ainmd) == 0);

    soc.adc_b.ra8_adc_b_adexdr(test_adexdr_vref).?.* = test_vref_raw;
    raw = 0;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_adc_read_internal_channel(ht.ra8_adc_chan_int_ref_volt, &raw),
    );
    try std.testing.expectEqual(test_vref_raw, raw);
    try std.testing.expect((soc.adc_b.ra8_adc_b_adrefcr().* & soc.adc_b.ra8_adrefcr_mask_vde) != 0);
}

test "die-temp closed loop -> 125000 mC" {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();

    injectCalWords(test_cal_hi_125, test_cal_lo_n40);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_init());
    const cfg = makeTsnCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_tsn_init(&cfg));

    soc.adc_b.ra8_adc_b_adexdr(test_adexdr_temp).?.* = test_temp_raw;
    var milli: i32 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_tsn_read_die_temp_milli_c(&milli));
    try std.testing.expectEqual(@as(i32, 125000), milli);

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_tsn_deinit());
}

test "die-temp guards (null + before init)" {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    _ = hal.abi.ra8_tsn_deinit();

    var milli: i32 = 0;
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.abi.ra8_tsn_read_die_temp_milli_c(null));
    try std.testing.expectEqual(
        fw_core.err.invalid_state,
        hal.abi.ra8_tsn_read_die_temp_milli_c(&milli),
    );
}

test "MC/DC: in_band AND, pass AND, supported_chan OR" {
    var code: u16 = 0;
    var pass: bool = false;

    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_init());
    soc.adc_b.ra8_adc_b_adexdr(test_adexdr_selfdiag0).?.* = test_exd_mode1_ideal;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_adc_self_diagnose(ht.ra8_adc_selfdiag_mode_1, &code, &pass),
    );
    try std.testing.expect(pass);

    soc.adc_b.ra8_adc_b_adexdr(test_adexdr_selfdiag0).?.* = test_exd_out_band_hi;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_adc_self_diagnose(ht.ra8_adc_selfdiag_mode_1, &code, &pass),
    );
    try std.testing.expect(!pass);

    soc.adc_b.ra8_adc_b_adexdr(test_adexdr_selfdiag0).?.* = test_exd_out_band_lo;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_adc_self_diagnose(ht.ra8_adc_selfdiag_mode_1, &code, &pass),
    );
    try std.testing.expect(!pass);

    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_init());
    soc.adc_b.ra8_adc_b_adexdr(test_adexdr_selfdiag0).?.* = test_exd_mode1_ideal;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_adc_self_diagnose(ht.ra8_adc_selfdiag_mode_1, &code, &pass),
    );
    try std.testing.expect(pass);

    soc.adc_b.ra8_adc_b_adexdr(test_adexdr_selfdiag0).?.* = test_exd_mode1_ideal | soc.adc_b.ra8_adexdr_mask_err;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_adc_self_diagnose(ht.ra8_adc_selfdiag_mode_1, &code, &pass),
    );
    try std.testing.expect(!pass);

    soc.adc_b.ra8_adc_b_adexdr(test_adexdr_selfdiag0).?.* = test_exd_out_band_hi;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_adc_self_diagnose(ht.ra8_adc_selfdiag_mode_1, &code, &pass),
    );
    try std.testing.expect(!pass);

    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_init());
    var raw: u16 = 0;
    soc.adc_b.ra8_adc_b_adexdr(test_adexdr_temp).?.* = test_temp_raw;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_adc_read_internal_channel(ht.ra8_adc_chan_temperature, &raw),
    );

    soc.adc_b.ra8_adc_b_adexdr(test_adexdr_vref).?.* = test_vref_raw;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_adc_read_internal_channel(ht.ra8_adc_chan_int_ref_volt, &raw),
    );

    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_adc_read_internal_channel(@as(ht.Ra8AdcInternalChan, 0x66), &raw),
    );
}
