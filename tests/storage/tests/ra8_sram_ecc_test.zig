//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ECC and runtime-control tests for the SRAM driver.

const std = @import("std");
const c = @import("storage_test_compat");

const k_t_ear_bank_first: u32 = 0x1000;
const k_t_ear_bank_mid: u32 = 0x2000;
const k_t_ear_bank_last: u32 = 0x3000;
const k_t_dword_fill: u64 = 0xDEADBEEFCAFEBABE;

const k_ra8_sram_test_bank_first: u8 = 0;
const k_ra8_sram_test_bank_one: u8 = 1;
const k_ra8_sram_test_bank_mid: u8 = 2;
const k_ra8_sram_test_bank_last: u8 = 3;
const k_ra8_sram_test_bank_bad: u8 = 4;
const k_ra8_sram_test_slot_bad: u8 = 2;

const k_ra8_sram_test_ctx_token: usize = 0xC0FFEE12;
const k_ra8_sram_test_bank_ctx_token: usize = 0xBEEF0001;
const k_ra8_sram_test_fault_addr: usize = 0x12340;

const k_ra8_sram_test_iclk_high: u32 = 200000000;
const k_ra8_sram_test_iclk_low: u32 = 100000000;
const k_ra8_sram_test_iclk_max: u32 = 250000000;
const k_ra8_sram_test_probe_off: u32 = 0x100;
const k_ra8_sram_test_sabar_off: u32 = 0x10000;
const k_ra8_sram_test_sabar_bad: u32 = 0x10001;

var s_cb_count: u32 = 0;
var s_cb_last_bank: u8 = 0;
var s_cb_last_2bit: bool = false;
var s_cb_last_addr: usize = 0;
var s_cb_last_ctx: ?*anyopaque = null;

var s_bank_cb_count: u32 = 0;
var s_bank_cb_last_bank: u8 = 0;
var s_bank_cb_last_2bit: bool = false;
var s_bank_cb_last_addr: usize = 0;
var s_bank_cb_last_ctx: ?*anyopaque = null;

fn stubErrorCb(ctx: ?*anyopaque, bank: u8, is_2bit: bool, err_addr: usize) callconv(.c) void {
    s_cb_count += 1;
    s_cb_last_bank = bank;
    s_cb_last_2bit = is_2bit;
    s_cb_last_addr = err_addr;
    s_cb_last_ctx = ctx;
}

fn stubBankErrorCb(ctx: ?*anyopaque, bank: u8, is_2bit: bool, err_addr: usize) callconv(.c) void {
    s_bank_cb_count += 1;
    s_bank_cb_last_bank = bank;
    s_bank_cb_last_2bit = is_2bit;
    s_bank_cb_last_addr = err_addr;
    s_bank_cb_last_ctx = ctx;
}

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    s_cb_count = 0;
    s_cb_last_bank = 0;
    s_cb_last_2bit = false;
    s_cb_last_addr = 0;
    s_cb_last_ctx = null;
    s_bank_cb_count = 0;
    s_bank_cb_last_bank = 0;
    s_bank_cb_last_2bit = false;
    s_bank_cb_last_addr = 0;
    s_bank_cb_last_ctx = null;
}

fn makeDefaultCfg() c.ra8_sram_config_t {
    var cfg: c.ra8_sram_config_t = .{};
    for (0..c.k_ra8_sram_bank_count) |i| {
        cfg.banks[i].ecc_mode = c.k_ra8_sram_ecc_disabled;
        cfg.banks[i].on_error = c.k_ra8_sram_on_error_interrupt;
        cfg.banks[i].enable_1bit_latch = false;
        cfg.banks[i].eccrgn = c.k_ra8_sram_region_off;
        cfg.banks[i].zero_init = false;
    }
    cfg.apply_security = false;
    return cfg;
}

test "sram set_mode reprograms one bank" {
    prep();
    const cfg = makeDefaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_init(&cfg));

    const bank_cfg: c.ra8_sram_bank_cfg_t = .{
        .ecc_mode = c.k_ra8_sram_ecc_with_chk,
        .on_error = c.k_ra8_sram_on_error_reset,
        .enable_1bit_latch = true,
        .eccrgn = c.k_ra8_sram_region_256kb,
        .zero_init = false,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_set_mode(k_ra8_sram_test_bank_mid, &bank_cfg));

    const regs = c.ra8_sram_regs();
    const cr = c.ra8_sram_cr_ptr(regs, k_ra8_sram_test_bank_mid).*;
    const want: u8 = c.k_ra8_sram_eccmod_with_chk | c.k_ra8_sram_cr_mask_oad | c.k_ra8_sram_cr_mask_e1stsen;
    try std.testing.expectEqual(want, cr);
    try std.testing.expectEqual(
        @as(u8, c.k_ra8_sram_eccrgn_256kb),
        c.ra8_sram_eccrgn_ptr(regs, k_ra8_sram_test_bank_mid).*,
    );
}

test "sram set_mode bad bank" {
    prep();
    const bank_cfg: c.ra8_sram_bank_cfg_t = .{
        .ecc_mode = c.k_ra8_sram_ecc_no_check,
        .on_error = c.k_ra8_sram_on_error_interrupt,
        .enable_1bit_latch = false,
        .eccrgn = c.k_ra8_sram_region_off,
        .zero_init = false,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sram_set_mode(k_ra8_sram_test_bank_bad, &bank_cfg));
}

test "sram set_mode null cfg" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sram_set_mode(k_ra8_sram_test_bank_first, null));
}

test "sram set_eccrgn updates SRAMECCRGNn only" {
    prep();
    const cfg = makeDefaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_set_eccrgn(k_ra8_sram_test_bank_one, c.k_ra8_sram_region_384kb));
    const regs = c.ra8_sram_regs();
    try std.testing.expectEqual(
        @as(u8, c.k_ra8_sram_eccrgn_384kb),
        c.ra8_sram_eccrgn_ptr(regs, k_ra8_sram_test_bank_one).*,
    );
}

test "sram set_eccrgn bank3 over 128 KB rejected" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sram_set_eccrgn(k_ra8_sram_test_bank_last, c.k_ra8_sram_region_256kb));
}

test "sram init/deinit never touch SRAMWTSC" {
    prep();
    const regs = c.ra8_sram_regs();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_set_wait_state_for_clock(k_ra8_sram_test_iclk_high, k_ra8_sram_test_iclk_max));
    try std.testing.expectEqual(@as(u8, c.k_ra8_sram_wtsc_wten), regs.*.SRAMWTSC);

    const cfg = makeDefaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_init(&cfg));
    try std.testing.expectEqual(@as(u8, c.k_ra8_sram_wtsc_wten), regs.*.SRAMWTSC);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_deinit());
    try std.testing.expectEqual(@as(u8, c.k_ra8_sram_wtsc_wten), regs.*.SRAMWTSC);
}

test "sram set_wait_state_for_clock follows HUM threshold" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_set_wait_state_for_clock(k_ra8_sram_test_iclk_high, k_ra8_sram_test_iclk_max));
    const regs = c.ra8_sram_regs();
    try std.testing.expectEqual(@as(u8, c.k_ra8_sram_wtsc_wten), regs.*.SRAMWTSC);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_set_wait_state_for_clock(k_ra8_sram_test_iclk_low, k_ra8_sram_test_iclk_max));
    try std.testing.expectEqual(@as(u8, 0), regs.*.SRAMWTSC);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sram_set_wait_state_for_clock(0, k_ra8_sram_test_iclk_max));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sram_set_wait_state_for_clock(k_ra8_sram_test_iclk_high, 0));
}

test "sram status decodes per-bank flags" {
    prep();
    const cfg = makeDefaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_init(&cfg));

    const regs = c.ra8_sram_regs();
    regs.*.SRAMESR = c.k_ra8_sram_err_bank0_1bit | c.k_ra8_sram_err_bank3_2bit;
    regs.*.SRAMEAR[k_ra8_sram_test_bank_first][0] = k_ra8_sram_test_fault_addr;
    regs.*.SRAMEAR[k_ra8_sram_test_bank_last][1] = k_ra8_sram_test_fault_addr;

    var out: c.ra8_sram_status_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_get_status(&out));
    try std.testing.expectEqual(@as(u16, c.k_ra8_sram_err_bank0_1bit | c.k_ra8_sram_err_bank3_2bit), out.raw_esr);
    try std.testing.expectEqual(@as(u8, 0x01), out.one_bit_mask);
    try std.testing.expectEqual(@as(u8, 0x08), out.two_bit_mask);
    const want_abs: usize = c.k_ra8_sram_data_base_addr + k_ra8_sram_test_fault_addr;
    try std.testing.expectEqual(want_abs, out.addr_1bit[k_ra8_sram_test_bank_first]);
    try std.testing.expectEqual(want_abs, out.addr_2bit[k_ra8_sram_test_bank_last]);
}

test "sram status null out" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sram_get_status(null));
}

test "sram clear_status writes ESCLR" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_clear_status(c.k_ra8_sram_err_bank2_2bit));
    try std.testing.expectEqual(@as(u16, c.k_ra8_sram_err_bank2_2bit), c.ra8_sram_regs().*.SRAMESCLR);
}

test "sram clear_status rejects reserved bits" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sram_clear_status(0x0100));
}

test "sram clear_address writes single ESCLR bit" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_clear_address(k_ra8_sram_test_bank_one, c.k_ra8_sram_ear_slot_2bit));
    try std.testing.expectEqual(@as(u16, c.k_ra8_sram_err_bank1_2bit), c.ra8_sram_regs().*.SRAMESCLR);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sram_clear_address(k_ra8_sram_test_bank_bad, c.k_ra8_sram_ear_slot_1bit));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sram_clear_address(k_ra8_sram_test_bank_first, k_ra8_sram_test_slot_bad));
}

test "sram zero_init_bank writes 64-bit zero across the bank" {
    prep();
    const dst = c.ra8_sram_bank_data_ptr(k_ra8_sram_test_bank_last);
    const bytes = c.ra8_sram_bank_size_bytes(k_ra8_sram_test_bank_last);
    const words = bytes >> @intCast(c.k_ra8_sram_ecc_word_shift);
    for (0..words) |i| {
        dst[i] = k_t_dword_fill;
    }

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_zero_init_bank(k_ra8_sram_test_bank_last));
    for (0..words) |i| {
        try std.testing.expectEqual(@as(u64, 0), dst[i]);
    }
    try std.testing.expectEqual(@as(u8, 0), c.ra8_sram_cr_ptr(c.ra8_sram_regs(), k_ra8_sram_test_bank_last).*);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sram_zero_init_bank(k_ra8_sram_test_bank_bad));
}

test "sram self_test reports a staged 1-bit latch as caught" {
    prep();
    const cfg = makeDefaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_init(&cfg));

    const regs = c.ra8_sram_regs();
    regs.*.SRAMESR = c.k_ra8_sram_err_bank1_1bit;

    var caught = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_self_test(k_ra8_sram_test_bank_one, k_ra8_sram_test_probe_off, false, &caught));
    try std.testing.expect(caught);
    try std.testing.expectEqual(
        @as(u8, c.k_ra8_sram_cr_self_test_phase_verify),
        c.ra8_sram_cr_ptr(regs, k_ra8_sram_test_bank_one).*,
    );
}

test "sram self_test reports a staged 2-bit latch as caught" {
    prep();
    const cfg = makeDefaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_init(&cfg));
    c.ra8_sram_regs().*.SRAMESR = c.k_ra8_sram_err_bank1_2bit;

    var caught = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_self_test(k_ra8_sram_test_bank_one, k_ra8_sram_test_probe_off, true, &caught));
    try std.testing.expect(caught);
}

test "sram self_test reports not-caught without the expected latch" {
    prep();
    const cfg = makeDefaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_init(&cfg));

    var caught = true;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_self_test(k_ra8_sram_test_bank_one, k_ra8_sram_test_probe_off, false, &caught));
    try std.testing.expect(!caught);

    c.ra8_sram_regs().*.SRAMESR = c.k_ra8_sram_err_bank1_1bit;
    caught = true;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_self_test(k_ra8_sram_test_bank_one, k_ra8_sram_test_probe_off, true, &caught));
    try std.testing.expect(!caught);
}

test "sram self_test rejects bad probe offset" {
    prep();
    var caught = false;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sram_self_test(k_ra8_sram_test_bank_first, 7, false, &caught));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sram_self_test(k_ra8_sram_test_bank_first, 0xFFFFFFF8, false, &caught));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sram_self_test(k_ra8_sram_test_bank_first, k_ra8_sram_test_probe_off, false, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sram_self_test(k_ra8_sram_test_bank_bad, k_ra8_sram_test_probe_off, false, &caught));
}

test "sram get_bank_info reports static layout" {
    prep();
    var info: c.ra8_sram_bank_info_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_get_bank_info(k_ra8_sram_test_bank_one, &info));
    try std.testing.expectEqual(k_ra8_sram_test_bank_one, info.bank);
    try std.testing.expectEqual(@as(usize, c.k_ra8_sram_data_base_addr + c.k_ra8_sram_bank1_data_off), info.data_base);
    try std.testing.expectEqual(@as(u32, c.k_ra8_sram_bank012_size), info.data_size);
    try std.testing.expectEqual(@as(usize, c.k_ra8_sram_data_base_addr + c.k_ra8_sram_ecc_bank1_off), info.ecc_base);
    try std.testing.expectEqual(@as(u32, c.k_ra8_sram_ecc_bank012_sz), info.ecc_size);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_get_bank_info(k_ra8_sram_test_bank_last, &info));
    try std.testing.expectEqual(@as(u32, c.k_ra8_sram_bank3_size), info.data_size);
    try std.testing.expectEqual(@as(u32, c.k_ra8_sram_ecc_bank3_sz), info.ecc_size);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sram_get_bank_info(k_ra8_sram_test_bank_bad, &info));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sram_get_bank_info(k_ra8_sram_test_bank_first, null));
}

test "sram set_security writes SRAMSAR" {
    prep();
    const mask: u32 = c.k_ra8_sram_sar_bit_sa0 | c.k_ra8_sram_sar_bit_wtsa;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_set_security(mask));
    try std.testing.expectEqual(mask, c.ra8_sram_cpscu_regs().*.SRAMSAR);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sram_set_security(0xFFFFFFFF));
}

test "sram set_ecc_security writes SRAMESAR" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_set_ecc_security(true));
    try std.testing.expectEqual(@as(u32, c.k_ra8_sram_esar_bit_esa), c.ra8_sram_cpscu_regs().*.SRAMESAR);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_set_ecc_security(false));
    try std.testing.expectEqual(@as(u32, 0), c.ra8_sram_cpscu_regs().*.SRAMESAR);
}

test "sram set_boundary writes SRAMSABARn" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_set_boundary(k_ra8_sram_test_bank_mid, k_ra8_sram_test_sabar_off));
    try std.testing.expectEqual(k_ra8_sram_test_sabar_off, c.ra8_sram_cpscu_regs().*.SRAMSABAR[k_ra8_sram_test_bank_mid]);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sram_set_boundary(k_ra8_sram_test_bank_mid, k_ra8_sram_test_sabar_bad));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sram_set_boundary(k_ra8_sram_test_bank_bad, k_ra8_sram_test_sabar_off));
}

test "sram attach rejects null fn" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sram_attach_handler(null, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sram_attach_bank_handler(k_ra8_sram_test_bank_first, null, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sram_attach_bank_handler(k_ra8_sram_test_bank_bad, stubBankErrorCb, null));
}

test "sram dispatch fires global + bank callbacks" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_attach_handler(stubErrorCb, @ptrFromInt(k_ra8_sram_test_ctx_token)));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_sram_attach_bank_handler(k_ra8_sram_test_bank_mid, stubBankErrorCb, @ptrFromInt(k_ra8_sram_test_bank_ctx_token)),
    );

    c.ra8_sram_dispatch(k_ra8_sram_test_bank_mid, true, k_ra8_sram_test_fault_addr);
    try std.testing.expectEqual(@as(u32, 1), s_cb_count);
    try std.testing.expectEqual(k_ra8_sram_test_bank_mid, s_cb_last_bank);
    try std.testing.expect(s_cb_last_2bit);
    try std.testing.expectEqual(k_ra8_sram_test_fault_addr, s_cb_last_addr);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrFromInt(k_ra8_sram_test_ctx_token)), s_cb_last_ctx);

    try std.testing.expectEqual(@as(u32, 1), s_bank_cb_count);
    try std.testing.expectEqual(k_ra8_sram_test_bank_mid, s_bank_cb_last_bank);
    try std.testing.expect(s_bank_cb_last_2bit);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrFromInt(k_ra8_sram_test_bank_ctx_token)), s_bank_cb_last_ctx);

    c.ra8_sram_dispatch(k_ra8_sram_test_bank_bad, false, k_ra8_sram_test_fault_addr);
    try std.testing.expectEqual(@as(u32, 1), s_cb_count);
    try std.testing.expectEqual(@as(u32, 1), s_bank_cb_count);
}

test "sram dispatch_from_esr fans every set bit" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_attach_handler(stubErrorCb, @ptrFromInt(k_ra8_sram_test_ctx_token)));

    const regs = c.ra8_sram_regs();
    regs.*.SRAMESR = c.k_ra8_sram_err_bank0_1bit | c.k_ra8_sram_err_bank2_2bit | c.k_ra8_sram_err_bank3_1bit;
    regs.*.SRAMEAR[k_ra8_sram_test_bank_first][0] = k_t_ear_bank_first;
    regs.*.SRAMEAR[k_ra8_sram_test_bank_mid][1] = k_t_ear_bank_mid;
    regs.*.SRAMEAR[k_ra8_sram_test_bank_last][0] = k_t_ear_bank_last;

    var snapshot: c.ra8_sram_status_t = .{};
    const fired = c.ra8_sram_dispatch_from_esr(&snapshot);
    const want: u16 = c.k_ra8_sram_err_bank0_1bit | c.k_ra8_sram_err_bank2_2bit | c.k_ra8_sram_err_bank3_1bit;
    try std.testing.expectEqual(want, fired);
    try std.testing.expectEqual(@as(u32, 3), s_cb_count);
    try std.testing.expectEqual(fired, snapshot.raw_esr);
}

test "sram MC/DC: set_wait_state_for_clock 2-cond decision" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sram_set_wait_state_for_clock(k_ra8_sram_test_iclk_high, k_ra8_sram_test_iclk_max));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sram_set_wait_state_for_clock(0, k_ra8_sram_test_iclk_max));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sram_set_wait_state_for_clock(k_ra8_sram_test_iclk_high, 0));
}
